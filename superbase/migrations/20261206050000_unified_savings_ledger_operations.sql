-- Unified LakayGoPay savings: wallet-backed, double-entry operations.
-- Additive only. Do not apply to Production until isolated PostgreSQL validation and review.
begin;

do $preflight$
begin
  if current_user <> 'postgres' then raise exception 'MIGRATION_MUST_RUN_AS_POSTGRES'; end if;
  if to_regclass('public.lg_savings_plans') is null
     or to_regclass('public.lg_savings_contributions') is null
     or to_regclass('public.wallets') is null
     or to_regclass('public.wallet_balances') is null
     or to_regclass('public.ledger_accounts') is null
     or to_regprocedure('public.post_ledger_transaction(uuid)') is null then
    raise exception 'SAVINGS_OR_LEDGER_CORE_SCHEMA_MISSING';
  end if;
end;
$preflight$;

-- DOP is already a supported LakayGoPay wallet/ledger currency.
alter table public.lg_savings_plans drop constraint if exists lg_savings_plans_currency_check;
alter table public.lg_savings_plans add constraint lg_savings_plans_currency_check
  check (currency in ('HTG','USD','EUR','DOP'));

alter table public.lg_savings_plans
  add column if not exists ledger_account_id uuid references public.ledger_accounts(id);

alter table public.lg_savings_contributions
  add column if not exists wallet_id uuid references public.wallets(id),
  add column if not exists ledger_transaction_id uuid references public.ledger_transactions(id),
  add column if not exists idempotency_key text;

alter table public.lg_savings_contributions
  drop constraint if exists lg_savings_contributions_currency_check;
alter table public.lg_savings_contributions
  add constraint lg_savings_contributions_currency_check
  check (currency in ('HTG','USD','EUR','DOP'));

alter table public.lg_savings_contributions
  drop constraint if exists lg_savings_contributions_verification_status_check;
alter table public.lg_savings_contributions
  add constraint lg_savings_contributions_verification_status_check
  check (verification_status in ('self_reported','posted','reversed'));

-- The client may manage plan status only; it cannot redirect the pocket ledger account
-- or alter ownership/currency. Contribution rows are written only by server RPCs.
revoke update on public.lg_savings_plans from authenticated;
grant update(status) on public.lg_savings_plans to authenticated;
revoke insert,update,delete on public.lg_savings_contributions from authenticated;
grant select on public.lg_savings_contributions to authenticated;
drop policy if exists lg_savings_contributions_insert_own on public.lg_savings_contributions;
grant select,insert,update,delete on public.lg_savings_contributions to service_role;

create unique index if not exists lg_savings_contributions_idempotency_uidx
  on public.lg_savings_contributions(user_id,idempotency_key)
  where idempotency_key is not null;

create table if not exists public.lg_savings_plan_balances (
  plan_id uuid primary key references public.lg_savings_plans(id) on delete restrict,
  user_id uuid not null references auth.users(id) on delete restrict,
  currency text not null check(currency in ('HTG','USD','EUR','DOP')),
  balance numeric(20,2) not null default 0 check(balance >= 0),
  reserved_amount numeric(20,2) not null default 0 check(reserved_amount >= 0 and reserved_amount <= balance),
  updated_at timestamptz not null default now()
);

create table if not exists public.lg_savings_transactions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete restrict,
  plan_id uuid not null references public.lg_savings_plans(id) on delete restrict,
  wallet_id uuid not null references public.wallets(id) on delete restrict,
  operation_type text not null check(operation_type in ('deposit','withdrawal')),
  amount numeric(20,2) not null check(amount > 0),
  fee_amount numeric(20,2) not null default 0 check(fee_amount >= 0 and fee_amount <= amount),
  net_amount numeric(20,2) not null check(net_amount >= 0),
  currency text not null check(currency in ('HTG','USD','EUR','DOP')),
  ledger_transaction_id uuid not null unique references public.ledger_transactions(id),
  idempotency_key text not null,
  emergency boolean not null default false,
  status text not null default 'posted' check(status in ('posted','reversed')),
  created_at timestamptz not null default now(),
  unique(user_id,idempotency_key)
);

