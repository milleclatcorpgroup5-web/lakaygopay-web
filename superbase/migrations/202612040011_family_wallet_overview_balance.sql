-- Expose the dedicated family wallet ID and its balance only to permitted members.
create or replace function public.lg_family_get_overview()
returns jsonb language plpgsql stable security definer set search_path=''
as $$
declare v_actor uuid:=auth.uid();
begin
 if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
 return jsonb_build_object('spaces',(
  select coalesce(jsonb_agg(
   to_jsonb(s)||jsonb_build_object(
    'family_wallet_id',(select w.id from public.wallets w where w.family_space_id=s.id and w.status='active' limit 1),
    'family_wallet_balance',case when s.owner_user_id=v_actor or exists(select 1 from public.lg_family_members vm where vm.family_space_id=s.id and vm.user_id=v_actor and vm.status='active' and vm.can_view_activity)
      then (select wb.balance from public.wallet_balances wb join public.wallets w on w.id=wb.wallet_id where w.family_space_id=s.id and w.status='active' limit 1)
      else null end,
    'members',(select coalesce(jsonb_agg(to_jsonb(m)-'family_space_id'),'[]'::jsonb) from public.lg_family_members m where m.family_space_id=s.id and (m.user_id=v_actor or s.owner_user_id=v_actor)),
    'invitations',(select coalesce(jsonb_agg(to_jsonb(i)-'token_hash'),'[]'::jsonb) from public.lg_family_invitations i where i.family_space_id=s.id and s.owner_user_id=v_actor),
    'audit',(select coalesce(jsonb_agg(to_jsonb(a)),'[]'::jsonb) from (select * from public.lg_family_audit a where a.family_space_id=s.id and s.owner_user_id=v_actor order by created_at desc limit 50) a)
   )
  ),'[]'::jsonb)
  from public.lg_family_spaces s
  where s.owner_user_id=v_actor or exists(select 1 from public.lg_family_members m where m.family_space_id=s.id and m.user_id=v_actor and m.status='active')
 ));
end $$;
