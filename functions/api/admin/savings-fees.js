import { json, readJson, callRpc } from "../../_shared/superbase.js";
import { requireAdminRoles } from "../../_shared/security.js";

const validRate = (value) =>
  typeof value === "number" && Number.isFinite(value) && value >= 0 && value <= 10;

export async function onRequestPatch({ request, env }) {
  const access = await requireAdminRoles(request, env,
    ["finance_admin", "risk_admin"], { requireFreshMfa: true });
  if (access.error) return access.error;
  try {
    const body = await readJson(request, 2000);
    if (!validRate(body?.goal_withdrawal_fee_percent) ||
        !validRate(body?.goal_emergency_fee_percent) ||
        !validRate(body?.free_withdrawal_fee_percent) ||
        typeof body?.emergency_withdrawals_enabled !== "boolean") {
      return json({ error: "INVALID_SAVINGS_FEE_SETTINGS" }, 400);
    }
    const result = await callRpc(env, "admin_update_savings_fee_settings", {
      p_goal_withdrawal_fee_percent: body.goal_withdrawal_fee_percent,
      p_goal_emergency_fee_percent: body.goal_emergency_fee_percent,
      p_free_withdrawal_fee_percent: body.free_withdrawal_fee_percent,
      p_emergency_withdrawals_enabled: body.emergency_withdrawals_enabled,
      p_actor_user_id: access.user.id
    });
    return json({ ok: true, ...result });
  } catch (error) {
    console.error("ADMIN_SAVINGS_FEES_UPDATE_FAILED", String(error?.message || "").slice(0, 80));
    return json({ error: "SAVINGS_FEE_SETTINGS_UPDATE_FAILED" }, 503);
  }
}
