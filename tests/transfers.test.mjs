import test from "node:test";
import assert from "node:assert/strict";
import { webcrypto } from "node:crypto";
import { onRequestPost as postTransfer } from "../functions/api/transfers.js";
import { onRequestPost as postLegacyTransfets } from "../functions/api/transfets.js";

if (!globalThis.crypto) globalThis.crypto = webcrypto;

const ENV = {
  SUPABASE_URL: "https://unit-test.supabase.co",
  SUPABASE_PUBLISHABLE_KEY: "sb_publishable_unit_test",
  SUPABASE_SECRET_KEY: "sb_secret_unit_test",
};
const USER_ID = "11111111-1111-4111-8111-111111111111";
const SENDER_WALLET = "22222222-2222-4222-8222-222222222222";
const RECIPIENT_WALLET = "33333333-3333-4333-8333-333333333333";
const USER_JWT = "verified-user-access-token";
const PIN = "1234";
const PIN_SALT = "0123456789abcdef0123456789abcdef";
const ITERATIONS = 600000;
const TRANSFER_ROW = {
  transfer_id: "44444444-4444-4444-8444-444444444444",
  ledger_transaction_id: "55555555-5555-4555-8555-555555555555",
  transfer_status: "posted",
  transfer_amount: "12.50",
  transfer_currency: "HTG",
  idempotent_replay: false,
};

let pinHash;

async function hashPin(pin) {
  const salt = Uint8Array.from(PIN_SALT.match(/.{2}/g), (part) => parseInt(part, 16));
  const material = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(pin),
    "PBKDF2",
    false,
    ["deriveBits"]
  );
  const bits = await crypto.subtle.deriveBits(
    { name: "PBKDF2", hash: "SHA-256", salt, iterations: ITERATIONS },
    material,
    256
  );
  return Array.from(new Uint8Array(bits), (byte) => byte.toString(16).padStart(2, "0")).join("");
}

function response(data, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { "content-type": "application/json" },
  });
}

function request(path, options = {}) {
  const key = options.key || "transfer-test-key-01";
  const body = {
    sender_wallet_id: options.senderWalletId || SENDER_WALLET,
    recipient_wallet_id: RECIPIENT_WALLET,
    amount: "12.50",
    note: "  tès  ",
    ...(options.extraBody || {}),
  };
  if (Object.prototype.hasOwnProperty.call(options, "pin")) {
    if (options.pin !== undefined) body.pin = options.pin;
  } else {
    body.pin = PIN;
  }
  return new Request("https://lakaygopay.test" + path, {
    method: "POST",
    headers: {
      authorization: "Bearer " + USER_JWT,
      "content-type": "application/json",
      "idempotency-key": key,
    },
    body: JSON.stringify(body),
  });
}

function installFetch({ validPinHash = pinHash, lockedUntil = null, attemptResult = null, onTransferRpc = null } = {}) {
  const calls = [];
  globalThis.fetch = async (url, init = {}) => {
    const target = String(url);
    const headers = new Headers(init.headers || {});
    calls.push({ url: target, method: init.method || "GET", headers, body: init.body });

    if (target.endsWith("/auth/v1/user")) {
      assert.equal(headers.get("authorization"), "Bearer " + USER_JWT);
      assert.equal(headers.get("apikey"), ENV.SUPABASE_PUBLISHABLE_KEY);
      return response({ id: USER_ID });
    }
    if (target.includes("/rest/v1/profiles?")) {
      assert.equal(headers.get("authorization"), "Bearer " + ENV.SUPABASE_SECRET_KEY);
      return response([{ account_status: "active" }]);
    }
    if (target.includes("/rest/v1/wallets?id=eq.")) {
      assert.equal(headers.get("authorization"), "Bearer " + ENV.SUPABASE_SECRET_KEY);
      return response([{ merchant_id: null }]);
    }
    if (target.includes("/rest/v1/user_security?")) {
      assert.equal(headers.get("authorization"), "Bearer " + ENV.SUPABASE_SECRET_KEY);
      return response([{
        pin_hash: validPinHash,
        pin_salt: PIN_SALT,
        pin_iterations: ITERATIONS,
        locked_until: lockedUntil,
      }]);
    }
    if (target.endsWith("/rest/v1/rpc/record_customer_pin_attempt")) {
      assert.equal(headers.get("authorization"), "Bearer " + ENV.SUPABASE_SECRET_KEY);
      const payload = JSON.parse(init.body);
      assert.equal(payload.p_user_id, USER_ID);
      calls.at(-1).payload = payload;
      const result = typeof attemptResult === "function"
        ? attemptResult(payload)
        : (attemptResult || { is_locked: false, locked_until: null, failed_attempts: payload.p_success ? 0 : 1 });
      return response([result]);
    }
    if (target.endsWith("/rest/v1/rpc/transfer_funds_server_authorized")) {
      // Critical regression check: money movement is invoked only through the
      // server-authorized wrapper after JWT, active-account and PIN validation.
      assert.equal(headers.get("authorization"), "Bearer " + ENV.SUPABASE_SECRET_KEY);
      assert.equal(headers.get("apikey"), ENV.SUPABASE_SECRET_KEY);
      const payload = JSON.parse(init.body);
      calls.at(-1).payload = payload;
      if (onTransferRpc) return onTransferRpc(payload, calls);
      return response([TRANSFER_ROW]);
    }
    if (target.endsWith("/rest/v1/rpc/post_wallet_transfer")) {
      assert.fail("Legacy incompatible post_wallet_transfer RPC must never be called");
    }
    throw new Error("Unexpected test fetch: " + target);
  };
  return calls;
}

