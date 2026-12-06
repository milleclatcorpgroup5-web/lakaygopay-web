import { json, requireUser, readJson, validAmount, validUuid, callRpc, callUserRest, fail } from "../../_shared/superbase.js";

export async function onRequestGet({ request, env }) {
  const auth = await requireUser(request, env);
  if (auth.error) return auth.error;
  try {
    const rows = await callUserRest(env, auth.accessToken,
      "lg_financial_budgets?select=id,category,amount,currency,period_start,period_end,created_at,updated_at&user_id=eq." +
      encodeURIComponent(auth.user.id) + "&order=period_start.desc&limit=300");
    return json({ ok: true, budgets: rows || [] });
  } catch (error) { return fail(error); }
}

export async function onRequestPost({ request, env }) {
  const auth = await requireUser(request, env);
  if (auth.error) return auth.error;
  try {
    const body = await readJson(request, 3000);
    const amount = validAmount(body?.amount);
    if ((body?.id != null && !validUuid(body.id)) ||
        typeof body?.category !== "string" || body.category.trim().length < 2 ||
        body.category.length > 60 || !amount ||
        !["HTG", "USD", "EUR", "DOP"].includes(body?.currency) ||
        typeof body?.period_start !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(body.period_start) ||
        typeof body?.period_end !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(body.period_end)) {
      return json({ error: "INVALID_FINANCIAL_BUDGET" }, 400);
    }
    const result = await callRpc(env, "lg_financial_upsert_budget", {
      p_actor_user_id: auth.user.id,
      p_budget_id: body.id || null,
      p_category: body.category.trim(),
      p_amount: amount,
      p_currency: body.currency,
      p_period_start: body.period_start,
      p_period_end: body.period_end
    });
    return json({ ok: true, ...result }, 200);
  } catch (error) { return fail(error); }
}
