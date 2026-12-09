-- Resident On-App Balance withdrawals (cash-out to GCash or Maya).
--
-- A resident asks to withdraw part or all of their On-App Balance. The amount
-- leaves the balance at once (held), so it cannot be spent on a booking while
-- the payout is pending. A System Administrator sends the money by hand and
-- records the GCash/Maya reference number (status 'paid'), or rejects the
-- request, which returns the held amount to the balance. The resident may
-- cancel while the request is still pending, which also returns it.
--
-- Clients never touch the table directly: every read and write goes through
-- the functions below.

BEGIN;

-- 1. Ledger entry types for the hold and its reversal.
ALTER TABLE public.wallet_transactions
    DROP CONSTRAINT IF EXISTS wallet_transactions_entry_type_check;
ALTER TABLE public.wallet_transactions
    ADD CONSTRAINT wallet_transactions_entry_type_check
    CHECK (entry_type IN (
        'rental_earning',
        'deposit_refund',
        'booking_payment',
        'adjustment',
        'withdrawal',
        'withdrawal_reversal'
    ));

-- 2. Withdrawal requests.
CREATE TABLE IF NOT EXISTS public.wallet_withdrawal_requests (
    withdrawal_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id bigint NOT NULL REFERENCES public.user_accounts (user_id) ON DELETE CASCADE,
    amount_php numeric(12, 2) NOT NULL CHECK (amount_php >= 100),
    payout_method text NOT NULL CHECK (payout_method IN ('gcash', 'maya')),
    account_name text NOT NULL CHECK (char_length(account_name) BETWEEN 2 AND 120),
    account_number text NOT NULL CHECK (account_number ~ '^09[0-9]{9}$'),
    status text NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'paid', 'rejected', 'cancelled')),
    payout_reference text CHECK (payout_reference IS NULL OR char_length(payout_reference) <= 80),
    admin_notes text CHECK (admin_notes IS NULL OR char_length(admin_notes) <= 500),
    requested_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
    resolved_at timestamptz,
    resolved_by bigint REFERENCES public.user_accounts (user_id) ON DELETE SET NULL
);

-- At most one open withdrawal per resident.
CREATE UNIQUE INDEX IF NOT EXISTS wallet_withdrawal_requests_one_pending
    ON public.wallet_withdrawal_requests (user_id)
    WHERE status = 'pending';
CREATE INDEX IF NOT EXISTS wallet_withdrawal_requests_user_idx
    ON public.wallet_withdrawal_requests (user_id, requested_at DESC);
CREATE INDEX IF NOT EXISTS wallet_withdrawal_requests_resolved_by_idx
    ON public.wallet_withdrawal_requests (resolved_by);

ALTER TABLE public.wallet_withdrawal_requests ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.wallet_withdrawal_requests FROM PUBLIC, anon, authenticated;

-- Signed-in, active resident's account id (or NULL).
CREATE OR REPLACE FUNCTION public.my_active_resident_wallet_owner()
RETURNS bigint
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
    SELECT ua.user_id
    FROM public.user_accounts AS ua
    WHERE ua.auth_user_id = (SELECT auth.uid())
      AND ua.account_role = 'resident'
      AND ua.account_status = 'active'
    LIMIT 1
$$;

REVOKE ALL ON FUNCTION public.my_active_resident_wallet_owner() FROM PUBLIC, anon, authenticated;

