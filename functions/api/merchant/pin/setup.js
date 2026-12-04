import { json, requireUser, callRpc, readJson } from "../../../_shared/superbase.js";

const ITERATIONS = 600000;
const WEAK_PINS = new Set([
  "000000","111111","222222","333333","444444","555555","666666","777777","888888","999999",
  "123456","234567","345678","456789","654321","543210","432109","987654","121212","112233","123123"
]);

function toHex(bytes) {
  return Array.from(bytes, (byte) => byte.toString(16).padStart(2, "0")).join("");
}

async function derivePinHash(pin, saltHex) {
  const salt = Uint8Array.from(saltHex.match(/.{2}/g), (part) => parseInt(part, 16));
  const material = await crypto.subtle.importKey(
    "raw", new TextEncoder().encode(pin), "PBKDF2", false, ["deriveBits"]
  );
  const bits = await crypto.subtle.deriveBits(
    { name: "PBKDF2", hash: "SHA-256", salt, iterations: ITERATIONS }, material, 256
  );
  return toHex(new Uint8Array(bits));
}

export async function onRequestPost({ request, env }) {
  try {
    const auth = await requireUser(request, env);
    if (auth.error) return auth.error;
    const body = await readJson(request, 2000);
    const pin = typeof body?.pin === "string" ? body.pin : "";
    if (!/^\d{6}$/.test(pin)) return json({ error: "MERCHANT_PIN_MUST_BE_6_DIGITS" }, 400);
    if (WEAK_PINS.has(pin) || /^([0-9])\1{5}$/.test(pin)) {
      return json({ error: "MERCHANT_PIN_TOO_WEAK" }, 400);
    }

    const salt = toHex(crypto.getRandomValues(new Uint8Array(16)));
    const pinHash = await derivePinHash(pin, salt);
    const saved = await callRpc(env, "store_merchant_pin_hash", {
      p_user_id: auth.user.id,
      p_pin_hash: pinHash,
      p_pin_salt: salt,
      p_pin_iterations: ITERATIONS
    });
    if (saved !== true) return json({ error: "MERCHANT_PIN_ALREADY_SET" }, 409);
    return json({ ok: true, pin_configured: true });
  } catch (error) {
    const code = String(error?.message || "");
    if (code.includes("MERCHANT_OR_AGENT_ACCOUNT_NOT_ACTIVE")) {
      return json({ error: "MERCHANT_OR_AGENT_ACCOUNT_NOT_ACTIVE" }, 403);
    }
    return json({ error: "MERCHANT_PIN_SETUP_UNAVAILABLE" }, 503);
  }
}
