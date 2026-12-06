-- Personal financial planning and read-only ledger reconciliation.
-- Manual budget entries never debit/credit wallets or create ledger transactions.
begin;

-- Fail closed if the unified savings/ledger prerequisites have not been deployed.
-- This migration must never create a partial financial feature on an older Production schema.
do $preflight$
begin
  if to_regclass('public.ledger_transactions') is null
     or to_regclass('public.ledger_entries') is null
     or to_regclass('public.ledger_accounts') is null
     or to_regclass('public.lg_savings_plans') is null
     or to_regclass('public.lg_savings_plan_balances') is null then
    raise exception 'FINANCIAL_RECONCILIATION_SCHEMA_NOT_READY';
  end if;

  if not exists(select 1 from information_schema.columns
    where table_schema='public' and table_name='ledger_transactions' and column_name='currency')
     or not exists(select 1 from information_schema.columns
    where table_schema='public' and table_name='ledger_transactions' and column_name='status')
     or not exists(select 1 from information_schema.columns
    where table_schema='public' and table_name='ledger_entries' and column_name='transaction_id')
     or not exists(select 1 from information_schema.columns
    where table_schema='public' and table_name='ledger_entries' and column_name='account_id')
     or not exists(select 1 from information_schema.columns
    where table_schema='public' and table_name='ledger_entries' and column_name='currency')
     or not exists(select 1 from information_schema.columns
    where table_schema='public' and table_name='ledger_accounts' and column_name='currency')
     or not exists(select 1 from information_schema.columns
    where table_schema='public' and table_name='lg_savings_plans' and column_name='ledger_account_id')
     or not exists(select 1 from information_schema.columns
    where table_schema='public' and table_name='lg_savings_plan_balances' and column_name='balance') then
    raise exception 'FINANCIAL_RECONCILIATION_SCHEMA_NOT_READY';
  end if;
end;
$preflight$;