-- 3. Resident: recent withdrawals, newest first.
CREATE OR REPLACE FUNCTION public.get_my_wallet_withdrawals(p_limit integer DEFAULT 10)
RETURNS TABLE (
    withdrawal_id bigint,
    amount_php numeric,
    payout_method text,
    account_name text,
    account_number_last4 text,
    status text,
    payout_reference text,
    admin_notes text,
    requested_at timestamptz,
    resolved_at timestamptz
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
    SELECT
        w.withdrawal_id,
        w.amount_php,
        w.payout_method,
        w.account_name,
        right(w.account_number, 4),
        w.status,
        w.payout_reference,
        w.admin_notes,
        w.requested_at,
        w.resolved_at
    FROM public.wallet_withdrawal_requests AS w
    WHERE w.user_id = public.my_active_resident_wallet_owner()
    ORDER BY w.requested_at DESC
    LIMIT greatest(1, least(coalesce(p_limit, 10), 50))
$$;

REVOKE ALL ON FUNCTION public.get_my_wallet_withdrawals(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_my_wallet_withdrawals(integer) TO authenticated;

-- 4. Resident: request a withdrawal. Holds the amount from the balance.
CREATE OR REPLACE FUNCTION public.request_my_wallet_withdrawal(
    p_amount numeric,
    p_payout_method text,
    p_account_name text,
    p_account_number text
)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    v_user_id bigint := public.my_active_resident_wallet_owner();
    v_amount numeric(12, 2) := round(coalesce(p_amount, 0), 2);
    v_method text := lower(btrim(coalesce(p_payout_method, '')));
    v_name text := btrim(coalesce(p_account_name, ''));
    v_number text := regexp_replace(coalesce(p_account_number, ''), '[^0-9]', '', 'g');
    v_balance numeric(12, 2);
    v_full_name text;
    v_withdrawal_id bigint;
BEGIN
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Active resident account required' USING ERRCODE = '42501';
    END IF;

    IF v_method NOT IN ('gcash', 'maya') THEN
        RAISE EXCEPTION 'Choose GCash or Maya' USING ERRCODE = '22023';
    END IF;
    IF char_length(v_name) < 2 OR char_length(v_name) > 120 THEN
        RAISE EXCEPTION 'Enter the account name' USING ERRCODE = '22023';
    END IF;
    -- Accept +63 / 63 prefixed numbers and normalise to 09XXXXXXXXX.
    IF v_number ~ '^639[0-9]{9}$' THEN
        v_number := '0' || substr(v_number, 3);
    END IF;
    IF v_number !~ '^09[0-9]{9}$' THEN
        RAISE EXCEPTION 'Enter an 11-digit mobile number starting with 09' USING ERRCODE = '22023';
    END IF;
    IF v_amount < 100 THEN
        RAISE EXCEPTION 'The minimum withdrawal is ₱100.00' USING ERRCODE = '22023';
    END IF;

    PERFORM public.ensure_resident_wallet(v_user_id);

    -- Lock the wallet so concurrent spends and double taps serialise here.
    SELECT balance_php INTO v_balance
    FROM public.resident_wallets
    WHERE user_id = v_user_id
    FOR UPDATE;

    IF EXISTS (
        SELECT 1 FROM public.wallet_withdrawal_requests
        WHERE user_id = v_user_id AND status = 'pending'
    ) THEN
        RAISE EXCEPTION 'You already have a withdrawal in progress' USING ERRCODE = '23505';
    END IF;

    IF v_amount > v_balance THEN
        RAISE EXCEPTION 'Amount is more than your On-App Balance' USING ERRCODE = '22023';
    END IF;

    INSERT INTO public.wallet_withdrawal_requests (
        user_id, amount_php, payout_method, account_name, account_number
    )
    VALUES (v_user_id, v_amount, v_method, v_name, v_number)
    RETURNING withdrawal_id INTO v_withdrawal_id;

    UPDATE public.resident_wallets
    SET balance_php = balance_php - v_amount,
        updated_at = CURRENT_TIMESTAMP
    WHERE user_id = v_user_id;

    INSERT INTO public.wallet_transactions (user_id, amount_php, entry_type, description)
    VALUES (
        v_user_id,
        -v_amount,
        'withdrawal',
        'Withdrawal to ' || CASE v_method WHEN 'gcash' THEN 'GCash' ELSE 'Maya' END
            || ' ••' || right(v_number, 4) || ' (processing)'
    );

    SELECT full_name INTO v_full_name FROM public.user_accounts WHERE user_id = v_user_id;

    PERFORM public.enqueue_notification(
        NULL,
        'administrators',
        'payment',
        'Withdrawal requested',
        coalesce(v_full_name, 'A resident') || ' asked to withdraw ₱'
            || to_char(v_amount, 'FM999999990.00') || ' to '
            || CASE v_method WHEN 'gcash' THEN 'GCash' ELSE 'Maya' END || '.',
        '/admin/transactions',
        NULL,
        jsonb_build_object('user_id', v_user_id, 'withdrawal_id', v_withdrawal_id),
        v_user_id
    );

    RETURN v_withdrawal_id;
END;
$$;

REVOKE ALL ON FUNCTION public.request_my_wallet_withdrawal(numeric, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.request_my_wallet_withdrawal(numeric, text, text, text) TO authenticated;

-- Internal: return a held withdrawal to the balance. Caller holds the row lock.
CREATE OR REPLACE FUNCTION public.reverse_wallet_withdrawal_hold(
    p_user_id bigint,
    p_amount numeric,
    p_description text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
BEGIN
    PERFORM public.ensure_resident_wallet(p_user_id);

    UPDATE public.resident_wallets
    SET balance_php = balance_php + p_amount,
        updated_at = CURRENT_TIMESTAMP
    WHERE user_id = p_user_id;

    INSERT INTO public.wallet_transactions (user_id, amount_php, entry_type, description)
    VALUES (p_user_id, p_amount, 'withdrawal_reversal', p_description);
END;
$$;

REVOKE ALL ON FUNCTION public.reverse_wallet_withdrawal_hold(bigint, numeric, text) FROM PUBLIC, anon, authenticated;

-- 5. Resident: cancel the open withdrawal and get the amount back.
CREATE OR REPLACE FUNCTION public.cancel_my_wallet_withdrawal()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    v_user_id bigint := public.my_active_resident_wallet_owner();
    v_row public.wallet_withdrawal_requests%ROWTYPE;
BEGIN
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Active resident account required' USING ERRCODE = '42501';
    END IF;

    SELECT * INTO v_row
    FROM public.wallet_withdrawal_requests
    WHERE user_id = v_user_id AND status = 'pending'
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN;
    END IF;

    UPDATE public.wallet_withdrawal_requests
    SET status = 'cancelled',
        resolved_at = CURRENT_TIMESTAMP,
        resolved_by = v_user_id
    WHERE withdrawal_id = v_row.withdrawal_id;

    PERFORM public.reverse_wallet_withdrawal_hold(
        v_user_id, v_row.amount_php, 'Withdrawal cancelled (returned to balance)'
    );
END;
$$;

REVOKE ALL ON FUNCTION public.cancel_my_wallet_withdrawal() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cancel_my_wallet_withdrawal() TO authenticated;

-- 6. Administrator: list withdrawals, open ones first.
CREATE OR REPLACE FUNCTION public.admin_list_wallet_withdrawals()
RETURNS TABLE (
    withdrawal_id bigint,
    user_id bigint,
    resident_name text,
    amount_php numeric,
    payout_method text,
    account_name text,
    account_number text,
    status text,
    payout_reference text,
    admin_notes text,
    requested_at timestamptz,
    resolved_at timestamptz
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
BEGIN
    IF NOT public.is_active_hulam_administrator() THEN
        RAISE EXCEPTION 'Administrator access required' USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT
        w.withdrawal_id,
        w.user_id,
        ua.full_name,
        w.amount_php,
        w.payout_method,
        w.account_name,
        w.account_number,
        w.status,
        w.payout_reference,
        w.admin_notes,
        w.requested_at,
        w.resolved_at
    FROM public.wallet_withdrawal_requests AS w
    LEFT JOIN public.user_accounts AS ua ON ua.user_id = w.user_id
    ORDER BY (w.status = 'pending') DESC, w.requested_at DESC
    LIMIT 200;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_list_wallet_withdrawals() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_wallet_withdrawals() TO authenticated;

-- 7. Administrator: mark paid (reference required) or reject (amount returned).
CREATE OR REPLACE FUNCTION public.admin_resolve_wallet_withdrawal(
    p_withdrawal_id bigint,
    p_paid boolean,
    p_reference text DEFAULT NULL,
    p_notes text DEFAULT NULL
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    v_admin_id bigint;
    v_row public.wallet_withdrawal_requests%ROWTYPE;
    v_reference text := NULLIF(left(btrim(coalesce(p_reference, '')), 80), '');
    v_notes text := NULLIF(left(btrim(coalesce(p_notes, '')), 500), '');
    v_status text;
    v_method_label text;
BEGIN
    IF NOT public.is_active_hulam_administrator() THEN
        RAISE EXCEPTION 'Administrator access required' USING ERRCODE = '42501';
    END IF;

    SELECT user_id INTO v_admin_id
    FROM public.user_accounts WHERE auth_user_id = (SELECT auth.uid());

    SELECT * INTO v_row
    FROM public.wallet_withdrawal_requests
    WHERE withdrawal_id = p_withdrawal_id AND status = 'pending'
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Open withdrawal not found' USING ERRCODE = 'P0002';
    END IF;

    v_method_label := CASE v_row.payout_method WHEN 'gcash' THEN 'GCash' ELSE 'Maya' END;

    IF coalesce(p_paid, false) THEN
        IF v_reference IS NULL THEN
            RAISE EXCEPTION 'Enter the % reference number', v_method_label USING ERRCODE = '22023';
        END IF;
        v_status := 'paid';
    ELSE
        v_status := 'rejected';
    END IF;

    UPDATE public.wallet_withdrawal_requests
    SET status = v_status,
        payout_reference = v_reference,
        admin_notes = v_notes,
        resolved_at = CURRENT_TIMESTAMP,
        resolved_by = v_admin_id
    WHERE withdrawal_id = p_withdrawal_id;

    IF v_status = 'rejected' THEN
        PERFORM public.reverse_wallet_withdrawal_hold(
            v_row.user_id, v_row.amount_php, 'Withdrawal rejected (returned to balance)'
        );
    END IF;

    PERFORM public.enqueue_notification(
        v_row.user_id,
        'user',
        'payment',
        CASE v_status WHEN 'paid' THEN 'Withdrawal sent' ELSE 'Withdrawal rejected' END,
        CASE v_status
            WHEN 'paid' THEN '₱' || to_char(v_row.amount_php, 'FM999999990.00')
                || ' was sent to your ' || v_method_label || ' ••' || right(v_row.account_number, 4)
                || '. Reference: ' || v_reference || '.'
            ELSE '₱' || to_char(v_row.amount_php, 'FM999999990.00')
                || ' is back in your On-App Balance. '
                || coalesce(v_notes, 'Check your payout details and try again.')
        END,
        NULL,
        'open_profile',
        jsonb_build_object('withdrawal_id', p_withdrawal_id),
        v_admin_id
    );

    RETURN v_status;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_resolve_wallet_withdrawal(bigint, boolean, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_resolve_wallet_withdrawal(bigint, boolean, text, text) TO authenticated;

COMMIT;
