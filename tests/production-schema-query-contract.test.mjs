import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const read = (path) => readFileSync(new URL(path, import.meta.url), "utf8");
const adminRecords = read("../functions/api/admin/records.js");
const adminHealth = read("../functions/api/admin/system-health.js");
const adminUi = read("../public/admin/admin.js");
const agentStatus = read("../functions/api/agents/status.js");
const appUi = read("../public/app.js");

test("Admin wallet and withdrawal queries use only confirmed Production columns", () => {
  assert.match(adminRecords, /wallet_balances\\?select=wallet_id,owner_user_id,merchant_id,currency,balance,created_at/);
  assert.match(adminRecords, /withdrawal_requests\\?select=id,requested_by_user_id,amount,currency,destination_type,status,created_at,updated_at/);
  assert.doesNotMatch(adminRecords, /requested_by(?:,|&)/);
  assert.match(adminUi, /\\["requested_by_user_id","Mande pa"\\]/);
});

test("unconfigured treasury stays explicitly disabled without querying absent system-wallet columns", () => {
  assert.doesNotMatch(adminHealth, /system_account_code|is_system/);
  assert.match(adminHealth, /id: "treasury_revenue_wallets"[\\s\\S]*status: "disabled"/);
  assert.match(adminHealth, /REVENUE_ACCOUNTS_NOT_CONFIGURED/);
});

test("agent status uses the deployed agent_code column and UI supports it", () => {
  assert.match(agentStatus, /agent_accounts\\?user_id=eq\\.\\$\\{userId\\}&select=agent_code,status,approved_at/);
  assert.doesNotMatch(agentStatus, /public_agent_id/);
  assert.match(appUi, /agent\\.agent_code/);
});
