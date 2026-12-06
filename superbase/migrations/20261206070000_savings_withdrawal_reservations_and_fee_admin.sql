-- Withdrawal reservation lifecycle and guarded Admin fee configuration.
-- No funds move while reserving. Confirmation posts through the existing ledger RPC.
begin;

create table if not exists public.lg_savings_withdrawal_reservations (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete restrict,
  plan_id uuid not null references public.lg_savings_plans(id) on delete restrict,
  wallet_id uuid not null references public.wallets(id) on delete restrict,
  amount numeric(20,2) not null check(amount > 0),
  fee_amount numeric(20,2) not null default 0 check(fee_amount >= 0 and fee_amount <= amount),
  net_amount numeric(20,2) not null check(net_amount >= 0),
  currency text not null check(currency in ('HTG','USD','EUR','DOP')),
  emergency boolean not null default false,
  status text not null default 'reserved' check(status in ('reserved','confirmed','cancelled','expired')),
  idempotency_key text not null,
  expires_at timestamptz not null,
  ledger_transaction_id uuid unique references public.ledger_transactions(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(user_id,idempotency_key)
);

create index if not exists lg_savings_withdrawal_reservations_expiry_idx
  on public.lg_savings_withdrawal_reservations(expires_at)
  where status='reserved';
create index if not exists lg_savings_withdrawal_reservations_user_idx
  on public.lg_savings_withdrawal_reservations(user_id,created_at desc);

alter table public.lg_savings_withdrawal_reservations enable row level security;
revoke all on public.lg_savings_withdrawal_reservations from public,anon;
grant select on public.lg_savings_withdrawal_reservations to authenticated;
grant select,insert,update on public.lg_savings_withdrawal_reservations to service_role;
drop policy if exists lg_savings_withdrawal_reservations_select_own on public.lg_savings_withdrawal_reservations;
create policy lg_savings_withdrawal_reservations_select_own
on public.lg_savings_withdrawal_reservations for select to authenticated
using(user_id=(select auth.uid()));

create or replace function public.lg_savings_expire_withdrawal_reservations(p_actor_user_id uuid)
returns integer language plpgsql security definer set search_path=''
as $fn$
declare v_released numeric(20,2):=0; v_count integer:=0; v_expected_count integer:=0;
begin
  if auth.role() is distinct from 'service_role' then raise exception 'SERVER_AUTHORIZATION_REQUIRED'; end if;
  if p_actor_user_id is null then raise exception 'AUTH_REQUIRED'; end if;
  with expired as (
    update public.lg_savings_withdrawal_reservations r
      set status='expired',updated_at=pg_catalog.now()
      where r.user_id=p_actor_user_id and r.status='reserved' and r.expires_at<=pg_catalog.now()
      returning r.plan_id,r.amount
  ), grouped as (
    select plan_id,sum(amount) as amount,count(*) as item_count from expired group by plan_id
  ), released as (
    update public.lg_savings_plan_balances b
      set reserved_amount=b.reserved_amount-g.amount,updated_at=pg_catalog.now()
      from grouped g
      where b.plan_id=g.plan_id and b.user_id=p_actor_user_id and b.reserved_amount>=g.amount
      returning g.item_count
  ), expected as (
    select coalesce(sum(item_count),0) as item_count from grouped
  ), actual as (
    select coalesce(sum(item_count),0) as item_count from released
  )
  select expected.item_count,actual.item_count
    into v_expected_count,v_count from expected cross join actual;
  if v_expected_count<>v_count then raise exception 'SAVINGS_RESERVATION_BALANCE_MISMATCH'; end if;
  return v_count;
end;
$fn$;

create or replace function public.lg_savings_reserve_withdrawal(
  p_actor_user_id uuid,p_plan_id uuid,p_wallet_id uuid,p_amount numeric,
  p_idempotency_key text,p_emergency boolean default false
) returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare
  v_plan public.lg_savings_plans%rowtype;
  v_wallet public.wallets%rowtype;
  v_balance public.lg_savings_plan_balances%rowtype;
  v_settings public.lg_savings_admin_settings%rowtype;
  v_existing public.lg_savings_withdrawal_reservations%rowtype;
  v_rate numeric(5,2):=0; v_fee numeric(20,2):=0; v_net numeric(20,2);
  v_key text; v_id uuid; v_expiry timestamptz; v_expired_count integer;
begin
  if auth.role() is distinct from 'service_role' then raise exception 'SERVER_AUTHORIZATION_REQUIRED'; end if;
  if p_actor_user_id is null or p_plan_id is null or p_wallet_id is null
    or p_amount is null or p_amount::text in ('NaN','Infinity','-Infinity')
    or p_amount<=0 or p_amount>=1000000000000000000 or p_amount<>pg_catalog.round(p_amount,2)
    or p_idempotency_key is null or pg_catalog.length(pg_catalog.btrim(p_idempotency_key)) not between 8 and 128
  then raise exception 'INVALID_SAVINGS_RESERVATION'; end if;
  if not exists(select 1 from public.profiles p where p.id=p_actor_user_id and p.account_status='active') then
    raise exception 'ACCOUNT_NOT_ACTIVE';
  end if;
  v_key:='savings:reserve:'||p_actor_user_id::text||':'||pg_catalog.btrim(p_idempotency_key);
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_key,0));
  select * into v_existing from public.lg_savings_withdrawal_reservations r
    where r.user_id=p_actor_user_id and r.idempotency_key=v_key;
  if found then
    if v_existing.plan_id<>p_plan_id or v_existing.wallet_id<>p_wallet_id or v_existing.amount<>p_amount then
      raise exception 'IDEMPOTENCY_KEY_REUSED';
    end if;
    return jsonb_build_object('ok',true,'replayed',true,'reservation_id',v_existing.id,
      'status',v_existing.status,'amount',v_existing.amount,'fee_amount',v_existing.fee_amount,
      'net_amount',v_existing.net_amount,'currency',v_existing.currency,'expires_at',v_existing.expires_at);
  end if;

  v_expired_count:=public.lg_savings_expire_withdrawal_reservations(p_actor_user_id);
  select * into v_plan from public.lg_savings_plans
    where id=p_plan_id and user_id=p_actor_user_id and status='active' for update;
  if not found then raise exception 'SAVINGS_PLAN_NOT_FOUND_OR_INACTIVE'; end if;
  select * into v_wallet from public.wallets where id=p_wallet_id for update;
  if not found or v_wallet.owner_user_id is distinct from p_actor_user_id
    or v_wallet.merchant_id is not null or v_wallet.family_space_id is not null
    or v_wallet.status is distinct from 'active' then raise exception 'SAVINGS_WALLET_FORBIDDEN'; end if;
  if v_wallet.currency is distinct from v_plan.currency then raise exception 'CURRENCY_MISMATCH'; end if;
  select * into v_balance from public.lg_savings_plan_balances where plan_id=p_plan_id for update;
  if not found then raise exception 'SAVINGS_BALANCE_NOT_FOUND'; end if;
  select * into v_settings from public.lg_savings_admin_settings where singleton=true;
  if not coalesce(v_settings.savings_enabled,false) then raise exception 'SAVINGS_MODULE_PAUSED'; end if;
  if v_plan.savings_kind='free' then
    v_rate:=coalesce(v_settings.free_withdrawal_fee_percent,0);
  elsif v_plan.target_date is not null and v_plan.target_date>current_date then
    if not coalesce(p_emergency,false) or not coalesce(v_settings.emergency_withdrawals_enabled,false) then
      raise exception 'SAVINGS_GOAL_LOCKED';
    end if;
    v_rate:=coalesce(v_settings.goal_emergency_fee_percent,0);
  else
    if coalesce(p_emergency,false) then raise exception 'EMERGENCY_FLAG_NOT_APPLICABLE'; end if;
    v_rate:=coalesce(v_settings.goal_withdrawal_fee_percent,0);
  end if;
  v_fee:=pg_catalog.round(p_amount*v_rate/100,2);
  v_net:=p_amount-v_fee;
  if v_net<=0 then raise exception 'SAVINGS_WITHDRAWAL_FEE_EXCEEDS_NET'; end if;
  if v_balance.balance-v_balance.reserved_amount<p_amount then raise exception 'INSUFFICIENT_SAVINGS_FUNDS'; end if;

  v_expiry:=pg_catalog.now()+interval '10 minutes';
  insert into public.lg_savings_withdrawal_reservations(
    user_id,plan_id,wallet_id,amount,fee_amount,net_amount,currency,emergency,idempotency_key,expires_at
  ) values(p_actor_user_id,p_plan_id,p_wallet_id,p_amount,v_fee,v_net,v_plan.currency,
    coalesce(p_emergency,false),v_key,v_expiry) returning id into v_id;
  update public.lg_savings_plan_balances
    set reserved_amount=reserved_amount+p_amount,updated_at=pg_catalog.now()
    where plan_id=p_plan_id and balance-reserved_amount>=p_amount;
  if not found then raise exception 'SAVINGS_RESERVATION_RACE'; end if;
  return jsonb_build_object('ok',true,'replayed',false,'reservation_id',v_id,'status','reserved',
    'amount',p_amount,'fee_amount',v_fee,'fee_percent',v_rate,'net_amount',v_net,
    'currency',v_plan.currency,'expires_at',v_expiry);
