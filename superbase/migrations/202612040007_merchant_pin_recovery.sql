-- Admin-mediated one-time recovery for a lost merchant/agent PIN.
-- The raw recovery code is disclosed once to a freshly authenticated Admin only.
-- No customer balances, wallets, or ledger rows are modified.

begin;

create table if not exists public.merchant_pin_recovery_challenges (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  challenge_hash text not null unique check (challenge_hash ~ '^[a-f0-9]{64}$'),
  issued_by_admin_id uuid not null references auth.users(id),
  identity_verification_method text not null
    check (identity_verification_method in ('callback_registered_phone','in_person_government_id','verified_document_review')),
  reason text not null check (char_length(trim(reason)) between 10 and 1000),
  created_at timestamptz not null default clock_timestamp(),
  expires_at timestamptz not null,
  consumed_at timestamptz,
  constraint merchant_pin_recovery_expiry_valid check (expires_at > created_at)
);

create index if not exists merchant_pin_recovery_user_active_idx
  on public.merchant_pin_recovery_challenges(user_id, expires_at desc)
  where consumed_at is null;

alter table public.merchant_pin_recovery_challenges enable row level security;
alter table public.merchant_pin_recovery_challenges force row level security;
revoke all on public.merchant_pin_recovery_challenges from public, anon, authenticated, service_role;

create or replace function public.issue_merchant_pin_recovery_challenge(
  p_user_id uuid,
  p_admin_user_id uuid,
  p_challenge_hash text,
  p_identity_verification_method text,
  p_reason text
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if p_user_id is null or p_admin_user_id is null
     or p_challenge_hash is null or p_challenge_hash !~ '^[a-f0-9]{64}

  if not exists (
    select 1 from public.merchants m
     where m.owner_user_id = p_user_id and lower(coalesce(m.status,'')) = 'active'
    union all
    select 1 from public.agent_accounts a
     where a.user_id = p_user_id and lower(coalesce(a.status,'')) = 'active'
  ) then
    raise exception 'MERCHANT_OR_AGENT_ACCOUNT_NOT_ACTIVE';
  end if;

  -- Serialize concurrent issue requests for one account so only one live code remains.
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_user_id::text, 0));

  update public.merchant_pin_recovery_challenges
     set consumed_at = clock_timestamp()
   where user_id = p_user_id
     and consumed_at is null;

  insert into public.merchant_pin_recovery_challenges(
    user_id, challenge_hash, issued_by_admin_id,
    identity_verification_method, reason, expires_at
  ) values (
    p_user_id, p_challenge_hash, p_admin_user_id,
    p_identity_verification_method, trim(p_reason),
    clock_timestamp() + interval '10 minutes'
  );

  insert into public.audit_logs(actor_user_id, action, resource_type, resource_id, outcome, metadata)
  values (
    p_admin_user_id,
    'merchant.pin.recovery_issued',
    'merchant_pin_recovery',
    p_user_id,
    'success',
    jsonb_build_object(
      'identity_verification_method', p_identity_verification_method,
      'expires_in_seconds', 600,
      'raw_code_disclosed_once', true
    )
  );

  return true;
end;
$function$;

