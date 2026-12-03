import test from "node:test";
import assert from "node:assert/strict";
import { webcrypto } from "node:crypto";
import { onRequestPost } from "../functions/api/pin/setup.js";

if (!globalThis.crypto) globalThis.crypto = webcrypto;

const USER_ID = "123e4567-e89b-42d3-a456-426614174000";
const env = {
  SUPABASE_URL: "https://example.supabase.co",
  SUPABASE_ANON_KEY: "test-publishable-key",
  SUPABASE_SERVICE_ROLE_KEY: "test-service-role-key",
};

function jsonResponse(data, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { "content-type": "application/json" },
  });
}

function request(pin = "2468") {
  return new Request("https://example.test/api/pin/setup", {
    method: "POST",
    headers: {
      authorization: "Bearer test-user-access-token",
      "content-type": "application/json",
    },
    body: JSON.stringify({ pin }),
  });
}

function installFetch({ securityStatus = 200, rpcStatus = 200, rpcBody = true } = {}) {
  const calls = [];
  globalThis.fetch = async (url, options = {}) => {
    calls.push({ url: String(url), options });
    if (String(url).endsWith("/auth/v1/user")) {
      return jsonResponse({ id: USER_ID });
    }
    if (String(url).includes("/rest/v1/profiles?")) {
      return jsonResponse([{ account_status: "active" }]);
    }
    if (String(url).includes("/rest/v1/user_security?")) {
      return securityStatus === 200 ? jsonResponse([]) : jsonResponse({ message: "private database detail" }, securityStatus);
    }
    if (String(url).endsWith("/rest/v1/rpc/store_user_pin_hash")) {
      return jsonResponse(rpcBody, rpcStatus);
    }
    throw new Error("UNEXPECTED_TEST_REQUEST");
  };
  return calls;
}

async function withCapturedLogs(run) {
  const entries = [];
  const originalError = console.error;
  const originalWarn = console.warn;
  console.error = (...args) => entries.push(args);
  console.warn = (...args) => entries.push(args);
  try {
    return { ...(await run()), entries };
  } finally {
    console.error = originalError;
    console.warn = originalWarn;
  }
}

test("PIN setup persists a salted PBKDF2 hash and returns configured status", async () => {
  const calls = installFetch();
  const response = await onRequestPost({ request: request(), env });
  const body = await response.json();
  assert.equal(response.status, 200);
  assert.deepEqual(body, { ok: true, pin_configured: true });

  const rpc = calls.find((call) => call.url.endsWith("/rest/v1/rpc/store_user_pin_hash"));
  assert.ok(rpc, "PIN hash must be persisted through the server RPC");
  const payload = JSON.parse(rpc.options.body);
  assert.equal(payload.p_user_id, USER_ID);
  assert.match(payload.p_pin_hash, /^[a-f0-9]{64}$/);
  assert.match(payload.p_pin_salt, /^[a-f0-9]{32}$/);
  assert.equal(payload.p_pin_iterations, 600000);
  assert.equal(payload.p_expected_current_hash, null);
  assert.notEqual(payload.p_pin_hash, "2468");
});

test("PIN setup rejects an RPC false result without exposing PIN material", async () => {
  installFetch({ rpcBody: false });
  const { response, entries } = await withCapturedLogs(async () => {
    const response = await onRequestPost({ request: request(), env });
    return { response };
  });
  const body = await response.json();
  assert.equal(response.status, 409);
  assert.deepEqual(body, { error: "PIN_SETUP_FAILED" });
  const logs = JSON.stringify(entries);
  assert.match(logs, /RPC_RETURNED_FALSE/);
  assert.doesNotMatch(logs, /2468|test-user-access-token|123e4567-e89b-42d3-a456-426614174000/);
});

test("PIN setup reports a safe diagnostic when the security record cannot be read", async () => {
  installFetch({ securityStatus: 500 });
  const { response, entries } = await withCapturedLogs(async () => {
    const response = await onRequestPost({ request: request(), env });
    return { response };
  });
  const body = await response.json();
  assert.equal(response.status, 503);
  assert.deepEqual(body, { error: "PIN_SETUP_UNAVAILABLE" });
  const logs = JSON.stringify(entries);
  assert.match(logs, /read_security_record/);
  assert.match(logs, /PIN_SECURITY_READ_FAILED/);
  assert.doesNotMatch(logs, /private database detail|2468|test-user-access-token|123e4567-e89b-42d3-a456-426614174000/);
});

test("PIN setup preserves a safe backend error code and never returns raw backend details", async () => {
  installFetch({ rpcStatus: 403, rpcBody: { message: "PIN_POLICY_REJECTED: private detail" } });
  const { response, entries } = await withCapturedLogs(async () => {
    const response = await onRequestPost({ request: request(), env });
    return { response };
  });
  const body = await response.json();
  assert.equal(response.status, 503);
  assert.deepEqual(body, { error: "PIN_SETUP_UNAVAILABLE" });
  const logs = JSON.stringify(entries);
  assert.match(logs, /PIN_POLICY_REJECTED/);
  assert.match(logs, /persist_pin_hash/);
  assert.doesNotMatch(logs, /private detail|2468|test-user-access-token|123e4567-e89b-42d3-a456-426614174000/);
});
