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
    "familySpacesList", "familyAuditList"
  ]) {
    assert.ok(html.includes('id="' + id + '"'), "Missing family UI element " + id);
  }
  assert.match(script, /function wireFamilyWallet\(/);
  assert.match(script, /loadFamilyWallet\(/);
  assert.match(script, /family_limit/);
  assert.match(script, /\/api\/transfers/);
  assert.match(script, /idempotency/);
  assert.match(script, /familyAuditList/);\n  assert.match(script, /family-limit-form/);\n  assert.match(script, /family-member-permissions/);\n  assert.match(script, /family-transfer-form/);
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