end;
$fn$;

create or replace function public.lg_savings_confirm_withdrawal_reservation(
  p_actor_user_id uuid,p_reservation_id uuid
) returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare
  v_res public.lg_savings_withdrawal_reservations%rowtype;
  v_result jsonb; v_tx uuid;
begin
  if auth.role() is distinct from 'service_role' then raise exception 'SERVER_AUTHORIZATION_REQUIRED'; end if;
  if p_actor_user_id is null or p_reservation_id is null then raise exception 'INVALID_RESERVATION'; end if;
  if not exists(select 1 from public.profiles p where p.id=p_actor_user_id and p.account_status='active') then
    raise exception 'ACCOUNT_NOT_ACTIVE';
  end if;
  select * into v_res from public.lg_savings_withdrawal_reservations
    where id=p_reservation_id and user_id=p_actor_user_id for update;
  if not found then raise exception 'RESERVATION_NOT_FOUND'; end if;
  if v_res.status='confirmed' then
    return jsonb_build_object('ok',true,'replayed',true,'reservation_id',v_res.id,
      'status',v_res.status,'ledger_transaction_id',v_res.ledger_transaction_id,
      'amount',v_res.amount,'fee_amount',v_res.fee_amount,'net_amount',v_res.net_amount,'currency',v_res.currency);
  end if;
  if v_res.status<>'reserved' then raise exception 'RESERVATION_NOT_ACTIVE'; end if;
  -- Match the wallet/plan/balance lock order used by the deposit and withdrawal RPCs.
  perform 1 from public.lg_savings_plans p
    where p.id=v_res.plan_id and p.user_id=p_actor_user_id for update;
  if not found then raise exception 'SAVINGS_PLAN_NOT_FOUND'; end if;
  perform 1 from public.wallets w
    where w.id=v_res.wallet_id and w.owner_user_id=p_actor_user_id for update;
  if not found then raise exception 'SAVINGS_WALLET_FORBIDDEN'; end if;
  perform 1 from public.lg_savings_plan_balances b where b.plan_id=v_res.plan_id for update;
  if not found then raise exception 'SAVINGS_BALANCE_NOT_FOUND'; end if;
  if v_res.expires_at<=pg_catalog.now() then
    update public.lg_savings_plan_balances set reserved_amount=greatest(0,reserved_amount-v_res.amount),updated_at=pg_catalog.now()
      where plan_id=v_res.plan_id and user_id=p_actor_user_id;
    update public.lg_savings_withdrawal_reservations set status='expired',updated_at=pg_catalog.now() where id=v_res.id;
    return jsonb_build_object('ok',false,'status','expired','reservation_id',v_res.id);
  end if;
  update public.lg_savings_plan_balances
    set reserved_amount=reserved_amount-v_res.amount,updated_at=pg_catalog.now()
    where plan_id=v_res.plan_id and user_id=p_actor_user_id and reserved_amount>=v_res.amount;
  if not found then raise exception 'SAVINGS_RESERVATION_BALANCE_MISMATCH'; end if;
  v_result:=public.lg_savings_post_withdrawal(
    p_actor_user_id,v_res.plan_id,v_res.wallet_id,v_res.amount,
    'savings:reservation:'||v_res.id::text,v_res.emergency
  );
  -- The user confirmed the quoted reservation, not a silently changed fee.
  if coalesce((v_result->>'fee')::numeric,-1)<>v_res.fee_amount
    or coalesce((v_result->>'net_amount')::numeric,-1)<>v_res.net_amount then
    raise exception 'SAVINGS_FEE_POLICY_CHANGED';
  end if;
  v_tx:=nullif(v_result->>'ledger_transaction_id','')::uuid;
  update public.lg_savings_withdrawal_reservations
    set status='confirmed',ledger_transaction_id=v_tx,updated_at=pg_catalog.now()
    where id=v_res.id;
  return jsonb_build_object('ok',true,'replayed',false,'reservation_id',v_res.id,
    'status','confirmed','withdrawal',v_result);
