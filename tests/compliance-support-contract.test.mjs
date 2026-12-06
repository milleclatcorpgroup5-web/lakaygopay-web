import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const read = (path) => readFileSync(new URL(path, import.meta.url), "utf8");
const migration = read("../supabase/migrations/20261206080000_compliance_and_support_foundation.sql");
const supportApi = read("../functions/api/support/tickets.js");
const adminSupportApi = read("../functions/api/admin/support-tickets.js");
const kycApi = read("../functions/api/kyc.js");
const adminKycApi = read("../functions/api/admin/kyc.js");
const adminAmlApi = read("../functions/api/admin/aml-cases.js");

test("support tickets and messages are customer-owned with internal notes hidden", () => {
  assert.match(migration, /lg_support_tickets/);
  assert.match(migration, /lg_support_messages/);
  assert.match(migration, /is_internal=false/);
  assert.match(migration, /admin_support_list_tickets/);
  assert.match(supportApi, /lg_support_create_ticket/);
  assert.match(supportApi, /lg_support_add_message/);
  assert.match(adminSupportApi, /requireAdminRoles/);
  assert.match(adminSupportApi, /requireFreshMfa:\s*true/);
});

test("KYC documents use a private bucket and only object keys are stored", () => {
  assert.match(migration, /lg-kyc-private/);
  assert.match(migration, /public=false/);
  assert.match(migration, /storage\.foldername\(name\)/i);
  assert.match(migration, /document_object_key/);
  assert.match(migration, /document_object_key like '%:\/\/%'/);
  assert.match(kycApi, /lg_kyc_submit_profile/);
  assert.match(adminKycApi, /expiresIn:\s*300/);
  assert.match(adminKycApi, /requireFreshMfa:\s*true/);
});

test("KYC review requires privileged Admin API and explicit decisions", () => {
  assert.match(migration, /admin_kyc_review/);
  assert.match(migration, /status in \('pending','under_review','needs_info','rejected'\)/i);
  assert.match(adminKycApi, /risk_admin/);
  assert.match(adminKycApi, /under_review.*verified.*rejected.*needs_info/);
});

test("posted ledger transactions enter a private AML screening queue", () => {
  assert.match(migration, /lg_aml_screening_queue/);
  assert.match(migration, /after insert or update of status on public\.ledger_transactions/i);
  assert.match(migration, /admin_aml_create_case_from_queue/);
  assert.match(migration, /admin_aml_review_case/);
  assert.match(adminAmlApi, /requireFreshMfa:\s*true/);
});

test("Admin console exposes support and KYC/AML review workspaces", () => {
  const html = read("../public/admin/index.html");
  const js = read("../public/admin/admin.js");
  assert.match(html, /adminSupportPanel/);
  assert.match(html, /adminCompliancePanel/);
  assert.match(js, /\/api\/admin\/support-tickets/);
  assert.match(js, /\/api\/admin\/kyc/);
  assert.match(js, /\/api\/admin\/aml-cases/);
  assert.match(js, /requireMfaForAdminAction\(\)/);
});

test("customer app includes support ticket and private KYC submission flows", () => {
  const html = read("../public/index.html");
  const js = read("../public/app.js");
  assert.match(html, /supportTicketForm/);
  assert.match(html, /kycSubmissionForm/);
  assert.match(html, /kycDocumentFile/);
  assert.match(js, /\/api\/support\/tickets/);
  assert.match(js, /\/api\/kyc/);
  assert.match(js, /lg-kyc-private/);
  assert.match(js, /loadSupportTickets\(\)/);
  assert.match(js, /loadKycProfile\(\)/);
});

test("support Admin authorization uses the repository's support_agent role", () => {
  assert.match(adminSupportApi, /support_agent/);
  assert.doesNotMatch(adminSupportApi, /support_admin/);
});