create table if not exists public.lg_financial_entries (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete restrict,
  entry_type text not null check(entry_type in ('income','expense')),
  amount numeric(20,2) not null check(amount>0 and amount<1000000000000000000),
  currency text not null check(currency in ('HTG','USD','EUR','DOP')),
  category text not null check(char_length(btrim(category)) between 2 and 60),
  note text check(note is null or char_length(note)<=300),
  occurred_on date not null default current_date,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists lg_financial_entries_user_date_idx
  on public.lg_financial_entries(user_id,occurred_on desc);
create index if not exists lg_financial_entries_user_currency_idx
  on public.lg_financial_entries(user_id,currency,entry_type,occurred_on);

create table if not exists public.lg_financial_budgets (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete restrict,
  category text not null check(char_length(btrim(category)) between 2 and 60),
  amount numeric(20,2) not null check(amount>0 and amount<1000000000000000000),
  currency text not null check(currency in ('HTG','USD','EUR','DOP')),
  period_start date not null,
  period_end date not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check(period_end>=period_start),
  unique(user_id,category,currency,period_start,period_end)
);
create index if not exists lg_financial_budgets_user_period_idx
  on public.lg_financial_budgets(user_id,period_start,period_end);

alter table public.lg_financial_entries enable row level security;
alter table public.lg_financial_budgets enable row level security;
revoke all on public.lg_financial_entries,public.lg_financial_budgets from public,anon;
grant select on public.lg_financial_entries,public.lg_financial_budgets to authenticated;
grant select,insert,update,delete on public.lg_financial_entries,public.lg_financial_budgets to service_role;
drop policy if exists lg_financial_entries_select_own on public.lg_financial_entries;
create policy lg_financial_entries_select_own on public.lg_financial_entries
for select to authenticated using(user_id=(select auth.uid()));
drop policy if exists lg_financial_budgets_select_own on public.lg_financial_budgets;
create policy lg_financial_budgets_select_own on public.lg_financial_budgets
for select to authenticated using(user_id=(select auth.uid()));

create or replace function public.lg_financial_add_entry(
  p_actor_user_id uuid,p_entry_type text,p_amount numeric,p_currency text,
  p_category text,p_note text,p_occurred_on date
) returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare v_id uuid;
begin
  if auth.role() is distinct from 'service_role' then raise exception 'SERVER_AUTHORIZATION_REQUIRED'; end if;
  if p_actor_user_id is null or not exists(select 1 from public.profiles p where p.id=p_actor_user_id and p.account_status='active')
    or p_entry_type not in ('income','expense')
    or p_amount is null or p_amount::text in ('NaN','Infinity','-Infinity')
    or p_amount<=0 or p_amount>=1000000000000000000 or p_amount<>pg_catalog.round(p_amount,2)
    or p_currency not in ('HTG','USD','EUR','DOP')
    or p_category is null or char_length(btrim(p_category)) not between 2 and 60
    or (p_note is not null and char_length(p_note)>300)
    or p_occurred_on is null or p_occurred_on>current_date or p_occurred_on<current_date-interval '10 years'
  then raise exception 'INVALID_FINANCIAL_ENTRY'; end if;
  insert into public.lg_financial_entries(user_id,entry_type,amount,currency,category,note,occurred_on)
    values(p_actor_user_id,p_entry_type,p_amount,p_currency,btrim(p_category),nullif(btrim(p_note),''),p_occurred_on)
    returning id into v_id;
  return jsonb_build_object('ok',true,'entry_id',v_id);
end;
$fn$;

create or replace function public.lg_financial_upsert_budget(
  p_actor_user_id uuid,p_budget_id uuid,p_category text,p_amount numeric,
  p_currency text,p_period_start date,p_period_end date
) returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare v_id uuid;
begin
  if auth.role() is distinct from 'service_role' then raise exception 'SERVER_AUTHORIZATION_REQUIRED'; end if;
  if p_actor_user_id is null or not exists(select 1 from public.profiles p where p.id=p_actor_user_id and p.account_status='active')
    or p_category is null or char_length(btrim(p_category)) not between 2 and 60
    or p_amount is null or p_amount::text in ('NaN','Infinity','-Infinity')
    or p_amount<=0 or p_amount>=1000000000000000000 or p_amount<>pg_catalog.round(p_amount,2)
    or p_currency not in ('HTG','USD','EUR','DOP')
    or p_period_start is null or p_period_end is null or p_period_end<p_period_start
    or p_period_end-p_period_start>366
  then raise exception 'INVALID_FINANCIAL_BUDGET'; end if;
  if p_budget_id is not null then
    update public.lg_financial_budgets set category=btrim(p_category),amount=p_amount,currency=p_currency,
      period_start=p_period_start,period_end=p_period_end,updated_at=pg_catalog.now()
      where id=p_budget_id and user_id=p_actor_user_id returning id into v_id;
    if v_id is null then raise exception 'FINANCIAL_BUDGET_NOT_FOUND'; end if;
  else
    insert into public.lg_financial_budgets(user_id,category,amount,currency,period_start,period_end)
      values(p_actor_user_id,btrim(p_category),p_amount,p_currency,p_period_start,p_period_end)
      on conflict(user_id,category,currency,period_start,period_end)
      do update set amount=excluded.amount,updated_at=pg_catalog.now()
      returning id into v_id;
  end if;
  return jsonb_build_object('ok',true,'budget_id',v_id);
end;
$fn$;

create table if not exists public.lg_reconciliation_runs (
  id uuid primary key default gen_random_uuid(),
  actor_user_id uuid not null references auth.users(id),
  status text not null check(status in ('clean','exceptions')),
  summary jsonb not null,
  created_at timestamptz not null default now()
);
alter table public.lg_reconciliation_runs enable row level security;
revoke all on public.lg_reconciliation_runs from public,anon,authenticated;
grant select,insert on public.lg_reconciliation_runs to service_role;

create or replace function public.admin_run_financial_reconciliation(p_actor_user_id uuid)
returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare
  v_unbalanced_count bigint:=0; v_unbalanced jsonb:='[]'::jsonb;
  v_savings_mismatch_count bigint:=0; v_savings_mismatches jsonb:='[]'::jsonb;
  v_summary jsonb; v_status text; v_run_id uuid;
begin
  if auth.role() is distinct from 'service_role' then raise exception 'SERVER_AUTHORIZATION_REQUIRED'; end if;
  if p_actor_user_id is null then raise exception 'AUTH_REQUIRED'; end if;

  select count(*) into v_unbalanced_count
  from (
    select t.id,t.currency,count(e.id) entry_count,
      count(e.id) filter(where e.currency is distinct from t.currency) currency_mismatch_count,
      coalesce(sum(e.amount) filter(where e.direction='debit' and e.currency=t.currency),0) debit_total,
      coalesce(sum(e.amount) filter(where e.direction='credit' and e.currency=t.currency),0) credit_total
    from public.ledger_transactions t
    left join public.ledger_entries e on e.transaction_id=t.id
    where t.status='posted'
    group by t.id,t.currency
    having count(e.id)<2
      or count(e.id) filter(where e.currency is distinct from t.currency)>0
      or coalesce(sum(e.amount) filter(where e.direction='debit' and e.currency=t.currency),0)
        <> coalesce(sum(e.amount) filter(where e.direction='credit' and e.currency=t.currency),0)
      or coalesce(sum(e.amount) filter(where e.direction='debit' and e.currency=t.currency),0)<=0
      or coalesce(sum(e.amount) filter(where e.direction='credit' and e.currency=t.currency),0)<=0
  ) x;
  select coalesce(jsonb_agg(to_jsonb(x)),'[]'::jsonb) into v_unbalanced
  from (
    select t.id as ledger_transaction_id,t.currency,count(e.id) entry_count,
      count(e.id) filter(where e.currency is distinct from t.currency) currency_mismatch_count,
      coalesce(sum(e.amount) filter(where e.direction='debit' and e.currency=t.currency),0) debit_total,
      coalesce(sum(e.amount) filter(where e.direction='credit' and e.currency=t.currency),0) credit_total
    from public.ledger_transactions t
    left join public.ledger_entries e on e.transaction_id=t.id
    where t.status='posted'
    group by t.id,t.currency
    having count(e.id)<2
      or count(e.id) filter(where e.currency is distinct from t.currency)>0
      or coalesce(sum(e.amount) filter(where e.direction='debit' and e.currency=t.currency),0)
        <> coalesce(sum(e.amount) filter(where e.direction='credit' and e.currency=t.currency),0)
      or coalesce(sum(e.amount) filter(where e.direction='debit' and e.currency=t.currency),0)<=0
      or coalesce(sum(e.amount) filter(where e.direction='credit' and e.currency=t.currency),0)<=0
    order by t.created_at desc limit 100
  ) x;

  select count(*) into v_savings_mismatch_count
  from (
    select b.plan_id,b.currency,b.balance,a.id as ledger_account_id,a.currency as ledger_account_currency,
      coalesce(lt.credit_total,0)-coalesce(lt.debit_total,0) as ledger_balance
    from public.lg_savings_plan_balances b
    join public.lg_savings_plans p on p.id=b.plan_id
    left join public.ledger_accounts a on a.id=p.ledger_account_id
    left join (
      select e.account_id,e.currency,
        coalesce(sum(e.amount) filter(where e.direction='credit'),0) as credit_total,
        coalesce(sum(e.amount) filter(where e.direction='debit'),0) as debit_total
      from public.ledger_entries e
      join public.ledger_transactions t
        on t.id=e.transaction_id and t.status='posted' and t.currency=e.currency
      group by e.account_id,e.currency
    ) lt on lt.account_id=a.id and lt.currency=b.currency
    where a.id is null or a.currency is distinct from b.currency
      or b.balance<>coalesce(lt.credit_total,0)-coalesce(lt.debit_total,0)
  ) x;
  select coalesce(jsonb_agg(to_jsonb(x)),'[]'::jsonb) into v_savings_mismatches
  from (
    select b.plan_id,b.currency,b.balance,a.id as ledger_account_id,
      a.currency as ledger_account_currency,
      coalesce(lt.credit_total,0)-coalesce(lt.debit_total,0) as ledger_balance
    from public.lg_savings_plan_balances b
    join public.lg_savings_plans p on p.id=b.plan_id
    left join public.ledger_accounts a on a.id=p.ledger_account_id
    left join (
      select e.account_id,e.currency,
        coalesce(sum(e.amount) filter(where e.direction='credit'),0) as credit_total,
        coalesce(sum(e.amount) filter(where e.direction='debit'),0) as debit_total
      from public.ledger_entries e
      join public.ledger_transactions t
        on t.id=e.transaction_id and t.status='posted' and t.currency=e.currency
      group by e.account_id,e.currency
    ) lt on lt.account_id=a.id and lt.currency=b.currency
    where a.id is null or a.currency is distinct from b.currency
      or b.balance<>coalesce(lt.credit_total,0)-coalesce(lt.debit_total,0)
    order by b.plan_id limit 100
  ) x;

  v_status:=case when v_unbalanced_count=0 and v_savings_mismatch_count=0 then 'clean' else 'exceptions' end;
  v_summary:=jsonb_build_object(
    'posted_transactions_unbalanced',v_unbalanced_count,
    'unbalanced_transactions_sample',v_unbalanced,
    'savings_pocket_ledger_mismatches',v_savings_mismatch_count,
    'savings_mismatch_sample',v_savings_mismatches,
    'scope','read_only_ledger_and_savings_pocket_checks'
  );
  insert into public.lg_reconciliation_runs(actor_user_id,status,summary)
    values(p_actor_user_id,v_status,v_summary) returning id into v_run_id;
  return jsonb_build_object('ok',true,'run_id',v_run_id,'status',v_status,'summary',v_summary);
end;
$fn$;

create or replace function public.admin_list_reconciliation_runs(p_limit integer default 30)
returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare v_rows jsonb;
begin
  if auth.role() is distinct from 'service_role' then raise exception 'SERVER_AUTHORIZATION_REQUIRED'; end if;
  if p_limit is null or p_limit not between 1 and 100 then raise exception 'INVALID_LIMIT'; end if;
  select coalesce(jsonb_agg(to_jsonb(r) order by r.created_at desc),'[]'::jsonb) into v_rows
    from (select * from public.lg_reconciliation_runs order by created_at desc limit p_limit) r;
  return jsonb_build_object('runs',v_rows);
end;
$fn$;

revoke all on function public.lg_financial_add_entry(uuid,text,numeric,text,text,text,date) from public,anon,authenticated;
revoke all on function public.lg_financial_upsert_budget(uuid,uuid,text,numeric,text,date,date) from public,anon,authenticated;
revoke all on function public.admin_run_financial_reconciliation(uuid) from public,anon,authenticated;
revoke all on function public.admin_list_reconciliation_runs(integer) from public,anon,authenticated;
grant execute on function public.lg_financial_add_entry(uuid,text,numeric,text,text,text,date) to service_role;
grant execute on function public.lg_financial_upsert_budget(uuid,uuid,text,numeric,text,date,date) to service_role;
grant execute on function public.admin_run_financial_reconciliation(uuid) to service_role;
grant execute on function public.admin_list_reconciliation_runs(integer) to service_role;

commit;
