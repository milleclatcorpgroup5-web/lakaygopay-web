-- Avoid recursive RLS policy evaluation between family spaces and members.
create schema if not exists private;
revoke all on schema private from public, anon, authenticated;
grant usage on schema private to authenticated;

create or replace function private.is_family_owner(p_family_space_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.lg_family_spaces s
    where s.id = p_family_space_id
      and s.owner_user_id = (select auth.uid())
  );
$$;

create or replace function private.is_active_family_member(p_family_space_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.lg_family_members m
    where m.family_space_id = p_family_space_id
      and m.user_id = (select auth.uid())
      and m.status = 'active'
  );
$$;

revoke all on function private.is_family_owner(uuid) from public, anon;
revoke all on function private.is_active_family_member(uuid) from public, anon;
grant execute on function private.is_family_owner(uuid) to authenticated;
grant execute on function private.is_active_family_member(uuid) to authenticated;

drop policy if exists lg_family_spaces_select_member on public.lg_family_spaces;
create policy lg_family_spaces_select_member on public.lg_family_spaces
for select to authenticated
using (
  owner_user_id = (select auth.uid())
  or (select private.is_active_family_member(id))
);

drop policy if exists lg_family_members_select_self_or_owner on public.lg_family_members;
create policy lg_family_members_select_self_or_owner on public.lg_family_members
for select to authenticated
using (
  user_id = (select auth.uid())
  or (select private.is_family_owner(family_space_id))
);

drop policy if exists lg_family_members_insert_owner on public.lg_family_members;
create policy lg_family_members_insert_owner on public.lg_family_members
for insert to authenticated
with check (
  (select private.is_family_owner(family_space_id))
  and status = 'invited'
  and can_spend = false
);

drop policy if exists lg_family_members_update_owner on public.lg_family_members;
create policy lg_family_members_update_owner on public.lg_family_members
for update to authenticated
using ((select private.is_family_owner(family_space_id)))
with check ((select private.is_family_owner(family_space_id)));
