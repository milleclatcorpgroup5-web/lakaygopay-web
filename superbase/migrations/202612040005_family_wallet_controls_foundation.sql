-- Family wallet controls foundation (no money movement).
-- These records define family membership and spending permissions only.
-- They do not create wallets, debit balances, or post ledger transactions.

create table if not exists public.lg_family_spaces (
  id uuid primary key default gen_random_uuid(),
  owner_user_id uuid not null references auth.users(id) on delete restrict,
  name text not null check (char_length(trim(name)) between 2 and 80),
  currency text not null check (currency in ('HTG','USD','EUR')),
  status text not null default 'setup' check (status in ('setup','active','paused','closed')),
  monthly_spending_limit numeric(18,2) not null default 0 check (monthly_spending_limit >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.lg_family_members (
  id uuid primary key default gen_random_uuid(),
  family_space_id uuid not null references public.lg_family_spaces(id) on delete restrict,
  user_id uuid not null references auth.users(id) on delete restrict,
  role text not null default 'member' check (role in ('member','guardian','teen')),
  status text not null default 'invited' check (status in ('invited','active','paused','removed')),
  can_view_activity boolean not null default false,
  can_request_payment boolean not null default true,
  can_spend boolean not null default false,
  daily_spending_limit numeric(18,2) not null default 0 check (daily_spending_limit >= 0),
  monthly_spending_limit numeric(18,2) not null default 0 check (monthly_spending_limit >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (family_space_id, user_id)
);

create index if not exists lg_family_spaces_owner_idx on public.lg_family_spaces(owner_user_id);
create index if not exists lg_family_members_user_idx on public.lg_family_members(user_id, status);
create index if not exists lg_family_members_space_idx on public.lg_family_members(family_space_id, status);

alter table public.lg_family_spaces enable row level security;
alter table public.lg_family_spaces force row level security;
alter table public.lg_family_members enable row level security;
alter table public.lg_family_members force row level security;

revoke all on public.lg_family_spaces from anon, authenticated;
revoke all on public.lg_family_members from anon, authenticated;
grant select, insert, update on public.lg_family_spaces to authenticated;
grant select, insert, update on public.lg_family_members to authenticated;
grant all on public.lg_family_spaces to service_role;
grant all on public.lg_family_members to service_role;

drop policy if exists lg_family_spaces_select_member on public.lg_family_spaces;
create policy lg_family_spaces_select_member on public.lg_family_spaces
for select to authenticated
using (
  owner_user_id = (select auth.uid())
  or exists (
    select 1 from public.lg_family_members m
    where m.family_space_id = id
      and m.user_id = (select auth.uid())
      and m.status = 'active'
  )
);

drop policy if exists lg_family_spaces_insert_owner on public.lg_family_spaces;
create policy lg_family_spaces_insert_owner on public.lg_family_spaces
for insert to authenticated
with check (owner_user_id = (select auth.uid()) and status = 'setup');

drop policy if exists lg_family_spaces_update_owner on public.lg_family_spaces;
create policy lg_family_spaces_update_owner on public.lg_family_spaces
for update to authenticated
using (owner_user_id = (select auth.uid()))
with check (owner_user_id = (select auth.uid()));

drop policy if exists lg_family_members_select_self_or_owner on public.lg_family_members;
create policy lg_family_members_select_self_or_owner on public.lg_family_members
for select to authenticated
using (
  user_id = (select auth.uid())
  or exists (
    select 1 from public.lg_family_spaces s
    where s.id = family_space_id and s.owner_user_id = (select auth.uid())
  )
);

drop policy if exists lg_family_members_insert_owner on public.lg_family_members;
create policy lg_family_members_insert_owner on public.lg_family_members
for insert to authenticated
with check (
  exists (
    select 1 from public.lg_family_spaces s
    where s.id = family_space_id
      and s.owner_user_id = (select auth.uid())
      and s.status in ('setup','active')
  )
  and status = 'invited'
  and can_spend = false
);

drop policy if exists lg_family_members_update_owner on public.lg_family_members;
create policy lg_family_members_update_owner on public.lg_family_members
for update to authenticated
using (
  exists (
    select 1 from public.lg_family_spaces s
    where s.id = family_space_id and s.owner_user_id = (select auth.uid())
  )
)
with check (
  exists (
    select 1 from public.lg_family_spaces s
    where s.id = family_space_id and s.owner_user_id = (select auth.uid())
  )
);
