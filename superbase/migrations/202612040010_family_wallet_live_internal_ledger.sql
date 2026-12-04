-- Dedicated family wallets and atomic transaction-limit enforcement.
-- Family wallets remain internal-ledger only; this does not enable external rails.

alter table public.wallets add column if not exists family_space_id uuid;
do $family$ begin
 if not exists(select 1 from pg_constraint where conrelid='public.wallets'::regclass and conname='wallets_family_space_id_fkey') then
  alter table public.wallets add constraint wallets_family_space_id_fkey
   foreign key (family_space_id) references public.lg_family_spaces(id) on delete restrict;
 end if;
end $family$;
alter table public.wallets drop constraint if exists wallets_check;
alter table public.wallets add constraint wallets_check check (
  (owner_user_id is not null and merchant_id is null and family_space_id is null)
  or (owner_user_id is null and merchant_id is not null and family_space_id is null)
  or (owner_user_id is null and merchant_id is null and family_space_id is not null)
);
create unique index if not exists wallets_family_space_currency_key
  on public.wallets(family_space_id,currency) where family_space_id is not null;

alter table public.wallet_balances add column if not exists family_space_id uuid;
do $family$ begin
 if not exists(select 1 from pg_constraint where conrelid='public.wallet_balances'::regclass and conname='wallet_balances_family_space_id_fkey') then
  alter table public.wallet_balances add constraint wallet_balances_family_space_id_fkey
   foreign key (family_space_id) references public.lg_family_spaces(id) on delete restrict;
 end if;
end $family$;
alter table public.wallet_balances drop constraint if exists wallet_balances_owner_xor_merchant;
alter table public.wallet_balances add constraint wallet_balances_owner_xor_merchant check (
 (owner_user_id is not null and merchant_id is null and family_space_id is null)
 or (owner_user_id is null and merchant_id is not null and family_space_id is null)
 or (owner_user_id is null and merchant_id is null and family_space_id is not null)
);
create or replace function public.create_wallet_balance()
returns trigger language plpgsql security definer set search_path=''
as $family$
begin
 insert into public.wallet_balances(wallet_id,owner_user_id,merchant_id,family_space_id,currency,balance)
 values(new.id,new.owner_user_id,new.merchant_id,new.family_space_id,new.currency,0);
 return new;
end;
$family$;

create or replace function private.enforce_family_wallet_spend(
  p_family_space_id uuid, p_user_id uuid, p_amount numeric
) returns void language plpgsql security definer set search_path=''
as $family$$
declare
  v_member public.lg_family_members%rowtype;
  v_family_limit numeric;
  v_day_total numeric;
  v_month_total numeric;
  v_wallet_id uuid;
  v_day_start timestamptz;
  v_month_start timestamptz;
begin
  select * into v_member from public.lg_family_members
  where family_space_id=p_family_space_id and user_id=p_user_id for update;
  if not found or v_member.status <> 'active' or not v_member.can_spend then
    raise exception 'FAMILY_SPENDING_NOT_AUTHORIZED';
  end if;
  select monthly_spending_limit into v_family_limit
  from public.lg_family_spaces where id=p_family_space_id and status='active';
  if not found then raise exception 'FAMILY_FORBIDDEN'; end if;
  if v_member.daily_spending_limit <= 0 or v_member.monthly_spending_limit <= 0 or v_family_limit <= 0 then
    raise exception 'FAMILY_SPENDING_LIMIT_NOT_CONFIGURED';
  end if;
  select id into v_wallet_id from public.wallets
  where family_space_id=p_family_space_id and status='active';
  if v_wallet_id is null then raise exception 'FAMILY_WALLET_NOT_FOUND'; end if;
  v_day_start := date_trunc('day', now() at time zone 'America/Port-au-Prince') at time zone 'America/Port-au-Prince';
  v_month_start := date_trunc('month', now() at time zone 'America/Port-au-Prince') at time zone 'America/Port-au-Prince';
  select coalesce(sum(t.amount),0) into v_day_total from public.transfers t
  where t.sender_wallet_id=v_wallet_id and t.status='posted' and t.created_at>=v_day_start;
  select coalesce(sum(t.amount),0) into v_month_total from public.transfers t
  where t.sender_wallet_id=v_wallet_id and t.status='posted' and t.created_at>=v_month_start;
  if v_day_total+p_amount > v_member.daily_spending_limit then raise exception 'FAMILY_DAILY_LIMIT_EXCEEDED'; end if;
  if v_month_total+p_amount > least(v_member.monthly_spending_limit,v_family_limit) then raise exception 'FAMILY_MONTHLY_LIMIT_EXCEEDED'; end if;
