BEGIN;

-- ---------------------------------------------------------------------------
-- Pessimistic locking hardening across booking, listing, rating, admin, and
-- PayMongo payment workflows.
--
-- Lock hierarchy (acquired in this order whenever multiple tables are locked):
--   1. public.equipment_requests (FOR UPDATE / FOR SHARE)
--   2. public.equipment_listings (FOR UPDATE / FOR SHARE)
--   3. pg_advisory_xact_lock('hulam.equipment_calendar:' || listing_id)
--   4. public.equipment_transactions (FOR UPDATE)
--   5. public.user_accounts (FOR UPDATE)
--
-- Every locked RPC uses a 5-second lock_timeout so competing transactions
-- serialize cleanly without hanging indefinitely.
-- ---------------------------------------------------------------------------

-- 1. Bound lock wait time on existing pessimistically locked RPCs.
ALTER FUNCTION public.advance_equipment_request(bigint, text)
    SET lock_timeout = '5s';

ALTER FUNCTION public.request_equipment_listing(bigint, date, date, text)
    SET lock_timeout = '5s';

ALTER FUNCTION public.add_equipment_block(bigint, date, date)
    SET lock_timeout = '5s';

ALTER FUNCTION public.admin_delete_resident_account(bigint)
    SET lock_timeout = '5s';

-- 2. Booking cancellation: explicitly lock equipment_requests FOR UPDATE.
CREATE OR REPLACE FUNCTION public.cancel_equipment_request(target_request_id bigint)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
SET lock_timeout = '5s'
AS $$
DECLARE
    resident bigint := public.active_resident_id();
    booking public.equipment_requests%ROWTYPE;
BEGIN
    IF resident IS NULL THEN
        RAISE EXCEPTION 'Active resident required' USING ERRCODE = '42501';
    END IF;

    SELECT * INTO booking
    FROM public.equipment_requests
    WHERE request_id = target_request_id
    FOR UPDATE;

    IF NOT FOUND
        OR booking.requester_id IS DISTINCT FROM resident
        OR booking.request_status <> 'pending' THEN
        RAISE EXCEPTION 'Request cannot be cancelled' USING ERRCODE = '42501';
    END IF;

    UPDATE public.equipment_requests
    SET request_status = 'cancelled',
        decided_at = GREATEST(statement_timestamp(), booking.submitted_at)
    WHERE request_id = target_request_id;
END;
$$;

-- 3. Booking decline: lock equipment_requests FOR UPDATE, then equipment_listings FOR SHARE.
CREATE OR REPLACE FUNCTION public.decline_equipment_request(target_request_id bigint)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
SET lock_timeout = '5s'
AS $$
DECLARE
    booking public.equipment_requests%ROWTYPE;
    listing public.equipment_listings%ROWTYPE;
    is_owner boolean;
BEGIN
    SELECT * INTO booking
    FROM public.equipment_requests
    WHERE request_id = target_request_id
    FOR UPDATE;

    IF NOT FOUND OR booking.request_status <> 'pending' THEN
        RAISE EXCEPTION 'Request cannot be declined' USING ERRCODE = '42501';
    END IF;

    SELECT * INTO listing
    FROM public.equipment_listings
    WHERE listing_id = booking.listing_id
    FOR SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Request cannot be declined' USING ERRCODE = '42501';
    END IF;

    SELECT EXISTS (
        SELECT 1
        FROM public.user_accounts AS account
        WHERE account.user_id = listing.owner_id
          AND account.auth_user_id = (SELECT auth.uid())
          AND account.account_status = 'active'
    ) INTO is_owner;

    IF NOT is_owner THEN
        RAISE EXCEPTION 'Request cannot be declined' USING ERRCODE = '42501';
    END IF;

    UPDATE public.equipment_requests
    SET request_status = 'declined',
        decided_at = GREATEST(statement_timestamp(), booking.submitted_at)
    WHERE request_id = target_request_id;
END;
$$;

