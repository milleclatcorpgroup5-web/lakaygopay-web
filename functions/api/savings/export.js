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
    const rows = await callUserRest(env, auth.accessToken,
      "lg_savings_transactions?select=id,plan_id,operation_type,amount,fee_amount,net_amount,currency,status,ledger_transaction_id,created_at&user_id=eq." +
      encodeURIComponent(auth.user.id) + "&order=created_at.asc&limit=5000");
    const header = ["transaction_id","plan_id","operation","gross_amount","fee_amount","net_amount","currency","status","ledger_transaction_id","created_at"];
    const lines = [header, ...(rows || []).map((row) => [
      row.id,row.plan_id,row.operation_type,row.amount,row.fee_amount,row.net_amount,
      row.currency,row.status,row.ledger_transaction_id,row.created_at
    ])].map((line) => line.map(csvCell).join(","));
    return new Response("\uFEFF" + lines.join("\r\n"), {
      status: 200,
      headers: {
        "content-type": "text/csv; charset=utf-8",
        "content-disposition": 'attachment; filename="lakaygopay-savings-ledger.csv"',
        "cache-control": "no-store",
        "x-content-type-options": "nosniff"
      }
    });
  } catch {
    return new Response(JSON.stringify({ error: "SAVINGS_EXPORT_UNAVAILABLE" }), {
      status: 503,
      headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" }
    });
  }
}
