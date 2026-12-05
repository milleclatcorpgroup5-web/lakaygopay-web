-- LakayGoPay: add Dominican Peso as a separate internal wallet currency.
-- Additive: existing balances, ledger entries, policies and payment rails are preserved.
-- DOP remains internal-only. Deposit, withdrawal, merchant QR/payment and FX rails stay restricted.

begin;

alter table public.wallets drop constraint if exists wallets_supported_currency_check;
alter table public.wallets add constraint wallets_supported_currency_check check (currency in ('HTG','USD','EUR','DOP'));

alter table public.wallet_balances drop constraint if exists wallet_balances_currency_check;
alter table public.wallet_balances add constraint wallet_balances_currency_check check (currency in ('HTG','USD','EUR','DOP'));

alter table public.ledger_accounts drop constraint if exists ledger_accounts_currency_check;
alter table public.ledger_accounts add constraint ledger_accounts_currency_check check (currency in ('HTG','USD','EUR','DOP'));

alter table public.ledger_entries drop constraint if exists ledger_entries_supported_currency_check;
alter table public.ledger_entries add constraint ledger_entries_supported_currency_check check (currency in ('HTG','USD','EUR','DOP'));

alter table public.ledger_transactions drop constraint if exists ledger_transactions_currency_check;
alter table public.ledger_transactions add constraint ledger_transactions_currency_check check (currency in ('HTG','USD','EUR','DOP'));

alter table public.transfers drop constraint if exists transfers_supported_currency_check;
alter table public.transfers add constraint transfers_supported_currency_check check (currency in ('HTG','USD','EUR','DOP'));

alter table public.lg_family_spaces drop constraint if exists lg_family_spaces_currency_check;
alter table public.lg_family_spaces add constraint lg_family_spaces_currency_check check (currency in ('HTG','USD','EUR','DOP'));

alter table public.lg_savings_plans drop constraint if exists lg_savings_plans_currency_check;
alter table public.lg_savings_plans add constraint lg_savings_plans_currency_check check (currency in ('HTG','USD','EUR','DOP'));

alter table public.lg_savings_contributions drop constraint if exists lg_savings_contributions_currency_check;
alter table public.lg_savings_contributions add constraint lg_savings_contributions_currency_check check (currency in ('HTG','USD','EUR','DOP'));

create or replace function public.handle_new_lakaygopay_user()
returns trigger language plpgsql security definer set search_path=''
as $$
begin
  insert into public.profiles(id,full_name,phone)
  values(new.id,coalesce(new.raw_user_meta_data->>'full_name',new.raw_user_meta_data->>'name',''),new.phone)
  on conflict(id) do nothing;

  insert into public.wallets(owner_user_id,currency,status)
  select new.id,c.currency,'active'
  from (values('HTG'::text),('USD'::text),('EUR'::text),('DOP'::text)) as c(currency)
  on conflict do nothing;

  return new;
end;
$$;

create or replace function public.create_merchant_multi_currency_wallets()
returns trigger language plpgsql security definer set search_path=''
as $$
begin
  insert into public.wallets(merchant_id,currency,status)
  values(new.id,'USD','active'),(new.id,'EUR','active'),(new.id,'DOP','active')
  on conflict do nothing;
  return new;
end;
$$;

create or replace function public.lg_family_create(p_name text,p_currency text,p_monthly_limit numeric)
returns uuid language plpgsql security definer set search_path=''
as $family$
declare
  v_id uuid;
  v_actor uuid:=auth.uid();
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if length(trim(coalesce(p_name,''))) not between 2 and 80 then raise exception 'INVALID_FAMILY_NAME'; end if;
  if p_currency not in ('HTG','USD','EUR','DOP') then raise exception 'INVALID_CURRENCY'; end if;
  if p_monthly_limit is null or p_monthly_limit<=0 then raise exception 'INVALID_LIMIT'; end if;

  insert into public.lg_family_spaces(owner_user_id,name,currency,status,monthly_spending_limit)
  values(v_actor,trim(p_name),p_currency,'active',p_monthly_limit)
  returning id into v_id;

  insert into public.wallets(owner_user_id,merchant_id,family_space_id,currency,status)
  values(null,null,v_id,p_currency,'active');

  insert into public.lg_family_members(family_space_id,user_id,role,status,can_view_activity,can_request_payment,can_spend,daily_spending_limit,monthly_spending_limit)
  values(v_id,v_actor,'guardian','active',true,true,true,p_monthly_limit,p_monthly_limit);

  insert into public.lg_family_audit(family_space_id,actor_user_id,action,after_state)
  values(v_id,v_actor,'family_created',jsonb_build_object('name',trim(p_name),'currency',p_currency,'monthly_limit',p_monthly_limit,'wallet_created',true));
  return v_id;
end;
$family$;

-- Existing users and merchants receive an empty DOP wallet. Wallet triggers
-- create the matching zero-balance row and ledger liability account.
insert into public.wallets(owner_user_id,currency,status)
select u.id,'DOP','active' from auth.users u
on conflict do nothing;

insert into public.wallets(merchant_id,currency,status)
select m.id,'DOP','active' from public.merchants m
on conflict do nothing;

commit;
