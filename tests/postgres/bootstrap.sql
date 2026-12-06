-- Minimal Supabase-compatible PostgreSQL fixture for migration integration tests.
create extension if not exists pgcrypto;

do $roles$
begin
  if not exists(select 1 from pg_roles where rolname='anon') then create role anon; end if;
  if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated; end if;
  if not exists(select 1 from pg_roles where rolname='service_role') then create role service_role bypassrls; end if;
end;
$roles$;

create schema if not exists auth;
create schema if not exists storage;

create table auth.users(id uuid primary key);
create or replace function auth.uid() returns uuid
language sql stable
as $$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
create or replace function auth.role() returns text
language sql stable
as $$ select coalesce(nullif(current_setting('request.jwt.claim.role',true),''),'') $$;

create table storage.buckets(
  id text primary key,name text not null,public boolean not null default false,
  file_size_limit bigint,allowed_mime_types text[]
);
create table storage.objects(
  id uuid primary key default gen_random_uuid(),bucket_id text not null references storage.buckets(id),
  name text not null,owner_id text,created_at timestamptz not null default now(),
  unique(bucket_id,name)
);
create or replace function storage.foldername(name text) returns text[]
language sql immutable
as $$ select string_to_array(name,'/') $$;

create table public.profiles(
  id uuid primary key references auth.users(id),
  account_status text not null default 'pending',
  full_name text,
  phone text
);
create table public.personal_receive_requests(
  id uuid primary key default gen_random_uuid(),
  recipient_user_id uuid not null references auth.users(id),
  public_token uuid not null unique,
  status text not null default 'pending',
  expires_at timestamptz not null default now()+interval '30 minutes',
  amount numeric not null check(amount>0),
  currency text not null,
  updated_at timestamptz not null default now()
);
create table public.lg_family_spaces(
  id uuid primary key default gen_random_uuid(),
  owner_user_id uuid not null references auth.users(id),
  name text not null,currency text not null,status text not null default 'setup',
  monthly_spending_limit numeric not null default 0,
  created_at timestamptz not null default now(),updated_at timestamptz not null default now()
);
create table public.lg_family_members(
  id uuid primary key default gen_random_uuid(),
  family_space_id uuid not null references public.lg_family_spaces(id),
  user_id uuid not null references auth.users(id),role text not null default 'member',
  status text not null default 'invited',can_view_activity boolean not null default false,
  can_request_payment boolean not null default true,can_spend boolean not null default false,
  daily_spending_limit numeric not null default 0,monthly_spending_limit numeric not null default 0,
  created_at timestamptz not null default now(),updated_at timestamptz not null default now(),
  unique(family_space_id,user_id)
);
create table public.lg_family_invitations(
  id uuid primary key default gen_random_uuid(),
  family_space_id uuid not null references public.lg_family_spaces(id),
  invited_email text not null,token_hash text not null unique,status text not null default 'pending',
  invited_by uuid not null references auth.users(id),expires_at timestamptz not null default now()+interval '7 days',
  accepted_by uuid references auth.users(id),accepted_at timestamptz,created_at timestamptz not null default now(),
  invited_role text not null default 'member',daily_spending_limit numeric not null default 0,
  monthly_spending_limit numeric not null default 0
);
create table public.lg_family_audit(
  id bigint generated always as identity primary key,
  family_space_id uuid not null references public.lg_family_spaces(id),
  actor_user_id uuid not null references auth.users(id),action text not null,
  target_user_id uuid references auth.users(id),before_state jsonb,after_state jsonb,
  created_at timestamptz not null default now()
);

create table public.wallets(
  id uuid primary key default gen_random_uuid(),
  owner_user_id uuid references auth.users(id),merchant_id uuid,
  family_space_id uuid references public.lg_family_spaces(id),
  currency text not null,status text not null default 'pending',
  created_at timestamptz not null default now()
);
create table public.wallet_balances(
  wallet_id uuid primary key references public.wallets(id),
  owner_user_id uuid references auth.users(id),merchant_id uuid,
  currency text not null,balance numeric not null default 0 check(balance>=0),
  created_at timestamptz not null default now(),
  family_space_id uuid references public.lg_family_spaces(id)
);
create table public.ledger_accounts(
  id uuid primary key default gen_random_uuid(),
  account_code text not null unique,account_name text not null,
  account_type text not null,currency text not null,
  wallet_id uuid references public.wallets(id),is_system boolean not null default false,
  created_at timestamptz not null default now()
);
create table public.ledger_transactions(
  id uuid primary key default gen_random_uuid(),transaction_type text not null,
  status text not null default 'pending',currency text not null,
  idempotency_key text unique,actor_user_id uuid references auth.users(id),
  description text,metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),posted_at timestamptz
);
create table public.ledger_entries(
  id uuid primary key default gen_random_uuid(),
  transaction_id uuid not null references public.ledger_transactions(id),
  account_id uuid not null references public.ledger_accounts(id),
  direction text not null,amount numeric not null check(amount>0),
  currency text not null,created_at timestamptz not null default now()
);
create or replace function public.post_ledger_transaction(p_transaction_id uuid)
returns void language plpgsql
as $$
begin
  update public.ledger_transactions set status='posted',posted_at=now()
  where id=p_transaction_id and status='pending';
end;
$$;

create table public.lg_savings_plans(
  id uuid primary key default gen_random_uuid(),user_id uuid not null references auth.users(id),
  title text not null,description text,currency text not null,goal_amount numeric,
  planned_contribution numeric,frequency text not null default 'flexible',
  target_date date,status text not null default 'active',savings_kind text not null default 'goal',
  created_at timestamptz not null default now(),updated_at timestamptz not null default now(),
  unique(id,user_id)
);
create table public.lg_savings_contributions(
  id uuid primary key default gen_random_uuid(),user_id uuid not null references auth.users(id),
  plan_id uuid not null,amount numeric not null,currency text not null,
  contribution_date date not null default current_date,note text,
  verification_status text not null default 'self_reported' check(verification_status='self_reported'),
  created_at timestamptz not null default now(),
  foreign key(plan_id,user_id) references public.lg_savings_plans(id,user_id)
);
create table public.lg_savings_admin_settings(
  singleton boolean primary key default true check(singleton),
  savings_enabled boolean not null default true,
  allow_self_reported_entries boolean not null default true,
  updated_by uuid references auth.users(id),
  updated_at timestamptz not null default now()
);
insert into public.lg_savings_admin_settings(singleton) values(true);
create table public.lg_savings_admin_audit(
  id bigint generated always as identity primary key,
  actor_user_id uuid not null references auth.users(id),
  action text not null check(action='settings_updated'),
  previous_settings jsonb not null,new_settings jsonb not null,
  created_at timestamptz not null default now()
);

create or replace function public.is_current_user_active()
returns boolean language sql stable security definer set search_path=''
as $$
  select exists(select 1 from public.profiles p where p.id=auth.uid() and p.account_status='active');
$$;
