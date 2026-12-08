-- Hardens PayMongo webhook settlement and account-deletion resolution:
-- 1. record_paymongo_payment_webhook verifies checkout_id alignment and checks
--    that paid amount_centavos covers the expected deposit + rental + service
--    fee total before settling equipment_transactions.
-- 2. admin_resolve_account_deletion_request refuses approval while the resident
--    is a borrower or owner on any currently released (unreturned) booking.

BEGIN;

CREATE OR REPLACE FUNCTION public.record_paymongo_payment_webhook(
    p_external_event_id text,
    p_event_type text,
    p_transaction_id bigint DEFAULT NULL,
    p_checkout_id text DEFAULT NULL,
    p_amount_centavos integer DEFAULT 0
)
RETURNS TABLE (
    duplicate boolean,
    resolved_transaction_id bigint,
    updated boolean
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
SET lock_timeout = '5s'
AS $$
DECLARE
    v_tx_id bigint := CASE WHEN p_transaction_id IS NOT NULL AND p_transaction_id > 0 THEN p_transaction_id ELSE NULL END;
    v_checkout_id text := nullif(btrim(coalesce(p_checkout_id, '')), '');
    tx public.equipment_transactions%ROWTYPE;
    v_has_tx boolean := false;
    v_event_id bigint;
    v_amount integer := GREATEST(coalesce(p_amount_centavos, 0), 0);
    v_expected_centavos integer := 0;
    v_event_status text := 'received';
    v_should_settle boolean := false;
BEGIN
    IF v_tx_id IS NULL AND v_checkout_id IS NOT NULL THEN
        SELECT t.transaction_id INTO v_tx_id
        FROM public.equipment_transactions AS t
        WHERE t.paymongo_checkout_id = v_checkout_id;
    END IF;

    IF v_tx_id IS NOT NULL THEN
        SELECT * INTO tx
        FROM public.equipment_transactions AS t
        WHERE t.transaction_id = v_tx_id
        FOR UPDATE;
        v_has_tx := FOUND;
        IF NOT v_has_tx THEN
            v_tx_id := NULL;
        END IF;
    END IF;

    IF p_event_type = 'checkout_session.payment.paid' THEN
        IF NOT v_has_tx THEN
            v_event_status := 'unmatched';
        ELSIF tx.paymongo_checkout_id IS NOT NULL
            AND v_checkout_id IS NOT NULL
            AND tx.paymongo_checkout_id <> v_checkout_id THEN
            v_event_status := 'checkout_mismatch';
        ELSE
            v_expected_centavos :=
                round(coalesce(tx.deposit_amount, 100.00) * 100)::integer
                + CASE
                    WHEN tx.request_type = 'rent'
                        THEN round(coalesce(tx.agreed_rental_fee, 0) * 100)::integer
                           + round(coalesce(tx.service_fee, 0) * 100)::integer
                    ELSE 0
                END;

            IF v_expected_centavos > 0 AND v_amount < v_expected_centavos THEN
                v_event_status := 'amount_mismatch';
            ELSE
                v_event_status := 'paid';
                v_should_settle := true;
            END IF;
        END IF;
    END IF;

    INSERT INTO public.payment_events (
        transaction_id,
        provider,
        external_event_id,
        event_type,
        amount_centavos,
        status
    )
    VALUES (
        v_tx_id,
        'paymongo',
        p_external_event_id,
        p_event_type,
        v_amount,
        v_event_status
    )
    ON CONFLICT (external_event_id) DO NOTHING
    RETURNING event_id INTO v_event_id;

    IF v_event_id IS NULL THEN
        RETURN QUERY SELECT true, v_tx_id, false;
        RETURN;
    END IF;

    IF v_should_settle AND v_has_tx THEN
        UPDATE public.equipment_transactions
        SET payment_status = 'paid',
            paid_at = coalesce(paid_at, CURRENT_TIMESTAMP),
            deposit_confirmed_at = coalesce(deposit_confirmed_at, CURRENT_TIMESTAMP)
        WHERE transaction_id = tx.transaction_id;

        RETURN QUERY SELECT false, tx.transaction_id, true;
        RETURN;
    END IF;

    RETURN QUERY SELECT false, v_tx_id, false;
END;
$$;

REVOKE ALL ON FUNCTION public.record_paymongo_payment_webhook(text, text, bigint, text, integer)
    FROM PUBLIC, anon, authenticated;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN
        GRANT EXECUTE ON FUNCTION public.record_paymongo_payment_webhook(text, text, bigint, text, integer)
            TO service_role;
    END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_resolve_account_deletion_request(
    p_request_id bigint,
    p_approve boolean,
    p_notes text DEFAULT NULL
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, auth, pg_temp
SET lock_timeout = '5s'
AS $$
DECLARE
    v_admin_id bigint;
    v_user_id bigint;
    v_auth_user_id uuid;
    v_status text;
    v_notes text := NULLIF(left(btrim(coalesce(p_notes, '')), 500), '');
    v_has_history boolean;
BEGIN
    IF NOT public.is_active_hulam_administrator() THEN
        RAISE EXCEPTION 'Administrator access required' USING ERRCODE = '42501';
    END IF;

    SELECT user_id INTO v_admin_id
    FROM public.user_accounts WHERE auth_user_id = auth.uid();

    SELECT r.user_id INTO v_user_id
    FROM public.account_deletion_requests r
    WHERE r.request_id = p_request_id AND r.status = 'pending'
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Open deletion request not found' USING ERRCODE = 'P0002';
    END IF;

    IF NOT coalesce(p_approve, false) THEN
        v_status := 'declined';
    ELSE
        SELECT ua.auth_user_id INTO v_auth_user_id
        FROM public.user_accounts ua
        WHERE ua.user_id = v_user_id
        FOR UPDATE;

        IF EXISTS (
            SELECT 1
            FROM public.equipment_transactions et
            JOIN public.equipment_requests er ON er.request_id = et.request_id
            JOIN public.equipment_listings el ON el.listing_id = er.listing_id
            WHERE et.transaction_status = 'released'
              AND (er.requester_id = v_user_id OR el.owner_id = v_user_id)
        ) THEN
            RAISE EXCEPTION 'Cannot approve deletion while equipment is currently out on a booking'
                USING ERRCODE = '22023';
        END IF;

        v_has_history :=
            EXISTS (SELECT 1 FROM public.equipment_listings WHERE owner_id = v_user_id)
            OR EXISTS (SELECT 1 FROM public.equipment_requests WHERE requester_id = v_user_id)
            OR EXISTS (SELECT 1 FROM public.listing_reviews WHERE administrator_id = v_user_id);

        IF v_has_history THEN
            UPDATE public.user_accounts
            SET account_status = 'inactive'
            WHERE user_id = v_user_id;
            v_status := 'deactivated';
        ELSE
            v_status := 'deleted';
        END IF;
    END IF;

    UPDATE public.account_deletion_requests
    SET status = v_status,
        admin_notes = v_notes,
        resolved_at = CURRENT_TIMESTAMP,
        resolved_by = v_admin_id
    WHERE request_id = p_request_id;

    IF v_status = 'deleted' THEN
        DELETE FROM public.user_accounts WHERE user_id = v_user_id;
        IF v_auth_user_id IS NOT NULL THEN
            DELETE FROM auth.users WHERE id = v_auth_user_id;
        END IF;
    ELSIF v_status = 'declined' THEN
        PERFORM public.enqueue_notification(
            v_user_id,
            'user',
            'system',
            'Account deletion request declined',
            coalesce(v_notes, 'Contact the barangay for details.'),
            NULL,
            'open_profile',
            jsonb_build_object('request_id', p_request_id),
            v_admin_id
        );
    END IF;

    RETURN v_status;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_resolve_account_deletion_request(bigint, boolean, text)
    FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_resolve_account_deletion_request(bigint, boolean, text)
    TO authenticated;

COMMIT;
