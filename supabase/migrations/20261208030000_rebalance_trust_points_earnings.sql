-- Rebalance Trust Points earnings to a tighter schedule while keeping EXP
-- and Level thresholds unchanged.
-- New Trust Points schedule:
--   id_verified (one-time):            +50 EXP, +5 pts
--   first_borrow (one-time):           +100 EXP, +5 pts
--   first_listing (one-time):          +100 EXP, +10 pts
--   listing_bonus (per listing):       +20 EXP, +2 pts
--   on_time_return_milestone (1-time): +150 EXP, +15 pts
--   on_time_return (per return):       +40 EXP, +5 pts
--   completed_lend (per lend):         +25 EXP, +5 pts

BEGIN;

CREATE OR REPLACE FUNCTION public.award_resident_xp_and_points(
    p_user_id bigint,
    p_xp_delta integer,
    p_points_delta integer,
    p_reason text,
    p_reference_key text DEFAULT NULL,
    p_request_id bigint DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
BEGIN
    IF p_user_id IS NULL OR (coalesce(p_xp_delta, 0) <= 0 AND coalesce(p_points_delta, 0) <= 0) THEN
        RETURN;
    END IF;

    PERFORM public.ensure_resident_wallet(p_user_id);

    IF p_reference_key IS NOT NULL THEN
        INSERT INTO public.trust_point_transactions (
            user_id, xp_delta, points_delta, reason, reference_key, request_id
        )
        VALUES (
            p_user_id, greatest(coalesce(p_xp_delta, 0), 0), greatest(coalesce(p_points_delta, 0), 0),
            p_reason, p_reference_key, p_request_id
        )
        ON CONFLICT (reference_key) DO NOTHING;

        IF NOT FOUND THEN
            RETURN;
        END IF;
    ELSE
        INSERT INTO public.trust_point_transactions (
            user_id, xp_delta, points_delta, reason, request_id
        )
        VALUES (
            p_user_id, greatest(coalesce(p_xp_delta, 0), 0), greatest(coalesce(p_points_delta, 0), 0),
            p_reason, p_request_id
        );
    END IF;

    UPDATE public.resident_wallets
    SET xp = xp + greatest(coalesce(p_xp_delta, 0), 0),
        trust_points = trust_points + greatest(coalesce(p_points_delta, 0), 0),
        updated_at = CURRENT_TIMESTAMP
    WHERE user_id = p_user_id;
END;
$$;

REVOKE ALL ON FUNCTION public.award_resident_xp_and_points(bigint, integer, integer, text, text, bigint)
    FROM PUBLIC, anon, authenticated;

-- Update 5-arg legacy overload to delegate cleanly with equal defaults if ever called.
CREATE OR REPLACE FUNCTION public.award_resident_xp_and_points(
    p_user_id bigint,
    p_delta integer,
    p_reason text,
    p_reference_key text DEFAULT NULL,
    p_request_id bigint DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
BEGIN
    PERFORM public.award_resident_xp_and_points(
        p_user_id, p_delta, p_delta, p_reason, p_reference_key, p_request_id
    );
END;
$$;

REVOKE ALL ON FUNCTION public.award_resident_xp_and_points(bigint, integer, text, text, bigint)
    FROM PUBLIC, anon, authenticated;

-- Update create_equipment_listing to award (+100 EXP, +10 pts) and (+20 EXP, +2 pts).
DROP FUNCTION IF EXISTS public.create_equipment_listing(text, text, text, numeric, bigint, text, numeric, double precision, double precision);
CREATE FUNCTION public.create_equipment_listing(
    equipment_name text,
    equipment_description text,
    offer text,
    daily_rate numeric,
    target_category_id bigint DEFAULT NULL,
    target_pickup_location text DEFAULT NULL,
    target_deposit_amount numeric DEFAULT 100.00,
    target_pickup_lat double precision DEFAULT NULL,
    target_pickup_lng double precision DEFAULT NULL
)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
SET lock_timeout = '5s'
AS $$
DECLARE
    resident bigint := public.active_resident_id();
    result bigint;
    cleaned_location text := NULLIF(btrim(coalesce(target_pickup_location, '')), '');
    resolved_deposit numeric(10, 2) := round(coalesce(target_deposit_amount, 100.00), 2);
    resident_xp integer := 0;
BEGIN
    IF resident IS NULL THEN
        RAISE EXCEPTION 'Active resident required' USING ERRCODE = '42501';
    END IF;

    IF offer IN ('rent', 'both') THEN
        PERFORM public.ensure_resident_wallet(resident);
        SELECT xp INTO resident_xp FROM public.resident_wallets WHERE user_id = resident;
        IF coalesce(resident_xp, 0) < 150 THEN
            RAISE EXCEPTION 'Reach Level 2 (150 EXP) to publish paid rentals. Publish a free borrow listing or complete a borrow first.'
                USING ERRCODE = '42501';
        END IF;
    END IF;

    IF resolved_deposit < 100.00 THEN
        RAISE EXCEPTION 'Refundable deposit must be at least ₱100 for PayMongo GCash'
            USING ERRCODE = '22023';
    END IF;

    IF (target_pickup_lat IS NULL) <> (target_pickup_lng IS NULL) THEN
        RAISE EXCEPTION 'Pickup latitude and longitude must both be provided'
            USING ERRCODE = '22023';
    END IF;

    IF target_pickup_lat IS NOT NULL AND NOT (target_pickup_lat >= -90 AND target_pickup_lat <= 90) THEN
        RAISE EXCEPTION 'Pickup latitude must be between -90 and 90'
            USING ERRCODE = '22023';
    END IF;

    IF target_pickup_lng IS NOT NULL AND NOT (target_pickup_lng >= -180 AND target_pickup_lng <= 180) THEN
        RAISE EXCEPTION 'Pickup longitude must be between -180 and 180'
            USING ERRCODE = '22023';
    END IF;

    INSERT INTO public.equipment_listings (
        owner_id,
        category_id,
        item_name,
        description,
        offer_type,
        rental_rate,
        rate_unit,
        pickup_location,
        deposit_amount,
        pickup_lat,
        pickup_lng
    )
    VALUES (
        resident,
        target_category_id,
        btrim(equipment_name),
        btrim(equipment_description),
        offer,
        CASE WHEN offer <> 'borrow' THEN daily_rate END,
        CASE WHEN offer <> 'borrow' THEN 'day' END,
        cleaned_location,
        resolved_deposit,
        target_pickup_lat,
        target_pickup_lng
    )
    RETURNING listing_id INTO result;

    PERFORM public.award_resident_xp_and_points(
        resident, 100, 10, 'first_listing', 'first_listing:' || resident::text
    );
    PERFORM public.award_resident_xp_and_points(
        resident, 20, 2, 'listing_bonus', 'listing_created:' || result::text
    );

    RETURN result;
END;
$$;

REVOKE ALL ON FUNCTION public.create_equipment_listing(text, text, text, numeric, bigint, text, numeric, double precision, double precision) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_equipment_listing(text, text, text, numeric, bigint, text, numeric, double precision, double precision) TO authenticated;

-- Update request_equipment_listing to award (+100 EXP, +5 pts).
CREATE OR REPLACE FUNCTION public.request_equipment_listing(
    target_listing bigint,
    start_on date,
    end_on date,
    mode text
)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
SET lock_timeout = '5s'
AS $$
DECLARE
    resident bigint := public.active_resident_id();
    request bigint;
BEGIN
    IF resident IS NULL THEN
        RAISE EXCEPTION 'An active resident profile is required' USING ERRCODE = '42501';
    END IF;
    IF mode IS NULL OR mode NOT IN ('borrow', 'rent') THEN
        RAISE EXCEPTION 'Choose borrowing or rental';
    END IF;
    IF start_on IS NULL OR end_on IS NULL OR NOT isfinite(start_on) OR NOT isfinite(end_on) OR start_on > end_on THEN
        RAISE EXCEPTION 'Choose a valid date range' USING ERRCODE = '22023';
    END IF;

    PERFORM 1 FROM public.equipment_listings
    WHERE listing_id = target_listing AND owner_id <> resident
      AND listing_status = 'active' AND offer_type IN (mode, 'both')
    FOR SHARE;
    IF NOT FOUND OR NOT public.borrow_listing_is_reviewed(target_listing) THEN
        RAISE EXCEPTION 'This listing is no longer available' USING ERRCODE = 'P0001';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended('hulam.equipment_calendar:' || target_listing::text, 0));

    SELECT request_id INTO request FROM public.equipment_requests
    WHERE listing_id = target_listing AND requester_id = resident AND request_type = mode
      AND requested_start_date = start_on AND requested_end_date = end_on AND request_status = 'pending'
    ORDER BY request_id LIMIT 1;
    IF FOUND THEN RETURN request; END IF;

    IF EXISTS (
        SELECT 1 FROM public.equipment_calendar WHERE listing_id = target_listing
          AND occupied_dates && daterange(start_on, end_on, '[]')
    ) THEN
        RAISE EXCEPTION 'This item is unavailable on those dates' USING ERRCODE = 'P0001';
    END IF;

    INSERT INTO public.equipment_requests (
        listing_id, requester_id, request_type, requested_start_date, requested_end_date
    ) VALUES (target_listing, resident, mode, start_on, end_on)
    RETURNING request_id INTO request;

    PERFORM public.award_resident_xp_and_points(
        resident, 100, 5, 'first_borrow', 'first_borrow:' || resident::text, request
    );

    RETURN request;
END;
$$;

-- Update review_resident_verification to award (+50 EXP, +5 pts).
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
    reviewer_role text;
    target_role text;
    target_status text;
    cleaned_notes text := nullif(btrim(coalesce(notes, '')), '');
BEGIN
    SELECT user_id, account_role
    INTO reviewer_id, reviewer_role
    FROM public.user_accounts
    WHERE auth_user_id = (SELECT auth.uid())
      AND account_role IN ('administrator', 'web_admin')
      AND account_status = 'active';

    IF reviewer_id IS NULL THEN
        RAISE EXCEPTION 'Moderator or administrator access required' USING ERRCODE = '42501';
    END IF;

    IF decision NOT IN ('verified', 'rejected') THEN
        RAISE EXCEPTION 'Decision must be verified or rejected' USING ERRCODE = '22023';
    END IF;

    IF decision = 'rejected' AND cleaned_notes IS NULL THEN
        RAISE EXCEPTION 'A rejection reason is required' USING ERRCODE = '22023';
    END IF;

    SELECT account_role, verification_status
    INTO target_role, target_status
    FROM public.user_accounts
    WHERE user_id = target_user_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Resident account not found' USING ERRCODE = 'P0002';
    END IF;

    IF reviewer_role = 'web_admin' THEN
        IF target_role <> 'resident' THEN
            RAISE EXCEPTION 'Moderators can only review resident accounts' USING ERRCODE = '42501';
        END IF;
        IF target_status = 'verified' THEN
            RAISE EXCEPTION 'Only system administrators can revoke an already-verified resident' USING ERRCODE = '42501';
        END IF;
    ELSIF target_role NOT IN ('resident', 'web_admin') THEN
        RAISE EXCEPTION 'Resident account not found' USING ERRCODE = 'P0002';
    END IF;

    UPDATE public.user_accounts
    SET verification_status = decision,
        verification_notes = cleaned_notes,
        verified_at = CASE WHEN decision = 'verified' THEN CURRENT_TIMESTAMP ELSE NULL END,
        verified_by = reviewer_id
    WHERE user_id = target_user_id;

    IF decision = 'verified' THEN
        PERFORM public.award_resident_xp_and_points(
            target_user_id, 50, 5, 'id_verified', 'id_verified:' || target_user_id::text
        );
    END IF;
END;
$$;

-- Update confirm_equipment_return to award (+150 EXP, +15 pts), (+40 EXP, +5 pts), (+25 EXP, +5 pts).
CREATE OR REPLACE FUNCTION public.confirm_equipment_return(
    target_request_id bigint,
    proof_photo_path text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
SET lock_timeout = '5s'
AS $$
DECLARE
    resident bigint := public.active_resident_id();
    booking public.equipment_requests%ROWTYPE;
    listing public.equipment_listings%ROWTYPE;
    handover public.equipment_transactions%ROWTYPE;
    local_today date := (CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Manila')::date;
    cleaned_photo text := NULLIF(btrim(coalesce(proof_photo_path, '')), '');
    first_wallet_id bigint;
    second_wallet_id bigint;
BEGIN
    IF resident IS NULL THEN
        RAISE EXCEPTION 'Active verified resident required' USING ERRCODE = '42501';
    END IF;

    IF cleaned_photo IS NOT NULL AND cleaned_photo NOT LIKE (target_request_id::text || '/lender\_%') ESCAPE '\' THEN
        RAISE EXCEPTION 'Invalid lender return proof photo path' USING ERRCODE = '22023';
    END IF;

    SELECT * INTO STRICT booking
    FROM public.equipment_requests
    WHERE request_id = target_request_id
    FOR UPDATE;

    SELECT * INTO STRICT listing
    FROM public.equipment_listings
    WHERE listing_id = booking.listing_id
    FOR SHARE;

    IF listing.owner_id IS DISTINCT FROM resident THEN
        RAISE EXCEPTION 'Only the lender can confirm that the item is returned' USING ERRCODE = '42501';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended('hulam.equipment_calendar:' || listing.listing_id::text, 0));

    SELECT * INTO STRICT handover
    FROM public.equipment_transactions
    WHERE request_id = target_request_id
    FOR UPDATE;

    IF handover.transaction_status = 'returned' THEN
        RETURN;
    END IF;

    IF handover.transaction_status <> 'released' THEN
        RAISE EXCEPTION 'Release the equipment before recording its return' USING ERRCODE = '22023';
    END IF;

    PERFORM public.ensure_resident_wallet(booking.requester_id);
    PERFORM public.ensure_resident_wallet(listing.owner_id);
    first_wallet_id := least(booking.requester_id, listing.owner_id);
    second_wallet_id := greatest(booking.requester_id, listing.owner_id);

    PERFORM 1 FROM public.resident_wallets WHERE user_id = first_wallet_id FOR UPDATE;
    IF second_wallet_id <> first_wallet_id THEN
        PERFORM 1 FROM public.resident_wallets WHERE user_id = second_wallet_id FOR UPDATE;
    END IF;

    UPDATE public.equipment_transactions
    SET transaction_status = 'returned',
        returned_at = CURRENT_TIMESTAMP,
        lender_return_photo_path = COALESCE(cleaned_photo, lender_return_photo_path)
    WHERE request_id = target_request_id;

    UPDATE public.equipment_calendar
    SET occupied_dates = daterange(
        booking.requested_start_date,
        least(local_today, booking.requested_end_date),
        '[]'
    )
    WHERE request_id = target_request_id;

    IF handover.request_type = 'rent'
       AND coalesce(handover.agreed_rental_fee, 0) > 0
       AND handover.deposit_confirmed_at IS NOT NULL THEN
        UPDATE public.resident_wallets
        SET balance_php = balance_php + handover.agreed_rental_fee,
            updated_at = CURRENT_TIMESTAMP
        WHERE user_id = listing.owner_id;

        INSERT INTO public.wallet_transactions (
            user_id, amount_php, entry_type, description, request_id
        )
        VALUES (
            listing.owner_id,
            handover.agreed_rental_fee,
            'rental_earning',
            'Rental earning for ' || listing.item_name || ' (#' || target_request_id::text || ')',
            target_request_id
        );
    END IF;

    IF handover.deposit_is_refundable
       AND coalesce(handover.deposit_amount, 0) > 0
       AND handover.deposit_confirmed_at IS NOT NULL THEN
        UPDATE public.resident_wallets
        SET balance_php = balance_php + handover.deposit_amount,
            updated_at = CURRENT_TIMESTAMP
        WHERE user_id = booking.requester_id;

        INSERT INTO public.wallet_transactions (
            user_id, amount_php, entry_type, description, request_id
        )
        VALUES (
            booking.requester_id,
            handover.deposit_amount,
            'deposit_refund',
            'Refundable deposit returned for ' || listing.item_name || ' (#' || target_request_id::text || ')',
            target_request_id
        );
    END IF;

    IF CURRENT_TIMESTAMP <= handover.return_due_at THEN
        PERFORM public.award_resident_xp_and_points(
            booking.requester_id,
            150,
            15,
            'on_time_return_milestone',
            'first_on_time_return:' || booking.requester_id::text,
            target_request_id
        );
        PERFORM public.award_resident_xp_and_points(
            booking.requester_id,
            40,
            5,
            'on_time_return',
            'on_time_return:' || target_request_id::text,
            target_request_id
        );
    END IF;

    PERFORM public.award_resident_xp_and_points(
        listing.owner_id,
        25,
        5,
        'completed_lend',
        'completed_lend:' || target_request_id::text,
        target_request_id
    );
END;
$$;

-- Update activity descriptions to reflect the rebalanced Trust Points schedule.
CREATE OR REPLACE FUNCTION public.get_my_wallet_activity(p_limit integer DEFAULT 30)
RETURNS TABLE (
    kind text,
    amount_label text,
    description text,
    created_at timestamptz,
    request_id bigint
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    resident bigint;
    bounded_limit integer := greatest(1, least(coalesce(p_limit, 30), 100));
BEGIN
    SELECT ua.user_id INTO resident
    FROM public.user_accounts AS ua
    WHERE ua.auth_user_id = (SELECT auth.uid())
      AND ua.account_role = 'resident'
      AND ua.account_status = 'active'
    LIMIT 1;

    IF resident IS NULL THEN
        RETURN;
    END IF;

    RETURN QUERY
    SELECT
        combined.kind,
        combined.amount_label,
        combined.description,
        combined.created_at,
        combined.request_id
    FROM (
        SELECT
            'wallet'::text AS kind,
            CASE
                WHEN wt.amount_php >= 0 THEN '+₱' || to_char(wt.amount_php, 'FM999999990.00')
                ELSE '-₱' || to_char(abs(wt.amount_php), 'FM999999990.00')
            END AS amount_label,
            wt.description,
            wt.created_at,
            wt.request_id
        FROM public.wallet_transactions AS wt
        WHERE wt.user_id = resident

        UNION ALL

        SELECT
            'points'::text AS kind,
            CASE
                WHEN pt.points_delta >= 0 THEN '+' || pt.points_delta::text || ' pts'
                ELSE pt.points_delta::text || ' pts'
            END AS amount_label,
            CASE pt.reason
                WHEN 'id_verified' THEN 'Barangay ID verified (+50 EXP · +5 pts)'
                WHEN 'first_listing' THEN 'First listing milestone (+100 EXP · +10 pts)'
                WHEN 'listing_bonus' THEN 'Published a listing (+20 EXP · +2 pts)'
                WHEN 'first_borrow' THEN 'First borrow milestone (+100 EXP · +5 pts)'
                WHEN 'on_time_return_milestone' THEN 'First on-time return milestone (+150 EXP · +15 pts)'
                WHEN 'on_time_return' THEN 'On-time return (+40 EXP · +5 pts)'
                WHEN 'completed_lend' THEN 'Completed lend (+25 EXP · +5 pts)'
                WHEN 'deposit_spent' THEN 'Non-refundable deposit paid with Trust Points'
                ELSE pt.reason
            END AS description,
            pt.created_at,
            pt.request_id
        FROM public.trust_point_transactions AS pt
        WHERE pt.user_id = resident
    ) AS combined
    ORDER BY combined.created_at DESC
    LIMIT bounded_limit;
END;
$$;

-- Rebalance existing trust_point_transactions rows and resident_wallets.trust_points
-- while keeping resident_wallets.xp and balance_php unchanged.
UPDATE public.trust_point_transactions
SET points_delta = CASE reason
    WHEN 'id_verified' THEN 5
    WHEN 'first_borrow' THEN 5
    WHEN 'first_listing' THEN 10
    WHEN 'listing_bonus' THEN 2
    WHEN 'on_time_return_milestone' THEN 15
    WHEN 'on_time_return' THEN 5
    WHEN 'completed_lend' THEN 5
    ELSE points_delta
END
WHERE reason IN (
    'id_verified',
    'first_borrow',
    'first_listing',
    'listing_bonus',
    'on_time_return_milestone',
    'on_time_return',
    'completed_lend'
);

UPDATE public.resident_wallets AS w
SET trust_points = greatest(
        0,
        (
            (CASE WHEN u.verification_status = 'verified' THEN 5 ELSE 0 END)
            + (CASE WHEN EXISTS (SELECT 1 FROM public.equipment_requests r WHERE r.requester_id = u.user_id) THEN 5 ELSE 0 END)
            + (CASE WHEN EXISTS (SELECT 1 FROM public.equipment_listings l WHERE l.owner_id = u.user_id) THEN 10 ELSE 0 END)
            + (CASE WHEN EXISTS (
                SELECT 1 FROM public.equipment_requests r
                JOIN public.equipment_transactions t USING (request_id)
                WHERE r.requester_id = u.user_id AND t.transaction_status = 'returned'
            ) THEN 15 ELSE 0 END)
            + ((SELECT count(*)::integer FROM public.equipment_listings l WHERE l.owner_id = u.user_id) * 2)
            + ((SELECT count(*)::integer
                FROM public.equipment_requests r
                JOIN public.equipment_transactions t USING (request_id)
                WHERE r.requester_id = u.user_id AND t.transaction_status = 'returned') * 5)
            + ((SELECT count(*)::integer
                FROM public.equipment_requests r
                JOIN public.equipment_listings l USING (listing_id)
                JOIN public.equipment_transactions t USING (request_id)
                WHERE l.owner_id = u.user_id AND t.transaction_status = 'returned') * 5)
            - coalesce((
                SELECT sum(abs(pt.points_delta))::integer
                FROM public.trust_point_transactions pt
                WHERE pt.user_id = u.user_id AND pt.reason = 'deposit_spent'
            ), 0)
        )
    ),
    updated_at = CURRENT_TIMESTAMP
FROM public.user_accounts AS u
WHERE u.user_id = w.user_id;

COMMIT;
