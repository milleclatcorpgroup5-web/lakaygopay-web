begin;
create table if not exists public.lg_savings_admin_settings (
  singleton boolean primary key default true check (singleton),
  savings_enabled boolean not null default true,
  allow_self_reported_entries boolean not null default true,
  updated_by uuid references auth.users(id) on delete set null,
  updated_at timestamptz not null default now()
);
insert into public.lg_savings_admin_settings(singleton,savings_enabled,allow_self_reported_entries)
values(true,true,true) on conflict(singleton) do nothing;
create table if not exists public.lg_savings_admin_audit (
  id bigint generated always as identity primary key,
  actor_user_id uuid not null references auth.users(id) on delete restrict,
  action text not null check(action in ('settings_updated')),
  previous_settings jsonb not null,
  new_settings jsonb not null,
  created_at timestamptz not null default now()
);
alter table public.lg_savings_admin_settings enable row level security;
alter table public.lg_savings_admin_settings force row level security;
alter table public.lg_savings_admin_audit enable row level security;
alter table public.lg_savings_admin_audit force row level security;
revoke all on public.lg_savings_admin_settings,public.lg_savings_admin_audit from public,anon,authenticated;
grant select,insert,update,delete on public.lg_savings_admin_settings to service_role;
grant select,insert on public.lg_savings_admin_audit to service_role;
grant usage,select on sequence public.lg_savings_admin_audit_id_seq to service_role;

create or replace function public.admin_savings_overview()
returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare v_settings jsonb; v_metrics jsonb; v_audit jsonb;
begin
 if auth.role() is distinct from 'service_role' then raise exception 'SERVER_AUTHORIZATION_REQUIRED'; end if;
 select jsonb_build_object('savings_enabled',s.savings_enabled,'allow_self_reported_entries',s.allow_self_reported_entries,'updated_at',s.updated_at,'updated_by',s.updated_by)
 into v_settings from public.lg_savings_admin_settings s where s.singleton=true;
 select jsonb_build_object(
   'plans_total',(select count(*) from public.lg_savings_plans),
   'plans_active',(select count(*) from public.lg_savings_plans where status='active'),
   'users_total',(select count(distinct user_id) from public.lg_savings_plans),
   'contributions_total',(select count(*) from public.lg_savings_contributions),
   'totals_by_currency',coalesce((select jsonb_object_agg(x.currency,jsonb_build_object('count',x.entry_count,'amount',x.amount_total)) from (
     select currency,count(*) entry_count,coalesce(sum(amount),0) amount_total from public.lg_savings_contributions group by currency
   ) x),'{}'::jsonb)
 ) into v_metrics;
 select coalesce(jsonb_agg(jsonb_build_object('id',a.id,'actor_user_id',a.actor_user_id,'previous_settings',a.previous_settings,'new_settings',a.new_settings,'created_at',a.created_at) order by a.created_at desc),'[]'::jsonb)
 into v_audit from (select * from public.lg_savings_admin_audit order by created_at desc limit 20) a;
 return jsonb_build_object('settings',coalesce(v_settings,'{}'::jsonb),'metrics',v_metrics,'recent_changes',v_audit);
end;$fn$;
revoke all on function public.admin_savings_overview() from public,anon,authenticated;
grant execute on function public.admin_savings_overview() to service_role;

create or replace function public.admin_update_savings_settings(
 p_savings_enabled boolean,p_allow_self_reported_entries boolean,p_actor_user_id uuid
) returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare v_old jsonb; v_new jsonb;
begin
 if auth.role() is distinct from 'service_role' then raise exception 'SERVER_AUTHORIZATION_REQUIRED'; end if;
 if p_actor_user_id is null or p_savings_enabled is null or p_allow_self_reported_entries is null then raise exception 'INVALID_SAVINGS_SETTINGS'; end if;
 select jsonb_build_object('savings_enabled',s.savings_enabled,'allow_self_reported_entries',s.allow_self_reported_entries)
 into v_old from public.lg_savings_admin_settings s where s.singleton=true for update;
 update public.lg_savings_admin_settings set savings_enabled=p_savings_enabled,
  allow_self_reported_entries=p_allow_self_reported_entries,updated_by=p_actor_user_id,updated_at=now()
 where singleton=true;
 select jsonb_build_object('savings_enabled',s.savings_enabled,'allow_self_reported_entries',s.allow_self_reported_entries)
 into v_new from public.lg_savings_admin_settings s where s.singleton=true;
 insert into public.lg_savings_admin_audit(actor_user_id,action,previous_settings,new_settings)
 values(p_actor_user_id,'settings_updated',coalesce(v_old,'{}'::jsonb),v_new);
 return public.admin_savings_overview();
end;$fn$;
revoke all on function public.admin_update_savings_settings(boolean,boolean,uuid) from public,anon,authenticated;
grant execute on function public.admin_update_savings_settings(boolean,boolean,uuid) to service_role;
commit;