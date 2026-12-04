-- Allow family owners to change the shared monthly cap with an audit trail.
create or replace function public.lg_family_set_limit(p_family_space_id uuid,p_monthly_limit numeric)
returns boolean language plpgsql security definer set search_path=''
as $$
declare v_actor uuid:=auth.uid(); v_before jsonb; v_after jsonb;
begin
 if v_actor is null then raise exception 'AUTH_REQUIRED'; end if;
 if p_monthly_limit is null or p_monthly_limit<=0 or p_monthly_limit>=1000000000000000000 then raise exception 'INVALID_LIMIT'; end if;
 select to_jsonb(s) into v_before from public.lg_family_spaces s
 where s.id=p_family_space_id and s.owner_user_id=v_actor and s.status='active' for update;
 if v_before is null then raise exception 'FAMILY_FORBIDDEN'; end if;
 update public.lg_family_spaces set monthly_spending_limit=p_monthly_limit,updated_at=now() where id=p_family_space_id;
 select to_jsonb(s) into v_after from public.lg_family_spaces s where s.id=p_family_space_id;
 insert into public.lg_family_audit(family_space_id,actor_user_id,action,before_state,after_state)
 values(p_family_space_id,v_actor,'family_limit_updated',v_before,v_after);
 return true;
end $$;
revoke all on function public.lg_family_set_limit(uuid,numeric) from public,anon;
grant execute on function public.lg_family_set_limit(uuid,numeric) to authenticated;