test("POST /api/transfers uses the server-authorized transfer RPC after PIN validation", async () => {
  pinHash = pinHash || await hashPin(PIN);
  const calls = installFetch();
  const result = await postTransfer({ request: request("/api/transfers"), env: ENV });
  assert.equal(result.status, 200);
  const body = await result.json();
  assert.equal(body.ok, true);
  assert.equal(body.transfer.transfer_status, "posted");

  const attempt = calls.find((item) => item.url.endsWith("/record_customer_pin_attempt"));
  assert.equal(attempt.payload.p_success, true);
  const transfer = calls.find((item) => item.url.endsWith("/transfer_funds_server_authorized"));
  assert.ok(transfer);
  assert.deepEqual(transfer.payload, {
    p_actor_user_id: USER_ID,
    p_sender_wallet_id: SENDER_WALLET,
    p_recipient_wallet_id: RECIPIENT_WALLET,
    p_amount: "12.50",
    p_note: "tès",
    p_idempotency_key: "transfer-test-key-01",
  });
});

test("missing 4-digit PIN is rejected before any transfer RPC", async () => {
  pinHash = pinHash || await hashPin(PIN);
  const calls = installFetch();
  const result = await postTransfer({
    request: request("/api/transfers", { pin: undefined }),
    env: ENV,
  });
  assert.equal(result.status, 400);
  assert.deepEqual(await result.json(), { error: "PIN_MUST_BE_4_DIGITS" });
  assert.equal(calls.some((item) => item.url.endsWith("/transfer_funds_server_authorized")), false);
});

test("incorrect PIN is recorded and cannot initiate a transfer", async () => {
  pinHash = pinHash || await hashPin(PIN);
  const calls = installFetch();
  const result = await postTransfer({
    request: request("/api/transfers", { pin: "0000" }),
    env: ENV,
  });
  assert.equal(result.status, 401);
  assert.deepEqual(await result.json(), { error: "PIN_INVALID" });
  const attempt = calls.find((item) => item.url.endsWith("/record_customer_pin_attempt"));
  assert.equal(attempt.payload.p_success, false);
  assert.equal(calls.some((item) => item.url.endsWith("/transfer_funds_server_authorized")), false);
});

test("legacy /api/transfets path cannot bypass the mandatory PIN", async () => {
  pinHash = pinHash || await hashPin(PIN);
  const calls = installFetch();
  const result = await postLegacyTransfets({
    request: request("/api/transfets", { pin: undefined }),
    env: ENV,
  });
  assert.equal(result.status, 400);
  assert.deepEqual(await result.json(), { error: "PIN_MUST_BE_4_DIGITS" });
  assert.equal(calls.some((item) => item.url.endsWith("/transfer_funds_server_authorized")), false);
});


test("PIN lock blocks a correct PIN and prevents the transfer RPC", async () => {
  pinHash = pinHash || await hashPin(PIN);
  const calls = installFetch({ lockedUntil: new Date(Date.now() + 15 * 60 * 1000).toISOString() });
  const result = await postTransfer({ request: request("/api/transfers"), env: ENV });
  assert.equal(result.status, 423);
  assert.deepEqual(await result.json(), { error: "PIN_TEMPORARILY_LOCKED" });
  assert.equal(calls.some((item) => item.url.endsWith("/transfer_funds_server_authorized")), false);
});

