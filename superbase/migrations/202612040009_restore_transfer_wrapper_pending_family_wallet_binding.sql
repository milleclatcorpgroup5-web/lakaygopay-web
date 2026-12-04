-- Restore the original server-authorized transfer wrapper until family spaces
-- are explicitly bound to dedicated wallets. Personal transfers must not inherit
-- family-member limits by accident.
create or replace function public.transfer_funds_server_authorized(p_actor_user_id uuid,p_sender_wallet_id uuid,p_recipient_wallet_id uuid,p_amount numeric,p_note text,p_idempotency_key text)
returns table(transfer_id uuid,ledger_transaction_id uuid,transfer_status text,transfer_amount numeric,transfer_currency text,created_at timestamptz,idempotent_replay boolean)
language plpgsql security definer set search_path=''
as $$
begin
 if auth.role() is distinct from 'service_role' then raise exception 'SERVER_AUTHORIZATION_REQUIRED'; end if;
 if p_actor_user_id is null then raise exception 'AUTH_REQUIRED'; end if;
 if not exists(select 1 from public.profiles where id=p_actor_user_id and account_status='active') then raise exception 'ACCOUNT_NOT_ACTIVE'; end if;
 perform pg_catalog.set_config('request.jwt.claim.sub',p_actor_user_id::text,true);
 return query select * from public.transfer_funds(p_sender_wallet_id,p_recipient_wallet_id,p_amount,p_note,p_idempotency_key);
end $$;
revoke all on function public.transfer_funds_server_authorized(uuid,uuid,uuid,numeric,text,text) from public,anon,authenticated;
grant execute on function public.transfer_funds_server_authorized(uuid,uuid,uuid,numeric,text,text) to service_role;
