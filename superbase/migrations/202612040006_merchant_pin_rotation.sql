-- Atomic merchant/agent PIN rotation after server-side verification of the current PIN.
begin;

create or replace function public.rotate_merchant_pin_hash(
  p_user_id uuid,
  p_expected_current_hash text,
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
     or p_expected_current_hash is null or p_expected_current_hash !~ '^[a-f0-9]{64}$'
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

  update public.merchant_security
     set pin_hash = p_pin_hash,
         pin_salt = p_pin_salt,
         pin_iterations = p_pin_iterations,
         failed_attempts = 0,
         locked_until = null,
         pin_updated_at = clock_timestamp(),
         updated_at = clock_timestamp()
   where user_id = p_user_id
     and pin_hash = p_expected_current_hash;

  get diagnostics v_rows = row_count;
  if v_rows = 1 then
    insert into public.audit_logs(actor_user_id, action, resource_type, resource_id, outcome, metadata)
    values (
      p_user_id,
      'merchant.pin.changed',
      'merchant_security',
      p_user_id,
      'success',
      jsonb_build_object('method','current_pin_verified','atomic_hash_compare',true)
    );
  end if;
  return v_rows = 1;
end;
$function$;

revoke all on function public.rotate_merchant_pin_hash(uuid,text,text,text,integer)
  from public, anon, authenticated;
grant execute on function public.rotate_merchant_pin_hash(uuid,text,text,text,integer)
  to service_role;

commit;
