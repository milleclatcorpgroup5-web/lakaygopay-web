-- Cache auth.uid() once per statement in existing owner-scoped policies.
-- This preserves every policy's role, command, joins, and ownership predicate.
ALTER POLICY deposits_read_own ON public.deposit_requests
  USING (EXISTS (
    SELECT 1 FROM public.wallets w
    WHERE w.id = deposit_requests.wallet_id
      AND w.owner_user_id = (SELECT auth.uid())
  ));

ALTER POLICY merchant_payment_records_read_own ON public.merchant_payment_records
  USING (
    payer_user_id = (SELECT auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.merchants m
      WHERE m.id = merchant_payment_records.merchant_id
        AND m.owner_user_id = (SELECT auth.uid())
    )
  );

ALTER POLICY "Users can view their own profile" ON public.profiles
  USING ((SELECT auth.uid()) = id);

ALTER POLICY profiles_update_self ON public.profiles
  USING (id = (SELECT auth.uid()))
  WITH CHECK (id = (SELECT auth.uid()));

ALTER POLICY transfers_read_own ON public.transfers
  USING (
    EXISTS (
      SELECT 1 FROM public.wallets w
      WHERE w.id = transfers.sender_wallet_id
        AND w.owner_user_id = (SELECT auth.uid())
    )
    OR EXISTS (
      SELECT 1 FROM public.wallets w
      WHERE w.id = transfers.recipient_wallet_id
        AND w.owner_user_id = (SELECT auth.uid())
    )
  );

ALTER POLICY wallet_balances_select_owner ON public.wallet_balances
  USING (
    owner_user_id = (SELECT auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.merchants m
      WHERE m.id = wallet_balances.merchant_id
        AND m.owner_user_id = (SELECT auth.uid())
    )
  );

ALTER POLICY wallets_select_owner ON public.wallets
  USING (
    owner_user_id = (SELECT auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.merchants m
      WHERE m.id = wallets.merchant_id
        AND m.owner_user_id = (SELECT auth.uid())
    )
  );

ALTER POLICY withdrawals_read_own ON public.withdrawal_requests
  USING (requested_by_user_id = (SELECT auth.uid()));
