import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const read = (path) => readFileSync(new URL(path, import.meta.url), "utf8");
const receiveSql = read("../superbase/migrations/202611210003_personal_receive_qr.sql");
const wrapperSql = read("../superbase/migrations/202611210004_server_authorized_financial_rpcs.sql");
const merchantSql = read("../superbase/migrations/202611220001_merchant_qr_production_safe.sql");
const pinHelper = read("../functions/_shared/pin.js");
const merchantPinHelper = read("../functions/_shared/merchant-pin.js");
const transferRoute = read("../functions/api/transfers.js");
const receivePayRoute = read("../functions/api/receive-requests/pay.js");
const merchantPayRoute = read("../functions/api/payment-requests/pay.js");

test("personal receive creation is idempotent and binds QR to the authenticated wallet owner", () => {
  assert.match(receiveSql, /pg_advisory_xact_lock[\s\S]*receive-create:/i);
  assert.match(receiveSql, /request_idempotency_key\s*=\s*pg_catalog\.btrim\(p_idempotency_key\)/i);
  assert.match(receiveSql, /request_fingerprint\s+is\s+distinct\s+from\s+v_fingerprint/i);
  assert.match(receiveSql, /owner_user_id\s*=\s*v_actor[\s\S]*merchant_id\s+is\s+null[\s\S]*status\s*=\s*'active'/i);
  assert.match(receiveSql, /expires_in_minutes\s+not between\s+15\s+and\s+30/i);
});

test("personal receive payment locks QR, checks expiry and delegates to ownership-checked transfer engine", () => {
  assert.match(receiveSql, /where public_token\s*=\s*p_public_token\s+for update/i);
  assert.match(receiveSql, /v_request\.expires_at\s*<=\s*pg_catalog\.now\(\)/i);
  assert.match(receiveSql, /v_request\.status\s*=\s*'paid'[\s\S]*paid_by_user_id\s+is\s+distinct\s+from\s+v_actor/i);
  assert.match(receiveSql, /public\.transfer_funds\([\s\S]*v_request\.recipient_wallet_id/i);
  assert.match(receiveSql, /where id\s*=\s*v_request\.id\s+and status\s*=\s*'pending'/i);
  assert.match(receivePayRoute, /assertTransactionPin[\s\S]*pay_personal_receive_request_server_authorized/i);
});

test("transfer wrapper is service-role-only and derives actor from a verified active profile", () => {
  assert.match(wrapperSql, /auth\.role\(\)\s+is distinct from\s+'service_role'/i);
  assert.match(wrapperSql, /account_status\s*=\s*'active'/i);
  assert.match(wrapperSql, /set_config\([\s\S]*request\.jwt\.claim\.sub/i);
  assert.match(wrapperSql, /revoke all on function public\.transfer_funds\([\s\S]*from public, anon, authenticated, service_role/i);
  assert.match(wrapperSql, /grant execute on function public\.transfer_funds_server_authorized[\s\S]*to service_role/i);
  assert.match(transferRoute, /assertTransactionPin[\s\S]*transfer_funds_server_authorized/i);
});

test("customer and merchant PIN checks honor lock state and fail closed on attempt RPC errors", () => {
  for (const source of [pinHelper, merchantPinHelper]) {
    assert.match(source, /locked_until[\s\S]*Date\.parse\(record\.locked_until\)\s*>\s*Date\.now\(\)/i);
    assert.match(source, /record_(customer|merchant)_pin_attempt/i);
    assert.match(source, /attempt(Result)?\[0\]\.is_locked/i);
    assert.match(source, /TEMPORARILY_LOCKED/i);
    assert.match(source, /SECURITY_UNAVAILABLE/i);
  }
  assert.match(transferRoute, /assertMerchantPin[\s\S]*assertTransactionPin/i);
});

test("merchant QR payment is serialized, expires atomically and stores unique idempotency", () => {
  assert.match(merchantSql, /primary key\s*\(payer_user_id,\s*idempotency_key\)/i);
  assert.match(merchantSql, /where public_token\s*=\s*p_public_token\s+for update/i);
  assert.match(merchantSql, /v_request\.expires_at\s*<=\s*pg_catalog\.now\(\)/i);
  assert.match(merchantSql, /v_request\.status\s*=\s*'paid'/i);
  assert.match(merchantSql, /order by wb\.wallet_id\s+for update/i);
  assert.match(merchantSql, /where id\s*=\s*v_request\.id\s+and status\s*=\s*'pending'/i);
  assert.match(merchantSql, /(?:primary key|unique)\s*\(payer_user_id,\s*idempotency_key\)/i);
  assert.match(merchantPayRoute, /assertTransactionPin[\s\S]*pay_merchant_qr_request_server_authorized/i);
});

test("browser roles cannot directly invoke underlying settlement RPCs", () => {
  assert.match(wrapperSql, /revoke all on function public\.pay_personal_receive_request\([\s\S]*from public, anon, authenticated, service_role/i);
  assert.match(wrapperSql, /revoke all on function public\.pay_personal_receive_request_server_authorized[\s\S]*from public, anon, authenticated/i);
  assert.match(merchantSql, /revoke all on function public\.pay_merchant_qr_request\([\s\S]*from public, anon, authenticated, service_role/i);
  assert.match(merchantSql, /revoke all on function public\.pay_merchant_qr_request_server_authorized[\s\S]*from public, anon, authenticated/i);
});


test("versioned transfer ledger baseline retains idempotency, ownership and wallet-lock safeguards", () => {
  // The deployed Production transfer_funds definition is separately inspected
  // read-only; this source contract protects the versioned wrapper and legacy
  // ledger implementation from weakening the same invariants.
  assert.match(wrapperSql, /set_config\([\s\S]*request\.jwt\.claim\.sub/i);
  assert.match(receiveSql, /idempotency_key/i);
  const legacyLedgerSql = read("../superbase/migrations/202611140001_financial_core.sql");
  assert.match(legacyLedgerSql, /insert into public\.idempotency_keys[\s\S]*on conflict do nothing/i);
  assert.match(legacyLedgerSql, /v_sender\.owner_user_id\s*=\s*p_actor_user_id/i);
  assert.match(legacyLedgerSql, /order by id\s+for update/i);
});

test("transfer API preserves idempotency semantics after transient backend failures", () => {
  const apiHelper = read("../functions/_shared/superbase.js");
  const financialErrors = read("../functions/_shared/financial-errors.js");
  const transferRoute = read("../functions/api/transfers.js");
  assert.match(apiHelper, /BACKEND_OPERATION_UNAVAILABLE/);
  assert.match(apiHelper, /response was lost/i);
  assert.match(financialErrors, /BACKEND_OPERATION_UNAVAILABLE/);
  assert.match(transferRoute, /BACKEND_OPERATION_UNAVAILABLE/);
});
