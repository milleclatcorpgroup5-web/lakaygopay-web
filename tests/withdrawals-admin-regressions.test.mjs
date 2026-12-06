import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { webcrypto } from "node:crypto";
import { onRequestPost as createWithdrawal } from "../functions/api/withdrawals.js";
import { onRequestGet as getAdminRecords } from "../functions/api/admin/records.js";

if (!globalThis.crypto) globalThis.crypto = webcrypto;

const USER_ID = "11111111-1111-4111-8111-111111111111";
const WALLET_ID = "22222222-2222-4222-8222-222222222222";
const USER_JWT = "verified-withdrawal-user-token";
const PIN = "1234";
const SALT = "0123456789abcdef0123456789abcdef";
const ITERATIONS = 600000;
const ENV = {
  SUPABASE_URL: "https://unit-test.supabase.co",
  SUPABASE_PUBLISHABLE_KEY: "sb_publishable_unit_test",
  SUPABASE_SECRET_KEY: "sb_secret_unit_test",
  WITHDRAWAL_DATA_KEY: btoa(String.fromCharCode(...new Uint8Array(32))),
};

let pinHash;
async function hashPin(pin) {
  const salt = Uint8Array.from(SALT.match(/.{2}/g), (part) => parseInt(part, 16));
  const material = await crypto.subtle.importKey("raw", new TextEncoder().encode(pin), "PBKDF2", false, ["deriveBits"]);
  const bits = await crypto.subtle.deriveBits({ name: "PBKDF2", hash: "SHA-256", salt, iterations: ITERATIONS }, material, 256);
  return Array.from(new Uint8Array(bits), (byte) => byte.toString(16).padStart(2, "0")).join("");
}

function response(data, status = 200) {
  return new Response(JSON.stringify(data), { status, headers: { "content-type": "application/json" } });
}

function request(body, { pin = PIN, key = "withdrawal-test-key" } = {}) {
  const payload = { ...body };
  if (pin !== null) payload.pin = pin;
  return new Request("https://lakaygopay.test/api/withdrawals", {
    method: "POST",
    headers: {
      authorization: "Bearer " + USER_JWT,
      "content-type": "application/json",
      "idempotency-key": key,
    },
    body: JSON.stringify(payload),
  });
}

function installFetch({ walletMerchantId = null } = {}) {
  const calls = [];
  globalThis.fetch = async (url, init = {}) => {
    const target = String(url);
    const headers = new Headers(init.headers || {});
    const payload = init.body ? JSON.parse(init.body) : null;
    calls.push({ target, headers, payload });

    if (target.endsWith("/auth/v1/user")) {
      assert.equal(headers.get("authorization"), "Bearer " + USER_JWT);
      assert.equal(headers.get("apikey"), ENV.SUPABASE_PUBLISHABLE_KEY);
      return response({ id: USER_ID });
    }
    if (target.includes("/rest/v1/profiles?")) {
      assert.equal(headers.get("authorization"), "Bearer " + ENV.SUPABASE_SECRET_KEY);
      return response([{ account_status: "active" }]);
    }
    if (target.includes("/rest/v1/wallets?")) {
      assert.equal(headers.get("authorization"), "Bearer " + ENV.SUPABASE_SECRET_KEY);
      return response([{ merchant_id: walletMerchantId }]);
    }
    if (target.includes("/rest/v1/user_security?")) {
      assert.equal(headers.get("authorization"), "Bearer " + ENV.SUPABASE_SECRET_KEY);
      return response([{ pin_hash: pinHash, pin_salt: SALT, pin_iterations: ITERATIONS, locked_until: null }]);
    }
    if (target.endsWith("/rest/v1/rpc/record_customer_pin_attempt")) {
      assert.equal(headers.get("authorization"), "Bearer " + ENV.SUPABASE_SECRET_KEY);
      return response([{ is_locked: false, locked_until: null, failed_attempts: 0 }]);
    }
    if (target.endsWith("/rest/v1/rpc/create_withdrawal_request")) {
      assert.equal(headers.get("authorization"), "Bearer " + ENV.SUPABASE_SECRET_KEY);
      assert.equal(headers.get("apikey"), ENV.SUPABASE_SECRET_KEY);
      return response({ id: "33333333-3333-4333-8333-333333333333", status: "pending" });
    }
    throw new Error("Unexpected test fetch: " + target);
  };
  return calls;
}

