import { json, requireUser, readJson, validAmount, validUuid, idempotencyKey, callRpc, callUserRest, config, fail } from "../../_shared/superbase.js";
import { assertTransactionPin } from "../../_shared/pin.js";

async function getSettings(env) {
  const { url, secretKey } = config(env);
  const response = await fetch(url + "/rest/v1/lg_savings_admin_settings?select=savings_enabled,goal_withdrawal_fee_percent,goal_emergency_fee_percent,free_withdrawal_fee_percent,emergency_withdrawals_enabled&singleton=eq.true&limit=1", {
    headers: { apikey: secretKey, authorization: "Bearer " + secretKey, accept: "application/json" }
  });
  if (!response.ok) throw Object.assign(new Error("SAVINGS_SETTINGS_UNAVAILABLE"), { status: 503 });
  const rows = await response.json();
  return rows?.[0] || null;
}

export async function onRequestGet({ request, env }) {
  try {
    const auth = await requireUser(request, env);
    if (auth.error) return auth.error;
    const url = new URL(request.url);
    const planId = url.searchParams.get("plan_id") || "";
    const amount = validAmount(url.searchParams.get("amount"));
    const emergency = url.searchParams.get("emergency") === "true";
    if (!validUuid(planId) || !amount) return json({ error: "INVALID_SAVINGS_QUOTE" }, 400);

    const plans = await callUserRest(env, auth.accessToken,
      "lg_savings_plans?select=id,savings_kind,currency,target_date,status&user_id=eq." +
      encodeURIComponent(auth.user.id) + "&id=eq." + encodeURIComponent(planId) + "&limit=1");
    if (!plans?.length || plans[0].status !== "active") return json({ error: "SAVINGS_PLAN_NOT_FOUND_OR_INACTIVE" }, 404);
    const settings = await getSettings(env);
    if (!settings?.savings_enabled) return json({ error: "SAVINGS_MODULE_PAUSED" }, 423);

    let feePercent = 0;
    let eligible = true;
    let reason = null;
    if (plans[0].savings_kind === "free") {
      feePercent = Number(settings.free_withdrawal_fee_percent || 0);
    } else if (plans[0].target_date && plans[0].target_date > new Date().toISOString().slice(0, 10)) {
      if (!emergency || !settings.emergency_withdrawals_enabled) {
        eligible = false;
        reason = "SAVINGS_GOAL_LOCKED";
      } else {
        feePercent = Number(settings.goal_emergency_fee_percent || 0);
      }
    } else {
      feePercent = Number(settings.goal_withdrawal_fee_percent || 0);
    }
    const gross = Number(amount);
    const fee = Math.round(gross * feePercent) / 100;
    const roundedFee = Math.round(fee * 100) / 100;
    return json({
      ok: true,
      eligible,
      reason,
      plan_id: planId,
      currency: plans[0].currency,
      gross_amount: gross,
      fee_percent: feePercent,
      fee_amount: roundedFee,
      net_amount: Math.round((gross - roundedFee) * 100) / 100,
      emergency
    });
  } catch (error) {
    return fail(error);
  }
}

export async function onRequestPost({ request, env }) {
  try {
    const auth = await requireUser(request, env);
    if (auth.error) return auth.error;
    const body = await readJson(request, 5000);
    if (!validUuid(body?.plan_id) || !validUuid(body?.wallet_id)) {
      return json({ error: "INVALID_SAVINGS_DESTINATION" }, 400);
    }
    const amount = validAmount(body?.amount);
    if (!amount) return json({ error: "INVALID_AMOUNT" }, 400);
    const key = idempotencyKey(request);
    if (!key) return json({ error: "IDEMPOTENCY_KEY_REQUIRED" }, 400);
    if (typeof body?.emergency !== "boolean") return json({ error: "INVALID_EMERGENCY_FLAG" }, 400);

    await assertTransactionPin(env, auth.user.id, body?.pin);
    const result = await callRpc(env, "lg_savings_post_withdrawal", {
      p_actor_user_id: auth.user.id,
      p_plan_id: body.plan_id,
      p_wallet_id: body.wallet_id,
      p_amount: amount,
      p_idempotency_key: key,
      p_emergency: body.emergency
    });
    return json({ ok: true, withdrawal: result }, 201);
  } catch (error) {
    return fail(error);
  }
}