end;
$fn$;

create or replace function public.lg_savings_cancel_withdrawal_reservation(
  p_actor_user_id uuid,p_reservation_id uuid
) returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare v_res public.lg_savings_withdrawal_reservations%rowtype;
begin
  if auth.role() is distinct from 'service_role' then raise exception 'SERVER_AUTHORIZATION_REQUIRED'; end if;
  if p_actor_user_id is null or p_reservation_id is null then raise exception 'INVALID_RESERVATION'; end if;
  select * into v_res from public.lg_savings_withdrawal_reservations
    where id=p_reservation_id and user_id=p_actor_user_id for update;
  if not found then raise exception 'RESERVATION_NOT_FOUND'; end if;
  if v_res.status='cancelled' then
    return jsonb_build_object('ok',true,'replayed',true,'status','cancelled','reservation_id',v_res.id);
  end if;
  if v_res.status<>'reserved' then raise exception 'RESERVATION_NOT_ACTIVE'; end if;
  perform 1 from public.lg_savings_plan_balances b where b.plan_id=v_res.plan_id for update;
  update public.lg_savings_plan_balances
    set reserved_amount=reserved_amount-v_res.amount,updated_at=pg_catalog.now()
    where plan_id=v_res.plan_id and user_id=p_actor_user_id and reserved_amount>=v_res.amount;
  if not found then raise exception 'SAVINGS_RESERVATION_BALANCE_MISMATCH'; end if;
  update public.lg_savings_withdrawal_reservations set status='cancelled',updated_at=pg_catalog.now() where id=v_res.id;
  return jsonb_build_object('ok',true,'replayed',false,'status','cancelled','reservation_id',v_res.id);
