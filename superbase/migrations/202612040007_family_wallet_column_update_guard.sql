-- Prevent owners from reassigning immutable ownership and membership keys.
revoke update on public.lg_family_spaces from authenticated;
grant update (name, currency, status, monthly_spending_limit, updated_at)
on public.lg_family_spaces to authenticated;

revoke update on public.lg_family_members from authenticated;
grant update (
  role, status, can_view_activity, can_request_payment, can_spend,
  daily_spending_limit, monthly_spending_limit, updated_at
) on public.lg_family_members to authenticated;
