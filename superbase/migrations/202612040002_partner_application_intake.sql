-- LakayGoPay partner intake and controlled review workflow.
-- Additive-only: does not activate or configure any payment rail/provider.
begin;

create table if not exists public.partner_applications (
  id uuid primary key default gen_random_uuid(),
  organization text not null check (char_length(btrim(organization)) between 2 and 120),
  contact_name text not null check (char_length(btrim(contact_name)) between 2 and 100),
  email text not null check (char_length(email) between 5 and 254),
  phone text not null check (char_length(phone) between 7 and 30),
  country text not null check (char_length(btrim(country)) between 2 and 80),
  category text not null check (category in (
    'bank_financial','card_network','mobile_money','merchant_platform',
    'api_technology','risk_compliance','agent_distribution','cloud_infrastructure','other'
  )),
  summary text not null check (char_length(btrim(summary)) between 30 and 2000),
  website text check (website is null or (website like 'https://%' and char_length(website) <= 200)),
  status text not null default 'submitted'
    check (status in ('submitted','under_review','needs_info','approved','rejected')),
  submission_key uuid not null unique,
  reviewed_by uuid references auth.users(id) on delete restrict,
  reviewed_at timestamptz,
  admin_note text check (admin_note is null or char_length(admin_note) <= 1000),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists partner_applications_status_created_idx
  on public.partner_applications(status, created_at asc);
create index if not exists partner_applications_email_created_idx
  on public.partner_applications(lower(email), created_at desc);

create table if not exists public.partner_submission_limits (
  email text primary key,
  window_started_at timestamptz not null default now(),
  submission_count integer not null default 0 check (submission_count between 0 and 3)
);

alter table public.partner_applications enable row level security;
alter table public.partner_applications force row level security;
alter table public.partner_submission_limits enable row level security;
alter table public.partner_submission_limits force row level security;
revoke all on public.partner_applications, public.partner_submission_limits from public, anon, authenticated;
grant select, insert, update on public.partner_applications to service_role;
grant select, insert, update, delete on public.partner_submission_limits to service_role;

create or replace function public.submit_partner_application(
  p_organization text,
  p_contact_name text,
  p_email text,
  p_phone text,
  p_country text,
  p_category text,
  p_summary text,
  p_website text,
  p_submission_key uuid
) returns jsonb
language plpgsql security definer set search_path=''
as $fn$
declare
  v_existing public.partner_applications%rowtype;
  v_count integer;
  v_id uuid;
begin
  if auth.role() is distinct from 'service_role' then raise exception 'SERVER_AUTHORIZATION_REQUIRED'; end if;
  if p_submission_key is null then raise exception 'INVALID_SUBMISSION_KEY'; end if;
  select * into v_existing from public.partner_applications where submission_key=p_submission_key;
  if v_existing.id is not null then
    return jsonb_build_object('id',v_existing.id,'status',v_existing.status,'duplicate',true);
  end if;

  insert into public.partner_submission_limits(email,window_started_at,submission_count)
  values(lower(btrim(p_email)),now(),1)
  on conflict(email) do update
    set submission_count=case
      when public.partner_submission_limits.window_started_at < now()-interval '24 hours' then 1
      else public.partner_submission_limits.submission_count+1
    end,
    window_started_at=case
      when public.partner_submission_limits.window_started_at < now()-interval '24 hours' then now()
      else public.partner_submission_limits.window_started_at
    end
  where public.partner_submission_limits.window_started_at < now()-interval '24 hours'
     or public.partner_submission_limits.submission_count < 3
  returning submission_count into v_count;
  if v_count is null then raise exception 'PARTNER_RATE_LIMITED'; end if;

  insert into public.partner_applications(
    organization,contact_name,email,phone,country,category,summary,website,submission_key
  ) values (
    btrim(p_organization),btrim(p_contact_name),lower(btrim(p_email)),btrim(p_phone),
    btrim(p_country),p_category,btrim(p_summary),nullif(btrim(p_website),''),p_submission_key
  ) returning id into v_id;

  return jsonb_build_object('id',v_id,'status','submitted','duplicate',false);
exception when undefined_table then
  raise exception 'PARTNER_SCHEMA_NOT_READY';
end;
$fn$;

create or replace function public.review_partner_application(
  p_admin_user_id uuid,
  p_application_id uuid,
  p_decision text,
  p_admin_note text
) returns jsonb
language plpgsql security definer set search_path=''
as $fn$
declare
  v_application public.partner_applications%rowtype;
begin
  if auth.role() is distinct from 'service_role' then raise exception 'SERVER_AUTHORIZATION_REQUIRED'; end if;
  if p_admin_user_id is null or p_decision not in ('under_review','needs_info','approved','rejected') then
    raise exception 'INVALID_PARTNER_DECISION';
  end if;
  select * into v_application from public.partner_applications
   where id=p_application_id for update;
  if v_application.id is null or v_application.status in ('approved','rejected') then
    raise exception 'PARTNER_APPLICATION_NOT_REVIEWABLE';
  end if;

  update public.partner_applications
     set status=p_decision,
         reviewed_by=p_admin_user_id,
         reviewed_at=now(),
         admin_note=nullif(btrim(p_admin_note),''),
         updated_at=now()
   where id=p_application_id;

  insert into public.audit_logs(actor_user_id,action,resource_type,resource_id,outcome,metadata)
  values(p_admin_user_id,'partner_application.'||p_decision,'partner_application',p_application_id,'success',
    jsonb_build_object('previous_status',v_application.status,'integration_activation',false));

  return jsonb_build_object('id',p_application_id,'status',p_decision,'integration_activated',false);
end;
$fn$;

revoke all on function public.submit_partner_application(text,text,text,text,text,text,text,text,uuid) from public, anon, authenticated;
revoke all on function public.review_partner_application(uuid,uuid,text,text) from public, anon, authenticated;
grant execute on function public.submit_partner_application(text,text,text,text,text,text,text,text,uuid) to service_role;
grant execute on function public.review_partner_application(uuid,uuid,text,text) to service_role;

commit;