end;
$fn$;

create or replace function public.admin_savings_overview()
returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare v_settings jsonb; v_metrics jsonb; v_audit jsonb;
begin
  if auth.role() is distinct from 'service_role' then raise exception 'SERVER_AUTHORIZATION_REQUIRED'; end if;
  select jsonb_build_object(
    'savings_enabled',s.savings_enabled,
    'allow_self_reported_entries',s.allow_self_reported_entries,
    'goal_withdrawal_fee_percent',s.goal_withdrawal_fee_percent,
    'goal_emergency_fee_percent',s.goal_emergency_fee_percent,
    'free_withdrawal_fee_percent',s.free_withdrawal_fee_percent,
    'emergency_withdrawals_enabled',s.emergency_withdrawals_enabled,
    'updated_at',s.updated_at,'updated_by',s.updated_by
  ) into v_settings
  from public.lg_savings_admin_settings s where s.singleton=true;
  select jsonb_build_object(
    'plans_total',(select count(*) from public.lg_savings_plans),
    'plans_active',(select count(*) from public.lg_savings_plans where status='active'),
    'users_total',(select count(distinct user_id) from public.lg_savings_plans),
    'contributions_total',(select count(*) from public.lg_savings_contributions where verification_status='posted'),
    'open_withdrawal_reservations',(select count(*) from public.lg_savings_withdrawal_reservations where status='reserved'),
    'expired_withdrawal_reservations',(select count(*) from public.lg_savings_withdrawal_reservations where status='expired'),
    'totals_by_currency',coalesce((
      select jsonb_object_agg(x.currency,jsonb_build_object('count',x.entry_count,'amount',x.amount_total))
      from (select currency,count(*) entry_count,coalesce(sum(amount),0) amount_total
        from public.lg_savings_contributions where verification_status='posted' group by currency) x
    ),'{}'::jsonb),
    'balances_by_currency',coalesce((
      select jsonb_object_agg(x.currency,x.total_balance)
      from (select currency,sum(balance) total_balance from public.lg_savings_plan_balances group by currency) x
    ),'{}'::jsonb)
  ) into v_metrics;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',a.id,'actor_user_id',a.actor_user_id,'previous_settings',a.previous_settings,
    'new_settings',a.new_settings,'created_at',a.created_at
  ) order by a.created_at desc),'[]'::jsonb)
  into v_audit from (select * from public.lg_savings_admin_audit order by created_at desc limit 20) a;
  return jsonb_build_object('settings',coalesce(v_settings,'{}'::jsonb),
    'metrics',v_metrics,'recent_changes',v_audit);
