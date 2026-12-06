import { json, requireUser, callUserRest, fail } from "../../_shared/superbase.js";

const round2 = (value) => Math.round((value + Number.EPSILON) * 100) / 100;

function adviceFor(currency, income, expense, budgetTotal, overspend, trackedDays) {
  const suggestions = [];
  if (income <= 0 && expense <= 0) {
    return { score: null, suggestions: ["Ajoute kèk revni ak depans pou KANÈ SA ka prepare yon analiz ki baze sou done ou."] };
  }
  const savingsRate = income > 0 ? (income - expense) / income : null;
  let score = 100;
  if (income <= 0 && expense > 0) {
    score -= 20;
    suggestions.push("Ou anrejistre depans, men pa gen revni pou peryòd la. Ajoute revni ki manke yo pou analiz la pa bay yon foto twonpe.");
  } else if (income > 0 && expense > income) {
    score -= 35;
    suggestions.push("Depans yo depase revni ki anrejistre yo. Revize depans ki pa esansyèl yo an premye.");
  } else if (savingsRate != null && savingsRate < 0.1) {
    score -= 20;
    suggestions.push("Eseye mete sou kote yon ti kantite fiks anvan lòt depans yo.");
  } else if (savingsRate != null) {
    suggestions.push("Kontinye suiv diferans ant revni ak depans pou konsève kapasite ekonomi ou.");
  }
  if (overspend > 0) {
    score -= 20;
    suggestions.push("Gen kategori bidjè ki depase limit yo. Ajiste limit la oswa diminye depans kategori sa yo.");
  }
  if (budgetTotal > 0 && trackedDays < 5) {
    score -= 10;
    suggestions.push("Anrejistre revni ak depans yo pi regilyèman pou analiz la vin pi fyab.");
  }
  return {
    score: Math.max(0, Math.min(100, score)),
    savings_rate_percent: savingsRate == null ? null : round2(savingsRate * 100),
    suggestions
  };
}

export async function onRequestGet({ request, env }) {
  const auth = await requireUser(request, env);
  if (auth.error) return auth.error;
  try {
    const now = new Date();
    const start = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), 1)).toISOString().slice(0, 10);
    const end = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth() + 1, 0)).toISOString().slice(0, 10);
    const [entries, budgets] = await Promise.all([
      callUserRest(env, auth.accessToken,
        "lg_financial_entries?select=entry_type,amount,currency,category,occurred_on&user_id=eq." +
        encodeURIComponent(auth.user.id) + "&and=(occurred_on.gte." + start + ",occurred_on.lte." + end + ")&limit=2000"),
      callUserRest(env, auth.accessToken,
        "lg_financial_budgets?select=category,amount,currency,period_start,period_end&user_id=eq." +
        encodeURIComponent(auth.user.id) + "&period_start=lte." + end + "&period_end=gte." + start + "&limit=500")
    ]);
    const currencies = ["HTG", "USD", "EUR", "DOP"];
    const summary = currencies.map((currency) => {
      const rows = (entries || []).filter((row) => row.currency === currency);
      const activeBudgets = (budgets || []).filter((row) => row.currency === currency);
      const income = rows.filter((row) => row.entry_type === "income").reduce((sum, row) => sum + Number(row.amount), 0);
      const expense = rows.filter((row) => row.entry_type === "expense").reduce((sum, row) => sum + Number(row.amount), 0);
      const budgetTotal = activeBudgets.reduce((sum, row) => sum + Number(row.amount), 0);
      const expenseByCategory = new Map();
      rows.filter((row) => row.entry_type === "expense").forEach((row) =>
        expenseByCategory.set(row.category, (expenseByCategory.get(row.category) || 0) + Number(row.amount)));
      const overspend = activeBudgets.reduce((sum, budget) => {
        const used = expenseByCategory.get(budget.category) || 0;
        return sum + Math.max(0, used - Number(budget.amount));
      }, 0);
      const trackedDays = new Set(rows.map((row) => row.occurred_on)).size;
      const coaching = adviceFor(currency, income, expense, budgetTotal, overspend, trackedDays);
      return {
        currency, income: round2(income), expenses: round2(expense),
        net_cash_flow: round2(income - expense), budget_total: round2(budgetTotal),
        budget_overspend: round2(overspend), tracked_days: trackedDays, ...coaching
      };
    }).filter((item) => item.income || item.expenses || item.budget_total);
    return json({ ok: true, period: { start, end }, currency_summaries: summary,
      disclaimer: "Analiz edikatif ki baze sou done ou anrejistre; li pa ranplase konsèy finansye pwofesyonèl." });
  } catch (error) { return fail(error); }
}
