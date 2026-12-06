-- Trigger functions are invoked by PostgreSQL's trigger engine, not directly by API roles.
-- Remove direct EXECUTE grants without changing trigger definitions or their SECURITY DEFINER behavior.
REVOKE EXECUTE ON FUNCTION public.audit_admin_secretariat_change() FROM PUBLIC, anon, authenticated, service_role;
REVOKE EXECUTE ON FUNCTION public.card_application_snapshot_limit() FROM PUBLIC, anon, authenticated, service_role;
REVOKE EXECUTE ON FUNCTION public.create_merchant_multi_currency_wallets() FROM PUBLIC, anon, authenticated, service_role;
REVOKE EXECUTE ON FUNCTION public.handle_new_lakaygopay_user() FROM PUBLIC, anon, authenticated, service_role;
REVOKE EXECUTE ON FUNCTION public.sync_lgp_onboarding_profile() FROM PUBLIC, anon, authenticated, service_role;
REVOKE EXECUTE ON FUNCTION public.validate_lgp_auth_signup() FROM PUBLIC, anon, authenticated, service_role;