-- 4. Listing visibility toggle: lock equipment_listings FOR UPDATE so it
--    serializes against FOR SHARE locks in request/approval workflows.
CREATE OR REPLACE FUNCTION public.set_my_listing_status(target_listing bigint, new_status text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
SET lock_timeout = '5s'
AS $$
DECLARE
    resident bigint := public.active_resident_id();
    listing_owner_id bigint;
BEGIN
    IF resident IS NULL THEN
        RAISE EXCEPTION 'Active resident required' USING ERRCODE = '42501';
    END IF;

    IF new_status IS NULL OR new_status NOT IN ('active', 'inactive') THEN
        RAISE EXCEPTION 'Choose active or inactive visibility' USING ERRCODE = '22023';
    END IF;

    SELECT owner_id INTO listing_owner_id
    FROM public.equipment_listings
    WHERE listing_id = target_listing
    FOR UPDATE;

    IF NOT FOUND OR listing_owner_id IS DISTINCT FROM resident THEN
        RAISE EXCEPTION 'Only the listing owner can change visibility' USING ERRCODE = '42501';
    END IF;

    UPDATE public.equipment_listings
    SET listing_status = new_status
    WHERE listing_id = target_listing;
END;
$$;

-- 5. Borrower rating submission: lock booking/listing (FOR SHARE) and
--    equipment_transactions (FOR UPDATE) to serialize duplicate ratings.
CREATE OR REPLACE FUNCTION public.submit_borrower_rating(
    target_request_id bigint,
    target_rating integer,
    target_comment text DEFAULT NULL
)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
SET lock_timeout = '5s'
AS $$
DECLARE
    caller_id bigint := public.active_resident_id();
    booking public.equipment_requests%ROWTYPE;
    listing public.equipment_listings%ROWTYPE;
    handover public.equipment_transactions%ROWTYPE;
    cleaned_comment text := NULLIF(btrim(coalesce(target_comment, '')), '');
    new_rating_id bigint;
BEGIN
    IF caller_id IS NULL THEN
        RAISE EXCEPTION 'Active verified resident account required' USING ERRCODE = '42501';
    END IF;

    IF target_rating IS NULL OR target_rating < 1 OR target_rating > 5 THEN
        RAISE EXCEPTION 'Rating must be between 1 and 5 stars' USING ERRCODE = '22023';
    END IF;

    IF cleaned_comment IS NOT NULL AND char_length(cleaned_comment) > 500 THEN
        RAISE EXCEPTION 'Comment must be 500 characters or fewer' USING ERRCODE = '22023';
    END IF;

    SELECT * INTO STRICT booking
    FROM public.equipment_requests
    WHERE request_id = target_request_id
    FOR SHARE;

    SELECT * INTO STRICT listing
    FROM public.equipment_listings
    WHERE listing_id = booking.listing_id
    FOR SHARE;

    IF listing.owner_id IS DISTINCT FROM caller_id THEN
        RAISE EXCEPTION 'Only the listing owner can rate the borrower' USING ERRCODE = '42501';
    END IF;

    SELECT * INTO STRICT handover
    FROM public.equipment_transactions
    WHERE request_id = target_request_id
    FOR UPDATE;

    IF handover.transaction_status <> 'returned' THEN
        RAISE EXCEPTION 'You can rate the borrower once the item has been returned'
            USING ERRCODE = '22023';
    END IF;

    IF EXISTS (SELECT 1 FROM public.borrower_ratings WHERE request_id = target_request_id) THEN
        RAISE EXCEPTION 'You have already rated the borrower for this booking'
            USING ERRCODE = '23505';
    END IF;

    INSERT INTO public.borrower_ratings (
        request_id,
        borrower_id,
        owner_id,
        rating,
        comment
    )
    VALUES (
        target_request_id,
        booking.requester_id,
        caller_id,
        target_rating::smallint,
        cleaned_comment
    )
    RETURNING rating_id INTO new_rating_id;

    RETURN new_rating_id;
END;
$$;

-- 6. Resident ID submission & admin account/verification RPCs: lock the
--    target user_accounts row FOR UPDATE before mutating state.
CREATE OR REPLACE FUNCTION public.submit_resident_id_document(document_path text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
SET lock_timeout = '5s'
AS $$
DECLARE
    cleaned text := btrim(coalesce(document_path, ''));
    target_user_id bigint;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;
    IF cleaned = '' OR NOT public.owns_resident_id_object(cleaned) THEN
        RAISE EXCEPTION 'Invalid Barangay ID upload path' USING ERRCODE = '22023';
    END IF;

    PERFORM public.activate_confirmed_resident();

    SELECT user_id INTO target_user_id
    FROM public.user_accounts
    WHERE auth_user_id = auth.uid()
      AND account_role = 'resident'
      AND account_status = 'active'
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Active resident profile not found' USING ERRCODE = 'P0002';
    END IF;

    UPDATE public.user_accounts
    SET id_document_path = cleaned,
        verification_status = 'pending',
        verification_notes = NULL,
        verified_at = NULL,
        verified_by = NULL
    WHERE user_id = target_user_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.review_resident_verification(
    target_user_id bigint,
    decision text,
    notes text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
SET lock_timeout = '5s'
AS $$
DECLARE
    reviewer_id bigint;
    cleaned_notes text := nullif(btrim(coalesce(notes, '')), '');
BEGIN
    SELECT user_id INTO reviewer_id
    FROM public.user_accounts
    WHERE auth_user_id = (SELECT auth.uid())
      AND account_role = 'administrator'
      AND account_status = 'active';

    IF reviewer_id IS NULL THEN
        RAISE EXCEPTION 'System administrator access required' USING ERRCODE = '42501';
    END IF;

    IF decision NOT IN ('verified', 'rejected') THEN
        RAISE EXCEPTION 'Decision must be verified or rejected' USING ERRCODE = '22023';
    END IF;

    IF decision = 'rejected' AND cleaned_notes IS NULL THEN
        RAISE EXCEPTION 'A rejection reason is required' USING ERRCODE = '22023';
    END IF;

    PERFORM 1
    FROM public.user_accounts
    WHERE user_id = target_user_id
      AND account_role IN ('resident', 'web_admin')
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Resident account not found' USING ERRCODE = 'P0002';
    END IF;

    UPDATE public.user_accounts
    SET verification_status = decision,
        verification_notes = cleaned_notes,
        verified_at = CASE WHEN decision = 'verified' THEN CURRENT_TIMESTAMP ELSE NULL END,
        verified_by = reviewer_id
    WHERE user_id = target_user_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.set_resident_account_status(target_user_id bigint, new_status text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
SET lock_timeout = '5s'
AS $$
BEGIN
    IF NOT public.is_active_hulam_administrator() THEN
        RAISE EXCEPTION 'Administrator access required' USING ERRCODE = '42501';
    END IF;

    PERFORM 1
    FROM public.user_accounts
    WHERE user_id = target_user_id
      AND account_role = 'resident'
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Resident account not found' USING ERRCODE = 'P0002';
    END IF;

    UPDATE public.user_accounts
    SET account_status = new_status
    WHERE user_id = target_user_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.set_resident_web_admin_role(target_user_id bigint, make_web_admin boolean)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
SET lock_timeout = '5s'
AS $$
BEGIN
    IF NOT public.is_active_hulam_administrator() THEN
        RAISE EXCEPTION 'System administrator access required' USING ERRCODE = '42501';
    END IF;

    PERFORM 1
    FROM public.user_accounts
    WHERE user_id = target_user_id
      AND account_role IN ('resident', 'web_admin')
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Target account not found or cannot be modified' USING ERRCODE = 'P0002';
    END IF;

    UPDATE public.user_accounts
    SET account_role = CASE WHEN make_web_admin THEN 'web_admin' ELSE 'resident' END
    WHERE user_id = target_user_id;
END;
$$;

-- 7. PayMongo checkout claim & webhook settlement RPCs (service-role only).
--    Tracks when a checkout creation claim was acquired so crashed Edge
--    Function invocations never leave a transaction stuck in 'pending'.
ALTER TABLE public.equipment_transactions
    ADD COLUMN IF NOT EXISTS paymongo_checkout_claimed_at timestamptz;

CREATE OR REPLACE FUNCTION public.claim_paymongo_checkout(
    p_request_id bigint,
    p_requester_id bigint
)
RETURNS TABLE (
    claim_status text,
    transaction_id bigint,
    request_type text,
    item_name text,
    agreed_rental_fee numeric(12, 2),
    deposit_amount numeric(10, 2),
    service_fee numeric(10, 2),
    paymongo_checkout_id text,
    paymongo_checkout_url text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
SET lock_timeout = '5s'
AS $$
DECLARE
    booking public.equipment_requests%ROWTYPE;
    listing public.equipment_listings%ROWTYPE;
    tx public.equipment_transactions%ROWTYPE;
BEGIN
    SELECT * INTO booking
    FROM public.equipment_requests
    WHERE request_id = p_request_id
    FOR SHARE;

    IF NOT FOUND THEN
        RETURN QUERY SELECT 'not_found'::text, NULL::bigint, NULL::text, NULL::text,
            NULL::numeric(12, 2), NULL::numeric(10, 2), NULL::numeric(10, 2),
            NULL::text, NULL::text;
        RETURN;
    END IF;

    IF booking.requester_id IS DISTINCT FROM p_requester_id THEN
        RETURN QUERY SELECT 'forbidden'::text, NULL::bigint, NULL::text, NULL::text,
            NULL::numeric(12, 2), NULL::numeric(10, 2), NULL::numeric(10, 2),
            NULL::text, NULL::text;
        RETURN;
    END IF;

    IF booking.request_type NOT IN ('rent', 'borrow') OR booking.request_status <> 'approved' THEN
        RETURN QUERY SELECT 'not_approved'::text, NULL::bigint, booking.request_type, NULL::text,
            NULL::numeric(12, 2), NULL::numeric(10, 2), NULL::numeric(10, 2),
            NULL::text, NULL::text;
        RETURN;
    END IF;

    SELECT * INTO listing
    FROM public.equipment_listings
    WHERE listing_id = booking.listing_id
    FOR SHARE;

    SELECT * INTO tx
    FROM public.equipment_transactions AS t
    WHERE t.request_id = p_request_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN QUERY SELECT 'tx_not_found'::text, NULL::bigint, booking.request_type, listing.item_name,
            NULL::numeric(12, 2), NULL::numeric(10, 2), NULL::numeric(10, 2),
            NULL::text, NULL::text;
        RETURN;
    END IF;

    IF tx.payment_status = 'paid' THEN
        RETURN QUERY SELECT 'already_paid'::text, tx.transaction_id, booking.request_type, listing.item_name,
            tx.agreed_rental_fee, tx.deposit_amount, tx.service_fee,
            tx.paymongo_checkout_id, tx.paymongo_checkout_url;
        RETURN;
    END IF;

    -- Reuse an existing active checkout URL instead of creating a duplicate session.
    IF tx.payment_status = 'pending'
        AND tx.paymongo_checkout_id IS NOT NULL
        AND tx.paymongo_checkout_url IS NOT NULL THEN
        RETURN QUERY SELECT 'reuse_existing'::text, tx.transaction_id, booking.request_type, listing.item_name,
            tx.agreed_rental_fee, tx.deposit_amount, tx.service_fee,
            tx.paymongo_checkout_id, tx.paymongo_checkout_url;
        RETURN;
    END IF;

    -- Another request is currently creating a PayMongo checkout session (within 60s window).
    IF tx.payment_status = 'pending'
        AND tx.paymongo_checkout_id IS NULL
        AND tx.paymongo_checkout_claimed_at IS NOT NULL
        AND tx.paymongo_checkout_claimed_at > CURRENT_TIMESTAMP - interval '60 seconds' THEN
        RETURN QUERY SELECT 'in_progress'::text, tx.transaction_id, booking.request_type, listing.item_name,
            tx.agreed_rental_fee, tx.deposit_amount, tx.service_fee,
            NULL::text, NULL::text;
        RETURN;
    END IF;

    UPDATE public.equipment_transactions AS t
    SET payment_method = 'paymongo',
        payment_status = 'pending',
        paymongo_checkout_id = NULL,
        paymongo_checkout_url = NULL,
        paymongo_checkout_claimed_at = CURRENT_TIMESTAMP
    WHERE t.transaction_id = tx.transaction_id;

    RETURN QUERY SELECT 'claimed'::text, tx.transaction_id, booking.request_type, listing.item_name,
        tx.agreed_rental_fee, tx.deposit_amount, tx.service_fee,
        NULL::text, NULL::text;
END;
$$;

CREATE OR REPLACE FUNCTION public.finalize_paymongo_checkout(
    p_transaction_id bigint,
    p_checkout_id text,
    p_checkout_url text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
SET lock_timeout = '5s'
AS $$
DECLARE
    tx public.equipment_transactions%ROWTYPE;
BEGIN
    SELECT * INTO STRICT tx
    FROM public.equipment_transactions
    WHERE transaction_id = p_transaction_id
    FOR UPDATE;

    UPDATE public.equipment_transactions
    SET payment_method = 'paymongo',
        payment_status = CASE WHEN tx.payment_status = 'paid' THEN 'paid' ELSE 'pending' END,
        paymongo_checkout_id = p_checkout_id,
        paymongo_checkout_url = p_checkout_url
    WHERE transaction_id = p_transaction_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.release_paymongo_checkout_claim(
    p_transaction_id bigint
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
SET lock_timeout = '5s'
AS $$
DECLARE
    tx public.equipment_transactions%ROWTYPE;
BEGIN
    SELECT * INTO tx
    FROM public.equipment_transactions
    WHERE transaction_id = p_transaction_id
    FOR UPDATE;

    IF FOUND AND tx.payment_status = 'pending' AND tx.paymongo_checkout_id IS NULL THEN
        UPDATE public.equipment_transactions
        SET payment_status = 'unpaid',
            paymongo_checkout_claimed_at = NULL
        WHERE transaction_id = p_transaction_id;
    END IF;
END;
$$;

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
    tx public.equipment_transactions%ROWTYPE;
    v_has_tx boolean := false;
    v_event_id bigint;
    v_amount integer := GREATEST(coalesce(p_amount_centavos, 0), 0);
BEGIN
    IF v_tx_id IS NULL AND nullif(btrim(coalesce(p_checkout_id, '')), '') IS NOT NULL THEN
        SELECT t.transaction_id INTO v_tx_id
        FROM public.equipment_transactions AS t
        WHERE t.paymongo_checkout_id = p_checkout_id;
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
        CASE WHEN p_event_type = 'checkout_session.payment.paid' THEN 'paid' ELSE 'received' END
    )
    ON CONFLICT (external_event_id) DO NOTHING
    RETURNING event_id INTO v_event_id;

    IF v_event_id IS NULL THEN
        RETURN QUERY SELECT true, v_tx_id, false;
        RETURN;
    END IF;

    IF p_event_type = 'checkout_session.payment.paid' AND v_has_tx THEN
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

-- Restrict service-role-only PayMongo RPCs from public/anon/authenticated callers.
REVOKE ALL ON FUNCTION
    public.claim_paymongo_checkout(bigint, bigint),
    public.finalize_paymongo_checkout(bigint, text, text),
    public.release_paymongo_checkout_claim(bigint),
    public.record_paymongo_payment_webhook(text, text, bigint, text, integer)
FROM PUBLIC, anon, authenticated;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN
        GRANT EXECUTE ON FUNCTION
            public.claim_paymongo_checkout(bigint, bigint),
            public.finalize_paymongo_checkout(bigint, text, text),
            public.release_paymongo_checkout_claim(bigint),
            public.record_paymongo_payment_webhook(text, text, bigint, text, integer)
        TO service_role;
    END IF;
END;
$$;

COMMIT;
