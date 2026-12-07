-- Profile avatars, lender applicant/schedule query, and owner booking reschedule RPC.

BEGIN;

-- 1. Profile avatar path on user_accounts.
ALTER TABLE public.user_accounts
    ADD COLUMN IF NOT EXISTS avatar_path text
    CHECK (avatar_path IS NULL OR btrim(avatar_path) <> '');

-- 2. Private storage bucket for resident profile avatars (signed URLs for active residents/admins).
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
    'profile-avatars',
    'profile-avatars',
    false,
    2097152,
    ARRAY['image/jpeg', 'image/png', 'image/webp']
)
ON CONFLICT (id) DO NOTHING;

CREATE OR REPLACE FUNCTION public.owns_profile_avatar(object_name text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
    SELECT public.signed_in_active_resident_id() IS NOT NULL
       AND split_part(object_name, '/', 1) = public.signed_in_active_resident_id()::text
$$;

REVOKE ALL ON FUNCTION public.owns_profile_avatar(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.owns_profile_avatar(text) TO authenticated;

CREATE POLICY resident_upload_own_avatar ON storage.objects
    FOR INSERT TO authenticated
    WITH CHECK (
        bucket_id = 'profile-avatars'
        AND public.owns_profile_avatar(name)
    );

CREATE POLICY resident_update_own_avatar ON storage.objects
    FOR UPDATE TO authenticated
    USING (
        bucket_id = 'profile-avatars'
        AND public.owns_profile_avatar(name)
    )
    WITH CHECK (
        bucket_id = 'profile-avatars'
        AND public.owns_profile_avatar(name)
    );

CREATE POLICY resident_delete_own_avatar ON storage.objects
    FOR DELETE TO authenticated
    USING (
        bucket_id = 'profile-avatars'
        AND public.owns_profile_avatar(name)
    );

CREATE POLICY resident_read_profile_avatars ON storage.objects
    FOR SELECT TO authenticated
    USING (
        bucket_id = 'profile-avatars'
        AND (
            public.signed_in_active_resident_id() IS NOT NULL
            OR public.is_active_hulam_web_or_system_admin()
        )
    );

-- 3. Update the signed-in resident's own avatar_path.
CREATE OR REPLACE FUNCTION public.update_my_avatar_path(new_avatar_path text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
SET lock_timeout = '5s'
AS $$
DECLARE
    caller_id bigint := public.signed_in_active_resident_id();
    cleaned text := NULLIF(btrim(coalesce(new_avatar_path, '')), '');
BEGIN
    IF caller_id IS NULL THEN
        RAISE EXCEPTION 'Active resident account required' USING ERRCODE = '42501';
    END IF;

    IF cleaned IS NOT NULL AND split_part(cleaned, '/', 1) <> caller_id::text THEN
        RAISE EXCEPTION 'Avatar path must belong to the signed-in resident' USING ERRCODE = '42501';
    END IF;

    PERFORM 1
    FROM public.user_accounts
    WHERE user_id = caller_id
    FOR UPDATE;

    UPDATE public.user_accounts
    SET avatar_path = cleaned
    WHERE user_id = caller_id;
END;
$$;

REVOKE ALL ON FUNCTION public.update_my_avatar_path(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_my_avatar_path(text) TO authenticated;

-- 4. Lender's applicants & schedule feed (includes borrower ratings, completed returns, and avatar_path).
CREATE OR REPLACE FUNCTION public.owner_listing_applicants_and_schedule(
    target_listing_id bigint DEFAULT NULL
)
RETURNS TABLE (
    request_id bigint,
    listing_id bigint,
    requester_id bigint,
    requester_name text,
    requester_avatar_path text,
    request_type text,
    request_status text,
    transaction_status text,
    payment_status text,
    requested_start_date date,
    requested_end_date date,
    submitted_at timestamptz,
    borrower_avg_rating numeric,
    borrower_rating_count bigint,
    completed_returns_count bigint
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
    SELECT
        req.request_id,
        req.listing_id,
        req.requester_id,
        borrower.full_name AS requester_name,
        borrower.avatar_path AS requester_avatar_path,
        req.request_type,
        req.request_status,
        tx.transaction_status,
        tx.payment_status,
        req.requested_start_date,
        req.requested_end_date,
        req.submitted_at,
        rating_agg.avg_rating AS borrower_avg_rating,
        coalesce(rating_agg.rating_count, 0)::bigint AS borrower_rating_count,
        coalesce(return_agg.completed_returns, 0)::bigint AS completed_returns_count
    FROM public.equipment_requests AS req
    JOIN public.equipment_listings AS listing
        ON listing.listing_id = req.listing_id
    JOIN public.user_accounts AS borrower
        ON borrower.user_id = req.requester_id
    LEFT JOIN public.equipment_transactions AS tx
        ON tx.request_id = req.request_id
    LEFT JOIN LATERAL (
        SELECT
            round(avg(br.rating)::numeric, 2) AS avg_rating,
            count(*)::bigint AS rating_count
        FROM public.borrower_ratings AS br
        WHERE br.borrower_id = req.requester_id
    ) AS rating_agg ON true
    LEFT JOIN LATERAL (
        SELECT count(*)::bigint AS completed_returns
        FROM public.equipment_requests AS prev_req
        JOIN public.equipment_transactions AS prev_tx
            ON prev_tx.request_id = prev_req.request_id
        WHERE prev_req.requester_id = req.requester_id
          AND prev_tx.transaction_status = 'returned'
    ) AS return_agg ON true
    WHERE listing.owner_id = public.signed_in_active_resident_id()
      AND (target_listing_id IS NULL OR req.listing_id = target_listing_id)
      AND req.request_status IN ('pending', 'approved')
      AND (tx.transaction_status IS NULL OR tx.transaction_status <> 'returned')
    ORDER BY req.submitted_at DESC, req.request_id DESC
$$;

REVOKE ALL ON FUNCTION public.owner_listing_applicants_and_schedule(bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.owner_listing_applicants_and_schedule(bigint) TO authenticated;

-- 5. Lender reschedules a pending or awaiting-release booking on their listing calendar.
CREATE OR REPLACE FUNCTION public.owner_reschedule_booking(
    target_request_id bigint,
    new_start_date date,
    new_end_date date
)
RETURNS void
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
    local_today date := (CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Manila')::date;
    old_days integer;
    new_days integer;
    target_range daterange;
BEGIN
    IF caller_id IS NULL THEN
        RAISE EXCEPTION 'Active verified resident account required' USING ERRCODE = '42501';
    END IF;

    IF new_start_date IS NULL OR new_end_date IS NULL
        OR NOT isfinite(new_start_date) OR NOT isfinite(new_end_date)
        OR new_start_date > new_end_date THEN
        RAISE EXCEPTION 'Choose a valid start and end date' USING ERRCODE = '22023';
    END IF;

    IF new_end_date < local_today THEN
        RAISE EXCEPTION 'Schedule dates cannot end in the past' USING ERRCODE = '22023';
    END IF;

    -- Lock hierarchy: 1. equipment_requests -> 2. equipment_listings -> 3. advisory calendar lock -> 4. equipment_transactions
    SELECT * INTO booking
    FROM public.equipment_requests
    WHERE request_id = target_request_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Booking request not found' USING ERRCODE = 'P0002';
    END IF;

    SELECT * INTO listing
    FROM public.equipment_listings
    WHERE listing_id = booking.listing_id
    FOR SHARE;

    IF NOT FOUND OR listing.owner_id IS DISTINCT FROM caller_id THEN
        RAISE EXCEPTION 'Only the active listing owner can reschedule bookings' USING ERRCODE = '42501';
    END IF;

    IF booking.request_status NOT IN ('pending', 'approved') THEN
        RAISE EXCEPTION 'Only pending or approved bookings can be rescheduled' USING ERRCODE = '22023';
    END IF;

    PERFORM pg_advisory_xact_lock(
        hashtextextended('hulam.equipment_calendar:' || listing.listing_id::text, 0)
    );

    target_range := daterange(new_start_date, new_end_date, '[]');

    IF EXISTS (
        SELECT 1
        FROM public.equipment_calendar AS cal
        WHERE cal.listing_id = listing.listing_id
          AND cal.occupied_dates && target_range
          AND cal.request_id IS DISTINCT FROM target_request_id
    ) THEN
        RAISE EXCEPTION 'Selected dates overlap an existing booking or blocked date'
            USING ERRCODE = '23P01';
    END IF;

    IF booking.request_status = 'approved' THEN
        SELECT * INTO handover
        FROM public.equipment_transactions
        WHERE request_id = target_request_id
        FOR UPDATE;

        IF NOT FOUND OR handover.transaction_status <> 'awaiting_release' THEN
            RAISE EXCEPTION 'Bookings can only be rescheduled before the item is released'
                USING ERRCODE = '22023';
        END IF;

        old_days := (booking.requested_end_date - booking.requested_start_date) + 1;
        new_days := (new_end_date - new_start_date) + 1;

        IF booking.request_type = 'rent'
            AND handover.payment_status = 'paid'
            AND new_days <> old_days THEN
            RAISE EXCEPTION 'Paid rentals can only be moved to another range of the same length'
                USING ERRCODE = '22023';
        END IF;

        UPDATE public.equipment_transactions
        SET return_due_at = (new_end_date + time '23:59') AT TIME ZONE 'Asia/Manila',
            agreed_rental_fee = CASE
                WHEN booking.request_type = 'rent' AND listing.rental_rate IS NOT NULL
                    THEN listing.rental_rate * new_days
                ELSE agreed_rental_fee
            END
        WHERE request_id = target_request_id;
    END IF;

    -- Updating equipment_requests triggers sync_request_calendar automatically.
    UPDATE public.equipment_requests
    SET requested_start_date = new_start_date,
        requested_end_date = new_end_date
    WHERE request_id = target_request_id;
END;
$$;

REVOKE ALL ON FUNCTION public.owner_reschedule_booking(bigint, date, date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.owner_reschedule_booking(bigint, date, date) TO authenticated;

COMMIT;