create or replace function public.complete_merchant_pin_recovery(
  p_user_id uuid,
  p_challenge_hash text,
  p_pin_hash text,
  p_pin_salt text,
  p_pin_iterations integer
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_challenge_id uuid;
  v_admin_user_id uuid;
  v_identity_method text;
begin
  if p_user_id is null
     or p_challenge_hash is null or p_challenge_hash !~ '^[a-f0-9]{64}$'
     or p_pin_hash is null or p_pin_hash !~ '^[a-f0-9]{64}$'
     or p_pin_salt is null or p_pin_salt !~ '^[a-f0-9]{32}$'
     or p_pin_iterations is null or p_pin_iterations not between 600000 and 1000000 then
    raise exception 'MERCHANT_PIN_CONFIGURATION_INVALID';
  end if;

  select c.id, c.issued_by_admin_id, c.identity_verification_method
    into v_challenge_id, v_admin_user_id, v_identity_method
    from public.merchant_pin_recovery_challenges c
   where c.user_id = p_user_id
     and c.challenge_hash = p_challenge_hash
     and c.consumed_at is null
     and c.expires_at > clock_timestamp()
   for update;

  if not found then
    raise exception 'MERCHANT_PIN_RECOVERY_CHALLENGE_INVALID';
  end if;

  if not exists (
    select 1 from public.merchants m
     where m.owner_user_id = p_user_id and lower(coalesce(m.status,'')) = 'active'
    union all
    select 1 from public.agent_accounts a
     where a.user_id = p_user_id and lower(coalesce(a.status,'')) = 'active'
  ) then
    raise exception 'MERCHANT_OR_AGENT_ACCOUNT_NOT_ACTIVE';
  end if;

  insert into public.merchant_security(
    user_id, pin_hash, pin_salt, pin_iterations, failed_attempts, locked_until,
    pin_created_at, pin_updated_at, updated_at
  ) values (
    p_user_id, p_pin_hash, p_pin_salt, p_pin_iterations, 0, null,
    clock_timestamp(), clock_timestamp(), clock_timestamp()
  )
  on conflict(user_id) do update
    set pin_hash = excluded.pin_hash,
        pin_salt = excluded.pin_salt,
        pin_iterations = excluded.pin_iterations,
        failed_attempts = 0,
        locked_until = null,
        pin_updated_at = clock_timestamp(),
        updated_at = clock_timestamp();

  update public.merchant_pin_recovery_challenges
     set consumed_at = clock_timestamp()
   where id = v_challenge_id and consumed_at is null;

  if not found then
    raise exception 'MERCHANT_PIN_RECOVERY_CHALLENGE_INVALID';
  end if;

  insert into public.audit_logs(actor_user_id, action, resource_type, resource_id, outcome, metadata)
  values (
    p_user_id,
    'merchant.pin.recovered',
    'merchant_security',
    p_user_id,
    'success',
    jsonb_build_object(
      'approved_by_admin_id', v_admin_user_id,
      'identity_verification_method', v_identity_method,
      'single_use_challenge', true
    )
  );

  return true;
end;
$function$;

revoke all on function public.issue_merchant_pin_recovery_challenge(uuid,uuid,text,text,text)
  from public, anon, authenticated;
revoke all on function public.complete_merchant_pin_recovery(uuid,text,text,text,integer)
  from public, anon, authenticated;
grant execute on function public.issue_merchant_pin_recovery_challenge(uuid,uuid,text,text,text)
  to service_role;
grant execute on function public.complete_merchant_pin_recovery(uuid,text,text,text,integer)
  to service_role;

commit;

     or p_identity_verification_method is null
     or p_identity_verification_method not in ('callback_registered_phone','in_person_government_id','verified_document_review')
     or p_reason is null or char_length(trim(p_reason)) not between 10 and 1000 then
    raise exception 'MERCHANT_PIN_RECOVERY_ARGUMENT_INVALID';
  end if;

  if not exists (
    select 1
      from public.admin_roles ar
     where ar.user_id = p_admin_user_id
       and ar.is_active = true
       and ar.role in ('super_admin','admin','risk_admin')
  ) then
    raise exception 'MERCHANT_PIN_RECOVERY_ADMIN_NOT_AUTHORIZED';
  end if;

  if not exists (
    select 1 from public.merchants m
     where m.owner_user_id = p_user_id and lower(coalesce(m.status,'')) = 'active'
    union all
    select 1 from public.agent_accounts a
     where a.user_id = p_user_id and lower(coalesce(a.status,'')) = 'active'
  ) then
    raise exception 'MERCHANT_OR_AGENT_ACCOUNT_NOT_ACTIVE';
  end if;

  -- Serialize concurrent issue requests for one account so only one live code remains.
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_user_id::text, 0));

  update public.merchant_pin_recovery_challenges
     set consumed_at = clock_timestamp()
   where user_id = p_user_id
     and consumed_at is null;

  insert into public.merchant_pin_recovery_challenges(
    user_id, challenge_hash, issued_by_admin_id,
    identity_verification_method, reason, expires_at
  ) values (
    p_user_id, p_challenge_hash, p_admin_user_id,
    p_identity_verification_method, trim(p_reason),
    clock_timestamp() + interval '10 minutes'
  );

  insert into public.audit_logs(actor_user_id, action, resource_type, resource_id, outcome, metadata)
  values (
    p_admin_user_id,
    'merchant.pin.recovery_issued',
    'merchant_pin_recovery',
    p_user_id,
    'success',
    jsonb_build_object(
      'identity_verification_method', p_identity_verification_method,
      'expires_in_seconds', 600,
      'raw_code_disclosed_once', true
    )
  );

  return true;
