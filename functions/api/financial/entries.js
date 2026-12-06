import { json, requireUser, readJson, validAmount, callRpc, callUserRest, fail } from "../../_shared/superbase.js";

export async function onRequestGet({ request, env }) {
  const auth = await requireUser(request, env);
  if (auth.error) return auth.error;
  try {
    const url = new URL(request.url);
    const currency = url.searchParams.get("currency");
    const allowed = ["HTG", "USD", "EUR", "DOP"];
    if (currency && !allowed.includes(currency)) return json({ error: "INVALID_CURRENCY" }, 400);
    const filter = currency ? "&currency=eq." + currency : "";
    const rows = await callUserRest(env, auth.accessToken,
      "lg_financial_entries?select=id,entry_type,amount,currency,category,note,occurred_on,created_at&user_id=eq." +
      encodeURIComponent(auth.user.id) + filter + "&order=occurred_on.desc,created_at.desc&limit=1000");
    return json({ ok: true, entries: rows || [] });
  } catch (error) { return fail(error); }
}

export async function onRequestPost({ request, env }) {
  const auth = await requireUser(request, env);
  if (auth.error) return auth.error;
  try {
    const body = await readJson(request, 3000);
    const amount = validAmount(body?.amount);
    if (!["income", "expense"].includes(body?.entry_type) || !amount ||
        !["HTG", "USD", "EUR", "DOP"].includes(body?.currency) ||
        typeof body?.category !== "string" || body.category.trim().length < 2 ||
        body.category.length > 60 ||
        (body.note != null && (typeof body.note !== "string" || body.note.length > 300)) ||
        typeof body?.occurred_on !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(body.occurred_on)) {
      return json({ error: "INVALID_FINANCIAL_ENTRY" }, 400);
    }
    const result = await callRpc(env, "lg_financial_add_entry", {
      p_actor_user_id: auth.user.id,
      p_entry_type: body.entry_type,
      p_amount: amount,
      p_currency: body.currency,
      p_category: body.category.trim(),
      p_note: body.note || null,
      p_occurred_on: body.occurred_on
    });
    return json({ ok: true, ...result }, 201);
  } catch (error) { return fail(error); }
}
