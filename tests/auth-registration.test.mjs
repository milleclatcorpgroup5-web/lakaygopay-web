import test from "node:test";
import assert from "node:assert/strict";
import { onRequestPost } from "../functions/api/auth/register.js";

const env = {
  SUPABASE_URL: "https://signup-test.supabase.co",
  SUPABASE_PUBLISHABLE_KEY: "sb_publishable_signup_test",
  SUPABASE_SECRET_KEY: "sb_secret_signup_test",
};

const location = {
  latitude: 18.5112,
  longitude: -72.2852,
  accuracy_m: 45,
};

function request(body) {
  return new Request("https://lakaygopay.test/api/auth/register", {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify(body),
  });
}

function authResponse({ session = true } = {}) {
  return new Response(JSON.stringify({
    user: {
      id: "11111111-1111-4111-8111-111111111111",
      email: "new.user@example.test",
      identities: [{ identity_id: "identity-1" }],
    },
    session: session ? {
      access_token: "unit-access-token",
      refresh_token: "unit-refresh-token",
    } : null,
  }), { status: 200, headers: { "content-type": "application/json" } });
}

test("customer signup sends profile and GPS metadata to Supabase Auth without sending transaction PIN", async () => {
  let sent;
  globalThis.fetch = async (url, init) => {
    assert.equal(String(url), env.SUPABASE_URL + "/auth/v1/signup");
    sent = JSON.parse(init.body);
    return authResponse();
  };
  const result = await onRequestPost({ request: request({
    account_type: "personal",
    first_name: "Jean",
    last_name: "Pierre",
    date_of_birth: "2000-01-01",
    phone: "+50937000000",
    email: "new.user@example.test",
    password: "a-strong-password",
    location,
  }), env });
  assert.equal(result.status, 201);
  const body = await result.json();
  assert.equal(body.needs_email_confirmation, false);
  assert.ok(body.session.access_token);
  assert.equal(sent.data.first_name, "Jean");
  assert.equal(sent.data.last_name, "Pierre");
  assert.equal(sent.data.phone, "+50937000000");
  assert.deepEqual(sent.data.signup_location, {
    latitude: 18.5112,
    longitude: -72.2852,
    accuracy_m: 45,
    captured_at: sent.data.signup_location.captured_at,
  });
  assert.equal("pin" in sent.data, false);
  assert.equal("password" in sent.data, false);
});

test("merchant signup stores business and responsible-contact metadata with GPS", async () => {
  let sent;
  globalThis.fetch = async (_url, init) => {
    sent = JSON.parse(init.body);
    return authResponse();
  };
  const result = await onRequestPost({ request: request({
    account_type: "merchant",
    business_name: "Boutik Lakay",
    business_type: "company",
    responsible_name: "Marie Joseph",
    responsible_phone: "+50937000001",
    business_phone: "+50937000002",
    email: "merchant@example.test",
    password: "a-strong-password",
    location,
  }), env });
  assert.equal(result.status, 201);
  assert.equal(sent.data.business_name, "Boutik Lakay");
  assert.equal(sent.data.business_type, "company");
  assert.equal(sent.data.responsible_name, "Marie Joseph");
  assert.equal(sent.data.responsible_phone, "+50937000001");
  assert.equal(sent.data.business_phone, "+50937000002");
  assert.deepEqual(sent.data.signup_location.latitude, location.latitude);
  assert.deepEqual(sent.data.signup_location.longitude, location.longitude);
  assert.equal("pin" in sent.data, false);
});

test("signup exposes the email-confirmation blocker when Supabase returns no session", async () => {
  globalThis.fetch = async () => authResponse({ session: false });
  const result = await onRequestPost({ request: request({
    account_type: "personal",
    first_name: "Jean",
    last_name: "Pierre",
    date_of_birth: "2000-01-01",
    phone: "+50937000000",
    email: "new.user@example.test",
    password: "a-strong-password",
    location,
  }), env });
  assert.equal(result.status, 201);
  const body = await result.json();
  assert.equal(body.needs_email_confirmation, true);
  assert.equal(body.session, null);
  assert.equal(body.verification_method, "email_otp");
});

test("signup rejects missing or invalid GPS coordinates before calling Supabase", async () => {
  let called = false;
  globalThis.fetch = async () => { called = true; throw new Error("must not call auth"); };
  const result = await onRequestPost({ request: request({
    account_type: "personal",
    first_name: "Jean",
    last_name: "Pierre",
    date_of_birth: "2000-01-01",
    phone: "+50937000000",
    email: "new.user@example.test",
    password: "a-strong-password",
    location: { latitude: 91, longitude: -72, accuracy_m: 20 },
  }), env });
  assert.equal(result.status, 400);
  assert.deepEqual(await result.json(), { error: "VALID_LOCATION_REQUIRED" });
  assert.equal(called, false);
});