end;
$function$;

create or replace function public.complete_merchant_pin_recovery(
  p_user_id uuid,
  p_challenge_hash text,
  p_pin_hash text,
  p_pin_salt text,
  p_pin_iterations integer
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_challenge_id uuid;
  v_admin_user_id uuid;
  v_identity_method text;
begin
  if p_user_id is null
     or p_challenge_hash is null or p_challenge_hash !~ '^[a-f0-9]{64}$'
     or p_pin_hash is null or p_pin_hash !~ '^[a-f0-9]{64}$'
     or p_pin_salt is null or p_pin_salt !~ '^[a-f0-9]{32}$'
     or p_pin_iterations is null or p_pin_iterations not between 600000 and 1000000 then
    raise exception 'MERCHANT_PIN_CONFIGURATION_INVALID';
  end if;

  select c.id, c.issued_by_admin_id, c.identity_verification_method
    into v_challenge_id, v_admin_user_id, v_identity_method
    from public.merchant_pin_recovery_challenges c
   where c.user_id = p_user_id
     and c.challenge_hash = p_challenge_hash
     and c.consumed_at is null
     and c.expires_at > clock_timestamp()
   for update;

  if not found then
    raise exception 'MERCHANT_PIN_RECOVERY_CHALLENGE_INVALID';
  end if;

  if not exists (
    select 1 from public.merchants m
     where m.owner_user_id = p_user_id and lower(coalesce(m.status,'')) = 'active'
    union all
    select 1 from public.agent_accounts a
     where a.user_id = p_user_id and lower(coalesce(a.status,'')) = 'active'
  ) then
    raise exception 'MERCHANT_OR_AGENT_ACCOUNT_NOT_ACTIVE';
  end if;

  insert into public.merchant_security(
    user_id, pin_hash, pin_salt, pin_iterations, failed_attempts, locked_until,
    pin_created_at, pin_updated_at, updated_at
  ) values (
    p_user_id, p_pin_hash, p_pin_salt, p_pin_iterations, 0, null,
    clock_timestamp(), clock_timestamp(), clock_timestamp()
  )
  on conflict(user_id) do update
    set pin_hash = excluded.pin_hash,
        pin_salt = excluded.pin_salt,
        pin_iterations = excluded.pin_iterations,
        failed_attempts = 0,
        locked_until = null,
        pin_updated_at = clock_timestamp(),
        updated_at = clock_timestamp();

  update public.merchant_pin_recovery_challenges
     set consumed_at = clock_timestamp()
   where id = v_challenge_id and consumed_at is null;

  if not found then
    raise exception 'MERCHANT_PIN_RECOVERY_CHALLENGE_INVALID';
  end if;

  insert into public.audit_logs(actor_user_id, action, resource_type, resource_id, outcome, metadata)
  values (
    p_user_id,
    'merchant.pin.recovered',
    'merchant_security',
    p_user_id,
    'success',
    jsonb_build_object(
      'approved_by_admin_id', v_admin_user_id,
      'identity_verification_method', v_identity_method,
      'single_use_challenge', true
    )
  );

  return true;
end;
$function$;

revoke all on function public.issue_merchant_pin_recovery_challenge(uuid,uuid,text,text,text)
  from public, anon, authenticated;
revoke all on function public.complete_merchant_pin_recovery(uuid,text,text,text,integer)
  from public, anon, authenticated;
grant execute on function public.issue_merchant_pin_recovery_challenge(uuid,uuid,text,text,text)
  to service_role;
grant execute on function public.complete_merchant_pin_recovery(uuid,text,text,text,integer)
  to service_role;

commit;
