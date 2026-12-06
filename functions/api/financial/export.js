import { requireUser, callUserRest } from "../../_shared/superbase.js";

function csvCell(value) {
  let text = value == null ? "" : String(value);
  if (/^[=+\-@\t\r]/.test(text)) text = "'" + text;
  return '"' + text.replace(/"/g, '""') + '"';
}

export async function onRequestGet({ request, env }) {
  const auth = await requireUser(request, env);
  if (auth.error) return auth.error;
  try {
    const [entries, budgets] = await Promise.all([
      callUserRest(env, auth.accessToken,
        "lg_financial_entries?select=id,entry_type,amount,currency,category,note,occurred_on,created_at&user_id=eq." +
        encodeURIComponent(auth.user.id) + "&order=occurred_on.asc&limit=5000"),
      callUserRest(env, auth.accessToken,
        "lg_financial_budgets?select=id,category,amount,currency,period_start,period_end&user_id=eq." +
        encodeURIComponent(auth.user.id) + "&order=period_start.asc&limit=2000")
    ]);
    const header = ["record_type","id","entry_type","category","amount","currency","note","occurred_on","period_start","period_end"];
    const lines = [header,
      ...(entries || []).map((row) => ["entry",row.id,row.entry_type,row.category,row.amount,row.currency,row.note,row.occurred_on,"",""]),
      ...(budgets || []).map((row) => ["budget",row.id,"",row.category,row.amount,row.currency,"","",row.period_start,row.period_end])
    ].map((row) => row.map(csvCell).join(","));
    return new Response("\uFEFF" + lines.join("\r\n"), {
      status: 200,
      headers: {
        "content-type": "text/csv; charset=utf-8",
        "content-disposition": 'attachment; filename="lakaygopay-financial-plan.csv"',
        "cache-control": "no-store",
        "x-content-type-options": "nosniff"
      }
    });
  } catch {
    return new Response(JSON.stringify({ error: "FINANCIAL_EXPORT_UNAVAILABLE" }), {
      status: 503, headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" }
    });
  }
}
