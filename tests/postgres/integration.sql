-- End-to-end SQL assertions against a disposable PostgreSQL database.
do $test$
declare
  v_user uuid:='00000000-0000-4000-8000-000000000001';
  v_wallet uuid; v_plan uuid; v_account uuid; v_result jsonb;
  v_family uuid; v_other_user uuid:='00000000-0000-4000-8000-000000000002';
  v_receive_token uuid:='00000000-0000-4000-8000-000000000099';
  v_balance numeric; v_reserved numeric; v_ticket uuid; v_queue uuid; v_case uuid;
  v_fee numeric; v_status text; v_blocked boolean:=false;
begin
  insert into auth.users(id) values(v_user);
  insert into public.profiles(id,account_status) values(v_user,'active');

  -- Verify all five family RPCs reject inactive accounts.
  perform set_config('request.jwt.claim.role','authenticated',false);
  perform set_config('request.jwt.claim.sub',v_user::text,false);
  update public.profiles set account_status='pending' where id=v_user;
  begin
    perform public.lg_family_create('Inactive family','HTG',1000);
  exception when others then
    v_blocked := (sqlerrm='ACCOUNT_NOT_ACTIVE');
  end;
  if not v_blocked then raise exception 'FAMILY_CREATE_ACTIVE_ACCOUNT_GUARD_FAILED'; end if;
  v_blocked:=false;
  begin perform public.lg_family_get_overview();
  exception when others then v_blocked:=(sqlerrm='ACCOUNT_NOT_ACTIVE'); end;
  if not v_blocked then raise exception 'FAMILY_OVERVIEW_ACTIVE_ACCOUNT_GUARD_FAILED'; end if;
  v_blocked:=false;
  begin perform public.lg_family_invite(null,'test@example.com','member',10,20,repeat('a',64));
  exception when others then v_blocked:=(sqlerrm='ACCOUNT_NOT_ACTIVE'); end;
  if not v_blocked then raise exception 'FAMILY_INVITE_ACTIVE_ACCOUNT_GUARD_FAILED'; end if;
  v_blocked:=false;
  begin perform public.lg_family_set_limit(null,100);
  exception when others then v_blocked:=(sqlerrm='ACCOUNT_NOT_ACTIVE'); end;
  if not v_blocked then raise exception 'FAMILY_LIMIT_ACTIVE_ACCOUNT_GUARD_FAILED'; end if;
  v_blocked:=false;
  begin perform public.lg_family_set_member_permissions(null,null,true,true,true,10,20,'active');
  exception when others then v_blocked:=(sqlerrm='ACCOUNT_NOT_ACTIVE'); end;
  if not v_blocked then raise exception 'FAMILY_MEMBER_ACTIVE_ACCOUNT_GUARD_FAILED'; end if;

  -- Exercise every active-account guard with a real authenticated identity.
  v_blocked:=false;
  begin perform public.lg_family_get_overview();
  exception when others then v_blocked:=(sqlerrm='ACCOUNT_NOT_ACTIVE'); end;
  if not v_blocked then raise exception 'FAMILY_OVERVIEW_ACTIVE_ACCOUNT_GUARD_FAILED'; end if;

  v_blocked:=false;
  begin perform public.lg_family_create('Inactive family','HTG',1000);
  exception when others then v_blocked:=(sqlerrm='ACCOUNT_NOT_ACTIVE'); end;
  if not v_blocked then raise exception 'FAMILY_CREATE_ACTIVE_ACCOUNT_GUARD_FAILED'; end if;

  v_blocked:=false;
  begin
    perform public.lg_family_invite(
      '00000000-0000-4000-8000-000000000099'::uuid,
      'inactive@example.com','member',10,20,repeat('a',64)
    );
  exception when others then v_blocked:=(sqlerrm='ACCOUNT_NOT_ACTIVE'); end;
  if not v_blocked then raise exception 'FAMILY_INVITE_ACTIVE_ACCOUNT_GUARD_FAILED'; end if;

  v_blocked:=false;
  begin
    perform public.lg_family_set_limit(
      '00000000-0000-4000-8000-000000000099'::uuid,100
    );
  exception when others then v_blocked:=(sqlerrm='ACCOUNT_NOT_ACTIVE'); end;
  if not v_blocked then raise exception 'FAMILY_SET_LIMIT_ACTIVE_ACCOUNT_GUARD_FAILED'; end if;

  -- Personal receive details must reject an inactive actor before locking or expiring the QR.
  insert into public.personal_receive_requests(recipient_user_id,public_token,status,expires_at,amount,currency)
    values(v_user,v_receive_token,'pending',now()+interval '30 minutes',25,'HTG');
  v_blocked:=false;
  begin perform public.get_personal_receive_request_details(v_receive_token);
  exception when others then v_blocked:=(sqlerrm='ACCOUNT_NOT_ACTIVE'); end;
  if not v_blocked then raise exception 'PERSONAL_RECEIVE_ACTIVE_ACCOUNT_GUARD_FAILED'; end if;

  update public.profiles set account_status='active',full_name='Integration User',phone='+50937001234' where id=v_user;
  select public.lg_family_create('Active family','HTG',1000) into v_family;
  if public.lg_family_get_overview()->'spaces' is null then
    raise exception 'ACTIVE_FAMILY_OVERVIEW_FAILED';
  end if;
  v_result:=public.get_personal_receive_request_details(v_receive_token);
  if v_result->>'request_id' is null then raise exception 'ACTIVE_PERSONAL_RECEIVE_LOOKUP_FAILED'; end if;

  -- A different authenticated user cannot invite into or manage another owner's family.
  insert into auth.users(id) values(v_other_user);
  insert into public.profiles(id,account_status) values(v_other_user,'active');
  perform set_config('request.jwt.claim.sub',v_other_user::text,false);
  v_blocked:=false;
  begin
    perform public.lg_family_invite(v_family,'unauthorized@example.com','member',10,20,repeat('b',64));
  exception when others then v_blocked:=(sqlerrm='FAMILY_FORBIDDEN'); end;
  if not v_blocked then raise exception 'FAMILY_NON_OWNER_INVITE_NOT_BLOCKED'; end if;
  perform set_config('request.jwt.claim.sub',v_user::text,false);

  perform set_config('request.jwt.claim.role','service_role',false);
  insert into public.wallets(owner_user_id,currency,status)
    values(v_user,'HTG','active') returning id into v_wallet;
  insert into public.wallet_balances(wallet_id,owner_user_id,currency,balance)
    values(v_wallet,v_user,'HTG',1000);
  insert into public.ledger_accounts(account_code,account_name,account_type,currency,wallet_id)
    values('test_wallet_'||v_user::text,'Test wallet','liability','HTG',v_wallet)
    returning id into v_account;
  insert into public.lg_savings_plans(user_id,title,currency,savings_kind,status)
    values(v_user,'Integration savings','HTG','free','active') returning id into v_plan;

  -- Real wallet debit + savings liability credit, idempotent and PIN-gated at the Worker layer.
  v_result:=public.lg_savings_post_deposit(v_user,v_plan,v_wallet,100,'integration-deposit-0001','integration');
  select balance into v_balance from public.lg_savings_plan_balances where plan_id=v_plan;
  if v_balance<>100 then raise exception 'SAVINGS_DEPOSIT_BALANCE_FAILED'; end if;
  select balance into v_balance from public.wallet_balances where wallet_id=v_wallet;
  if v_balance<>900 then raise exception 'WALLET_DEBIT_FAILED'; end if;

  -- Reservation lifecycle is tested when the reservation migration is present.
  if to_regprocedure('public.lg_savings_reserve_withdrawal(uuid,uuid,uuid,numeric,text,boolean)') is not null then
    perform public.admin_update_savings_fee_settings(1,1,0,false,v_user);
    v_result:=public.lg_savings_reserve_withdrawal(v_user,v_plan,v_wallet,10,'integration-reserve-0001',false);
    if (v_result->>'fee_amount')::numeric<>0 then raise exception 'FREE_SAVINGS_FEE_MISMATCH'; end if;
    select (v_result->>'reservation_id')::uuid into v_ticket;
    select reserved_amount into v_reserved from public.lg_savings_plan_balances where plan_id=v_plan;
    if v_reserved<>10 then raise exception 'RESERVATION_HOLD_FAILED'; end if;
    perform public.lg_savings_cancel_withdrawal_reservation(v_user,v_ticket);
    select reserved_amount into v_reserved from public.lg_savings_plan_balances where plan_id=v_plan;
    if v_reserved<>0 then raise exception 'RESERVATION_CANCEL_RELEASE_FAILED'; end if;

    -- A changed fee policy must not silently alter an already-confirmed quote.
    perform public.admin_update_savings_fee_settings(1,1,1,false,v_user);
    v_result:=public.lg_savings_reserve_withdrawal(v_user,v_plan,v_wallet,10,'integration-reserve-quote-0001',false);
    select (v_result->>'reservation_id')::uuid into v_ticket;
    if (v_result->>'fee_amount')::numeric<>0.10 then raise exception 'RESERVATION_FEE_QUOTE_FAILED'; end if;
    perform public.admin_update_savings_fee_settings(1,1,2,false,v_user);
    v_blocked:=false;
    begin
      perform public.lg_savings_confirm_withdrawal_reservation(v_user,v_ticket);
    exception when others then
      v_blocked:=(sqlerrm='SAVINGS_FEE_POLICY_CHANGED');
    end;
    if not v_blocked then raise exception 'RESERVATION_FEE_CHANGE_NOT_BLOCKED'; end if;
    perform public.lg_savings_cancel_withdrawal_reservation(v_user,v_ticket);
    perform public.admin_update_savings_fee_settings(1,1,0,false,v_user);

    -- A successful confirmation posts the withdrawal to the wallet ledger.
    v_result:=public.lg_savings_reserve_withdrawal(v_user,v_plan,v_wallet,10,'integration-reserve-confirm-0001',false);
    select (v_result->>'reservation_id')::uuid into v_ticket;
    perform public.lg_savings_confirm_withdrawal_reservation(v_user,v_ticket);
    select balance into v_balance from public.lg_savings_plan_balances where plan_id=v_plan;
    if v_balance<>90 then raise exception 'RESERVATION_CONFIRM_SAVINGS_DEBIT_FAILED'; end if;
    select balance into v_balance from public.wallet_balances where wallet_id=v_wallet;
    if v_balance<>910 then raise exception 'RESERVATION_CONFIRM_WALLET_CREDIT_FAILED'; end if;

    v_result:=public.lg_savings_reserve_withdrawal(v_user,v_plan,v_wallet,5,'integration-reserve-0002',false);
    select (v_result->>'reservation_id')::uuid into v_ticket;
    update public.lg_savings_withdrawal_reservations set expires_at=now()-interval '1 second' where id=v_ticket;
    perform public.lg_savings_expire_withdrawal_reservations(v_user);
    select reserved_amount into v_reserved from public.lg_savings_plan_balances where plan_id=v_plan;
    if v_reserved<>0 then raise exception 'RESERVATION_EXPIRY_RELEASE_FAILED'; end if;
    if not exists(select 1 from public.lg_savings_withdrawal_reservations where id=v_ticket and status='expired') then
      raise exception 'RESERVATION_EXPIRY_STATUS_FAILED';
    end if;
  end if;

  -- Support center and internal-note visibility model.
  if to_regprocedure('public.lg_support_create_ticket(uuid,text,text,text)') is not null then
    v_result:=public.lg_support_create_ticket(v_user,'Account help','account','Please review my account question.');
    v_ticket:=(v_result->>'ticket_id')::uuid;
    perform public.lg_support_add_message(v_user,v_ticket,'Additional customer detail.');
    perform public.admin_support_reply(v_user,v_ticket,'Internal support note','awaiting_user',true);
    if not exists(select 1 from public.lg_support_messages where ticket_id=v_ticket and is_internal=true) then
      raise exception 'SUPPORT_INTERNAL_NOTE_MISSING';
    end if;
  end if;

  -- Private KYC document reference must point to an uploaded object in the private bucket.
  if to_regprocedure('public.lg_kyc_submit_profile(uuid,text,date,text,text,text)') is not null then
    insert into storage.objects(bucket_id,name,owner_id)
      values('lg-kyc-private',v_user::text||'/identity.pdf',v_user::text);
    perform public.lg_kyc_submit_profile(v_user,'Test User',date '1990-01-01','HT','passport',v_user::text||'/identity.pdf');
    if not exists(select 1 from public.lg_kyc_profiles where user_id=v_user and status='pending') then
      raise exception 'KYC_SUBMISSION_FAILED';
    end if;
    perform public.admin_kyc_review(v_user,v_user,'verified','Test review');
  end if;

  -- A posted ledger transaction enters the AML queue and can be triaged.
  if to_regprocedure('public.admin_aml_create_case_from_queue(uuid,uuid,text,text,jsonb)') is not null then
    select id into v_queue from public.lg_aml_screening_queue where user_id=v_user order by created_at limit 1;
    if v_queue is null then raise exception 'AML_SCREENING_QUEUE_NOT_POPULATED'; end if;
    v_result:=public.admin_aml_create_case_from_queue(v_user,v_queue,'MANUAL_REVIEW','medium','{}'::jsonb);
    v_case:=(v_result->>'case_id')::uuid;
    perform public.admin_aml_review_case(v_user,v_case,'cleared','Reviewed in isolated test');
    if not exists(select 1 from public.lg_aml_cases where id=v_case and status='cleared') then
      raise exception 'AML_CASE_REVIEW_FAILED';
    end if;
  end if;

  -- Budget and expense tracking are planning-only records, never wallet transactions.
  if to_regprocedure('public.lg_financial_add_entry(uuid,text,numeric,text,text,text,date)') is not null then
    perform public.lg_financial_add_entry(v_user,'income',500,'HTG','Salary',null,current_date);
    perform public.lg_financial_add_entry(v_user,'expense',125,'HTG','Food',null,current_date);
    perform public.lg_financial_upsert_budget(v_user,null,'Food',200,'HTG',
      date_trunc('month',current_date)::date,(date_trunc('month',current_date)+interval '1 month'-interval '1 day')::date);
    v_result:=public.admin_run_financial_reconciliation(v_user);
    if v_result->>'status'<>'clean' then raise exception 'FINANCIAL_RECONCILIATION_NOT_CLEAN: %',v_result; end if;
  end if;
end;
$test$;
