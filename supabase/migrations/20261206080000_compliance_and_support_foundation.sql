-- LakayGoPay compliance and support foundations.
-- KYC documents stay in a private Storage bucket; database stores object keys only.
begin;

create table if not exists public.lg_support_tickets (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete restrict,
  subject text not null check(char_length(btrim(subject)) between 4 and 120),
  category text not null check(category in ('account','wallet','transfer','savings','security','identity','other')),
  priority text not null default 'normal' check(priority in ('low','normal','high','urgent')),
  status text not null default 'open' check(status in ('open','awaiting_support','awaiting_user','resolved','closed')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  last_message_at timestamptz not null default now()
);
create index if not exists lg_support_tickets_user_idx on public.lg_support_tickets(user_id,created_at desc);
create index if not exists lg_support_tickets_queue_idx on public.lg_support_tickets(status,priority,updated_at desc);

create table if not exists public.lg_support_messages (
  id uuid primary key default gen_random_uuid(),
  ticket_id uuid not null references public.lg_support_tickets(id) on delete restrict,
  sender_user_id uuid not null references auth.users(id) on delete restrict,
  sender_role text not null check(sender_role in ('customer','staff')),
  message text not null check(char_length(btrim(message)) between 1 and 4000),
  is_internal boolean not null default false,
  created_at timestamptz not null default now()
);
create index if not exists lg_support_messages_ticket_idx on public.lg_support_messages(ticket_id,created_at);

alter table public.lg_support_tickets enable row level security;
alter table public.lg_support_messages enable row level security;
revoke all on public.lg_support_tickets,public.lg_support_messages from public,anon;
grant select on public.lg_support_tickets,public.lg_support_messages to authenticated;
grant select,insert,update on public.lg_support_tickets to service_role;
grant select,insert,update on public.lg_support_messages to service_role;
drop policy if exists lg_support_tickets_select_own on public.lg_support_tickets;
create policy lg_support_tickets_select_own on public.lg_support_tickets
for select to authenticated using(user_id=(select auth.uid()));
drop policy if exists lg_support_messages_select_own on public.lg_support_messages;
create policy lg_support_messages_select_own on public.lg_support_messages
for select to authenticated using(
  is_internal=false and exists(
    select 1 from public.lg_support_tickets t
    where t.id=ticket_id and t.user_id=(select auth.uid())
  )
);

create or replace function public.lg_support_create_ticket(
  p_actor_user_id uuid,p_subject text,p_category text,p_message text
) returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare v_ticket uuid; v_message uuid;
begin
  if auth.role() is distinct from 'service_role' then raise exception 'SERVER_AUTHORIZATION_REQUIRED'; end if;
  if p_actor_user_id is null or p_subject is null or char_length(btrim(p_subject)) not between 4 and 120
    or p_category not in ('account','wallet','transfer','savings','security','identity','other')
    or p_message is null or char_length(btrim(p_message)) not between 1 and 4000
  then raise exception 'INVALID_SUPPORT_TICKET'; end if;
  insert into public.lg_support_tickets(user_id,subject,category,status)
    values(p_actor_user_id,btrim(p_subject),p_category,'open') returning id into v_ticket;
  insert into public.lg_support_messages(ticket_id,sender_user_id,sender_role,message)
    values(v_ticket,p_actor_user_id,'customer',btrim(p_message)) returning id into v_message;
  return jsonb_build_object('ticket_id',v_ticket,'message_id',v_message,'status','open');
end;
$fn$;

create or replace function public.lg_support_add_message(
  p_actor_user_id uuid,p_ticket_id uuid,p_message text
) returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare v_ticket public.lg_support_tickets%rowtype; v_message uuid;
begin
  if auth.role() is distinct from 'service_role' then raise exception 'SERVER_AUTHORIZATION_REQUIRED'; end if;
  if p_actor_user_id is null or p_ticket_id is null or p_message is null
    or char_length(btrim(p_message)) not between 1 and 4000 then raise exception 'INVALID_SUPPORT_MESSAGE'; end if;
  select * into v_ticket from public.lg_support_tickets
    where id=p_ticket_id and user_id=p_actor_user_id for update;
  if not found then raise exception 'SUPPORT_TICKET_NOT_FOUND'; end if;
  if v_ticket.status='closed' then raise exception 'SUPPORT_TICKET_CLOSED'; end if;
  insert into public.lg_support_messages(ticket_id,sender_user_id,sender_role,message)
    values(p_ticket_id,p_actor_user_id,'customer',btrim(p_message)) returning id into v_message;
  update public.lg_support_tickets set status='awaiting_support',updated_at=pg_catalog.now(),
    last_message_at=pg_catalog.now() where id=p_ticket_id;
  return jsonb_build_object('ticket_id',p_ticket_id,'message_id',v_message,'status','awaiting_support');
end;
$fn$;

create or replace function public.admin_support_list_tickets(p_status text default null,p_limit integer default 50)
returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare v_rows jsonb;
begin
  if auth.role() is distinct from 'service_role' then raise exception 'SERVER_AUTHORIZATION_REQUIRED'; end if;
  if p_limit is null or p_limit not between 1 and 100 then raise exception 'INVALID_LIMIT'; end if;
  if p_status is not null and p_status not in ('open','awaiting_support','awaiting_user','resolved','closed') then raise exception 'INVALID_TICKET_STATUS'; end if;
  select coalesce(jsonb_agg(x.item order by x.updated_at desc),'[]'::jsonb) into v_rows
  from (
    select jsonb_build_object('ticket',to_jsonb(t),'messages',coalesce((
      select jsonb_agg(to_jsonb(m) order by m.created_at)
      from public.lg_support_messages m where m.ticket_id=t.id
    ),'[]'::jsonb)) item,t.updated_at
    from public.lg_support_tickets t
    where p_status is null or t.status=p_status
    order by t.updated_at desc limit p_limit
  ) x;
  return jsonb_build_object('tickets',v_rows);
end;
$fn$;

create or replace function public.admin_support_reply(
  p_actor_user_id uuid,p_ticket_id uuid,p_message text,p_status text,p_internal boolean default false
) returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare v_ticket public.lg_support_tickets%rowtype; v_message uuid;
begin
  if auth.role() is distinct from 'service_role' then raise exception 'SERVER_AUTHORIZATION_REQUIRED'; end if;
  if p_actor_user_id is null or p_ticket_id is null or p_message is null
    or char_length(btrim(p_message)) not between 1 and 4000
    or p_status not in ('awaiting_user','resolved','closed','awaiting_support')
    or p_internal is null then raise exception 'INVALID_SUPPORT_REPLY'; end if;
  select * into v_ticket from public.lg_support_tickets where id=p_ticket_id for update;
  if not found then raise exception 'SUPPORT_TICKET_NOT_FOUND'; end if;
  insert into public.lg_support_messages(ticket_id,sender_user_id,sender_role,message,is_internal)
    values(p_ticket_id,p_actor_user_id,'staff',btrim(p_message),p_internal) returning id into v_message;
  update public.lg_support_tickets set status=p_status,updated_at=pg_catalog.now(),
    last_message_at=pg_catalog.now() where id=p_ticket_id;
  return jsonb_build_object('ticket_id',p_ticket_id,'message_id',v_message,'status',p_status);
end;
$fn$;

create table if not exists public.lg_kyc_profiles (
  user_id uuid primary key references auth.users(id) on delete restrict,
  legal_name text not null check(char_length(btrim(legal_name)) between 2 and 160),
  date_of_birth date not null,
  country_code text not null check(country_code ~ '^[A-Z]{2}$'),
  document_type text not null check(document_type in ('passport','national_id','drivers_license')),
  document_object_key text not null check(char_length(document_object_key) between 8 and 300),
  status text not null default 'pending' check(status in ('pending','under_review','verified','rejected','needs_info')),
  submitted_at timestamptz not null default now(),
  reviewed_by uuid references auth.users(id),
  reviewed_at timestamptz,
  review_note text check(review_note is null or char_length(review_note)<=1000),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.lg_kyc_profiles enable row level security;
revoke all on public.lg_kyc_profiles from public,anon;
grant select on public.lg_kyc_profiles to authenticated;
grant select,insert,update on public.lg_kyc_profiles to service_role;
drop policy if exists lg_kyc_profiles_select_own on public.lg_kyc_profiles;
create policy lg_kyc_profiles_select_own on public.lg_kyc_profiles
for select to authenticated using(user_id=(select auth.uid()));

-- Private document bucket: users may upload/read only their own folder.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('lg-kyc-private','lg-kyc-private',false,5242880,array['image/jpeg','image/png','application/pdf'])
on conflict(id) do update set public=false,file_size_limit=5242880,
  allowed_mime_types=array['image/jpeg','image/png','application/pdf'];
drop policy if exists lg_kyc_private_insert_own on storage.objects;
create policy lg_kyc_private_insert_own on storage.objects for insert to authenticated
with check(bucket_id='lg-kyc-private' and (storage.foldername(name))[1]=(select auth.uid())::text);
drop policy if exists lg_kyc_private_select_own on storage.objects;
create policy lg_kyc_private_select_own on storage.objects for select to authenticated
using(bucket_id='lg-kyc-private' and (storage.foldername(name))[1]=(select auth.uid())::text);

create or replace function public.lg_kyc_submit_profile(
  p_actor_user_id uuid,p_legal_name text,p_date_of_birth date,p_country_code text,
  p_document_type text,p_document_object_key text
) returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare v_status text;
begin
  if auth.role() is distinct from 'service_role' then raise exception 'SERVER_AUTHORIZATION_REQUIRED'; end if;
  if p_actor_user_id is null or not exists(
    select 1 from public.profiles p where p.id=p_actor_user_id and p.account_status='active'
  ) then raise exception 'ACCOUNT_NOT_ACTIVE'; end if;
  if p_legal_name is null or char_length(btrim(p_legal_name)) not between 2 and 160
    or p_date_of_birth is null or p_date_of_birth>current_date-interval '18 years'
    or p_date_of_birth<current_date-interval '120 years'
    or p_country_code !~ '^[A-Z]{2}$'
    or p_document_type not in ('passport','national_id','drivers_license')
    or p_document_object_key is null
    or p_document_object_key not like p_actor_user_id::text||'/%'
    or p_document_object_key like '%..%' or p_document_object_key like '%://%'
    or not exists(select 1 from storage.objects o
      where o.bucket_id='lg-kyc-private' and o.name=p_document_object_key)
  then raise exception 'INVALID_KYC_SUBMISSION'; end if;
  select status into v_status from public.lg_kyc_profiles where user_id=p_actor_user_id for update;
  if v_status in ('verified','under_review') then raise exception 'KYC_SUBMISSION_NOT_EDITABLE'; end if;
  insert into public.lg_kyc_profiles(user_id,legal_name,date_of_birth,country_code,document_type,document_object_key,status,submitted_at,reviewed_by,reviewed_at,review_note,updated_at)
  values(p_actor_user_id,btrim(p_legal_name),p_date_of_birth,p_country_code,p_document_type,p_document_object_key,'pending',pg_catalog.now(),null,null,null,pg_catalog.now())
  on conflict(user_id) do update set legal_name=excluded.legal_name,date_of_birth=excluded.date_of_birth,
    country_code=excluded.country_code,document_type=excluded.document_type,
    document_object_key=excluded.document_object_key,status='pending',submitted_at=pg_catalog.now(),
    reviewed_by=null,reviewed_at=null,review_note=null,updated_at=pg_catalog.now();
  return jsonb_build_object('ok',true,'status','pending');
end;
$fn$;

create or replace function public.admin_kyc_list_profiles(p_status text default null,p_limit integer default 100)
returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare v_rows jsonb;
begin
  if auth.role() is distinct from 'service_role' then raise exception 'SERVER_AUTHORIZATION_REQUIRED'; end if;
  if p_limit is null or p_limit not between 1 and 200 then raise exception 'INVALID_LIMIT'; end if;
  if p_status is not null and p_status not in ('pending','under_review','verified','rejected','needs_info') then raise exception 'INVALID_KYC_STATUS'; end if;
  select coalesce(jsonb_agg(to_jsonb(k) order by k.submitted_at),'[]'::jsonb) into v_rows
  from (select * from public.lg_kyc_profiles where p_status is null or status=p_status
    order by submitted_at limit p_limit) k;
  return jsonb_build_object('profiles',v_rows);
end;
$fn$;

create or replace function public.admin_kyc_review(
  p_actor_user_id uuid,p_user_id uuid,p_decision text,p_review_note text
) returns jsonb language plpgsql security definer set search_path=''
as $fn$
begin
  if auth.role() is distinct from 'service_role' then raise exception 'SERVER_AUTHORIZATION_REQUIRED'; end if;
  if p_actor_user_id is null or p_user_id is null
    or p_decision not in ('under_review','verified','rejected','needs_info')
    or (p_review_note is not null and char_length(p_review_note)>1000)
  then raise exception 'INVALID_KYC_REVIEW'; end if;
  update public.lg_kyc_profiles set status=p_decision,reviewed_by=p_actor_user_id,
    reviewed_at=pg_catalog.now(),review_note=nullif(btrim(p_review_note),''),updated_at=pg_catalog.now()
    where user_id=p_user_id and status in ('pending','under_review','needs_info','rejected');
  if not found then raise exception 'KYC_PROFILE_NOT_REVIEWABLE'; end if;
  return jsonb_build_object('ok',true,'user_id',p_user_id,'status',p_decision);
end;
$fn$;

create table if not exists public.lg_aml_cases (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete restrict,
  source text not null check(source in ('manual','ledger_screening','customer_report')),
  reason_code text not null check(reason_code ~ '^[A-Z0-9_]{3,64}$'),
  severity text not null check(severity in ('low','medium','high','critical')),
  status text not null default 'open' check(status in ('open','under_review','cleared','escalated','reported')),
  metadata jsonb not null default '{}'::jsonb,
  assigned_to uuid references auth.users(id),
  reviewed_by uuid references auth.users(id),
  reviewed_at timestamptz,
  resolution_note text check(resolution_note is null or char_length(resolution_note)<=2000),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists lg_aml_cases_status_idx on public.lg_aml_cases(status,severity,created_at desc);
alter table public.lg_aml_cases enable row level security;
revoke all on public.lg_aml_cases from public,anon,authenticated;
grant select,insert,update on public.lg_aml_cases to service_role;

create table if not exists public.lg_aml_screening_queue (
  id uuid primary key default gen_random_uuid(),
  ledger_transaction_id uuid not null unique references public.ledger_transactions(id) on delete restrict,
  user_id uuid not null references auth.users(id) on delete restrict,
  status text not null default 'queued' check(status in ('queued','processed','failed')),
  case_id uuid references public.lg_aml_cases(id),
  attempts integer not null default 0 check(attempts>=0),
  created_at timestamptz not null default now(),
  processed_at timestamptz
);
create index if not exists lg_aml_screening_queue_status_idx on public.lg_aml_screening_queue(status,created_at);
alter table public.lg_aml_screening_queue enable row level security;
revoke all on public.lg_aml_screening_queue from public,anon,authenticated;
grant select,insert,update on public.lg_aml_screening_queue to service_role;

create or replace function public.lg_aml_enqueue_posted_transaction()
returns trigger language plpgsql security definer set search_path=''
as $fn$
begin
  if new.status='posted' and new.actor_user_id is not null
    and (tg_op='INSERT' or old.status is distinct from new.status) then
    insert into public.lg_aml_screening_queue(ledger_transaction_id,user_id)
      values(new.id,new.actor_user_id) on conflict(ledger_transaction_id) do nothing;
  end if;
  return new;
end;
$fn$;
drop trigger if exists lg_aml_enqueue_posted_transaction on public.ledger_transactions;
create trigger lg_aml_enqueue_posted_transaction
after insert or update of status on public.ledger_transactions
for each row execute function public.lg_aml_enqueue_posted_transaction();

create or replace function public.admin_aml_list_cases(p_status text default null,p_limit integer default 100)
returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare v_cases jsonb; v_queue jsonb;
begin
  if auth.role() is distinct from 'service_role' then raise exception 'SERVER_AUTHORIZATION_REQUIRED'; end if;
  if p_limit is null or p_limit not between 1 and 200 then raise exception 'INVALID_LIMIT'; end if;
  if p_status is not null and p_status not in ('open','under_review','cleared','escalated','reported') then raise exception 'INVALID_AML_STATUS'; end if;
  select coalesce(jsonb_agg(to_jsonb(c) order by c.created_at desc),'[]'::jsonb) into v_cases
    from (select * from public.lg_aml_cases where p_status is null or status=p_status
      order by created_at desc limit p_limit) c;
  select coalesce(jsonb_agg(to_jsonb(q) order by q.created_at),'[]'::jsonb) into v_queue
    from (select * from public.lg_aml_screening_queue where status='queued'
      order by created_at limit p_limit) q;
  return jsonb_build_object('cases',v_cases,'screening_queue',v_queue);
end;
$fn$;

create or replace function public.admin_aml_create_case_from_queue(
  p_actor_user_id uuid,p_queue_id uuid,p_reason_code text,p_severity text,p_metadata jsonb
) returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare v_queue public.lg_aml_screening_queue%rowtype; v_case uuid;
begin
  if auth.role() is distinct from 'service_role' then raise exception 'SERVER_AUTHORIZATION_REQUIRED'; end if;
  if p_actor_user_id is null or p_queue_id is null
    or p_reason_code !~ '^[A-Z0-9_]{3,64}$'
    or p_severity not in ('low','medium','high','critical')
  then raise exception 'INVALID_AML_CASE'; end if;
  select * into v_queue from public.lg_aml_screening_queue where id=p_queue_id for update;
  if not found then raise exception 'AML_QUEUE_ITEM_NOT_FOUND'; end if;
  if v_queue.status='processed' and v_queue.case_id is not null then
    return jsonb_build_object('ok',true,'replayed',true,'case_id',v_queue.case_id);
  end if;
  if v_queue.status<>'queued' then raise exception 'AML_QUEUE_ITEM_NOT_OPEN'; end if;
  insert into public.lg_aml_cases(user_id,source,reason_code,severity,metadata,assigned_to)
    values(v_queue.user_id,'ledger_screening',p_reason_code,p_severity,
      coalesce(p_metadata,'{}'::jsonb)||jsonb_build_object('ledger_transaction_id',v_queue.ledger_transaction_id),
      p_actor_user_id) returning id into v_case;
  update public.lg_aml_screening_queue set status='processed',case_id=v_case,
    attempts=attempts+1,processed_at=pg_catalog.now() where id=p_queue_id;
  return jsonb_build_object('ok',true,'case_id',v_case);
end;
$fn$;

create or replace function public.admin_aml_review_case(
  p_actor_user_id uuid,p_case_id uuid,p_status text,p_resolution_note text
) returns jsonb language plpgsql security definer set search_path=''
as $fn$
begin
  if auth.role() is distinct from 'service_role' then raise exception 'SERVER_AUTHORIZATION_REQUIRED'; end if;
  if p_actor_user_id is null or p_case_id is null
    or p_status not in ('under_review','cleared','escalated','reported')
    or (p_resolution_note is not null and char_length(p_resolution_note)>2000)
  then raise exception 'INVALID_AML_REVIEW'; end if;
  update public.lg_aml_cases set status=p_status,reviewed_by=p_actor_user_id,
    reviewed_at=pg_catalog.now(),resolution_note=nullif(btrim(p_resolution_note),''),
    updated_at=pg_catalog.now() where id=p_case_id;
  if not found then raise exception 'AML_CASE_NOT_FOUND'; end if;
  return jsonb_build_object('ok',true,'case_id',p_case_id,'status',p_status);
end;
$fn$;

revoke all on function public.lg_support_create_ticket(uuid,text,text,text) from public,anon,authenticated;
revoke all on function public.lg_support_add_message(uuid,uuid,text) from public,anon,authenticated;
revoke all on function public.admin_support_list_tickets(text,integer) from public,anon,authenticated;
revoke all on function public.admin_support_reply(uuid,uuid,text,text,boolean) from public,anon,authenticated;
revoke all on function public.lg_kyc_submit_profile(uuid,text,date,text,text,text) from public,anon,authenticated;
revoke all on function public.admin_kyc_list_profiles(text,integer) from public,anon,authenticated;
revoke all on function public.admin_kyc_review(uuid,uuid,text,text) from public,anon,authenticated;
revoke all on function public.lg_aml_enqueue_posted_transaction() from public,anon,authenticated,service_role;
revoke all on function public.admin_aml_list_cases(text,integer) from public,anon,authenticated;
revoke all on function public.admin_aml_create_case_from_queue(uuid,uuid,text,text,jsonb) from public,anon,authenticated;
revoke all on function public.admin_aml_review_case(uuid,uuid,text,text) from public,anon,authenticated;

grant execute on function public.lg_support_create_ticket(uuid,text,text,text) to service_role;
grant execute on function public.lg_support_add_message(uuid,uuid,text) to service_role;
grant execute on function public.admin_support_list_tickets(text,integer) to service_role;
grant execute on function public.admin_support_reply(uuid,uuid,text,text,boolean) to service_role;
grant execute on function public.lg_kyc_submit_profile(uuid,text,date,text,text,text) to service_role;
grant execute on function public.admin_kyc_list_profiles(text,integer) to service_role;
grant execute on function public.admin_kyc_review(uuid,uuid,text,text) to service_role;
grant execute on function public.admin_aml_list_cases(text,integer) to service_role;
grant execute on function public.admin_aml_create_case_from_queue(uuid,uuid,text,text,jsonb) to service_role;
grant execute on function public.admin_aml_review_case(uuid,uuid,text,text) to service_role;

commit;
