import test from "node:test";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";

const [server, adminJs, adminHtml] = await Promise.all([
  readFile(new URL("../functions/_shared/admin-pin.js", import.meta.url), "utf8"),
  readFile(new URL("../public/admin/admin.js", import.meta.url), "utf8"),
  readFile(new URL("../public/admin/index.html", import.meta.url), "utf8"),
]);

test("Admin PIN server accepts exactly eight digits", () => {
  assert.match(server, /const PIN_PATTERN = \/\^\\d\{8\}\$\//);
  assert.match(server, /ADMIN_PIN_MUST_BE_8_DIGITS/);
  assert.doesNotMatch(server, /ADMIN_PIN_MUST_BE_6_DIGITS/);
});

test("Admin PIN setup, verification and recovery enforce eight digits", () => {
  assert.ok(adminJs.includes('!/^\\d{8}$/.test(pin)'));
  assert.match(adminJs, /Nouvo PIN lan dwe gen 8 chif/);
  // Recovery intentionally reuses the same two-field eight-digit setup form.
  assert.match(adminJs, /adminPinRecoveryMode[\s\S]*?adminPinSetupForm/);
  for (const id of ["adminPinInput", "adminPinNew", "adminPinConfirm"]) {
    const field = adminHtml.match(new RegExp('<input id="' + id + '"[^>]*>'))?.[0] || "";
    assert.ok(field.includes('pattern="[0-9]{8}"'), id);
    assert.match(field, /minlength="8"/, id);
    assert.match(field, /maxlength="8"/, id);
  }
});

test("Authenticator TOTP remains six digits", () => {
  const field = adminHtml.match(/<input id="adminPinRecoveryCode"[^>]*>/)?.[0] || "";
  assert.ok(field.includes('pattern="[0-9]{6}"'));
  assert.match(field, /minlength="6"/);
  assert.match(field, /maxlength="6"/);
  assert.match(adminJs, /MFA_CODE_MUST_BE_6_DIGITS/);
  assert.match(adminJs, /if \(!\/\^\\d\{6\}\$\/\.test\(code\)\)/);
});
