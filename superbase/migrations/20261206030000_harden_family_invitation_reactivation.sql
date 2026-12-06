-- Harden family invitation reactivation without touching wallet or ledger data.
-- Re-accepting an invitation must never inherit stale permissions from a prior membership.

create or replace function public.lg_family_accept_invite(p_token_hash text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := auth.uid();
  v_email text;
  v_family uuid;
  v_inv public.lg_family_invitations%rowtype;
begin
  if v_actor is null then
    raise exception 'AUTH_REQUIRED';
  end if;

  if p_token_hash is null or p_token_hash !~ '^[a-f0-9]{64}$' then
    raise exception 'INVITATION_INVALID_OR_EXPIRED';
  end if;

  if not exists (
    select 1
    from public.profiles p
    where p.id = v_actor
      and p.account_status = 'active'
  ) then
    raise exception 'ACCOUNT_NOT_ACTIVE';
  end if;

  select *
    into v_inv
  from public.lg_family_invitations
  where token_hash = p_token_hash
    and status = 'pending'
    and expires_at > pg_catalog.now()
  for update;

  if not found then
    raise exception 'INVITATION_INVALID_OR_EXPIRED';
  end if;

  select pg_catalog.lower(u.email)
    into v_email
  from auth.users u
  where u.id = v_actor;

  if v_email is distinct from v_inv.invited_email then
    raise exception 'INVITATION_EMAIL_MISMATCH';
  end if;

  v_family := v_inv.family_space_id;

  update public.lg_family_invitations
  set status = 'accepted',
      accepted_by = v_actor,
      accepted_at = pg_catalog.now()
  where id = v_inv.id;

  insert into public.lg_family_members (
    family_space_id,
    user_id,
    role,
    status,
    can_view_activity,
    can_request_payment,
    can_spend,
    daily_spending_limit,
    monthly_spending_limit
  )
  values (
    v_family,
    v_actor,
    v_inv.invited_role,
    'active',
    false,
    true,
    false,
    v_inv.daily_spending_limit,
    v_inv.monthly_spending_limit
  )
  on conflict (family_space_id, user_id)
  do update set
    status = 'active',
    role = excluded.role,
    can_view_activity = false,
    can_request_payment = true,
    can_spend = false,
    daily_spending_limit = excluded.daily_spending_limit,
    monthly_spending_limit = excluded.monthly_spending_limit,
    updated_at = pg_catalog.now();

  insert into public.lg_family_audit (
    family_space_id,
    actor_user_id,
    action,
    target_user_id,
    after_state
  )
  values (
    v_family,
    v_actor,
    'invitation_accepted',
    v_actor,
    pg_catalog.jsonb_build_object(
      'invitation_id', v_inv.id,
      'role', v_inv.invited_role,
      'permissions_reset_to_safe_defaults', true
    )
  );

  return v_family;
end;
$$;

revoke all on function public.lg_family_accept_invite(text) from public, anon;
grant execute on function public.lg_family_accept_invite(text) to authenticated;
