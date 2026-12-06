import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const sql = readFileSync(
  new URL('../supabase/migrations/20261206000000_family_functions_require_active_account.sql', import.meta.url),
  'utf8',
);

const functions = [
  'lg_family_create',
  'lg_family_get_overview',
  'lg_family_invite',
  'lg_family_set_limit',
  'lg_family_set_member_permissions',
];

test('all five family SECURITY DEFINER RPCs enforce active account status', () => {
  for (const name of functions) {
    const start = sql.indexOf(`CREATE OR REPLACE FUNCTION public.${name}(`);
    assert.notEqual(start, -1, `missing function: ${name}`);
    const next = sql.indexOf('CREATE OR REPLACE FUNCTION public.', start + 1);
    const body = sql.slice(start, next === -1 ? undefined : next);
    assert.match(body, /SECURITY DEFINER/i, `${name} must remain SECURITY DEFINER`);
    assert.match(body, /SET search_path TO ''/i, `${name} must retain empty search_path`);
    assert.match(body, /if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;/i);
    assert.match(body, /if not public\.is_current_user_active\(\) then raise exception 'ACCOUNT_NOT_ACTIVE'; end if;/i);
  }
});

test('migration does not alter grants, RLS, wallets, or ledger schema', () => {
  assert.doesNotMatch(sql, /\b(GRANT|REVOKE|ENABLE ROW LEVEL SECURITY|DISABLE ROW LEVEL SECURITY|CREATE POLICY|DROP POLICY)\b/i);
  assert.doesNotMatch(sql, /\b(INSERT INTO public\.(wallets|wallet_balances|transactions|ledger)|UPDATE public\.(wallets|wallet_balances|transactions|ledger)|DELETE FROM public\.(wallets|wallet_balances|transactions|ledger))\b/i);
});
