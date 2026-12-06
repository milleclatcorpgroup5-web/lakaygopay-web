import { json, readJson, callRpc } from "../../../_shared/superbase.js";
import { requireAdminRoles } from "../../../_shared/security.js";

const readRoles = ["super_admin", "finance_admin", "accountant", "auditor"];
const writeRoles = ["super_admin", "finance_admin"];

export async function onRequestGet({ request, env }) {
  const access = await requireAdminRoles(request, env, readRoles, { requireFreshMfa: true });
  if (access.error) return access.error;
  try {
    const result = await callRpc(env, "admin_list_reconciliation_runs", { p_limit: 30 });
    return json({ ok: true, ...result });
  } catch (error) {
    console.error("RECONCILIATION_HISTORY_FAILED", String(error?.message || "").slice(0, 80));
    return json({ error: "RECONCILIATION_HISTORY_UNAVAILABLE" }, 503);
  }
}

export async function onRequestPost({ request, env }) {
  const access = await requireAdminRoles(request, env, writeRoles, { requireFreshMfa: true });
  if (access.error) return access.error;
  try {
    await readJson(request, 1000).catch(() => ({}));
    const result = await callRpc(env, "admin_run_financial_reconciliation", {
      p_actor_user_id: access.user.id
    });
    return json({ ok: true, ...result }, 201);
  } catch (error) {
    console.error("RECONCILIATION_RUN_FAILED", String(error?.message || "").slice(0, 80));
    return json({ error: "RECONCILIATION_RUN_FAILED" }, 503);
  }
}
