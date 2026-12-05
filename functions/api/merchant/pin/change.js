import { json, requireUser, callRpc, readJson } from "../../../_shared/superbase.js";
import { assertMerchantPin } from "../../../_shared/merchant-pin.js";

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
    const currentPin = typeof body?.current_pin === "string" ? body.current_pin : "";
    const newPin = typeof body?.new_pin === "string" ? body.new_pin : "";
    const confirmPin = typeof body?.confirm_pin === "string" ? body.confirm_pin : "";

    if (!/^\d{6}$/.test(currentPin)) return json({ error: "CURRENT_MERCHANT_PIN_REQUIRED" }, 400);
    if (!/^\d{6}$/.test(newPin)) return json({ error: "MERCHANT_PIN_MUST_BE_6_DIGITS" }, 400);
    if (newPin !== confirmPin) return json({ error: "MERCHANT_PIN_CONFIRMATION_MISMATCH" }, 400);
    if (newPin === currentPin) return json({ error: "MERCHANT_PIN_MUST_DIFFER_FROM_CURRENT" }, 400);
    if (WEAK_PINS.has(newPin) || /^([0-9])\1{5}$/.test(newPin)) {
      return json({ error: "MERCHANT_PIN_TOO_WEAK" }, 400);
    }

    const expectedCurrentHash = await assertMerchantPin(env, auth.user.id, currentPin, { returnHash: true });
    const salt = toHex(crypto.getRandomValues(new Uint8Array(16)));
    const pinHash = await derivePinHash(newPin, salt);
    const saved = await callRpc(env, "rotate_merchant_pin_hash", {
      p_user_id: auth.user.id,
      p_expected_current_hash: expectedCurrentHash,
      p_pin_hash: pinHash,
      p_pin_salt: salt,
      p_pin_iterations: ITERATIONS
    });
    if (saved !== true) return json({ error: "MERCHANT_PIN_CHANGE_CONFLICT" }, 409);
    return json({ ok: true, pin_changed: true });
  } catch (error) {
    const code = String(error?.message || "");
    const status = Number(error?.status) || 503;
    if (["MERCHANT_PIN_MUST_BE_6_DIGITS","MERCHANT_PIN_NOT_SET","MERCHANT_PIN_TEMPORARILY_LOCKED","MERCHANT_PIN_INVALID","MERCHANT_PIN_TOO_WEAK"].includes(code)) {
      return json({ error: code }, status);
    }
    if (code.includes("MERCHANT_OR_AGENT_ACCOUNT_NOT_ACTIVE")) {
      return json({ error: "MERCHANT_OR_AGENT_ACCOUNT_NOT_ACTIVE" }, 403);
    }
    return json({ error: "MERCHANT_PIN_CHANGE_UNAVAILABLE" }, 503);
  }
}
