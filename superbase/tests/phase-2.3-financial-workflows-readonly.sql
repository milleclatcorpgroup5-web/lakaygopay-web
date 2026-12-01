-- Phase 2.3 — read-only Production schema/function/privilege diagnostic.
-- Catalog and information_schema queries only. No rows, balances, ledger entries,
-- permissions, schema, or settings are modified.
BEGIN TRANSACTION READ ONLY;

-- 1. Confirm the relations involved in deposits, withdrawals, wallets and PINs.
SELECT
  relation_name,
  to_regclass('public.' || relation_name) AS relation
FROM (VALUES
  ('deposit_requests'),
  ('withdrawal_requests'),
  ('withdrawal_approvals'),
  ('wallets'),
  ('wallet_balances'),
  ('ledger_accounts'),
  ('ledger_entries'),
  ('ledger_transactions'),
  ('transfers'),
  ('idempotency_keys'),
  ('user_security'),
  ('admin_security'),
  ('admin_pin_reset_challenges')
) AS requested(relation_name)
ORDER BY relation_name;

-- 2. Compare actual column names/types/defaults. This is especially important
-- for the known withdrawal schema/migration drift.
SELECT
  table_name,
  ordinal_position,
  column_name,
  data_type,
  udt_name,
  is_nullable,
  column_default,
  character_maximum_length,
  numeric_precision,
  numeric_scale
FROM information_schema.columns
WHERE table_schema = 'public'
  AND table_name IN (
    'deposit_requests',
    'withdrawal_requests',
    'withdrawal_approvals',
    'wallets',
    'wallet_balances',
    'ledger_accounts',
    'ledger_entries',
    'ledger_transactions',
    'transfers',
    'user_security',
    'admin_security',
    'admin_pin_reset_challenges'
  )
ORDER BY table_name, ordinal_position;

-- 3. Check constraints, foreign keys and unique constraints on workflow tables.
SELECT
  c.conrelid::regclass AS table_name,
  c.conname AS constraint_name,
  c.contype AS constraint_type,
  pg_get_constraintdef(c.oid) AS definition,
  c.convalidated AS is_validated
FROM pg_constraint c
WHERE c.conrelid IN (
  to_regclass('public.deposit_requests'),
  to_regclass('public.withdrawal_requests'),
  to_regclass('public.withdrawal_approvals'),
  to_regclass('public.wallet_balances')
)
ORDER BY c.conrelid::regclass::text, c.conname;

-- 4. Inventory relevant financial/Admin RPCs and effective execute grants.
-- The result reports function signatures and settings; it does not expose data.
SELECT
  p.oid::regprocedure AS function_signature,
  pg_get_userbyid(p.proowner) AS function_owner,
  p.prosecdef AS security_definer,
  p.proconfig AS function_settings,
  p.proacl::text AS explicit_acl,
  has_function_privilege('anon', p.oid, 'EXECUTE') AS anon_can_execute,
  has_function_privilege('authenticated', p.oid, 'EXECUTE') AS authenticated_can_execute,
  has_function_privilege('service_role', p.oid, 'EXECUTE') AS service_role_can_execute
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public'
  AND p.prokind = 'f'
  AND p.proname IN (
    'create_deposit_request',
    'record_deposit_confirmation',
    'create_withdrawal_request',
    'record_withdrawal_approval',
    'pay_merchant_qr_request',
    'pay_merchant_qr_request_server_authorized',
    'pay_personal_receive_request',
    'pay_personal_receive_request_server_authorized',
    'transfer_funds',
    'transfer_funds_server_authorized',
    'post_wallet_transfer',
    'post_ledger_transaction',
    'record_customer_pin_attempt',
    'record_admin_pin_attempt',
    'reset_admin_pin'
  )
ORDER BY p.proname, p.oid::regprocedure::text;

-- 5. RLS status for relevant tables.
SELECT
  c.oid::regclass AS table_name,
  c.relrowsecurity AS rls_enabled,
  c.relforcerowsecurity AS rls_forced,
  pg_get_userbyid(c.relowner) AS table_owner
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname = 'public'
  AND c.relkind IN ('r','p')
  AND c.relname IN (
    'deposit_requests',
    'withdrawal_requests',
    'withdrawal_approvals',
    'wallets',
    'wallet_balances',
    'user_security',
    'admin_security',
    'admin_pin_reset_challenges'
  )
ORDER BY c.relname;

-- 6. Policies for the same workflows.
SELECT
  schemaname,
  tablename,
  policyname,
  permissive,
  roles,
  cmd,
  qual,
  with_check
FROM pg_policies
WHERE schemaname = 'public'
  AND tablename IN (
    'deposit_requests',
    'withdrawal_requests',
    'withdrawal_approvals',
    'wallets',
    'wallet_balances',
    'user_security',
    'admin_security',
    'admin_pin_reset_challenges'
  )
ORDER BY tablename, policyname;

ROLLBACK;
