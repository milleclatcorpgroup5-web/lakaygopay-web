import { json, readJson, callRpc } from "../../_shared/superbase.js";
import { requireAdminRoles } from "../../_shared/security.js";

const roles = ["super_admin", "risk_admin"];

export async function onRequestGet({ request, env }) {
  const access = await requireAdminRoles(request, env, roles, { requireFreshMfa: true });
  if (access.error) return access.error;
  try {
    const url = new URL(request.url);
    const status = url.searchParams.get("status") || null;
    const result = await callRpc(env, "admin_aml_list_cases", {
      p_status: status,
      p_limit: 100
    });
    return json({ ok: true, ...result });
  } catch (error) {
    console.error("ADMIN_AML_LIST_FAILED", String(error?.message || "").slice(0, 80));
    return json({ error: "AML_ADMIN_UNAVAILABLE" }, 503);
  }
}

export async function onRequestPost({ request, env }) {
  const access = await requireAdminRoles(request, env, roles, { requireFreshMfa: true });
  if (access.error) return access.error;
  try {
    const body = await readJson(request, 3000);
    if (typeof body?.queue_id !== "string" ||
        !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(body.queue_id) ||
        typeof body?.reason_code !== "string" ||
        !/^[A-Z0-9_]{3,64}$/.test(body.reason_code) ||
        !["low", "medium", "high", "critical"].includes(body?.severity)) {
      return json({ error: "INVALID_AML_CASE" }, 400);
    }
    const result = await callRpc(env, "admin_aml_create_case_from_queue", {
      p_actor_user_id: access.user.id,
      p_queue_id: body.queue_id,
      p_reason_code: body.reason_code,
      p_severity: body.severity,
      p_metadata: body.metadata && typeof body.metadata === "object" ? body.metadata : {}
    });
    return json({ ok: true, ...result }, 201);
  } catch (error) {
    console.error("ADMIN_AML_CASE_CREATE_FAILED", String(error?.message || "").slice(0, 80));
    return json({ error: "AML_CASE_CREATE_FAILED" }, 503);
  }
}

export async function onRequestPatch({ request, env }) {
  const access = await requireAdminRoles(request, env, roles, { requireFreshMfa: true });
  if (access.error) return access.error;
  try {
    const body = await readJson(request, 3000);
    if (typeof body?.case_id !== "string" ||
        !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(body.case_id) ||
        !["under_review", "cleared", "escalated", "reported"].includes(body?.status) ||
        (body.resolution_note != null && (typeof body.resolution_note !== "string" || body.resolution_note.length > 2000))) {
      return json({ error: "INVALID_AML_REVIEW" }, 400);
    }
    const result = await callRpc(env, "admin_aml_review_case", {
      p_actor_user_id: access.user.id,
      p_case_id: body.case_id,
      p_status: body.status,
      p_resolution_note: body.resolution_note || null
    });
    return json({ ok: true, ...result });
  } catch (error) {
    console.error("ADMIN_AML_REVIEW_FAILED", String(error?.message || "").slice(0, 80));
    return json({ error: "AML_REVIEW_FAILED" }, 503);
  }
}
