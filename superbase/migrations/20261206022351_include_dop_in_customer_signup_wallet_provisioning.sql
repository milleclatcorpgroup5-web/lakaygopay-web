-- Ensure new personal accounts receive all four internal wallet currencies.
-- Existing wallets are preserved by the unique conflict guard.
CREATE OR REPLACE FUNCTION public.create_customer_wallets(p_user_id uuid)
RETURNS SETOF public.wallets
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM auth.users
    WHERE id = p_user_id
  ) THEN
    RAISE EXCEPTION 'USER_NOT_FOUND';
  END IF;

  INSERT INTO public.wallets (
    owner_user_id,
    merchant_id,
    currency,
    status
  )
  VALUES
    (p_user_id, NULL, 'HTG', 'active'),
    (p_user_id, NULL, 'USD', 'active'),
    (p_user_id, NULL, 'EUR', 'active'),
    (p_user_id, NULL, 'DOP', 'active')
  ON CONFLICT (owner_user_id, currency)
  DO NOTHING;

  RETURN QUERY
    SELECT *
    FROM public.wallets
    WHERE owner_user_id = p_user_id
      AND currency IN ('HTG', 'USD', 'EUR', 'DOP')
    ORDER BY currency;
END;
$function$;
