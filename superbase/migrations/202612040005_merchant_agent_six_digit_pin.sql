-- Role-separated 6-digit PIN for approved merchants and active cash agents.
-- Hashes only; no balances, wallets, or ledger rows are modified.

begin;

create table if not exists public.merchant_security (
  user_id uuid primary key references auth.users(id) on delete cascade,
  pin_hash text check (pin_hash is null or pin_hash ~ '^[a-f0-9]{64}$'),
  pin_salt text check (pin_salt is null or pin_salt ~ '^[a-f0-9]{32}$'),
  pin_iterations integer not null default 600000
    check (pin_iterations between 600000 and 1000000),
  failed_attempts integer not null default 0
    check (failed_attempts between 0 and 1000),
  locked_until timestamptz,
  pin_created_at timestamptz,
  pin_updated_at timestamptz,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  constraint merchant_security_hash_salt_pair
    check ((pin_hash is null and pin_salt is null) or (pin_hash is not null and pin_salt is not null))
);

alter table public.merchant_security enable row level security;
alter table public.merchant_security force row level security;
revoke all on public.merchant_security from public, anon, authenticated;
grant select, insert, update on public.merchant_security to service_role;

create or replace function public.store_merchant_pin_hash(
  p_user_id uuid,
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
  v_rows integer;
begin
  if p_user_id is null
     or p_pin_hash is null or p_pin_hash !~ '^[a-f0-9]{64}$'
     or p_pin_salt is null or p_pin_salt !~ '^[a-f0-9]{32}$'
     or p_pin_iterations is null or p_pin_iterations not between 600000 and 1000000 then
    raise exception 'MERCHANT_PIN_CONFIGURATION_INVALID';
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
    user_id,pin_hash,pin_salt,pin_iterations,failed_attempts,locked_until,
    pin_created_at,pin_updated_at,updated_at
  )
  values(p_user_id,p_pin_hash,p_pin_salt,p_pin_iterations,0,null,clock_timestamp(),clock_timestamp(),clock_timestamp())
  on conflict(user_id) do update
    set pin_hash = excluded.pin_hash,
        pin_salt = excluded.pin_salt,
        pin_iterations = excluded.pin_iterations,
        failed_attempts = 0,
        locked_until = null,
        pin_updated_at = clock_timestamp(),
        updated_at = clock_timestamp()
    where public.merchant_security.pin_hash is null;

  get diagnostics v_rows = row_count;
  return v_rows = 1;
end;
$function$;

create or replace function public.record_merchant_pin_attempt(
  p_user_id uuid,
  p_success boolean
)
returns table(is_locked boolean, locked_until timestamptz, failed_attempts integer)
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_failed integer;
  v_locked_until timestamptz;
begin
  if p_user_id is null or p_success is null then
    raise exception 'MERCHANT_PIN_ATTEMPT_ARGUMENT_INVALID';
  end if;

  select s.failed_attempts,s.locked_until
    into v_failed,v_locked_until
    from public.merchant_security s
   where s.user_id = p_user_id
   for update;

  if not found then
    raise exception 'MERCHANT_PIN_NOT_SET';
  end if;

  if v_locked_until is not null and v_locked_until > clock_timestamp() then
    return query select true,v_locked_until,v_failed;
    return;
  end if;

  if p_success then
    v_failed := 0;
    v_locked_until := null;
  else
    v_failed := least(v_failed + 1,1000);
    v_locked_until := case when v_failed >= 5
      then clock_timestamp() + interval '15 minutes' else null end;
  end if;

  update public.merchant_security
     set failed_attempts = v_failed,
         locked_until = v_locked_until,
         updated_at = clock_timestamp()
   where user_id = p_user_id;

  return query select
    (v_locked_until is not null and v_locked_until > clock_timestamp()),
    v_locked_until,v_failed;
end;
$function$;

revoke all on function public.store_merchant_pin_hash(uuid,text,text,integer)
  from public,anon,authenticated;
revoke all on function public.record_merchant_pin_attempt(uuid,boolean)
  from public,anon,authenticated;
grant execute on function public.store_merchant_pin_hash(uuid,text,text,integer)
  to service_role;
grant execute on function public.record_merchant_pin_attempt(uuid,boolean)
  to service_role;

commit;
