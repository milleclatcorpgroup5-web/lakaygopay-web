import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const read = (path) => readFileSync(new URL(path, import.meta.url), "utf8");

test("family wallet API exposes authenticated family lifecycle and limit controls", () => {
  const api = read("../functions/api/family.js");
  for (const action of ['"create"', '"invite"', '"accept"', '"permissions"', '"family_limit"']) {
    assert.ok(api.includes('action===' + action), "Missing family API action " + action);
  }
  assert.match(api, /requireUser\(request,env\)/);
  assert.match(api, /lg_family_create/);
  assert.match(api, /lg_family_invite/);
  assert.match(api, /lg_family_accept_invite/);
  assert.match(api, /lg_family_set_member_permissions/);
  assert.match(api, /lg_family_set_limit/);
  assert.match(api, /SHA-256/);
});

test("family wallet workspace has forms and client-side handlers for funding, spending, invites and limits", () => {
  const html = read("../public/index.html");
  const script = read("../public/app.js");
  for (const id of [
    "familyCreateForm", "familyInviteForm", "familyAcceptForm",
    "familySpacesList"
  ]) {
    assert.ok(html.includes('id="' + id + '"'), "Missing family UI element " + id);
  }
  assert.match(script, /function wireFamilyWallet\(/);
  assert.match(script, /loadFamilyWallet\(/);
  assert.match(script, /family_limit/);
  assert.match(script, /\/api\/transfers/);
  assert.match(script, /idempotency/);
  assert.match(script, /family-limit-form/);
  assert.match(script, /family-member-permissions/);
  assert.match(script, /family-transfer-form/);
});

test("family spending remains subject to transaction PIN and does not expose external payment rails", () => {
  const script = read("../public/app.js");
  const api = read("../functions/api/family.js");
  assert.match(script, /transaction_pin|transactionPin|pin/);
  assert.match(script, /\/api\/transfers/);
  assert.match(api, /requireUser\(request,env\)/);
  assert.doesNotMatch(api, /service_role|SUPABASE_SERVICE_ROLE_KEY/);
});


test("family wallet is a dedicated responsive customer workspace screen", () => {
  const workspace = read("../public/workspace-ui.js");
  const styles = read("../public/workspace-ui.css");
  assert.match(workspace, /\["family","familyTitle"\]/);
  assert.match(workspace, /family:\["familyWalletSection","familySendSection"\]/);
  assert.match(workspace, /\["family","♧","family"\]/);
  assert.match(workspace, /familyAction/);
  assert.match(workspace, /personalReceiveLookupSection/);
  assert.match(workspace, /partnerCenterSection/);
  assert.match(styles, /data-lgp-screen-panel="family"/);
  assert.match(styles, /overflow-x:auto/);
});

test("family invitation reactivation resets all inherited permissions to safe defaults", () => {
  const migration = read("../superbase/migrations/20261206030000_harden_family_invitation_reactivation.sql");
  assert.match(migration, /auth\.uid\(\)/);
  assert.match(migration, /account_status\s*=\s*'active'/);
  assert.match(migration, /p_token_hash\s+!~\s+'\^\[a-f0-9\]\{64\}\$'/);
  assert.match(migration, /can_view_activity\s*=\s*false/);
  assert.match(migration, /can_request_payment\s*=\s*true/);
  assert.match(migration, /can_spend\s*=\s*false/);
  assert.match(migration, /permissions_reset_to_safe_defaults/);
  assert.match(migration, /revoke all on function public\.lg_family_accept_invite\(text\) from public, anon/i);
  assert.match(migration, /grant execute on function public\.lg_family_accept_invite\(text\) to authenticated/i);
  assert.doesNotMatch(migration, /\b(insert|update|delete)\s+into\s+public\.(wallet_balances|ledger_accounts|ledger_entries|ledger_transactions|transfers)\b/i);
  assert.doesNotMatch(migration, /\b(update|delete)\s+public\.wallets\b/i);
});



test("family limit and permission RPCs validate bounds and authorization at the database boundary", () => {
  const migration = read("../superbase/migrations/20261206040000_harden_family_limit_permission_validation.sql");
  assert.ok(migration.includes("p_monthly_limit::text in ('NaN','Infinity','-Infinity')"));
  assert.ok(migration.includes("p_daily_limit > p_monthly_limit"));
  assert.ok(migration.includes("p_monthly_limit > v_family_limit"));
  assert.ok(migration.includes("p_token_hash !~ '^[a-f0-9]{64}$'"));
  assert.ok(migration.includes("p_can_view is null or p_can_request is null or p_can_spend is null"));
  assert.ok(migration.includes("p_status is null"));
  assert.ok(migration.includes("owner_user_id=v_actor and s.status='active'"));
  assert.match(migration, /for update/i);
  assert.match(migration, /revoke all on function public\.lg_family_set_member_permissions/i);
  assert.match(migration, /grant execute on function public\.lg_family_set_member_permissions[\s\S]*to authenticated/i);
  assert.doesNotMatch(migration, /\b(insert|update|delete)\s+into\s+public\.(wallet_balances|ledger_accounts|ledger_entries|ledger_transactions|transfers)\b/i);\n  assert.doesNotMatch(migration, /\b(update|delete)\s+public\.wallets\b/i);
});
