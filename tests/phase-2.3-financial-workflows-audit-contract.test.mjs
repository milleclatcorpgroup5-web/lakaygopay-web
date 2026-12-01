import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const sql = readFileSync(
  new URL("../superbase/tests/phase-2.3-financial-workflows-readonly.sql", import.meta.url),
  "utf8"
);

test("Phase 2.3 Production workflow diagnostic is read-only", () => {
  assert.match(sql, /^begin transaction read only;/im);
  assert.match(sql, /^rollback;\s*$/im);
  assert.match(sql, /information_schema\.columns/i);
  assert.match(sql, /pg_constraint/i);
  assert.match(sql, /has_function_privilege/i);
  assert.match(sql, /pg_policies/i);

  const executableLines = sql
    .split("\n")
    .filter((line) => !/^\s*--/.test(line))
    .join("\n");

  assert.doesNotMatch(
    executableLines,
    /^\s*(insert|update|delete|truncate|alter|create|drop|grant|revoke|call|do)\b/im
  );
});

test("Phase 2.3 diagnostic covers QR, Personal Receive, deposits, withdrawals and PIN RPCs", () => {
  for (const name of [
    "deposit_requests",
    "withdrawal_requests",
    "withdrawal_approvals",
    "create_withdrawal_request",
    "record_withdrawal_approval",
    "pay_merchant_qr_request_server_authorized",
    "pay_personal_receive_request_server_authorized",
    "record_customer_pin_attempt",
    "record_admin_pin_attempt",
    "reset_admin_pin",
  ]) {
    assert.ok(sql.includes(name), `missing diagnostic coverage: ${name}`);
  }
});
