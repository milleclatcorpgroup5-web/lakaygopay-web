begin;
alter table public.lg_savings_plans alter column goal_amount drop not null;
alter table public.lg_savings_plans add column if not exists savings_kind text not null default 'goal' check (savings_kind in ('goal','free'));
alter table public.lg_savings_plans drop constraint if exists lg_savings_plans_goal_amount_check;
alter table public.lg_savings_plans add constraint lg_savings_plans_goal_amount_check check ((savings_kind='goal' and goal_amount is not null and goal_amount>0) or (savings_kind='free' and goal_amount is null));
create unique index if not exists lg_savings_plans_id_user_uidx on public.lg_savings_plans(id,user_id);
create table if not exists public.lg_savings_contributions (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references auth.users(id) on delete restrict,
 plan_id uuid not null,
 amount numeric(20,2) not null check(amount>0 and amount<1000000000000000000),
 currency text not null check(currency in ('HTG','USD','EUR')),
 contribution_date date not null default current_date,
 note text check(note is null or char_length(note)<=200),
 verification_status text not null default 'self_reported' check(verification_status='self_reported'),
 created_at timestamptz not null default now(),
 constraint lg_savings_contributions_plan_owner_fk foreign key(plan_id,user_id) references public.lg_savings_plans(id,user_id) on delete restrict
);
create index if not exists lg_savings_contributions_user_date_idx on public.lg_savings_contributions(user_id,contribution_date desc);
alter table public.lg_savings_contributions enable row level security;
revoke all on table public.lg_savings_contributions from public,anon;
grant select,insert on table public.lg_savings_contributions to authenticated;
drop policy if exists lg_savings_contributions_select_own on public.lg_savings_contributions;
create policy lg_savings_contributions_select_own on public.lg_savings_contributions for select to authenticated using(user_id=(select auth.uid()));
drop policy if exists lg_savings_contributions_insert_own on public.lg_savings_contributions;
create policy lg_savings_contributions_insert_own on public.lg_savings_contributions for insert to authenticated with check(user_id=(select auth.uid()) and exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.account_status='active') and exists(select 1 from public.lg_savings_plans s where s.id=plan_id and s.user_id=(select auth.uid()) and s.currency=lg_savings_contributions.currency));
commit;