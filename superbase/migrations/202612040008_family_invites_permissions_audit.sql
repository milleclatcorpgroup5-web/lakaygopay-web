-- Family invitations, permission audit, and authenticated RPCs.
-- This migration intentionally does not attach a family space to a wallet.
-- Therefore family limits are recorded but do not affect personal transfers yet.

create table if not exists public.lg_family_invitations (
 id uuid primary key default gen_random_uuid(),
 family_space_id uuid not null references public.lg_family_spaces(id) on delete restrict,
 invited_email text not null,
 invited_role text not null default 'member' check(invited_role in ('member','guardian','teen')),
 daily_spending_limit numeric(18,2) not null default 0 check(daily_spending_limit>=0),
 monthly_spending_limit numeric(18,2) not null default 0 check(monthly_spending_limit>=0),
 token_hash text not null unique,
 status text not null default 'pending' check(status in ('pending','accepted','revoked','expired')),
 invited_by uuid not null references auth.users(id),
 expires_at timestamptz not null default (now()+interval '7 days'),
 accepted_by uuid references auth.users(id),
 accepted_at timestamptz,
 created_at timestamptz not null default now()
);
create table if not exists public.lg_family_audit (
 id bigint generated always as identity primary key,
 family_space_id uuid not null references public.lg_family_spaces(id) on delete restrict,
 actor_user_id uuid not null,
 action text not null,
 target_user_id uuid,
 before_state jsonb,
 after_state jsonb,
 created_at timestamptz not null default now()
);
create index if not exists lg_family_invites_space_idx on public.lg_family_invitations(family_space_id,status);
alter table public.lg_family_invitations enable row level security;
alter table public.lg_family_invitations force row level security;
alter table public.lg_family_audit enable row level security;
alter table public.lg_family_audit force row level security;
revoke all on public.lg_family_invitations,public.lg_family_audit from public,anon,authenticated;
grant all on public.lg_family_invitations,public.lg_family_audit to service_role;

create or replace function public.lg_family_create(p_name text,p_currency text,p_monthly_limit numeric)
returns uuid language plpgsql security definer set search_path=''
as $$
declare v_id uuid; v_actor uuid:=auth.uid();
begin
 if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
 if length(trim(coalesce(p_name,''))) not between 2 and 80 then raise exception 'INVALID_FAMILY_NAME'; end if;
 if p_currency not in ('HTG','USD','EUR') then raise exception 'INVALID_CURRENCY'; end if;
 if p_monthly_limit is null or p_monthly_limit<0 then raise exception 'INVALID_LIMIT'; end if;
 insert into public.lg_family_spaces(owner_user_id,name,currency,status,monthly_spending_limit) values(v_actor,trim(p_name),p_currency,'active',p_monthly_limit) returning id into v_id;
 insert into public.lg_family_members(family_space_id,user_id,role,status,can_view_activity,can_request_payment,can_spend,daily_spending_limit,monthly_spending_limit) values(v_id,v_actor,'guardian','active',true,true,true,p_monthly_limit,p_monthly_limit);
 insert into public.lg_family_audit(family_space_id,actor_user_id,action,after_state) values(v_id,v_actor,'family_created',jsonb_build_object('name',trim(p_name),'currency',p_currency,'monthly_limit',p_monthly_limit));
 return v_id;
end $$;

create or replace function public.lg_family_invite(p_family_space_id uuid,p_email text,p_role text,p_daily_limit numeric,p_monthly_limit numeric,p_token_hash text)
returns uuid language plpgsql security definer set search_path=''
as $$
declare v_actor uuid:=auth.uid(); v_invite uuid; v_email text:=lower(trim(coalesce(p_email,'')));
begin
 if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
 if not exists(select 1 from public.lg_family_spaces s where s.id=p_family_space_id and s.owner_user_id=v_actor and s.status='active') then raise exception 'FAMILY_FORBIDDEN'; end if;
 if v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\\.[^@[:space:]]+$' or length(v_email)>254 then raise exception 'INVALID_EMAIL'; end if;
 if p_role not in ('member','guardian','teen') or p_daily_limit<0 or p_monthly_limit<0 or p_token_hash is null then raise exception 'INVALID_INVITATION'; end if;
 insert into public.lg_family_invitations(family_space_id,invited_email,invited_role,daily_spending_limit,monthly_spending_limit,token_hash,invited_by) values(p_family_space_id,v_email,p_role,p_daily_limit,p_monthly_limit,p_token_hash,v_actor) returning id into v_invite;
 insert into public.lg_family_audit(family_space_id,actor_user_id,action,after_state) values(p_family_space_id,v_actor,'member_invited',jsonb_build_object('email',v_email,'role',p_role,'daily_limit',p_daily_limit,'monthly_limit',p_monthly_limit,'invitation_id',v_invite));
 return v_invite;
end $$;

