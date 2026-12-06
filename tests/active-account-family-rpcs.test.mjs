import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const migration = readFileSync(new URL(
  "../supabase/migrations/20261206110000_require_active_account_for_family_and_receive_rpcs.sql",
  import.meta.url
), "utf8");

const targets = [
  ["get_personal_receive_request_details", "uuid"],
  ["lg_family_get_overview", ""],
  ["lg_family_create", "text,text,numeric"],
  ["lg_family_invite", "uuid,text,text,numeric,numeric,text"],
  ["lg_family_set_limit", "uuid,numeric"],
  ["lg_family_set_member_permissions", "uuid,uuid,boolean,boolean,boolean,numeric,numeric,text"]
];

test("all six privileged RPCs reject missing, inactive, or blocked profiles before work", () => {
  for (const [name] of targets) {
    const start = migration.indexOf(`create or replace function public.${name}(`);
    assert.notEqual(start, -1, `missing replacement for ${name}`);
    const next = migration.indexOf("create or replace function public.", start + 1);
    const body = migration.slice(start, next === -1 ? migration.indexOf("-- CREATE OR REPLACE preserves", start) : next);
    assert.match(body, /auth\.uid\(\)/i, `${name} must bind actor to auth.uid()`);
    assert.match(body, /account_status\s*=\s*'active'/i, `${name} must require active profile`);
    assert.match(body, /ACCOUNT_NOT_ACTIVE/, `${name} must fail closed`);
    assert.match(body, /security definer/i);
    assert.match(body, /set search_path to ''/i);
  }
});

test("family RPC ownership and validation checks remain present", () => {
  assert.match(migration, /owner_user_id=v_actor and s\.status='active'/i);
  assert.match(migration, /FAMILY_FORBIDDEN/);
  assert.match(migration, /INVALID_INVITATION/);
  assert.match(migration, /INVALID_MEMBER_UPDATE/);
  assert.match(migration, /FAMILY_MEMBER_NOT_FOUND/);
});

test("migration removes PUBLIC and anon execute without granting wider access", () => {
  for (const [name, signature] of targets) {
    const exact = signature ? `${name}(${signature})` : `${name}()`;
    assert.ok(
      migration.toLowerCase().includes(`revoke all on function public.${exact} from public, anon;`.toLowerCase()),
      `missing narrow PUBLIC/anon revoke for ${exact}`
    );
  }
  assert.doesNotMatch(migration, /grant execute/i);
  assert.doesNotMatch(migration, /alter table[\s\S]*disable row level security/i);
});

test("personal receive lookup is guarded before locking or expiring a request", () => {
  const start = migration.indexOf("create or replace function public.get_personal_receive_request_details(");
  const body = migration.slice(start, migration.indexOf("create or replace function public.lg_family_get_overview()", start));
  assert.ok(body.indexOf("ACCOUNT_NOT_ACTIVE") < body.indexOf("for update"));
  assert.ok(body.indexOf("ACCOUNT_NOT_ACTIVE") < body.indexOf("set status = 'expired'"));
});