alter table public.lg_savings_admin_settings
  add column if not exists goal_withdrawal_fee_percent numeric(5,2) not null default 0,
  add column if not exists goal_emergency_fee_percent numeric(5,2) not null default 0,
  add column if not exists free_withdrawal_fee_percent numeric(5,2) not null default 0,
  add column if not exists emergency_withdrawals_enabled boolean not null default false;

alter table public.lg_savings_admin_settings
  drop constraint if exists lg_savings_admin_settings_goal_withdrawal_fee_percent_check;
alter table public.lg_savings_admin_settings
  add constraint lg_savings_admin_settings_goal_withdrawal_fee_percent_check
  check(goal_withdrawal_fee_percent between 0 and 10);
alter table public.lg_savings_admin_settings
  drop constraint if exists lg_savings_admin_settings_goal_emergency_fee_percent_check;
alter table public.lg_savings_admin_settings
  add constraint lg_savings_admin_settings_goal_emergency_fee_percent_check
  check(goal_emergency_fee_percent between 0 and 10);
alter table public.lg_savings_admin_settings
  drop constraint if exists lg_savings_admin_settings_free_withdrawal_fee_percent_check;
alter table public.lg_savings_admin_settings
  add constraint lg_savings_admin_settings_free_withdrawal_fee_percent_check
  check(free_withdrawal_fee_percent between 0 and 10);

alter table public.lg_savings_plan_balances enable row level security;
alter table public.lg_savings_transactions enable row level security;
revoke all on public.lg_savings_plan_balances,public.lg_savings_transactions from public,anon;
grant select on public.lg_savings_plan_balances,public.lg_savings_transactions to authenticated;
grant select,insert,update on public.lg_savings_plan_balances to service_role;
grant select,insert,update on public.lg_savings_transactions to service_role;

drop policy if exists lg_savings_plan_balances_select_own on public.lg_savings_plan_balances;
create policy lg_savings_plan_balances_select_own on public.lg_savings_plan_balances
for select to authenticated using(user_id=(select auth.uid()));
drop policy if exists lg_savings_transactions_select_own on public.lg_savings_transactions;
create policy lg_savings_transactions_select_own on public.lg_savings_transactions
for select to authenticated using(user_id=(select auth.uid()));

-- Create one liability ledger account for each savings pocket. Existing self-reported
-- entries are deliberately NOT converted into real balances.
create or replace function public.lg_savings_provision_plan_account()
returns trigger language plpgsql security definer set search_path=''
as $fn$
declare v_account_id uuid;
begin
  insert into public.ledger_accounts(account_code,account_name,account_type,currency,wallet_id,is_system)
  values('savings_plan_'||new.id::text,'Savings pocket: '||new.title,'liability',new.currency,null,false)
  on conflict(account_code) do update set account_name=excluded.account_name
  returning id into v_account_id;

  new.ledger_account_id:=v_account_id;

  return new;
end;
$fn$;

create or replace function public.lg_savings_initialize_plan_balance()
returns trigger language plpgsql security definer set search_path=''
as $fn$
begin
  insert into public.lg_savings_plan_balances(plan_id,user_id,currency,balance,reserved_amount)
  values(new.id,new.user_id,new.currency,0,0)
  on conflict(plan_id) do nothing;
  return new;
end;
$fn$;

drop trigger if exists lg_savings_plan_account_before_insert on public.lg_savings_plans;
create trigger lg_savings_plan_account_before_insert
before insert on public.lg_savings_plans
for each row execute function public.lg_savings_provision_plan_account();

drop trigger if exists lg_savings_plan_balance_after_insert on public.lg_savings_plans;
create trigger lg_savings_plan_balance_after_insert
after insert on public.lg_savings_plans
for each row execute function public.lg_savings_initialize_plan_balance();

