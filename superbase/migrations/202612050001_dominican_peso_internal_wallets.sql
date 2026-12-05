-- LakayGoPay: add Dominican Peso as a separate internal wallet currency.
-- Additive/idempotent: existing balances, ledger entries, policies and payment rails are preserved.
-- DOP is for internal wallet accounting only. FX involving DOP remains unsupported.
begin;
do $$
declare v_row record; v_constraint_name text;
begin
  for v_row in
    select c.conrelid::regclass as relation_name,c.conname
      from pg_constraint c join pg_class t on t.oid=c.conrelid join pg_namespace n on n.oid=t.relnamespace
     where n.nspname='public' and t.relkind in ('r','p') and c.contype='c'
       and exists(select 1 from information_schema.columns col where col.table_schema='public' and col.table_name=t.relname and col.column_name='currency')
       and pg_get_constraintdef(c.oid) ilike '%currency%'
       and (pg_get_constraintdef(c.oid) ilike '%HTG%' or pg_get_constraintdef(c.oid) ilike '%USD%' or pg_get_constraintdef(c.oid) ilike '%EUR%')
  loop execute format('alter table %s drop constraint %I',v_row.relation_name,v_row.conname); end loop;
  for v_row in
    select t.relname as table_name from pg_class t join pg_namespace n on n.oid=t.relnamespace
      join information_schema.columns col on col.table_schema=n.nspname and col.table_name=t.relname and col.column_name='currency'
     where n.nspname='public' and t.relkind in ('r','p')
  loop
    v_constraint_name:=v_row.table_name||'_supported_currency_check';
    if exists(select 1 from pg_constraint c join pg_class t on t.oid=c.conrelid join pg_namespace n on n.oid=t.relnamespace where n.nspname='public' and t.relname=v_row.table_name and c.conname=v_constraint_name)
    then execute format('alter table public.%I drop constraint %I',v_row.table_name,v_constraint_name); end if;
    execute format('alter table public.%I add constraint %I check (currency in (''HTG'',''USD'',''EUR'',''DOP''))',v_row.table_name,v_constraint_name);
  end loop;
end $$;

create or replace function public.handle_new_lakaygopay_user()
returns trigger language plpgsql security definer set search_path=''
as $$
begin
  insert into public.profiles(id,full_name,phone)
  values(new.id,coalesce(new.raw_user_meta_data->>'full_name',new.raw_user_meta_data->>'name',''),new.phone)
  on conflict(id) do nothing;
  insert into public.wallets(owner_user_id,currency,status)
  select new.id,c.currency,'active' from (values('HTG'::char(3)),('USD'::char(3)),('EUR'::char(3)),('DOP'::char(3))) c(currency)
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

insert into public.wallets(owner_user_id,currency,status) select u.id,'DOP','active' from auth.users u on conflict do nothing;
insert into public.wallets(merchant_id,currency,status) select m.id,'DOP','active' from public.merchants m on conflict do nothing;

create or replace function public.lg_family_create(p_name text,p_currency text,p_monthly_limit numeric)
returns uuid language plpgsql security definer set search_path=''
as $family$
declare v_id uuid; v_actor uuid:=auth.uid();
begin
 if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
 if length(trim(coalesce(p_name,''))) not between 2 and 80 then raise exception 'INVALID_FAMILY_NAME'; end if;
 if p_currency not in ('HTG','USD','EUR','DOP') then raise exception 'INVALID_CURRENCY'; end if;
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
end $family$;
commit;
