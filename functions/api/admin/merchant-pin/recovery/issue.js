import { json, callRpc, readJson, validUuid } from "../../../../_shared/superbase.js";
import { requireAdminRoles } from "../../../../_shared/security.js";

function toHex(bytes) {
  return Array.from(bytes, (byte) => byte.toString(16).padStart(2, "0")).join("");
}

async function sha256(value) {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
  return toHex(new Uint8Array(digest));
}

const VERIFICATION_METHODS = new Set([
  "callback_registered_phone",
  "in_person_government_id",
  "verified_document_review"
]);

export async function onRequestPost({ request, env }) {
  const auth = await requireAdminRoles(request, env, ["admin", "risk_admin"], { requireFreshMfa: true });
  if (auth.error) return auth.error;

  try {
    const body = await readJson(request, 4000);
    const userId = typeof body?.user_id === "string" ? body.user_id.trim() : "";
    const reason = typeof body?.reason === "string" ? body.reason.trim() : "";
    const method = typeof body?.identity_verification_method === "string"
      ? body.identity_verification_method
      : "";

    if (!validUuid(userId)) return json({ error: "INVALID_USER_ID" }, 400);
    if (reason.length < 10 || reason.length > 1000) {
      return json({ error: "MERCHANT_PIN_RECOVERY_REASON_INVALID" }, 400);
    }
    if (!VERIFICATION_METHODS.has(method)) {
      return json({ error: "MERCHANT_PIN_RECOVERY_METHOD_INVALID" }, 400);
    }

    const recoveryCode = toHex(crypto.getRandomValues(new Uint8Array(32)));
    const challengeHash = await sha256(recoveryCode);
    const issued = await callRpc(env, "issue_merchant_pin_recovery_challenge", {
      p_user_id: userId,
      p_admin_user_id: auth.user.id,
      p_challenge_hash: challengeHash,
      p_identity_verification_method: method,
      p_reason: reason
    });
    if (issued !== true) return json({ error: "MERCHANT_PIN_RECOVERY_ISSUE_FAILED" }, 409);

    return json({
      ok: true,
      recovery_code: recoveryCode,
      expires_in_seconds: 600,
      single_use: true,
      delivery_instruction: "Share this code only with the account holder after verified out-of-band identity confirmation. It is shown once."
    });
  } catch (error) {
    const code = String(error?.message || "");
    if (code.includes("MERCHANT_OR_AGENT_ACCOUNT_NOT_ACTIVE")) {
      return json({ error: "MERCHANT_OR_AGENT_ACCOUNT_NOT_ACTIVE" }, 403);
    }
    if (code.includes("MERCHANT_PIN_RECOVERY_ADMIN_NOT_AUTHORIZED")) {
      return json({ error: "MERCHANT_PIN_RECOVERY_ADMIN_NOT_AUTHORIZED" }, 403);
    }
    if (code.includes("MERCHANT_PIN_RECOVERY_ARGUMENT_INVALID")) {
      return json({ error: "MERCHANT_PIN_RECOVERY_ARGUMENT_INVALID" }, 400);
    }
    console.error("MERCHANT_PIN_RECOVERY_ISSUE_FAILED", JSON.stringify({
      error_name: String(error?.name || "Error").slice(0, 40)
    }));
    return json({ error: "MERCHANT_PIN_RECOVERY_ISSUE_UNAVAILABLE" }, 503);
  }
}
