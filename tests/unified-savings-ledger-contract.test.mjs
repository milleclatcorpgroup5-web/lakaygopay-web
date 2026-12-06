import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const read = (path) => readFileSync(new URL(path, import.meta.url), "utf8");
const migration = read("../superbase/migrations/20261206050000_unified_savings_ledger_operations.sql");
const depositApi = read("../functions/api/savings/contributions.js");
const withdrawalApi = read("../functions/api/savings/withdrawals.js");
const plansApi = read("../functions/api/savings/plans.js");

test("savings ledger migration is service-role-only and enforces active users", () => {
  for (const fn of ["lg_savings_post_deposit", "lg_savings_post_withdrawal"]) {
    const start = migration.indexOf(`create or replace function public.${fn}(`);
    assert.notEqual(start, -1, "missing function " + fn);
    const next = migration.indexOf("create or replace function public.", start + 1);
    const body = migration.slice(start, next === -1 ? undefined : next);
    assert.match(body, /auth\.role\(\) is distinct from 'service_role'/i);
    assert.match(body, /account_status='active'/i);
    assert.match(body, /pg_advisory_xact_lock/i);
    assert.match(body, /for update/i);
    assert.match(body, /post_ledger_transaction/i);
  }
});

test("savings deposit posts a wallet debit and savings liability credit", () => {
  const start = migration.indexOf("create or replace function public.lg_savings_post_deposit(");
  const end = migration.indexOf("create or replace function public.lg_savings_post_withdrawal(", start);
  const body = migration.slice(start, end);
  assert.match(body, /'debit',p_amount/);
  assert.match(body, /'credit',p_amount/);
  assert.match(body, /wallet_balances set balance=balance-p_amount/i);
  assert.match(body, /verification_status/i);
  assert.match(body, /'posted'/i);
  assert.match(body, /idempotency_key/i);
});

test("savings withdrawal returns net funds to the user's own wallet and records fees", () => {
  const start = migration.indexOf("create or replace function public.lg_savings_post_withdrawal(");
  const body = migration.slice(start);
  assert.match(body, /owner_user_id is distinct from p_actor_user_id/i);
  assert.match(body, /wallet_balances set balance=balance\+v_net/i);
  assert.match(body, /goal_emergency_fee_percent/i);
  assert.match(body, /SAVINGS_GOAL_LOCKED/);
  assert.match(body, /reserved_amount/i);
  assert.match(body, /savings_fee_/i);
});

test("customer savings money movement requires PIN, idempotency and server-only RPC", () => {
  assert.match(depositApi, /assertTransactionPin/);
  assert.match(depositApi, /idempotencyKey\(request\)/);
  assert.match(depositApi, /lg_savings_post_deposit/);
  assert.match(withdrawalApi, /assertTransactionPin/);
  assert.match(withdrawalApi, /idempotencyKey\(request\)/);
  assert.match(withdrawalApi, /lg_savings_post_withdrawal/);
  assert.doesNotMatch(depositApi + withdrawalApi, /SUPABASE_SERVICE_ROLE_KEY|SUPABASE_SECRET_KEY/);
});

test("savings history totals only ledger-verified contributions", () => {
  assert.match(plansApi, /verification_status=eq\.posted/);
  assert.match(plansApi, /lg_savings_plan_balances/);
  assert.match(plansApi, /lg_savings_transactions/);
});