create or replace function public.lg_family_accept_invite(p_token_hash text)
returns uuid language plpgsql security definer set search_path=''
as $$
declare v_actor uuid:=auth.uid(); v_email text; v_family uuid; v_inv public.lg_family_invitations%rowtype;
begin
 if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
 select * into v_inv from public.lg_family_invitations where token_hash=p_token_hash and status='pending' and expires_at>now() for update;
 if not found then raise exception 'INVITATION_INVALID_OR_EXPIRED'; end if;
 select lower(email) into v_email from auth.users where id=v_actor;
 if v_email is distinct from v_inv.invited_email then raise exception 'INVITATION_EMAIL_MISMATCH'; end if;
 v_family:=v_inv.family_space_id;
 update public.lg_family_invitations set status='accepted',accepted_by=v_actor,accepted_at=now() where id=v_inv.id;
 insert into public.lg_family_members(family_space_id,user_id,role,status,can_view_activity,can_request_payment,can_spend,daily_spending_limit,monthly_spending_limit) values(v_family,v_actor,v_inv.invited_role,'active',false,true,false,v_inv.daily_spending_limit,v_inv.monthly_spending_limit)
 on conflict(family_space_id,user_id) do update set status='active',role=excluded.role,daily_spending_limit=excluded.daily_spending_limit,monthly_spending_limit=excluded.monthly_spending_limit,can_spend=false;
 insert into public.lg_family_audit(family_space_id,actor_user_id,action,target_user_id,after_state) values(v_family,v_actor,'invitation_accepted',v_actor,jsonb_build_object('invitation_id',v_inv.id,'role',v_inv.invited_role));
 return v_family;
end $$;

create or replace function public.lg_family_set_member_permissions(p_family_space_id uuid,p_member_user_id uuid,p_can_view boolean,p_can_request boolean,p_can_spend boolean,p_daily_limit numeric,p_monthly_limit numeric,p_status text)
returns boolean language plpgsql security definer set search_path=''
as $$
declare v_actor uuid:=auth.uid(); v_before jsonb; v_after jsonb;
begin
 if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
 if not exists(select 1 from public.lg_family_spaces where id=p_family_space_id and owner_user_id=v_actor and status='active') then raise exception 'FAMILY_FORBIDDEN'; end if;
 if p_member_user_id=v_actor or p_daily_limit<0 or p_monthly_limit<0 or p_status not in ('active','paused','removed') then raise exception 'INVALID_MEMBER_UPDATE'; end if;
 select to_jsonb(m) into v_before from public.lg_family_members m where family_space_id=p_family_space_id and user_id=p_member_user_id for update;
 if v_before is null then raise exception 'FAMILY_MEMBER_NOT_FOUND'; end if;
 update public.lg_family_members set can_view_activity=p_can_view,can_request_payment=p_can_request,can_spend=p_can_spend,daily_spending_limit=p_daily_limit,monthly_spending_limit=p_monthly_limit,status=p_status,updated_at=now() where family_space_id=p_family_space_id and user_id=p_member_user_id;
 select to_jsonb(m) into v_after from public.lg_family_members m where family_space_id=p_family_space_id and user_id=p_member_user_id;
 insert into public.lg_family_audit(family_space_id,actor_user_id,action,target_user_id,before_state,after_state) values(p_family_space_id,v_actor,'member_permissions_updated',p_member_user_id,v_before,v_after);
 return true;
end $$;

create or replace function public.lg_family_get_overview()
returns jsonb language plpgsql stable security definer set search_path=''
as $$
declare v_actor uuid:=auth.uid();
begin
 if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
 return jsonb_build_object('spaces',(select coalesce(jsonb_agg(to_jsonb(s)||jsonb_build_object('members',(select coalesce(jsonb_agg(to_jsonb(m)-'family_space_id'),'[]'::jsonb) from public.lg_family_members m where m.family_space_id=s.id and (m.user_id=v_actor or s.owner_user_id=v_actor)),'invitations',(select coalesce(jsonb_agg(to_jsonb(i)-'token_hash'),'[]'::jsonb) from public.lg_family_invitations i where i.family_space_id=s.id and s.owner_user_id=v_actor),'audit',(select coalesce(jsonb_agg(to_jsonb(a)),'[]'::jsonb) from (select * from public.lg_family_audit a where a.family_space_id=s.id and s.owner_user_id=v_actor order by created_at desc limit 50) a))),'[]'::jsonb) from public.lg_family_spaces s where s.owner_user_id=v_actor or exists(select 1 from public.lg_family_members m where m.family_space_id=s.id and m.user_id=v_actor and m.status='active')));
end $$;

revoke all on function public.lg_family_create(text,text,numeric) from public,anon;
revoke all on function public.lg_family_invite(uuid,text,text,numeric,numeric,text) from public,anon;
revoke all on function public.lg_family_accept_invite(text) from public,anon;
revoke all on function public.lg_family_set_member_permissions(uuid,uuid,boolean,boolean,boolean,numeric,numeric,text) from public,anon;
revoke all on function public.lg_family_get_overview() from public,anon;
grant execute on function public.lg_family_create(text,text,numeric) to authenticated;
grant execute on function public.lg_family_invite(uuid,text,text,numeric,numeric,text) to authenticated;
grant execute on function public.lg_family_accept_invite(text) to authenticated;
grant execute on function public.lg_family_set_member_permissions(uuid,uuid,boolean,boolean,boolean,numeric,numeric,text) to authenticated;
grant execute on function public.lg_family_get_overview() to authenticated;