test("withdrawal request validates PIN, encrypts destination data and uses an idempotency key", async () => {
  pinHash = pinHash || await hashPin(PIN);
  const calls = installFetch();
  const result = await createWithdrawal({
    request: request({
      wallet_id: WALLET_ID,
      amount: "50.00",
      destination_type: "moncash",
      destination_reference: "+50937000000",
    }),
    env: ENV,
  });
  assert.equal(result.status, 201);
  const body = await result.json();
  assert.equal(body.withdrawal.status, "pending");

  const pinAttempt = calls.find((call) => call.target.endsWith("/record_customer_pin_attempt"));
  const settlement = calls.find((call) => call.target.endsWith("/create_withdrawal_request"));
  assert.ok(pinAttempt);
  assert.ok(settlement);
  assert.ok(calls.findIndex((call) => call.target.includes("/user_security?")) < calls.indexOf(pinAttempt));
  assert.ok(calls.indexOf(pinAttempt) < calls.indexOf(settlement));
  assert.equal(settlement.payload.p_actor_user_id, USER_ID);
  assert.equal(settlement.payload.p_wallet_id, WALLET_ID);
  assert.equal(settlement.payload.p_amount, "50.00");
  assert.equal(settlement.payload.p_destination_type, "moncash");
  assert.equal(settlement.payload.p_idempotency_key, "withdrawal-test-key");
  assert.match(settlement.payload.p_destination_reference_encrypted, /^enc:v1:/);
  assert.equal(settlement.payload.p_destination_reference_encrypted.includes("+50937000000"), false);
});

test("withdrawal without a valid transaction PIN never calls the withdrawal RPC", async () => {
  pinHash = pinHash || await hashPin(PIN);
  const calls = installFetch();
  const result = await createWithdrawal({
    request: request({ wallet_id: WALLET_ID, amount: "50.00", destination_type: "moncash" }, { pin: null }),
    env: ENV,
  });
  assert.equal(result.status, 400);
  assert.deepEqual(await result.json(), { error: "PIN_MUST_BE_4_DIGITS" });
  assert.equal(calls.some((call) => call.target.endsWith("/create_withdrawal_request")), false);
});

test("Admin withdrawal records use the confirmed requester column and role scope", () => {
  const api = readFileSync(new URL("../functions/api/admin/records.js", import.meta.url), "utf8");
  const ui = readFileSync(new URL("../public/admin/admin.js", import.meta.url), "utf8");
  assert.match(api, /withdrawals:\s*\{\s*roles:\s*\["admin","finance_admin","risk_admin"\]/);
  assert.match(api, /withdrawal_requests\?select=id,requested_by_user_id,amount,currency,destination_type,status,created_at,updated_at/);
  assert.doesNotMatch(api, /withdrawal_requests\?select=[^"]*requested_by,/);
  assert.match(api, /requireAdminRoles\(request, env, definition\.roles\)/);
  assert.match(ui, /\["requested_by_user_id","Mande pa"\]/);
});

test("Admin rejects an unknown records type before attempting privileged access", async () => {
  const original = globalThis.fetch;
  let called = false;
  globalThis.fetch = async () => { called = true; throw new Error("unexpected fetch"); };
  try {
    const result = await getAdminRecords({
      request: new Request("https://lakaygopay.test/api/admin/records?type=unknown"),
      env: ENV,
    });
    assert.equal(result.status, 400);
    assert.deepEqual(await result.json(), { error: "ADMIN_RECORD_TYPE_INVALID" });
    assert.equal(called, false);
  } finally {
    globalThis.fetch = original;
  }
});