-- Backfill only account metadata and zero balances; never credit historical declarations.
do $backfill$
declare r record; v_account uuid;
begin
 for r in select id,user_id,title,currency from public.lg_savings_plans loop
   insert into public.ledger_accounts(account_code,account_name,account_type,currency,wallet_id,is_system)
   values('savings_plan_'||r.id::text,'Savings pocket: '||r.title,'liability',r.currency,null,false)
   on conflict(account_code) do update set account_name=excluded.account_name
   returning id into v_account;
   update public.lg_savings_plans set ledger_account_id=v_account where id=r.id and ledger_account_id is distinct from v_account;
   insert into public.lg_savings_plan_balances(plan_id,user_id,currency,balance,reserved_amount)
   values(r.id,r.user_id,r.currency,0,0) on conflict(plan_id) do nothing;
 end loop;
end;
$backfill$;

-- Server-only RPC: caller identity is passed only after Worker JWT + PIN verification.
create or replace function public.lg_savings_post_deposit(
 p_actor_user_id uuid,p_plan_id uuid,p_wallet_id uuid,p_amount numeric,p_idempotency_key text,p_note text default null
) returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare
 v_plan public.lg_savings_plans%rowtype; v_wallet public.wallets%rowtype;
 v_balance public.wallet_balances%rowtype; v_plan_balance public.lg_savings_plan_balances%rowtype;
 v_wallet_account uuid; v_tx uuid; v_existing public.lg_savings_transactions%rowtype;
 v_key text; v_rows integer;
