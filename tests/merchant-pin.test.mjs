import test from "node:test";
import assert from "node:assert/strict";
import { webcrypto } from "node:crypto";
import { assertMerchantPin } from "../functions/_shared/merchant-pin.js";

if (!globalThis.crypto) globalThis.crypto = webcrypto;

const ENV = {
  SUPABASE_URL: "https://unit-test.supabase.co",
  SUPABASE_PUBLISHABLE_KEY: "sb_publishable_unit_test",
  SUPABASE_SECRET_KEY: "sb_secret_unit_test",
};
const USER_ID = "11111111-1111-4111-8111-111111111111";
const PIN = "826491";
const SALT = "0123456789abcdef0123456789abcdef";
const ITERATIONS = 600000;

async function hashPin(pin) {
  const salt = Uint8Array.from(SALT.match(/.{2}/g), (part) => parseInt(part, 16));
  const material = await crypto.subtle.importKey(
    "raw", new TextEncoder().encode(pin), "PBKDF2", false, ["deriveBits"]
  );
  const bits = await crypto.subtle.deriveBits(
    { name: "PBKDF2", hash: "SHA-256", salt, iterations: ITERATIONS }, material, 256
  );
  return Array.from(new Uint8Array(bits), (byte) => byte.toString(16).padStart(2, "0")).join("");
}

function response(data, status = 200) {
  return new Response(JSON.stringify(data), { status, headers: { "content-type": "application/json" } });
}

async function withFetch(record, attempt = [{ is_locked: false, locked_until: null, failed_attempts: 0 }], run) {
  const original = globalThis.fetch;
  const calls = [];
  globalThis.fetch = async (url, init = {}) => {
    const target = String(url);
    calls.push({ target, init });
    if (target.includes("/rest/v1/merchant_security?")) return response([record]);
    if (target.endsWith("/rest/v1/rpc/record_merchant_pin_attempt")) {
      const payload = JSON.parse(init.body);
      assert.equal(payload.p_user_id, USER_ID);
      return response(attempt);
    }
    throw new Error("Unexpected fetch " + target);
  };
  try { return await run(calls); } finally { globalThis.fetch = original; }
}

test("valid merchant PIN is verified and attempt is recorded", async () => {
  const pin_hash = await hashPin(PIN);
  await withFetch({ pin_hash, pin_salt: SALT, pin_iterations: ITERATIONS, locked_until: null },
    [{ is_locked: false, locked_until: null, failed_attempts: 0 }],
    async (calls) => {
      assert.equal(await assertMerchantPin(ENV, USER_ID, PIN), true);
      assert.equal(calls.length, 2);
      assert.equal(JSON.parse(calls[1].init.body).p_success, true);
    });
});

test("valid merchant PIN returns its hash only when explicitly requested", async () => {
  const pin_hash = await hashPin(PIN);
  await withFetch({ pin_hash, pin_salt: SALT, pin_iterations: ITERATIONS, locked_until: null },
    [{ is_locked: false, locked_until: null, failed_attempts: 0 }],
    async () => {
      assert.equal(await assertMerchantPin(ENV, USER_ID, PIN, { returnHash: true }), pin_hash);
    });
});

test("wrong merchant PIN is recorded and rejected", async () => {
  const pin_hash = await hashPin(PIN);
  await withFetch({ pin_hash, pin_salt: SALT, pin_iterations: ITERATIONS, locked_until: null },
    [{ is_locked: false, locked_until: null, failed_attempts: 1 }],
    async (calls) => {
      await assert.rejects(() => assertMerchantPin(ENV, USER_ID, "000000"),
        (error) => error.message === "MERCHANT_PIN_INVALID" && error.status === 401);
      assert.equal(JSON.parse(calls[1].init.body).p_success, false);
    });
});

test("malformed merchant PIN is rejected before database access", async () => {
  const original = globalThis.fetch;
  let called = false;
  globalThis.fetch = async () => { called = true; throw new Error("unexpected"); };
  try {
    await assert.rejects(() => assertMerchantPin(ENV, USER_ID, "1234"),
      (error) => error.message === "MERCHANT_PIN_MUST_BE_6_DIGITS" && error.status === 400);
    assert.equal(called, false);
  } finally { globalThis.fetch = original; }
});

test("database lock is authoritative even when a PIN matches", async () => {
  const pin_hash = await hashPin(PIN);
  await withFetch({ pin_hash, pin_salt: SALT, pin_iterations: ITERATIONS, locked_until: null },
    [{ is_locked: true, locked_until: "2026-12-04T20:00:00Z", failed_attempts: 5 }],
    async () => {
      await assert.rejects(() => assertMerchantPin(ENV, USER_ID, PIN),
        (error) => error.message === "MERCHANT_PIN_TEMPORARILY_LOCKED" && error.status === 423);
    });
});
