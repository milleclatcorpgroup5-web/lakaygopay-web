import { json, requireUser, readJson, validAmount, validUuid, idempotencyKey, callRpc, fail } from "../../_shared/superbase.js";
import { assertTransactionPin } from "../../_shared/pin.js";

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
    if (typeof body?.note === "string" && body.note.trim().length > 200) {
      return json({ error: "SAVINGS_NOTE_TOO_LONG" }, 400);
    }

    await assertTransactionPin(env, auth.user.id, body?.pin);
    const result = await callRpc(env, "lg_savings_post_deposit", {
      p_actor_user_id: auth.user.id,
      p_plan_id: body.plan_id,
      p_wallet_id: body.wallet_id,
      p_amount: amount,
      p_idempotency_key: key,
      p_note: typeof body.note === "string" ? body.note.trim() || null : null
    });
    return json({ ok: true, contribution: result }, 201);
  } catch (error) {
    return fail(error);
  }
}
