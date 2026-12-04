import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
const read = (path) => readFileSync(new URL(path, import.meta.url), "utf8");

test("partner intake is validated server-side and same-origin only", () => {
  const api = read("../functions/api/partners/apply.js");
  assert.match(api, /origin !== new URL\(request\.url\)\.origin/);
  assert.match(api, /submit_partner_application/);
  assert.match(api, /PARTNER_RATE_LIMITED/);
  assert.match(api, /CATEGORIES/);
  assert.ok(api.includes('replace(/\\s+/g, " ")'), "input normalization must collapse real whitespace");
  assert.ok(api.includes('/^[^\\s@]+@[^\\s@]+\\.[^\\s@]{2,}$/'), "email validation must reject whitespace and require a domain");
});
test("partner review APIs enforce admin role, fresh MFA for decisions, and audit RPC", () => {
  const list = read("../functions/api/admin/partners/index.js");
  const review = read("../functions/api/admin/partners/review.js");
  assert.match(list, /requireAdminRoles/);
  assert.match(review, /requireFreshMfa:\s*true/);
  assert.match(review, /review_partner_application/);
});
test("partner intake database is private, rate-limited, and never activates payment rails", () => {
  const sql = read("../superbase/migrations/202612040002_partner_application_intake.sql");
  assert.match(sql, /enable row level security/i);
  assert.match(sql, /force row level security/i);
  assert.match(sql, /submission_count < 3/);
  assert.match(sql, /integration_activation',false/);
  assert.match(sql, /grant execute on function public\.submit_partner_application[\s\S]*to service_role/i);
});
test("public partner page submits a request and discloses that integrations remain inactive", () => {
  const page = read("../public/partners/index.html");
  assert.match(page, /id="partnerApplicationForm"/);
  assert.match(page, /fetch\("\/api\/partners\/apply"/);
  assert.match(page, /Okenn sèvis finansye pa aktive/);
});
test("Admin partner queue is permission-gated and review actions use MFA", () => {
  const page = read("../public/admin/index.html");
  const script = read("../public/admin/admin.js");
  assert.match(page, /id="adminPartnerIntakePanel"/);
  assert.match(script, /canManagePartners/);
  assert.match(script, /requireMfaForAdminAction\(\)/);
  assert.match(script, /api\/admin\/partners\/review/);
});
