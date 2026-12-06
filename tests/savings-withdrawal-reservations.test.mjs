import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const read = (path) => readFileSync(new URL(path, import.meta.url), "utf8");
const migration = read("../supabase/migrations/20261206070000_savings_withdrawal_reservations_and_fee_admin.sql");
const reservationsApi = read("../functions/api/savings/withdrawal-reservations.js");
const adminFeesApi = read("../functions/api/admin/savings-fees.js");

test("withdrawal reservations are owner-scoped and expire after a bounded interval", () => {
  assert.match(migration, /lg_savings_withdrawal_reservations/);
  assert.match(migration, /using\(user_id=\(select auth\.uid\(\)\)\)/i);
  assert.match(migration, /interval '10 minutes'/i);
  assert.match(migration, /status='expired'/i);
});

test("reservation and confirmation RPCs are service-role only and require active accounts", () => {
  for (const fn of [
    "lg_savings_expire_withdrawal_reservations",
    "lg_savings_reserve_withdrawal",
    "lg_savings_confirm_withdrawal_reservation",
    "lg_savings_cancel_withdrawal_reservation"
  ]) {
    const start = migration.indexOf("create or replace function public." + fn);
    assert.notEqual(start, -1, "missing " + fn);
    const next = migration.indexOf("create or replace function public.", start + 1);
    const body = migration.slice(start, next < 0 ? undefined : next);
    assert.match(body, /auth\.role\(\) is distinct from 'service_role'/i);
  }
  for (const fn of ["lg_savings_reserve_withdrawal", "lg_savings_confirm_withdrawal_reservation"]) {
    const start = migration.indexOf("create or replace function public." + fn);
    const next = migration.indexOf("create or replace function public.", start + 1);
    assert.match(migration.slice(start, next < 0 ? undefined : next), /account_status='active'/i);
  }
});

test("reservation confirmation atomically releases reserved funds before ledger withdrawal", () => {
  const start = migration.indexOf("create or replace function public.lg_savings_confirm_withdrawal_reservation");
  const next = migration.indexOf("create or replace function public.lg_savings_cancel_withdrawal_reservation", start);
  const body = migration.slice(start, next);
  assert.match(body, /reserved_amount=reserved_amount-v_res\.amount/i);
  assert.match(body, /lg_savings_post_withdrawal/i);
  assert.match(body, /status='confirmed'/i);
  assert.match(body, /expires_at<=pg_catalog\.now\(\)/i);
});

test("customer reservation API requires authentication, PIN and idempotency for money intent", () => {
  assert.match(reservationsApi, /requireUser/);
  assert.match(reservationsApi, /assertTransactionPin/);
  assert.match(reservationsApi, /idempotencyKey\(request\)/);
  assert.match(reservationsApi, /lg_savings_reserve_withdrawal/);
  assert.match(reservationsApi, /lg_savings_confirm_withdrawal_reservation/);
  assert.match(reservationsApi, /lg_savings_cancel_withdrawal_reservation/);
});

test("Admin fee changes require Finance/Risk role and fresh MFA", () => {
  assert.match(adminFeesApi, /finance_admin.*risk_admin/);
  assert.match(adminFeesApi, /requireFreshMfa:\s*true/);
  assert.match(adminFeesApi, /admin_update_savings_fee_settings/);
  assert.match(adminFeesApi, /value <= 10/);
});

test("Admin savings overview exposes current fee and reservation controls", () => {
  assert.match(migration, /create or replace function public\.admin_savings_overview\(\)/i);
  assert.match(migration, /goal_withdrawal_fee_percent/i);
  assert.match(migration, /goal_emergency_fee_percent/i);
  assert.match(migration, /emergency_withdrawals_enabled/i);
  assert.match(migration, /open_withdrawal_reservations/i);
});

test("confirmation uses the reservation fee quote and consistent row-lock order", () => {
  const start = migration.indexOf("create or replace function public.lg_savings_confirm_withdrawal_reservation");
  const next = migration.indexOf("create or replace function public.lg_savings_cancel_withdrawal_reservation", start);
  const body = migration.slice(start, next);
  assert.ok(body.indexOf("public.lg_savings_plans") < body.indexOf("public.lg_savings_plan_balances"));
  assert.match(body, /SAVINGS_FEE_POLICY_CHANGED/);
  assert.match(body, /v_res\.fee_amount/);
  assert.match(body, /v_res\.net_amount/);
});

test("Admin UI exposes MFA-protected savings fee configuration", () => {
  const html = read("../public/admin/index.html");
  const js = read("../public/admin/admin.js");
  assert.match(html, /savingsAdminFeeForm/);
  assert.match(html, /savingsGoalFeePercent/);
  assert.match(html, /savingsEmergencyEnabled/);
  assert.match(js, /\/api\/admin\/savings-fees/);
  assert.match(js, /requireMfaForAdminAction\(\)/);
});
