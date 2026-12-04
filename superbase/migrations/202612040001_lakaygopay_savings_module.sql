-- LakayGoPay + KANÈ SA unified savings module.
-- Additive-only: does not create profiles, roles, wallets, balances, ledger or Auth.
-- This migration creates goal metadata only. It does not move, hold or credit funds.
begin;

do $preflight$
begin
  if current_user <> 'postgres' then
    raise exception 'MIGRATION_MUST_RUN_AS_POSTGRES';
  end if;
  if to_regclass('public.profiles') is null
     or to_regclass('public.wallets') is null
     or to_regclass('public.ledger_transactions') is null then
    raise exception 'LAKAYGOPAY_CORE_SCHEMA_MISSING';
  end if;
end;
$preflight$;

create table if not exists public.lg_savings_plans (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete restrict,
  title text not null check (char_length(btrim(title)) between 2 and 80),
  description text check (description is null or char_length(description) <= 500),
  currency text not null check (currency in ('HTG','USD','EUR')),
  goal_amount numeric(20,2) not null check (goal_amount > 0 and goal_amount < 1000000000000000000),
  planned_contribution numeric(20,2) check (planned_contribution is null or planned_contribution > 0),
  frequency text not null default 'flexible'
    check (frequency in ('daily','weekly','monthly','flexible')),
  target_date date,
  status text not null default 'active'
    check (status in ('active','paused','completed','archived')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (target_date is null or target_date >= current_date)
);

create index if not exists lg_savings_plans_user_created_idx
  on public.lg_savings_plans(user_id, created_at desc);
create index if not exists lg_savings_plans_active_idx
  on public.lg_savings_plans(user_id, status) where status in ('active','paused');

create or replace function public.lg_savings_set_updated_at()
returns trigger language plpgsql set search_path = ''
as $$
begin
  new.updated_at := pg_catalog.now();
  return new;
end;
$$;

drop trigger if exists lg_savings_plans_updated_at on public.lg_savings_plans;
create trigger lg_savings_plans_updated_at
before update on public.lg_savings_plans
for each row execute function public.lg_savings_set_updated_at();

alter table public.lg_savings_plans enable row level security;
revoke all on table public.lg_savings_plans from public, anon;
grant select, insert, update, delete on table public.lg_savings_plans to authenticated;

drop policy if exists lg_savings_plans_select_own on public.lg_savings_plans;
create policy lg_savings_plans_select_own on public.lg_savings_plans
for select to authenticated using (user_id = (select auth.uid()));

drop policy if exists lg_savings_plans_insert_own on public.lg_savings_plans;
create policy lg_savings_plans_insert_own on public.lg_savings_plans
for insert to authenticated with check (
  user_id = (select auth.uid())
  and exists (
    select 1 from public.profiles p
    where p.id = (select auth.uid()) and p.account_status = 'active'
  )
);

drop policy if exists lg_savings_plans_update_own on public.lg_savings_plans;
create policy lg_savings_plans_update_own on public.lg_savings_plans
for update to authenticated using (user_id = (select auth.uid()))
with check (user_id = (select auth.uid()));

drop policy if exists lg_savings_plans_delete_own on public.lg_savings_plans;
create policy lg_savings_plans_delete_own on public.lg_savings_plans
for delete to authenticated using (user_id = (select auth.uid()));

revoke all on function public.lg_savings_set_updated_at() from public, anon, authenticated, service_role;

-- Explicit postflight checks: fail closed if RLS or grants are missing.
do $verify$
begin
  if not (select c.relrowsecurity from pg_class c where c.oid = 'public.lg_savings_plans'::regclass) then
    raise exception 'SAVINGS_RLS_NOT_ENABLED';
  end if;
  if not has_table_privilege('authenticated','public.lg_savings_plans','SELECT')
     or not has_table_privilege('authenticated','public.lg_savings_plans','INSERT') then
    raise exception 'SAVINGS_AUTHENTICATED_GRANTS_MISSING';
  end if;
  if has_table_privilege('anon','public.lg_savings_plans','SELECT') then
    raise exception 'SAVINGS_ANON_ACCESS_MUST_BE_DENIED';
  end if;
end;
$verify$;

commit;
