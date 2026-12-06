-- Require active profiles before personal receive-request lookup and family-wallet RPCs.
-- This is additive: existing ownership checks, business rules, RLS, and authenticated grants remain intact.
begin;

create or replace function public.get_personal_receive_request_details(p_public_token uuid)
 returns jsonb
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  v_actor uuid := auth.uid();
  v_request public.personal_receive_requests%rowtype;
  v_profile public.profiles%rowtype;
  v_phone text;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists (
    select 1 from public.profiles p
    where p.id = v_actor and p.account_status = 'active'
  ) then raise exception 'ACCOUNT_NOT_ACTIVE'; end if;
  if p_public_token is null then raise exception 'INVALID_RECEIVE_TOKEN'; end if;

  select * into v_request
  from public.personal_receive_requests
  where public_token = p_public_token
  for update;
  if not found then raise exception 'RECEIVE_REQUEST_NOT_FOUND'; end if;

  if v_request.status = 'pending' and v_request.expires_at <= pg_catalog.now() then
    update public.personal_receive_requests
      set status = 'expired', updated_at = pg_catalog.now()
      where id = v_request.id;
    v_request.status := 'expired';
  end if;

  select * into v_profile
  from public.profiles
  where id = v_request.recipient_user_id;
  v_phone := coalesce(v_profile.phone, '');

  return pg_catalog.jsonb_build_object(
    'request_id', v_request.id,
    'recipient_name', coalesce(nullif(pg_catalog.btrim(v_profile.full_name), ''), 'Itilizatè LakayGoPay'),
    'recipient_phone_masked',
      case
        when pg_catalog.char_length(pg_catalog.regexp_replace(v_phone, '\D', '', 'g')) >= 4
          then '••••' || pg_catalog.right(pg_catalog.regexp_replace(v_phone, '\D', '', 'g'), 4)
        else 'Nimewo pa disponib'
      end,
    'amount', v_request.amount,
    'currency', v_request.currency,
    'status', v_request.status,
    'expires_at', v_request.expires_at
  );
end;
$function$;

create or replace function public.lg_family_get_overview()
 returns jsonb
 language plpgsql
 stable
 security definer
 set search_path to ''
as $function$
declare
  v_actor uuid := auth.uid();
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists (
    select 1 from public.profiles p
    where p.id = v_actor and p.account_status = 'active'
  ) then raise exception 'ACCOUNT_NOT_ACTIVE'; end if;

  return jsonb_build_object('spaces', (
    select coalesce(jsonb_agg(
      to_jsonb(s) || jsonb_build_object(
        'family_wallet_id', (
          select w.id from public.wallets w
          where w.family_space_id = s.id and w.status = 'active' limit 1
        ),
        'family_wallet_balance',
          case
            when s.owner_user_id = v_actor or exists (
              select 1 from public.lg_family_members vm
              where vm.family_space_id = s.id and vm.user_id = v_actor
                and vm.status = 'active' and vm.can_view_activity
            )
            then (
              select wb.balance
              from public.wallet_balances wb
              join public.wallets w on w.id = wb.wallet_id
              where w.family_space_id = s.id and w.status = 'active' limit 1
            )
            else null
          end,
        'members', (
          select coalesce(jsonb_agg(to_jsonb(m) - 'family_space_id'), '[]'::jsonb)
          from public.lg_family_members m
          where m.family_space_id = s.id
            and (m.user_id = v_actor or s.owner_user_id = v_actor)
        ),
        'invitations', (
          select coalesce(jsonb_agg(to_jsonb(i) - 'token_hash'), '[]'::jsonb)
          from public.lg_family_invitations i
          where i.family_space_id = s.id and s.owner_user_id = v_actor
        ),
        'audit', (
          select coalesce(jsonb_agg(to_jsonb(a)), '[]'::jsonb)
          from (
            select * from public.lg_family_audit a
            where a.family_space_id = s.id and s.owner_user_id = v_actor
            order by created_at desc limit 50
          ) a
        )
      )
    ), '[]'::jsonb)
    from public.lg_family_spaces s
    where s.owner_user_id = v_actor
      or exists (
        select 1 from public.lg_family_members m
        where m.family_space_id = s.id and m.user_id = v_actor and m.status = 'active'
      )
  ));
end;
$function$;

