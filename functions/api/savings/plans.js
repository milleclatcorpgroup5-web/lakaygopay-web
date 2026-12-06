import { json, requireUser, readJson, validAmount, fail, config } from "../../_shared/superbase.js";
async function getGlobalSettings(env){
 const {url,secretKey}=config(env);
 const response=await fetch(url+"/rest/v1/lg_savings_admin_settings?select=savings_enabled,allow_self_reported_entries&singleton=eq.true&limit=1",{headers:{apikey:secretKey,authorization:"Bearer "+secretKey,accept:"application/json"}});
 if(!response.ok)throw Object.assign(new Error("SAVINGS_SETTINGS_UNAVAILABLE"),{status:503});
 const rows=await response.json();return rows?.[0]||{savings_enabled:true,allow_self_reported_entries:true};
}


const FIELDS = "id,title,description,currency,goal_amount,planned_contribution,frequency,target_date,status,savings_kind,created_at,updated_at";
const CURRENCIES = new Set(["HTG", "USD", "EUR", "DOP"]);
const FREQUENCIES = new Set(["daily", "weekly", "monthly", "flexible"]);

function backend(env) {
  const url = String(env.SUPABASE_URL || "").replace(/\/$/, "");
  const key = env.SUPABASE_PUBLISHABLE_KEY || env.SUPABASE_ANON_KEY;
  if (!url || !key) throw Object.assign(new Error("BACKEND_NOT_CONFIGURED"), { status: 503 });
  return { url, key };
}

async function db(request, env, method, path, body) {
  const { url, key } = backend(env);
  const response = await fetch(`${url}/rest/v1/${path}`, {
    method,
    headers: {
      apikey: key,
      authorization: request.headers.get("authorization"),
      "content-type": "application/json",
      accept: "application/json",
      prefer: "return=representation"
    },
    ...(body ? { body: JSON.stringify(body) } : {})
  });
  const raw = await response.text();
  let data = null;
  try { data = raw ? JSON.parse(raw) : null; } catch { /* handled below */ }
  if (!response.ok) {
    const status = response.status === 401 ? 401 : response.status === 403 ? 403 : 400;
    throw Object.assign(new Error("SAVINGS_DATABASE_OPERATION_FAILED"), { status });
  }
  return data;
}

export async function onRequestGet({ request, env }) {
  try {
    const auth = await requireUser(request, env);
    if (auth.error) return auth.error;
    const [rows, entries, balances, savingsTransactions] = await Promise.all([
      db(request, env, "GET", `lg_savings_plans?select=${FIELDS}&user_id=eq.${encodeURIComponent(auth.user.id)}&order=created_at.desc`),
      db(request, env, "GET", `lg_savings_contributions?select=id,plan_id,amount,currency,contribution_date,note,verification_status,ledger_transaction_id,created_at&user_id=eq.${encodeURIComponent(auth.user.id)}&verification_status=eq.posted&order=contribution_date.desc,created_at.desc`),
      db(request, env, "GET", `lg_savings_plan_balances?select=plan_id,balance,reserved_amount,currency&user_id=eq.${encodeURIComponent(auth.user.id)}`),
      db(request, env, "GET", `lg_savings_transactions?select=id,plan_id,operation_type,amount,fee_amount,net_amount,currency,status,created_at&user_id=eq.${encodeURIComponent(auth.user.id)}&order=created_at.desc&limit=100`)
    ]);
    const totals = new Map();
    (entries || []).forEach(entry => totals.set(entry.plan_id, (totals.get(entry.plan_id) || 0) + Number(entry.amount || 0)));
    const balanceMap = new Map((balances || []).map(item => [item.plan_id, item]));
    return json({ ok: true, plans: (rows || []).map(plan => ({ ...plan, posted_total: Number((totals.get(plan.id) || 0).toFixed(2)), balance: Number(balanceMap.get(plan.id)?.balance || 0), reserved_amount: Number(balanceMap.get(plan.id)?.reserved_amount || 0) })), contributions: entries || [], transactions: savingsTransactions || [] });
  } catch (error) { return fail(error); }
}

export async function onRequestPost({ request, env }) {
  try {
    const auth = await requireUser(request, env);
    if (auth.error) return auth.error;
    const settings=await getGlobalSettings(env);
    if(!settings.savings_enabled)return json({error:"SAVINGS_MODULE_PAUSED"},423);
    const body = await readJson(request, 8000);
    const title = typeof body.title === "string" ? body.title.trim() : "";
    const description = typeof body.description === "string" ? body.description.trim() : null;
    const savingsKind = String(body.savings_kind || "goal");
    const goal = savingsKind === "free" ? null : validAmount(body.goal_amount);
    const contribution = body.planned_contribution == null || body.planned_contribution === ""
      ? null : validAmount(body.planned_contribution);
    const currency = String(body.currency || "");
    const frequency = String(body.frequency || "flexible");
    const targetDate = body.target_date || null;

    if (title.length < 2 || title.length > 80) return json({ error: "INVALID_SAVINGS_TITLE" }, 400);
    if (description && description.length > 500) return json({ error: "INVALID_SAVINGS_DESCRIPTION" }, 400);
    if (!["goal","free"].includes(savingsKind) || (savingsKind === "goal" && !goal) || (savingsKind === "free" && body.goal_amount) || (body.planned_contribution != null && body.planned_contribution !== "" && !contribution)) {
      return json({ error: "INVALID_AMOUNT" }, 400);
    }
    if (!CURRENCIES.has(currency) || !FREQUENCIES.has(frequency)) {
      return json({ error: "INVALID_SAVINGS_OPTIONS" }, 400);
    }
    if (targetDate && (!/^\d{4}-\d{2}-\d{2}$/.test(targetDate) || targetDate < new Date().toISOString().slice(0,10))) {
      return json({ error: "INVALID_TARGET_DATE" }, 400);
    }

    const rows = await db(request, env, "POST", "lg_savings_plans", {
      user_id: auth.user.id, title, description: description || null,
      currency, savings_kind: savingsKind, goal_amount: goal, planned_contribution: contribution,
      frequency, target_date: targetDate, status: "active"
    });
    return json({ ok: true, plan: rows?.[0] || null }, 201);
  } catch (error) { return fail(error); }
}

export async function onRequestPatch({ request, env }) {
  try {
    const auth = await requireUser(request, env);
    if (auth.error) return auth.error;
    const body = await readJson(request, 4000);
    const id = String(body.id || "");
    const status = String(body.status || "");
    if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(id)
      || !["active", "paused", "archived"].includes(status)) {
      return json({ error: "INVALID_SAVINGS_UPDATE" }, 400);
    }
    const rows = await db(request, env, "PATCH",
      `lg_savings_plans?id=eq.${encodeURIComponent(id)}&user_id=eq.${encodeURIComponent(auth.user.id)}`,
      { status });
    if (!rows?.length) return json({ error: "SAVINGS_PLAN_NOT_FOUND" }, 404);
    return json({ ok: true, plan: rows[0] });
  } catch (error) { return fail(error); }
}
