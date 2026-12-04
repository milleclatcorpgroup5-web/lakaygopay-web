import { json, callRpc, readJson, validUuid } from "../../../_shared/superbase.js";
import { requireAdminRoles } from "../../../_shared/security.js";

const DECISIONS = new Set(["under_review", "needs_info", "approved", "rejected"]);

export async function onRequestPost({ request, env }) {
  try {
    const auth = await requireAdminRoles(request, env, ["admin", "risk_admin"], { requireFreshMfa: true });
    if (auth.error) return auth.error;
    const body = await readJson(request, 5000);
    if (!validUuid(body?.application_id)) return json({ error: "INVALID_APPLICATION_ID" }, 400);
    if (!DECISIONS.has(body?.decision)) return json({ error: "INVALID_PARTNER_DECISION" }, 400);
    if (body?.admin_note != null && (typeof body.admin_note !== "string" || body.admin_note.trim().length > 1000)) {
      return json({ error: "ADMIN_NOTE_TOO_LONG" }, 400);
    }
    const result = await callRpc(env, "review_partner_application", {
      p_admin_user_id: auth.user.id,
      p_application_id: body.application_id,
      p_decision: body.decision,
      p_admin_note: body.admin_note?.trim() || null
    });
    return json({ ok: true, result });
  } catch (error) {
    const message = String(error?.message || "");
    if (message.includes("PARTNER_APPLICATION_NOT_REVIEWABLE")) return json({ error: "PARTNER_APPLICATION_NOT_REVIEWABLE" }, 409);
    if (message.includes("INVALID_PARTNER_DECISION")) return json({ error: "INVALID_PARTNER_DECISION" }, 400);
    console.error("PARTNER_APPLICATION_REVIEW_FAILED", JSON.stringify({ name: String(error?.name || "Error").slice(0, 40) }));
    return json({ error: "PARTNER_REVIEW_UNAVAILABLE" }, 503);
  }
}
