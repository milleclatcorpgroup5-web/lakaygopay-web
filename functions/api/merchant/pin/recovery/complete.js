import { json, requireUser, callRpc, readJson } from "../../../../_shared/superbase.js";

const ITERATIONS = 600000;
const WEAK_PINS = new Set([
  "000000","111111","222222","333333","444444","555555","666666","777777","888888","999999",
  "123456","234567","345678","456789","654321","543210","432109","987654","121212","112233","123123"
]);

function toHex(bytes) {
  return Array.from(bytes, (byte) => byte.toString(16).padStart(2, "0")).join("");
}

async function sha256(value) {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
  return toHex(new Uint8Array(digest));
}

async function derivePinHash(pin, saltHex) {
  const salt = Uint8Array.from(saltHex.match(/.{2}/g), (part) => parseInt(part, 16));
  const material = await crypto.subtle.importKey(
    "raw", new TextEncoder().encode(pin), "PBKDF2", false, ["deriveBits"]
  );
  const bits = await crypto.subtle.deriveBits(
    { name: "PBKDF2", hash: "SHA-256", salt, iterations: ITERATIONS },
    material,
    256
  );
  return toHex(new Uint8Array(bits));
}

export async function onRequestPost({ request, env }) {
  try {
    const auth = await requireUser(request, env);
    if (auth.error) return auth.error;
    const body = await readJson(request, 3000);
    const recoveryCode = typeof body?.recovery_code === "string" ? body.recovery_code.trim().toLowerCase() : "";
    const newPin = typeof body?.new_pin === "string" ? body.new_pin : "";
    const confirmPin = typeof body?.confirm_pin === "string" ? body.confirm_pin : "";

    if (!/^[a-f0-9]{64}$/.test(recoveryCode)) {
      return json({ error: "MERCHANT_PIN_RECOVERY_CHALLENGE_INVALID" }, 400);
    }
    if (!/^\d{6}$/.test(newPin)) return json({ error: "MERCHANT_PIN_MUST_BE_6_DIGITS" }, 400);
    if (newPin !== confirmPin) return json({ error: "MERCHANT_PIN_CONFIRMATION_MISMATCH" }, 400);
    if (WEAK_PINS.has(newPin) || /^([0-9])\1{5}$/.test(newPin)) {
      return json({ error: "MERCHANT_PIN_TOO_WEAK" }, 400);
    }

    const salt = toHex(crypto.getRandomValues(new Uint8Array(16)));
    const pinHash = await derivePinHash(newPin, salt);
    const challengeHash = await sha256(recoveryCode);
    const recovered = await callRpc(env, "complete_merchant_pin_recovery", {
      p_user_id: auth.user.id,
      p_challenge_hash: challengeHash,
      p_pin_hash: pinHash,
      p_pin_salt: salt,
      p_pin_iterations: ITERATIONS
    });
    if (recovered !== true) return json({ error: "MERCHANT_PIN_RECOVERY_CHALLENGE_INVALID" }, 401);
    return json({ ok: true, pin_recovered: true });
  } catch (error) {
    const code = String(error?.message || "");
    if (code.includes("MERCHANT_PIN_RECOVERY_CHALLENGE_INVALID")) {
      return json({ error: "MERCHANT_PIN_RECOVERY_CHALLENGE_INVALID" }, 401);
    }
    if (code.includes("MERCHANT_OR_AGENT_ACCOUNT_NOT_ACTIVE")) {
      return json({ error: "MERCHANT_OR_AGENT_ACCOUNT_NOT_ACTIVE" }, 403);
    }
    if (code.includes("MERCHANT_PIN_CONFIGURATION_INVALID")) {
      return json({ error: "MERCHANT_PIN_CONFIGURATION_INVALID" }, 400);
    }
    console.error("MERCHANT_PIN_RECOVERY_COMPLETE_FAILED", JSON.stringify({
      error_name: String(error?.name || "Error").slice(0, 40)
    }));
    return json({ error: "MERCHANT_PIN_RECOVERY_UNAVAILABLE" }, 503);
  }
}