end;
$fn$;

create or replace function public.admin_update_savings_fee_settings(
  p_goal_withdrawal_fee_percent numeric,
  p_goal_emergency_fee_percent numeric,
  p_free_withdrawal_fee_percent numeric,
  p_emergency_withdrawals_enabled boolean,
  p_actor_user_id uuid
) returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare v_before jsonb; v_after jsonb;
begin
  if auth.role() is distinct from 'service_role' then raise exception 'SERVER_AUTHORIZATION_REQUIRED'; end if;
  if p_actor_user_id is null or p_emergency_withdrawals_enabled is null
    or p_goal_withdrawal_fee_percent is null or p_goal_emergency_fee_percent is null or p_free_withdrawal_fee_percent is null
    or p_goal_withdrawal_fee_percent::text in ('NaN','Infinity','-Infinity')
    or p_goal_emergency_fee_percent::text in ('NaN','Infinity','-Infinity')
    or p_free_withdrawal_fee_percent::text in ('NaN','Infinity','-Infinity')
    or p_goal_withdrawal_fee_percent not between 0 and 10
    or p_goal_emergency_fee_percent not between 0 and 10
    or p_free_withdrawal_fee_percent not between 0 and 10
  then raise exception 'INVALID_SAVINGS_FEE_SETTINGS'; end if;
  select pg_catalog.to_jsonb(s) into v_before from public.lg_savings_admin_settings s
    where singleton=true for update;
  if v_before is null then raise exception 'SAVINGS_SETTINGS_NOT_FOUND'; end if;
  update public.lg_savings_admin_settings set
    goal_withdrawal_fee_percent=p_goal_withdrawal_fee_percent,
    goal_emergency_fee_percent=p_goal_emergency_fee_percent,
    free_withdrawal_fee_percent=p_free_withdrawal_fee_percent,
    emergency_withdrawals_enabled=p_emergency_withdrawals_enabled,
    updated_by=p_actor_user_id,updated_at=pg_catalog.now()
    where singleton=true;
  select pg_catalog.to_jsonb(s) into v_after from public.lg_savings_admin_settings s where singleton=true;
  insert into public.lg_savings_admin_audit(actor_user_id,action,previous_settings,new_settings)
    values(p_actor_user_id,'settings_updated',v_before,v_after);
  return jsonb_build_object('ok',true,'settings',v_after);
end;
$fn$;

revoke all on function public.lg_savings_expire_withdrawal_reservations(uuid) from public,anon,authenticated;
revoke all on function public.lg_savings_reserve_withdrawal(uuid,uuid,uuid,numeric,text,boolean) from public,anon,authenticated;
revoke all on function public.lg_savings_confirm_withdrawal_reservation(uuid,uuid) from public,anon,authenticated;
revoke all on function public.lg_savings_cancel_withdrawal_reservation(uuid,uuid) from public,anon,authenticated;
revoke all on function public.admin_update_savings_fee_settings(numeric,numeric,numeric,boolean,uuid) from public,anon,authenticated;
grant execute on function public.lg_savings_expire_withdrawal_reservations(uuid) to service_role;
grant execute on function public.lg_savings_reserve_withdrawal(uuid,uuid,uuid,numeric,text,boolean) to service_role;
grant execute on function public.lg_savings_confirm_withdrawal_reservation(uuid,uuid) to service_role;
grant execute on function public.lg_savings_cancel_withdrawal_reservation(uuid,uuid) to service_role;
grant execute on function public.admin_update_savings_fee_settings(numeric,numeric,numeric,boolean,uuid) to service_role;

commit;
