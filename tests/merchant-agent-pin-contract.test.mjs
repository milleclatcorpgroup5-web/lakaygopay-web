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
