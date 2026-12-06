import { json, readJson, callRpc } from "../../_shared/superbase.js";
import { requireAdminRoles } from "../../_shared/security.js";

export async function onRequestGet({ request, env }) {
  const access = await requireAdminRoles(request, env, ["super_admin", "support_agent"]);
  if (access.error) return access.error;
  try {
    const url = new URL(request.url);
    const status = url.searchParams.get("status") || null;
    const result = await callRpc(env, "admin_support_list_tickets", {
      p_status: status,
      p_limit: 100
    });
    return json({ ok: true, ...result });
  } catch (error) {
    console.error("ADMIN_SUPPORT_LIST_FAILED", String(error?.message || "").slice(0, 80));
    return json({ error: "SUPPORT_ADMIN_UNAVAILABLE" }, 503);
  }
}

export async function onRequestPatch({ request, env }) {
  const access = await requireAdminRoles(request, env, ["super_admin", "support_agent"], { requireFreshMfa: true });
  if (access.error) return access.error;
  try {
    const body = await readJson(request, 5000);
    if (typeof body?.ticket_id !== "string" ||
        !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(body.ticket_id) ||
        typeof body?.message !== "string" || body.message.trim().length < 1 || body.message.length > 4000 ||
        !["awaiting_user", "resolved", "closed", "awaiting_support"].includes(body?.status) ||
        (body.internal != null && typeof body.internal !== "boolean")) {
      return json({ error: "INVALID_SUPPORT_REPLY" }, 400);
    }
    const result = await callRpc(env, "admin_support_reply", {
      p_actor_user_id: access.user.id,
      p_ticket_id: body.ticket_id,
      p_message: body.message.trim(),
      p_status: body.status,
      p_internal: body.internal === true
    });
    return json({ ok: true, ...result });
  } catch (error) {
    console.error("ADMIN_SUPPORT_REPLY_FAILED", String(error?.message || "").slice(0, 80));
    return json({ error: "SUPPORT_REPLY_FAILED" }, 503);
  }
}
