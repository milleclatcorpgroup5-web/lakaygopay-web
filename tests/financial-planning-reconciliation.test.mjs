import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const read = (path) => readFileSync(new URL(path, import.meta.url), "utf8");
const migration = read("../supabase/migrations/20261206090000_financial_planning_and_reconciliation.sql");
const entries = read("../functions/api/financial/entries.js");
const budgets = read("../functions/api/financial/budgets.js");
const overview = read("../functions/api/financial/overview.js");
const exportApi = read("../functions/api/financial/export.js");
const reconciliation = read("../functions/api/admin/finance/reconciliation.js");

test("financial records are private and never write to wallet or ledger tables", () => {
  assert.match(migration, /lg_financial_entries/);
  assert.match(migration, /lg_financial_budgets/);
  assert.match(migration, /FINANCIAL_RECONCILIATION_SCHEMA_NOT_READY/);
  assert.match(migration, /to_regclass\('public\.lg_savings_plan_balances'\)/);
  assert.match(migration, /column_name='ledger_account_id'/);
  assert.match(migration, /using\(user_id=\(select auth\.uid\(\)\)\)/i);
  assert.doesNotMatch(migration, /insert into public\.(wallet_balances|ledger_entries|ledger_transactions)/i);
  assert.match(entries, /lg_financial_add_entry/);
  assert.match(budgets, /lg_financial_upsert_budget/);
});

test("financial overview computes separate currency summaries and coaching", () => {
  assert.match(overview, /currency_summaries/);
  assert.match(overview, /savings_rate_percent/);
  assert.match(overview, /budget_overspend/);
  assert.match(overview, /row\.occurred_on >= budget\.period_start/);
  assert.match(overview, /row\.occurred_on <= budget\.period_end/);
  assert.match(overview, /HTG.*USD.*EUR.*DOP/);
});

test("financial CSV export neutralizes spreadsheet formulas", () => {
  assert.match(exportApi, /csvCell/);
  assert.match(exportApi, /lakaygopay-financial-plan\.csv/);
  assert.match(exportApi, /callUserRest/);
});

test("reconciliation is read-only against the ledger and checks double-entry equality", () => {
  assert.match(migration, /admin_run_financial_reconciliation/);
  assert.match(migration, /posted_transactions_unbalanced/);
  assert.match(migration, /savings_pocket_ledger_mismatches/);
  assert.match(migration, /sum\(e\.amount\) filter\(where e\.direction='debit'\)/i);
  assert.match(migration, /sum\(e\.amount\) filter\(where e\.direction='credit'\)/i);
  assert.match(migration, /count\(e\.id\)<2/i);
  assert.match(migration, /e\.currency is distinct from t\.currency/i);
  assert.match(migration, /t\.status='posted'/i);
  assert.match(migration, /a\.id is null or a\.currency is distinct from b\.currency/i);
  const getHandler = reconciliation.split("export async function onRequestGet")[1].split("export async function onRequestPost")[0];
  const postHandler = reconciliation.split("export async function onRequestPost")[1];
  assert.doesNotMatch(getHandler, /requireFreshMfa/);
  assert.match(postHandler, /requireFreshMfa:\s*true/);
  assert.match(reconciliation, /admin_run_financial_reconciliation/);
});

test("customer app exposes KANÈ SA budget, coaching and CSV controls", () => {
  const html = read("../public/index.html");
  const js = read("../public/app.js");
  assert.match(html, /financialEntryForm/);
  assert.match(html, /financialBudgetForm/);
  assert.match(html, /financialOverviewCards/);
  assert.match(html, /financialExportButton/);
  assert.match(js, /\/api\/financial\/entries/);
  assert.match(js, /\/api\/financial\/budgets/);
  assert.match(js, /\/api\/financial\/overview/);
  assert.match(js, /\/api\/financial\/export/);
  assert.match(js, /wireFinancialWorkspace\(\)/);
});

test("Admin console exposes read-only reconciliation history and controlled run action", () => {
  const html = read("../public/admin/index.html");
  const js = read("../public/admin/admin.js");
  assert.match(html, /runReconciliationButton/);
  assert.match(html, /reconciliationRuns/);
  assert.match(js, /\/api\/admin\/finance\/reconciliation/);
  assert.match(js, /requireMfaForAdminAction\(\)/);
});