create or replace function public.lg_family_create(
  p_name text, p_currency text, p_monthly_limit numeric
) returns uuid
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  v_id uuid;
  v_actor uuid := auth.uid();
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists (
    select 1 from public.profiles p
    where p.id = v_actor and p.account_status = 'active'
  ) then raise exception 'ACCOUNT_NOT_ACTIVE'; end if;
  if pg_catalog.length(pg_catalog.btrim(coalesce(p_name,''))) not between 2 and 80
    then raise exception 'INVALID_FAMILY_NAME'; end if;
  if p_currency is null or p_currency not in ('HTG','USD','EUR','DOP')
    then raise exception 'INVALID_CURRENCY'; end if;
  if p_monthly_limit is null
    or p_monthly_limit::text in ('NaN','Infinity','-Infinity')
    or p_monthly_limit <= 0 or p_monthly_limit >= 1000000000000000000
    then raise exception 'INVALID_LIMIT'; end if;

  insert into public.lg_family_spaces(owner_user_id,name,currency,status,monthly_spending_limit)
    values(v_actor,pg_catalog.btrim(p_name),p_currency,'active',p_monthly_limit)
    returning id into v_id;
  insert into public.wallets(owner_user_id,merchant_id,family_space_id,currency,status)
    values(null,null,v_id,p_currency,'active');
  insert into public.lg_family_members(
    family_space_id,user_id,role,status,can_view_activity,can_request_payment,can_spend,
    daily_spending_limit,monthly_spending_limit
  ) values(v_id,v_actor,'guardian','active',true,true,true,p_monthly_limit,p_monthly_limit);
  insert into public.lg_family_audit(family_space_id,actor_user_id,action,after_state)
    values(v_id,v_actor,'family_created',pg_catalog.jsonb_build_object(
      'name',pg_catalog.btrim(p_name),'currency',p_currency,
      'monthly_limit',p_monthly_limit,'wallet_created',true
    ));
  return v_id;
end;
$function$;

create or replace function public.lg_family_invite(
  p_family_space_id uuid, p_email text, p_role text,
  p_daily_limit numeric, p_monthly_limit numeric, p_token_hash text
) returns uuid
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  v_actor uuid := auth.uid();
  v_invite uuid;
  v_email text := pg_catalog.lower(pg_catalog.btrim(coalesce(p_email,'')));
  v_family_limit numeric;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists (
    select 1 from public.profiles p
    where p.id = v_actor and p.account_status = 'active'
  ) then raise exception 'ACCOUNT_NOT_ACTIVE'; end if;

  select s.monthly_spending_limit into v_family_limit
  from public.lg_family_spaces s
  where s.id=p_family_space_id and s.owner_user_id=v_actor and s.status='active'
  for update;
  if not found then raise exception 'FAMILY_FORBIDDEN'; end if;
  if v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'
    or pg_catalog.length(v_email)>254 then raise exception 'INVALID_EMAIL'; end if;
  if p_role is null or p_role not in ('member','guardian','teen')
    or p_token_hash is null or p_token_hash !~ '^[a-f0-9]{64}$'
    or p_daily_limit is null or p_monthly_limit is null
    or p_daily_limit::text in ('NaN','Infinity','-Infinity')
    or p_monthly_limit::text in ('NaN','Infinity','-Infinity')
    or p_daily_limit < 0 or p_monthly_limit < 0
    or p_daily_limit >= 1000000000000000000
    or p_monthly_limit >= 1000000000000000000
    or p_daily_limit > p_monthly_limit
    or p_monthly_limit > v_family_limit then
    raise exception 'INVALID_INVITATION';
  end if;

  insert into public.lg_family_invitations(
    family_space_id,invited_email,invited_role,daily_spending_limit,
    monthly_spending_limit,token_hash,invited_by
  ) values(
    p_family_space_id,v_email,p_role,p_daily_limit,p_monthly_limit,p_token_hash,v_actor
  ) returning id into v_invite;
  insert into public.lg_family_audit(family_space_id,actor_user_id,action,after_state)
    values(p_family_space_id,v_actor,'member_invited',pg_catalog.jsonb_build_object(
      'email',v_email,'role',p_role,'daily_limit',p_daily_limit,
      'monthly_limit',p_monthly_limit,'invitation_id',v_invite
    ));
  return v_invite;
end;
$function$;

