import { config, callRpc } from "./superbase.js";

const PIN_PATTERN = /^\d{6}$/;

function fail(code, status) {
  const error = new Error(code);
  error.status = status;
  throw error;
}

function toHex(bytes) {
  return Array.from(bytes, (byte) => byte.toString(16).padStart(2, "0")).join("");
}

function constantTimeEqual(a, b) {
  if (typeof a !== "string" || typeof b !== "string" || a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

export async function assertMerchantPin(env, userId, pin, options = {}) {
  if (!PIN_PATTERN.test(typeof pin === "string" ? pin : "")) {
    fail("MERCHANT_PIN_MUST_BE_6_DIGITS", 400);
  }

  const settings = config(env);
  const response = await fetch(
    settings.url + "/rest/v1/merchant_security?user_id=eq." +
      encodeURIComponent(userId) +
      "&select=pin_hash,pin_salt,pin_iterations,locked_until&limit=1",
    {
      headers: {
        apikey: settings.secretKey,
        authorization: "Bearer " + settings.secretKey,
        accept: "application/json",
      },
    }
  );
  if (!response.ok) fail("MERCHANT_PIN_SECURITY_UNAVAILABLE", 503);
  const rows = await response.json();
  const record = rows?.[0];
  if (!record?.pin_hash || !record?.pin_salt) fail("MERCHANT_PIN_NOT_SET", 409);

  if (record.locked_until && Date.parse(record.locked_until) > Date.now()) {
    fail("MERCHANT_PIN_TEMPORARILY_LOCKED", 423);
  }

  const iterations = Number(record.pin_iterations);
  if (
    !Number.isInteger(iterations) || iterations < 600000 || iterations > 1000000 ||
    !/^[a-f0-9]{32}$/.test(record.pin_salt) ||
    !/^[a-f0-9]{64}$/.test(record.pin_hash)
  ) fail("MERCHANT_PIN_CONFIGURATION_INVALID", 503);

  const salt = Uint8Array.from(record.pin_salt.match(/.{2}/g), (part) => parseInt(part, 16));
  const material = await crypto.subtle.importKey(
    "raw", new TextEncoder().encode(pin), "PBKDF2", false, ["deriveBits"]
  );
  const bits = await crypto.subtle.deriveBits(
    { name: "PBKDF2", hash: "SHA-256", salt, iterations }, material, 256
  );
  const valid = constantTimeEqual(toHex(new Uint8Array(bits)), record.pin_hash);

  const attempt = await callRpc(env, "record_merchant_pin_attempt", {
    p_user_id: userId,
    p_success: valid,
  });
  if (!Array.isArray(attempt) || attempt.length !== 1 || typeof attempt[0]?.is_locked !== "boolean") {
    fail("MERCHANT_PIN_SECURITY_UNAVAILABLE", 503);
  }
  if (attempt[0].is_locked) fail("MERCHANT_PIN_TEMPORARILY_LOCKED", 423);
  if (!valid) fail("MERCHANT_PIN_INVALID", 401);
  return options.returnHash === true ? record.pin_hash : true;
}