test("third failed PIN attempt activates the lock and cannot post a transfer", async () => {
  pinHash = pinHash || await hashPin(PIN);
  const calls = installFetch({
    attemptResult: { is_locked: true, locked_until: new Date(Date.now() + 15 * 60 * 1000).toISOString(), failed_attempts: 3 },
  });
  const result = await postTransfer({ request: request("/api/transfers", { pin: "0000" }), env: ENV });
  assert.equal(result.status, 423);
  assert.deepEqual(await result.json(), { error: "PIN_TEMPORARILY_LOCKED" });
  assert.equal(calls.some((item) => item.url.endsWith("/transfer_funds_server_authorized")), false);
});

test("network response loss returns 503 and a same-key retry receives the idempotent result", async () => {
  pinHash = pinHash || await hashPin(PIN);
  let rpcCalls = 0;
  let committed = false;
  const calls = installFetch({
    onTransferRpc: async () => {
      rpcCalls += 1;
      if (rpcCalls === 1) {
        // Model a commit that succeeded in Postgres but whose HTTP response was lost.
        committed = true;
        throw new TypeError("simulated connection reset after commit");
      }
      assert.equal(committed, true);
      return response([{ ...TRANSFER_ROW, idempotent_replay: true }]);
    },
  });
  const first = await postTransfer({ request: request("/api/transfers", { key: "retry-after-network-01" }), env: ENV });
  assert.equal(first.status, 503);
  assert.deepEqual(await first.json(), { error: "BACKEND_OPERATION_UNAVAILABLE" });

  const retry = await postTransfer({ request: request("/api/transfers", { key: "retry-after-network-01" }), env: ENV });
  assert.equal(retry.status, 200);
  const body = await retry.json();
  assert.equal(body.transfer.transfer_id, TRANSFER_ROW.transfer_id);
  assert.equal(body.transfer.idempotent_replay, true);
  assert.equal(rpcCalls, 2);
  const rpcKeys = calls.filter((item) => item.url.endsWith("/transfer_funds_server_authorized"))
    .map((item) => item.payload.p_idempotency_key);
  assert.deepEqual(rpcKeys, ["retry-after-network-01", "retry-after-network-01"]);
});

test("simultaneous same-key requests resolve to one committed transfer", async () => {
  pinHash = pinHash || await hashPin(PIN);
  let rpcCalls = 0;
  let commitCount = 0;
  let sharedCommit;
  const calls = installFetch({
    onTransferRpc: async () => {
      rpcCalls += 1;
      if (!sharedCommit) {
        sharedCommit = new Promise((resolve) => {
          setTimeout(() => {
            commitCount += 1;
            resolve(TRANSFER_ROW);
          }, 15);
        });
        return response([await sharedCommit]);
      }
      const row = await sharedCommit;
      return response([{ ...row, idempotent_replay: true }]);
    },
  });
  const req = () => postTransfer({ request: request("/api/transfers", { key: "parallel-transfer-0001" }), env: ENV });
  const results = await Promise.all([req(), req()]);
  const bodies = await Promise.all(results.map((item) => item.json()));
  assert.deepEqual(results.map((item) => item.status), [200, 200]);
  assert.equal(rpcCalls, 2);
  assert.equal(commitCount, 1);
  assert.equal(bodies[0].transfer.transfer_id, bodies[1].transfer.transfer_id);
  assert.deepEqual(bodies.map((item) => item.transfer.idempotent_replay).sort(), [false, true]);
});

test("another user's wallet cannot be spent by spoofing the actor in the request body", async () => {
  pinHash = pinHash || await hashPin(PIN);
  const otherWallet = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa";
  const otherUser = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb";
  const calls = installFetch({
    onTransferRpc: async (payload) => {
      assert.equal(payload.p_actor_user_id, USER_ID, "actor must come from the verified JWT, not request JSON");
      assert.equal(payload.p_sender_wallet_id, otherWallet);
      assert.notEqual(payload.p_actor_user_id, otherUser);
      return response({ message: "SENDER_WALLET_FORBIDDEN" }, 400);
    },
  });
  const result = await postTransfer({
    request: request("/api/transfers", {
      senderWalletId: otherWallet,
      extraBody: { actor_user_id: otherUser, p_actor_user_id: otherUser },
    }),
    env: ENV,
  });
  assert.equal(result.status, 400);
  assert.deepEqual(await result.json(), { error: "SENDER_WALLET_FORBIDDEN" });
  assert.equal(calls.some((item) => item.url.endsWith("/transfer_funds_server_authorized")), true);
});