create or replace function public.lg_family_set_limit(
  p_family_space_id uuid, p_monthly_limit numeric
) returns boolean
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  v_actor uuid := auth.uid();
  v_before jsonb;
  v_after jsonb;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists (
    select 1 from public.profiles p
    where p.id = v_actor and p.account_status = 'active'
  ) then raise exception 'ACCOUNT_NOT_ACTIVE'; end if;
  if p_monthly_limit is null
    or p_monthly_limit::text in ('NaN','Infinity','-Infinity')
    or p_monthly_limit <= 0 or p_monthly_limit >= 1000000000000000000
    then raise exception 'INVALID_LIMIT'; end if;

  select pg_catalog.to_jsonb(s) into v_before
  from public.lg_family_spaces s
  where s.id=p_family_space_id and s.owner_user_id=v_actor and s.status='active'
  for update;
  if v_before is null then raise exception 'FAMILY_FORBIDDEN'; end if;
  update public.lg_family_spaces
    set monthly_spending_limit=p_monthly_limit,updated_at=pg_catalog.now()
    where id=p_family_space_id;
  select pg_catalog.to_jsonb(s) into v_after
    from public.lg_family_spaces s where s.id=p_family_space_id;
  insert into public.lg_family_audit(
    family_space_id,actor_user_id,action,before_state,after_state
  ) values(p_family_space_id,v_actor,'family_limit_updated',v_before,v_after);
  return true;
end;
$function$;

create or replace function public.lg_family_set_member_permissions(
  p_family_space_id uuid, p_member_user_id uuid, p_can_view boolean,
  p_can_request boolean, p_can_spend boolean, p_daily_limit numeric,
  p_monthly_limit numeric, p_status text
) returns boolean
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  v_actor uuid := auth.uid();
  v_family_limit numeric;
  v_before jsonb;
  v_after jsonb;
begin
  if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
  if not exists (
    select 1 from public.profiles p
    where p.id = v_actor and p.account_status = 'active'
  ) then raise exception 'ACCOUNT_NOT_ACTIVE'; end if;

  select s.monthly_spending_limit into v_family_limit
  from public.lg_family_spaces s
  where s.id=p_family_space_id and s.owner_user_id=v_actor and s.status='active'
  for update;
  if not found then raise exception 'FAMILY_FORBIDDEN'; end if;
  if p_member_user_id is null or p_member_user_id=v_actor
    or p_can_view is null or p_can_request is null or p_can_spend is null
    or p_daily_limit is null or p_monthly_limit is null
    or p_daily_limit::text in ('NaN','Infinity','-Infinity')
    or p_monthly_limit::text in ('NaN','Infinity','-Infinity')
    or p_daily_limit < 0 or p_monthly_limit < 0
    or p_daily_limit >= 1000000000000000000
    or p_monthly_limit >= 1000000000000000000
    or p_daily_limit > p_monthly_limit
    or p_monthly_limit > v_family_limit
    or p_status is null or p_status not in ('active','paused','removed') then
    raise exception 'INVALID_MEMBER_UPDATE';
  end if;

  select pg_catalog.to_jsonb(m) into v_before
  from public.lg_family_members m
  where m.family_space_id=p_family_space_id and m.user_id=p_member_user_id
  for update;
  if v_before is null then raise exception 'FAMILY_MEMBER_NOT_FOUND'; end if;
  update public.lg_family_members
    set can_view_activity=p_can_view,can_request_payment=p_can_request,
      can_spend=p_can_spend,daily_spending_limit=p_daily_limit,
      monthly_spending_limit=p_monthly_limit,status=p_status,updated_at=pg_catalog.now()
    where family_space_id=p_family_space_id and user_id=p_member_user_id;
  select pg_catalog.to_jsonb(m) into v_after
    from public.lg_family_members m
    where m.family_space_id=p_family_space_id and m.user_id=p_member_user_id;
  insert into public.lg_family_audit(
    family_space_id,actor_user_id,action,target_user_id,before_state,after_state
  ) values(
    p_family_space_id,v_actor,'member_permissions_updated',p_member_user_id,v_before,v_after
  );
  return true;
end;
$function$;

-- CREATE OR REPLACE preserves existing role grants. Explicitly remove only broad/public execution.
revoke all on function public.get_personal_receive_request_details(uuid) from public, anon;
revoke all on function public.lg_family_get_overview() from public, anon;
revoke all on function public.lg_family_create(text,text,numeric) from public, anon;
revoke all on function public.lg_family_invite(uuid,text,text,numeric,numeric,text) from public, anon;
revoke all on function public.lg_family_set_limit(uuid,numeric) from public, anon;
revoke all on function public.lg_family_set_member_permissions(uuid,uuid,boolean,boolean,boolean,numeric,numeric,text) from public, anon;

commit;
