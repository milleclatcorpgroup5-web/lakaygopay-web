import { json, readJson, callRpc, config } from "../../_shared/superbase.js";
import { requireAdminRoles } from "../../_shared/security.js";

function objectPath(value) {
  return String(value || "").split("/").map(encodeURIComponent).join("/");
}
async function signKycObject(env, key) {
  const { url, secretKey } = config(env);
  const response = await fetch(url + "/storage/v1/object/sign/lg-kyc-private/" + objectPath(key), {
    method: "POST",
    headers: { apikey: secretKey, authorization: "Bearer " + secretKey, "content-type": "application/json" },
    body: JSON.stringify({ expiresIn: 300 })
  });
  if (!response.ok) return null;
  const data = await response.json();
  const signed = data.signedURL || data.signedUrl;
  return signed ? (signed.startsWith("http") ? signed : url + signed) : null;
}

export async function onRequestGet({ request, env }) {
  const access = await requireAdminRoles(request, env, ["super_admin", "risk_admin"], { requireFreshMfa: true });
  if (access.error) return access.error;
  try {
    const url = new URL(request.url);
    const status = url.searchParams.get("status") || null;
    const result = await callRpc(env, "admin_kyc_list_profiles", {
      p_status: status,
      p_limit: 100
    });
    const profiles = await Promise.all((result.profiles || []).map(async (profile) => ({
      ...profile,
      document_signed_url: await signKycObject(env, profile.document_object_key)
    })));
    return json({ ok: true, profiles });
  } catch (error) {
    console.error("ADMIN_KYC_LIST_FAILED", String(error?.message || "").slice(0, 80));
    return json({ error: "KYC_ADMIN_UNAVAILABLE" }, 503);
  }
}

export async function onRequestPatch({ request, env }) {
  const access = await requireAdminRoles(request, env, ["super_admin", "risk_admin"], { requireFreshMfa: true });
  if (access.error) return access.error;
  try {
    const body = await readJson(request, 2500);
    if (typeof body?.user_id !== "string" ||
        !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(body.user_id) ||
        !["under_review", "verified", "rejected", "needs_info"].includes(body?.decision) ||
        (body.review_note != null && (typeof body.review_note !== "string" || body.review_note.length > 1000))) {
      return json({ error: "INVALID_KYC_REVIEW" }, 400);
    }
    const result = await callRpc(env, "admin_kyc_review", {
      p_actor_user_id: access.user.id,
      p_user_id: body.user_id,
      p_decision: body.decision,
      p_review_note: body.review_note || null
    });
    return json({ ok: true, ...result });
  } catch (error) {
    console.error("ADMIN_KYC_REVIEW_FAILED", String(error?.message || "").slice(0, 80));
    return json({ error: "KYC_REVIEW_FAILED" }, 503);
  }
}
