import { json, requireUser, readJson, validAmount, validUuid, idempotencyKey, callRpc, callUserRest, fail } from "../../_shared/superbase.js";
import { assertTransactionPin } from "../../_shared/pin.js";

export async function onRequestGet({ request, env }) {
  try {
    const auth = await requireUser(request, env);
    if (auth.error) return auth.error;
    await callRpc(env, "lg_savings_expire_withdrawal_reservations", {
      p_actor_user_id: auth.user.id
    });
    const rows = await callUserRest(env, auth.accessToken,
      "lg_savings_withdrawal_reservations?select=id,plan_id,wallet_id,amount,fee_amount,net_amount,currency,emergency,status,expires_at,ledger_transaction_id,created_at,updated_at&user_id=eq." +
      encodeURIComponent(auth.user.id) + "&order=created_at.desc&limit=100");
    return json({ ok: true, reservations: rows || [] });
  } catch (error) {
    return fail(error);
  }
}

export async function onRequestPost({ request, env }) {
  try {
    const auth = await requireUser(request, env);
    if (auth.error) return auth.error;
    const body = await readJson(request, 4000);
    if (!validUuid(body?.plan_id) || !validUuid(body?.wallet_id) ||
        typeof body?.emergency !== "boolean") {
      return json({ error: "INVALID_SAVINGS_RESERVATION" }, 400);
    }
    const amount = validAmount(body?.amount);
    if (!amount) return json({ error: "INVALID_AMOUNT" }, 400);
    const key = idempotencyKey(request);
    if (!key) return json({ error: "IDEMPOTENCY_KEY_REQUIRED" }, 400);
    await assertTransactionPin(env, auth.user.id, body?.pin);
    const reservation = await callRpc(env, "lg_savings_reserve_withdrawal", {
      p_actor_user_id: auth.user.id,
      p_plan_id: body.plan_id,
      p_wallet_id: body.wallet_id,
      p_amount: amount,
      p_idempotency_key: key,
      p_emergency: body.emergency
    });
    return json({ ok: true, reservation }, 201);
  } catch (error) {
    return fail(error);
  }
}

export async function onRequestPatch({ request, env }) {
  try {
    const auth = await requireUser(request, env);
    if (auth.error) return auth.error;
    const body = await readJson(request, 3000);
    if (!validUuid(body?.reservation_id) || !["confirm", "cancel"].includes(body?.action)) {
      return json({ error: "INVALID_RESERVATION_ACTION" }, 400);
    }
    if (body.action === "confirm") {
      await assertTransactionPin(env, auth.user.id, body?.pin);
    }
    const fn = body.action === "confirm"
      ? "lg_savings_confirm_withdrawal_reservation"
      : "lg_savings_cancel_withdrawal_reservation";
    const result = await callRpc(env, fn, {
      p_actor_user_id: auth.user.id,
      p_reservation_id: body.reservation_id
    });
    return json({ ok: true, result });
  } catch (error) {
    return fail(error);
  }
}