begin
 if auth.role() is distinct from 'service_role' then raise exception 'SERVER_AUTHORIZATION_REQUIRED'; end if;
 if p_actor_user_id is null or p_plan_id is null or p_wallet_id is null
    or p_amount is null or p_amount::text in ('NaN','Infinity','-Infinity')
    or p_amount<=0 or p_amount>=1000000000000000000 or p_amount<>pg_catalog.round(p_amount,2)
    or p_idempotency_key is null or pg_catalog.length(pg_catalog.btrim(p_idempotency_key)) not between 8 and 128
    or (p_note is not null and pg_catalog.length(p_note)>200) then raise exception 'INVALID_SAVINGS_DEPOSIT'; end if;
 if not exists(select 1 from public.profiles p where p.id=p_actor_user_id and p.account_status='active') then raise exception 'ACCOUNT_NOT_ACTIVE'; end if;
 if not exists(select 1 from public.lg_savings_admin_settings s where s.singleton=true and s.savings_enabled=true) then raise exception 'SAVINGS_MODULE_PAUSED'; end if;

 v_key:='savings:deposit:'||p_actor_user_id::text||':'||pg_catalog.btrim(p_idempotency_key);
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_key,0));
 select * into v_existing from public.lg_savings_transactions t where t.user_id=p_actor_user_id and t.idempotency_key=v_key;
 if found then
   if v_existing.plan_id<>p_plan_id or v_existing.wallet_id<>p_wallet_id or v_existing.amount<>p_amount or v_existing.operation_type<>'deposit' then raise exception 'IDEMPOTENCY_KEY_REUSED'; end if;
   return jsonb_build_object('ok',true,'replayed',true,'transaction_id',v_existing.id,'ledger_transaction_id',v_existing.ledger_transaction_id,'amount',v_existing.amount,'currency',v_existing.currency);
 end if;

 select * into v_plan from public.lg_savings_plans where id=p_plan_id and user_id=p_actor_user_id and status='active' for update;
 if not found then raise exception 'SAVINGS_PLAN_NOT_FOUND_OR_INACTIVE'; end if;
 select * into v_wallet from public.wallets where id=p_wallet_id for update;
 if not found or v_wallet.owner_user_id is distinct from p_actor_user_id or v_wallet.merchant_id is not null or v_wallet.family_space_id is not null or v_wallet.status is distinct from 'active' then raise exception 'SAVINGS_WALLET_FORBIDDEN'; end if;
 if v_wallet.currency is distinct from v_plan.currency then raise exception 'CURRENCY_MISMATCH'; end if;

 select * into v_balance from public.wallet_balances where wallet_id=p_wallet_id for update;
 if not found or v_balance.balance<p_amount then raise exception 'INSUFFICIENT_FUNDS'; end if;
 select * into v_plan_balance from public.lg_savings_plan_balances where plan_id=p_plan_id for update;
 if not found then raise exception 'SAVINGS_BALANCE_NOT_FOUND'; end if;
 select id into v_wallet_account from public.ledger_accounts where wallet_id=p_wallet_id and currency=v_wallet.currency and account_type='liability' for update;
 if v_wallet_account is null or v_plan.ledger_account_id is null then raise exception 'SAVINGS_LEDGER_ACCOUNT_MISSING'; end if;

 insert into public.ledger_transactions(transaction_type,status,currency,idempotency_key,actor_user_id,description,metadata)
 values('savings_deposit','pending',v_plan.currency,v_key,p_actor_user_id,'LakayGoPay savings deposit',
  pg_catalog.jsonb_build_object('plan_id',p_plan_id,'wallet_id',p_wallet_id))
 returning id into v_tx;
 insert into public.ledger_entries(transaction_id,account_id,direction,amount,currency)
 values(v_tx,v_wallet_account,'debit',p_amount,v_plan.currency),
       (v_tx,v_plan.ledger_account_id,'credit',p_amount,v_plan.currency);
 update public.wallet_balances set balance=balance-p_amount where wallet_id=p_wallet_id and balance>=p_amount;
 get diagnostics v_rows=row_count;
 if v_rows<>1 then raise exception 'SAVINGS_WALLET_DEBIT_FAILED'; end if;
 update public.lg_savings_plan_balances set balance=balance+p_amount,updated_at=pg_catalog.now() where plan_id=p_plan_id;
 perform public.post_ledger_transaction(v_tx);

 insert into public.lg_savings_transactions(user_id,plan_id,wallet_id,operation_type,amount,fee_amount,net_amount,currency,ledger_transaction_id,idempotency_key)
 values(p_actor_user_id,p_plan_id,p_wallet_id,'deposit',p_amount,0,p_amount,v_plan.currency,v_tx,v_key);
 insert into public.lg_savings_contributions(user_id,plan_id,amount,currency,contribution_date,note,verification_status,wallet_id,ledger_transaction_id,idempotency_key)
 values(p_actor_user_id,p_plan_id,p_amount,v_plan.currency,current_date,nullif(pg_catalog.btrim(p_note),''),'posted',p_wallet_id,v_tx,v_key);
 return jsonb_build_object('ok',true,'replayed',false,'ledger_transaction_id',v_tx,'amount',p_amount,'currency',v_plan.currency,'balance',v_plan_balance.balance+p_amount);
end;
$fn$;

create or replace function public.lg_savings_post_withdrawal(
 p_actor_user_id uuid,p_plan_id uuid,p_wallet_id uuid,p_amount numeric,p_idempotency_key text,p_emergency boolean default false
) returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare
 v_plan public.lg_savings_plans%rowtype; v_wallet public.wallets%rowtype;
 v_plan_balance public.lg_savings_plan_balances%rowtype; v_wallet_balance public.wallet_balances%rowtype;
 v_settings public.lg_savings_admin_settings%rowtype;
 v_wallet_account uuid; v_fee_account uuid; v_tx uuid; v_fee numeric(20,2):=0; v_net numeric(20,2);
 v_rate numeric(5,2):=0; v_key text; v_existing public.lg_savings_transactions%rowtype; v_rows integer;