end;
$$;
revoke all on function private.enforce_family_wallet_spend(uuid,uuid,numeric) from public,anon,authenticated;

create or replace function public.lg_family_create(p_name text,p_currency text,p_monthly_limit numeric)
returns uuid language plpgsql security definer set search_path=''
as $family$$
declare v_id uuid; v_actor uuid:=auth.uid();
begin
 if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
 if length(trim(coalesce(p_name,''))) not between 2 and 80 then raise exception 'INVALID_FAMILY_NAME'; end if;
 if p_currency not in ('HTG','USD','EUR') then raise exception 'INVALID_CURRENCY'; end if;
 if p_monthly_limit is null or p_monthly_limit<=0 then raise exception 'INVALID_LIMIT'; end if;
 insert into public.lg_family_spaces(owner_user_id,name,currency,status,monthly_spending_limit)
 values(v_actor,trim(p_name),p_currency,'active',p_monthly_limit) returning id into v_id;
 insert into public.wallets(owner_user_id,merchant_id,family_space_id,currency,status)
 values(null,null,v_id,p_currency,'active');
 insert into public.lg_family_members(family_space_id,user_id,role,status,can_view_activity,can_request_payment,can_spend,daily_spending_limit,monthly_spending_limit)
 values(v_id,v_actor,'guardian','active',true,true,true,p_monthly_limit,p_monthly_limit);
 insert into public.lg_family_audit(family_space_id,actor_user_id,action,after_state)
 values(v_id,v_actor,'family_created',jsonb_build_object('name',trim(p_name),'currency',p_currency,'monthly_limit',p_monthly_limit,'wallet_created',true));
 return v_id;
end $$;

do $$
declare v_def text; v_new text;
begin
 v_def := pg_get_functiondef('public.transfer_funds(uuid,uuid,numeric,text,text)'::regprocedure);
 if position('private.enforce_family_wallet_spend' in v_def)=0 then
  v_new := regexp_replace(v_def,
   $re$IF v_sender_wallet\.owner_user_id IS DISTINCT FROM v_user_id\s+OR v_sender_wallet\.merchant_id IS NOT NULL THEN\s+RAISE EXCEPTION 'Sender does not own this customer wallet';\s+END IF;$re$,
   $rep$IF v_sender_wallet.family_space_id IS NOT NULL THEN
  PERFORM private.enforce_family_wallet_spend(v_sender_wallet.family_space_id,v_user_id,p_amount);
ELSIF v_sender_wallet.owner_user_id IS DISTINCT FROM v_user_id OR v_sender_wallet.merchant_id IS NOT NULL THEN
  RAISE EXCEPTION 'Sender does not own this customer wallet';
END IF;$rep$,'s');
  if v_new=v_def then raise exception 'FAMILY_SENDER_GUARD_REPLACEMENT_FAILED'; end if;
  v_def:=v_new;
 end if;
 if position('Recipient must have a customer or family wallet' in v_def)=0 then
  v_new := regexp_replace(v_def,
   $re$IF v_recipient_wallet\.owner_user_id IS NULL\s+OR v_recipient_wallet\.merchant_id IS NOT NULL THEN\s+RAISE EXCEPTION 'Recipient must have a customer wallet';\s+END IF;$re$,
   $rep$IF (v_recipient_wallet.owner_user_id IS NULL AND v_recipient_wallet.family_space_id IS NULL)
  OR v_recipient_wallet.merchant_id IS NOT NULL THEN
  RAISE EXCEPTION 'Recipient must have a customer or family wallet';
END IF;$rep$,'s');
  if v_new=v_def then raise exception 'FAMILY_RECIPIENT_GUARD_REPLACEMENT_FAILED'; end if;
  v_def:=v_new;
 end if;
 execute v_def;
end $$;
