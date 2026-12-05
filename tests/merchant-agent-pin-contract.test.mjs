import test from "node:test";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";

const read = (path) => readFile(new URL("../" + path, import.meta.url), "utf8");

test("Merchant and cash-agent PIN is separate and six digits", async () => {
  const [helper, migration, setup, rotation, change, workspace, app] = await Promise.all([
    read("functions/_shared/merchant-pin.js"),
    read("superbase/migrations/202612040005_merchant_agent_six_digit_pin.sql"),
    read("functions/api/merchant/pin/setup.js"),
    read("superbase/migrations/202612040006_merchant_pin_rotation.sql"),
    read("functions/api/merchant/pin/change.js"),
    read("public/workspace-ui.js"),
    read("public/app.js")
  ]);
  assert.match(helper, /PIN_PATTERN = \/\^\\d\{6\}\$\//);
  assert.match(migration, /create table if not exists public\.merchant_security/i);
  assert.match(migration, /enable row level security/i);
  assert.match(migration, /force row level security/i);
  assert.match(migration, /record_merchant_pin_attempt/i);
  assert.match(setup, /store_merchant_pin_hash/);
  assert.match(setup, /MERCHANT_PIN_MUST_BE_6_DIGITS/);
  assert.ok(rotation.includes("create or replace function public.rotate_merchant_pin_hash"));
  assert.ok(rotation.includes("revoke all on function public.rotate_merchant_pin_hash"));
  assert.ok(change.includes("assertMerchantPin(env, auth.user.id, currentPin, { returnHash: true })"));
  assert.ok(workspace.includes('const form=event.target.closest("#agentPinChangeForm")'));
  assert.ok(app.includes('$("#agentPinChangeCard").hidden = false') || app.includes('if ($("#agentPinChangeCard")) $("#agentPinChangeCard").hidden = false;'));
  assert.ok(app.includes('if ($("#merchantPinChangeCard")) $("#merchantPinChangeCard").hidden = false;'));
  assert.match(workspace, /merchantPinChangeForm/);
  assert.match(workspace, /agentPinChangeForm/);
  assert.match(workspace, /merchantPinPanel/);
});

test("Merchant-owned wallet transfers and withdrawals require merchant PIN", async () => {
  const [transfers, withdrawals, agentCash] = await Promise.all([
    read("functions/api/transfers.js"),
    read("functions/api/withdrawals.js"),
    read("functions/api/agent-cash-withdrawals.js")
  ]);
  assert.match(transfers, /assertMerchantPin/);
  assert.match(transfers, /assertTransactionPin/);
  assert.match(withdrawals, /assertMerchantPin/);
  assert.match(withdrawals, /assertTransactionPin/);
  assert.match(agentCash, /assertMerchantPin/);
});

test("Merchant PIN routes exist without exposing PIN hashes", async () => {
  const [status, verify] = await Promise.all([
    read("functions/api/merchant/pin/status.js"),
    read("functions/api/merchant/pin/verify.js")
  ]);
  assert.match(status, /pin_configured: Boolean\(record\?\.pin_hash\)/);
  assert.doesNotMatch(status, /pin_hash:\s*record/);
  assert.match(verify, /assertMerchantPin/);
});

test("Personal savings space is gated by the existing four-digit customer PIN", async () => {
  const [html, app] = await Promise.all([
    read("public/index.html"),
    read("public/app.js")
  ]);
  assert.ok(html.includes('id="savingsUnlockForm"'));
  assert.ok(html.includes('id="savingsLockedContent" hidden'));
  assert.ok(html.includes('id="savingsUnlockPin"'));
  assert.match(app, /api\("\/api\/pin\/verify"/);
  assert.match(app, /savingsLockedContent/);
  assert.match(app, /Promise\.resolve\(\{ plans: \[\], contributions: \[\] \}\)/);
});


test("lost merchant/agent PIN recovery is admin-issued, single-use, and audited", async () => {
  const [migration, issue, complete, workspace, adminHtml, adminApp] = await Promise.all([
    read("superbase/migrations/202612040007_merchant_pin_recovery.sql"),
    read("functions/api/admin/merchant-pin/recovery/issue.js"),
    read("functions/api/merchant/pin/recovery/complete.js"),
    read("public/workspace-ui.js"),
    read("public/admin/index.html"),
    read("public/admin/admin.js")
  ]);

  assert.match(migration, /create table if not exists public\\.merchant_pin_recovery_challenges/i);
  assert.match(migration, /enable row level security/i);
  assert.match(migration, /force row level security/i);
  assert.match(migration, /revoke all on public\\.merchant_pin_recovery_challenges from public, anon, authenticated, service_role/i);
  assert.match(migration, /grant execute on function public\\.issue_merchant_pin_recovery_challenge[\\s\\S]*to service_role/i);
  assert.match(migration, /grant execute on function public\\.complete_merchant_pin_recovery[\\s\\S]*to service_role/i);
  assert.match(migration, /expires_at > clock_timestamp\\(\\)/);
  assert.match(migration, /consumed_at is null/);
  assert.match(migration, /merchant\\.pin\\.recovered/);

  assert.match(issue, /requireAdminRoles\\(request, env, \\[\"admin\", \"risk_admin\"\\], \\{ requireFreshMfa: true \\}\\)/);
  assert.match(issue, /crypto\\.getRandomValues/);
  assert.match(issue, /issue_merchant_pin_recovery_challenge/);
  assert.match(issue, /recovery_code: recoveryCode/);
  assert.match(complete, /requireUser\\(request, env\\)/);
  assert.match(complete, /complete_merchant_pin_recovery/);
  assert.match(complete, /p_user_id: auth\\.user\\.id/);
  assert.doesNotMatch(complete, /assertMerchantPin/);

  assert.match(workspace, /agentPinRecoveryForm/);
  assert.match(workspace, /merchantPinRecoveryForm/);
  assert.match(workspace, /api\\/merchant\\/pin\\/recovery\\/complete/);
  assert.match(adminHtml, /id=\"merchantPinRecoveryForm\"/);
  assert.match(adminHtml, /callback_registered_phone/);
  assert.match(adminApp, /api\\/admin\\/merchant-pin\\/recovery\\/issue/);
  assert.match(adminApp, /requireMfaForAdminAction/);
  assert.match(adminApp, /merchantPinRecoveryCopyButton/);
});