begin
 if auth.role() is distinct from 'service_role' then raise exception 'SERVER_AUTHORIZATION_REQUIRED'; end if;
 if p_actor_user_id is null or p_plan_id is null or p_wallet_id is null
    or p_amount is null or p_amount::text in ('NaN','Infinity','-Infinity')
    or p_amount<=0 or p_amount>=1000000000000000000 or p_amount<>pg_catalog.round(p_amount,2)
    or p_idempotency_key is null or pg_catalog.length(pg_catalog.btrim(p_idempotency_key)) not between 8 and 128 then raise exception 'INVALID_SAVINGS_WITHDRAWAL'; end if;
 if not exists(select 1 from public.profiles p where p.id=p_actor_user_id and p.account_status='active') then raise exception 'ACCOUNT_NOT_ACTIVE'; end if;
 select * into v_settings from public.lg_savings_admin_settings where singleton=true;
 if not coalesce(v_settings.savings_enabled,false) then raise exception 'SAVINGS_MODULE_PAUSED'; end if;
 v_key:='savings:withdrawal:'||p_actor_user_id::text||':'||pg_catalog.btrim(p_idempotency_key);
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_key,0));
 select * into v_existing from public.lg_savings_transactions t where t.user_id=p_actor_user_id and t.idempotency_key=v_key;
 if found then
   if v_existing.plan_id<>p_plan_id or v_existing.wallet_id<>p_wallet_id or v_existing.amount<>p_amount or v_existing.operation_type<>'withdrawal' then raise exception 'IDEMPOTENCY_KEY_REUSED'; end if;
   return jsonb_build_object('ok',true,'replayed',true,'transaction_id',v_existing.id,'ledger_transaction_id',v_existing.ledger_transaction_id,'amount',v_existing.amount,'fee',v_existing.fee_amount,'net_amount',v_existing.net_amount,'currency',v_existing.currency);
 end if;

 select * into v_plan from public.lg_savings_plans where id=p_plan_id and user_id=p_actor_user_id and status='active' for update;
 if not found then raise exception 'SAVINGS_PLAN_NOT_FOUND_OR_INACTIVE'; end if;
 select * into v_wallet from public.wallets where id=p_wallet_id for update;
 if not found or v_wallet.owner_user_id is distinct from p_actor_user_id or v_wallet.merchant_id is not null or v_wallet.family_space_id is not null or v_wallet.status is distinct from 'active' then raise exception 'SAVINGS_WALLET_FORBIDDEN'; end if;
 if v_wallet.currency is distinct from v_plan.currency then raise exception 'CURRENCY_MISMATCH'; end if;
 select * into v_plan_balance from public.lg_savings_plan_balances where plan_id=p_plan_id for update;
 if not found or v_plan_balance.balance-v_plan_balance.reserved_amount<p_amount then raise exception 'INSUFFICIENT_SAVINGS_FUNDS'; end if;
 select * into v_wallet_balance from public.wallet_balances where wallet_id=p_wallet_id for update;
 if not found then raise exception 'SAVINGS_WALLET_BALANCE_NOT_FOUND'; end if;

 if v_plan.savings_kind='free' then
   v_rate:=coalesce(v_settings.free_withdrawal_fee_percent,0);
 elsif v_plan.target_date is not null and v_plan.target_date>current_date then
   if not coalesce(p_emergency,false) or not coalesce(v_settings.emergency_withdrawals_enabled,false) then raise exception 'SAVINGS_GOAL_LOCKED'; end if;
   v_rate:=coalesce(v_settings.goal_emergency_fee_percent,0);
 else
   if coalesce(p_emergency,false) then raise exception 'EMERGENCY_FLAG_NOT_APPLICABLE'; end if;
   v_rate:=coalesce(v_settings.goal_withdrawal_fee_percent,0);
 end if;
 v_fee:=pg_catalog.round(p_amount*v_rate/100,2);
 v_net:=p_amount-v_fee;
 if v_net<=0 then raise exception 'SAVINGS_WITHDRAWAL_FEE_EXCEEDS_NET'; end if;
 select id into v_wallet_account from public.ledger_accounts where wallet_id=p_wallet_id and currency=v_wallet.currency and account_type='liability' for update;
 if v_wallet_account is null or v_plan.ledger_account_id is null then raise exception 'SAVINGS_LEDGER_ACCOUNT_MISSING'; end if;
 if v_fee>0 then
   insert into public.ledger_accounts(account_code,account_name,account_type,currency,wallet_id,is_system)
   values('savings_fee_'||v_plan.currency,'LakayGoPay savings fees '||v_plan.currency,'income',v_plan.currency,null,true)
   on conflict(account_code) do update set account_name=excluded.account_name
   returning id into v_fee_account;
 end if;

 insert into public.ledger_transactions(transaction_type,status,currency,idempotency_key,actor_user_id,description,metadata)
 values('savings_withdrawal','pending',v_plan.currency,v_key,p_actor_user_id,'LakayGoPay savings withdrawal',
  pg_catalog.jsonb_build_object('plan_id',p_plan_id,'wallet_id',p_wallet_id,'emergency',coalesce(p_emergency,false),'fee',v_fee))
 returning id into v_tx;
 insert into public.ledger_entries(transaction_id,account_id,direction,amount,currency)
 values(v_tx,v_plan.ledger_account_id,'debit',p_amount,v_plan.currency),
       (v_tx,v_wallet_account,'credit',v_net,v_plan.currency);
 if v_fee>0 then
   insert into public.ledger_entries(transaction_id,account_id,direction,amount,currency)
   values(v_tx,v_fee_account,'credit',v_fee,v_plan.currency);
 end if;
 update public.wallet_balances set balance=balance+v_net where wallet_id=p_wallet_id;
 get diagnostics v_rows=row_count;
 if v_rows<>1 then raise exception 'SAVINGS_WALLET_CREDIT_FAILED'; end if;
 update public.lg_savings_plan_balances set balance=balance-p_amount,updated_at=pg_catalog.now()
 where plan_id=p_plan_id and balance-reserved_amount>=p_amount;
 get diagnostics v_rows=row_count;
 if v_rows<>1 then raise exception 'SAVINGS_BALANCE_DEBIT_FAILED'; end if;
 perform public.post_ledger_transaction(v_tx);
 insert into public.lg_savings_transactions(user_id,plan_id,wallet_id,operation_type,amount,fee_amount,net_amount,currency,ledger_transaction_id,idempotency_key,emergency)
 values(p_actor_user_id,p_plan_id,p_wallet_id,'withdrawal',p_amount,v_fee,v_net,v_plan.currency,v_tx,v_key,coalesce(p_emergency,false));
 return jsonb_build_object('ok',true,'replayed',false,'ledger_transaction_id',v_tx,'amount',p_amount,'fee',v_fee,'fee_percent',v_rate,'net_amount',v_net,'currency',v_plan.currency,'balance',v_plan_balance.balance-p_amount);
end;
$fn$;

revoke all on function public.lg_savings_provision_plan_account() from public,anon,authenticated,service_role;
revoke all on function public.lg_savings_post_deposit(uuid,uuid,uuid,numeric,text,text) from public,anon,authenticated;
revoke all on function public.lg_savings_post_withdrawal(uuid,uuid,uuid,numeric,text,boolean) from public,anon,authenticated;
grant execute on function public.lg_savings_post_deposit(uuid,uuid,uuid,numeric,text,text) to service_role;
grant execute on function public.lg_savings_post_withdrawal(uuid,uuid,uuid,numeric,text,boolean) to service_role;

-- Stop accepting user-declared savings entries. Existing declarations remain visible
-- but are not counted as funds and are never auto-converted into ledger balances.
update public.lg_savings_admin_settings
set allow_self_reported_entries=false,updated_at=pg_catalog.now()
where singleton=true;

commit;
