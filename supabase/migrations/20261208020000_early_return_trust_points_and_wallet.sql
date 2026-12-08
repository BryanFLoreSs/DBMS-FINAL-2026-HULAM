-- Early return requests with lender-only confirmation, optional return proof photos,
-- persisted EXP levels, spendable Trust Points (non-refundable deposits),
-- per-level percentage discounts on deposits & rental fees, on-app peso balance,
-- and Level 2 onboarding gate for paid rental listings.

BEGIN;

-- =============================================================================
-- 1. Private storage bucket & RLS for optional return proof photos
-- =============================================================================
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
    'return-proofs',
    'return-proofs',
    false,
    5242880,
    ARRAY['image/jpeg', 'image/png', 'image/webp']
)
ON CONFLICT (id) DO NOTHING;

CREATE OR REPLACE FUNCTION public.can_upload_return_proof(object_name text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM public.equipment_requests AS req
        JOIN public.equipment_listings AS listing
            ON listing.listing_id = req.listing_id
        JOIN public.equipment_transactions AS tx
            ON tx.request_id = req.request_id
        WHERE req.request_id::text = split_part(object_name, '/', 1)
          AND tx.transaction_status = 'released'
          AND (
              (
                  req.requester_id = public.active_resident_id()
                  AND split_part(object_name, '/', 2) LIKE 'borrower\_%' ESCAPE '\'
              )
              OR (
                  listing.owner_id = public.active_resident_id()
                  AND split_part(object_name, '/', 2) LIKE 'lender\_%' ESCAPE '\'
              )
          )
    )
$$;

CREATE OR REPLACE FUNCTION public.can_read_return_proof(object_name text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
    SELECT public.is_active_hulam_web_or_system_admin()
        OR EXISTS (
            SELECT 1
            FROM public.equipment_requests AS req
            JOIN public.equipment_listings AS listing
                ON listing.listing_id = req.listing_id
            WHERE req.request_id::text = split_part(object_name, '/', 1)
              AND (
                  req.requester_id = public.active_resident_id()
                  OR listing.owner_id = public.active_resident_id()
              )
        )
$$;

REVOKE ALL ON FUNCTION public.can_upload_return_proof(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.can_upload_return_proof(text) TO authenticated;
REVOKE ALL ON FUNCTION public.can_read_return_proof(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.can_read_return_proof(text) TO authenticated;

DROP POLICY IF EXISTS participant_upload_return_proof ON storage.objects;
CREATE POLICY participant_upload_return_proof
    ON storage.objects FOR INSERT TO authenticated
    WITH CHECK (bucket_id = 'return-proofs' AND public.can_upload_return_proof(name));

DROP POLICY IF EXISTS participant_read_return_proof ON storage.objects;
CREATE POLICY participant_read_return_proof
    ON storage.objects FOR SELECT TO authenticated
    USING (bucket_id = 'return-proofs' AND public.can_read_return_proof(name));

-- =============================================================================
-- 2. Extend equipment_transactions for early returns, proofs & discounts
-- =============================================================================
ALTER TABLE public.equipment_transactions
    ADD COLUMN IF NOT EXISTS early_return_requested_at timestamptz,
    ADD COLUMN IF NOT EXISTS early_return_note text
        CHECK (early_return_note IS NULL OR char_length(early_return_note) <= 300),
    ADD COLUMN IF NOT EXISTS borrower_return_photo_path text,
    ADD COLUMN IF NOT EXISTS lender_return_photo_path text,
    ADD COLUMN IF NOT EXISTS discount_percent smallint NOT NULL DEFAULT 0
        CHECK (discount_percent BETWEEN 0 AND 50),
    ADD COLUMN IF NOT EXISTS original_deposit_amount numeric(10, 2),
    ADD COLUMN IF NOT EXISTS original_rental_fee numeric(12, 2),
    ADD COLUMN IF NOT EXISTS trust_points_used integer NOT NULL DEFAULT 0
        CHECK (trust_points_used >= 0),
    ADD COLUMN IF NOT EXISTS deposit_is_refundable boolean NOT NULL DEFAULT true;

DO $$
DECLARE
    constraint_name text;
BEGIN
    SELECT c.conname INTO constraint_name
    FROM pg_constraint AS c
    JOIN pg_class AS t ON t.oid = c.conrelid
    JOIN pg_namespace AS n ON n.oid = t.relnamespace
    WHERE n.nspname = 'public'
      AND t.relname = 'equipment_transactions'
      AND c.contype = 'c'
      AND pg_get_constraintdef(c.oid) ILIKE '%payment_method%';

    IF constraint_name IS NOT NULL THEN
        EXECUTE format('ALTER TABLE public.equipment_transactions DROP CONSTRAINT %I', constraint_name);
    END IF;
END $$;

ALTER TABLE public.equipment_transactions
    ADD CONSTRAINT equipment_transactions_payment_method_check
    CHECK (payment_method IN ('paymongo', 'in_person', 'trust_points', 'wallet', 'trust_points_and_wallet'));

GRANT SELECT (
    early_return_requested_at,
    early_return_note,
    borrower_return_photo_path,
    lender_return_photo_path,
    discount_percent,
    original_deposit_amount,
    original_rental_fee,
    trust_points_used,
    deposit_is_refundable
) ON public.equipment_transactions TO authenticated;

-- =============================================================================
-- 3. Resident wallets, Trust Points ledger & On-App Balance ledger
-- =============================================================================
CREATE TABLE IF NOT EXISTS public.resident_wallets (
    user_id bigint PRIMARY KEY REFERENCES public.user_accounts (user_id) ON DELETE CASCADE,
    xp integer NOT NULL DEFAULT 0 CHECK (xp >= 0),
    trust_points integer NOT NULL DEFAULT 0 CHECK (trust_points >= 0),
    balance_php numeric(12, 2) NOT NULL DEFAULT 0.00 CHECK (balance_php >= 0),
    updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS public.trust_point_transactions (
    entry_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id bigint NOT NULL REFERENCES public.user_accounts (user_id) ON DELETE CASCADE,
    xp_delta integer NOT NULL DEFAULT 0,
    points_delta integer NOT NULL,
    reason text NOT NULL,
    reference_key text UNIQUE,
    request_id bigint REFERENCES public.equipment_requests (request_id) ON DELETE SET NULL,
    created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS public.wallet_transactions (
    entry_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id bigint NOT NULL REFERENCES public.user_accounts (user_id) ON DELETE CASCADE,
    amount_php numeric(12, 2) NOT NULL,
    entry_type text NOT NULL
        CHECK (entry_type IN ('rental_earning', 'deposit_refund', 'booking_payment', 'adjustment')),
    description text NOT NULL,
    request_id bigint REFERENCES public.equipment_requests (request_id) ON DELETE SET NULL,
    created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS trust_point_transactions_user_idx
    ON public.trust_point_transactions (user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS wallet_transactions_user_idx
    ON public.wallet_transactions (user_id, created_at DESC);

ALTER TABLE public.resident_wallets ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.trust_point_transactions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.wallet_transactions ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE
    public.resident_wallets,
    public.trust_point_transactions,
    public.wallet_transactions
FROM PUBLIC, anon, authenticated;

GRANT SELECT ON TABLE
    public.resident_wallets,
    public.trust_point_transactions,
    public.wallet_transactions
TO authenticated;

DROP POLICY IF EXISTS resident_read_own_wallet ON public.resident_wallets;
CREATE POLICY resident_read_own_wallet ON public.resident_wallets
    FOR SELECT TO authenticated
    USING (user_id = public.active_resident_id() OR public.is_active_hulam_web_or_system_admin());

DROP POLICY IF EXISTS resident_read_own_trust_point_tx ON public.trust_point_transactions;
CREATE POLICY resident_read_own_trust_point_tx ON public.trust_point_transactions
    FOR SELECT TO authenticated
    USING (user_id = public.active_resident_id() OR public.is_active_hulam_web_or_system_admin());

DROP POLICY IF EXISTS resident_read_own_wallet_tx ON public.wallet_transactions;
CREATE POLICY resident_read_own_wallet_tx ON public.wallet_transactions
    FOR SELECT TO authenticated
    USING (user_id = public.active_resident_id() OR public.is_active_hulam_web_or_system_admin());

-- =============================================================================
-- 4. Level tier helper, wallet bootstrap & backfill
-- =============================================================================
CREATE OR REPLACE FUNCTION public.hulam_level_for_xp(p_xp integer)
RETURNS TABLE (
    level integer,
    level_title text,
    discount_percent smallint,
    floor_xp integer,
    next_level_xp integer
)
LANGUAGE sql
IMMUTABLE
SET search_path = pg_catalog, public, pg_temp
AS $$
    SELECT
        CASE
            WHEN coalesce(p_xp, 0) >= 500 THEN 4
            WHEN coalesce(p_xp, 0) >= 350 THEN 3
            WHEN coalesce(p_xp, 0) >= 150 THEN 2
            ELSE 1
        END,
        CASE
            WHEN coalesce(p_xp, 0) >= 500 THEN 'Barangay Champion'
            WHEN coalesce(p_xp, 0) >= 350 THEN 'Community Builder'
            WHEN coalesce(p_xp, 0) >= 150 THEN 'Active Sharer'
            ELSE 'New Neighbor'
        END,
        CASE
            WHEN coalesce(p_xp, 0) >= 500 THEN 15::smallint
            WHEN coalesce(p_xp, 0) >= 350 THEN 10::smallint
            WHEN coalesce(p_xp, 0) >= 150 THEN 5::smallint
            ELSE 0::smallint
        END,
        CASE
            WHEN coalesce(p_xp, 0) >= 500 THEN 500
            WHEN coalesce(p_xp, 0) >= 350 THEN 350
            WHEN coalesce(p_xp, 0) >= 150 THEN 150
            ELSE 0
        END,
        CASE
            WHEN coalesce(p_xp, 0) >= 500 THEN 600
            WHEN coalesce(p_xp, 0) >= 350 THEN 500
            WHEN coalesce(p_xp, 0) >= 150 THEN 350
            ELSE 150
        END
$$;

REVOKE ALL ON FUNCTION public.hulam_level_for_xp(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.hulam_level_for_xp(integer) TO authenticated;

CREATE OR REPLACE FUNCTION public.ensure_resident_wallet(p_user_id bigint)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
BEGIN
    IF p_user_id IS NULL THEN
        RETURN;
    END IF;
    INSERT INTO public.resident_wallets (user_id)
    VALUES (p_user_id)
    ON CONFLICT (user_id) DO NOTHING;
END;
$$;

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
    IF p_user_id IS NULL OR coalesce(p_delta, 0) <= 0 THEN
        RETURN;
    END IF;

    PERFORM public.ensure_resident_wallet(p_user_id);

    IF p_reference_key IS NOT NULL THEN
        INSERT INTO public.trust_point_transactions (
            user_id, xp_delta, points_delta, reason, reference_key, request_id
        )
        VALUES (
            p_user_id, p_delta, p_delta, p_reason, p_reference_key, p_request_id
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
            p_user_id, p_delta, p_delta, p_reason, p_request_id
        );
    END IF;

    UPDATE public.resident_wallets
    SET xp = xp + p_delta,
        trust_points = trust_points + p_delta,
        updated_at = CURRENT_TIMESTAMP
    WHERE user_id = p_user_id;
END;
$$;

REVOKE ALL ON FUNCTION public.ensure_resident_wallet(bigint) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.award_resident_xp_and_points(bigint, integer, text, text, bigint) FROM PUBLIC, anon, authenticated;

-- Backfill wallets for existing users based on their current activity so
-- existing residents retain their earned EXP and receive equal Trust Points.
INSERT INTO public.resident_wallets (user_id, xp, trust_points, balance_php)
SELECT
    u.user_id,
    computed.total_xp,
    computed.total_xp,
    0.00
FROM public.user_accounts AS u
CROSS JOIN LATERAL (
    SELECT
        (CASE WHEN u.verification_status = 'verified' THEN 50 ELSE 0 END)
        + (CASE WHEN EXISTS (SELECT 1 FROM public.equipment_requests r WHERE r.requester_id = u.user_id) THEN 100 ELSE 0 END)
        + (CASE WHEN EXISTS (SELECT 1 FROM public.equipment_listings l WHERE l.owner_id = u.user_id) THEN 100 ELSE 0 END)
        + (CASE WHEN EXISTS (
            SELECT 1 FROM public.equipment_requests r
            JOIN public.equipment_transactions t USING (request_id)
            WHERE r.requester_id = u.user_id AND t.transaction_status = 'returned'
        ) THEN 150 ELSE 0 END)
        + ((SELECT count(*)::integer FROM public.equipment_listings l WHERE l.owner_id = u.user_id) * 20)
        + ((SELECT count(*)::integer
            FROM public.equipment_requests r
            JOIN public.equipment_transactions t USING (request_id)
            WHERE r.requester_id = u.user_id AND t.transaction_status = 'returned') * 40) AS total_xp
) AS computed
ON CONFLICT (user_id) DO NOTHING;

-- Record idempotent marker entries for already-earned one-time milestones so
-- existing residents are not double-awarded on their next action.
INSERT INTO public.trust_point_transactions (user_id, xp_delta, points_delta, reason, reference_key)
SELECT u.user_id, 50, 50, 'id_verified', 'id_verified:' || u.user_id::text
FROM public.user_accounts AS u
WHERE u.verification_status = 'verified'
ON CONFLICT (reference_key) DO NOTHING;

INSERT INTO public.trust_point_transactions (user_id, xp_delta, points_delta, reason, reference_key)
SELECT DISTINCT r.requester_id, 100, 100, 'first_borrow', 'first_borrow:' || r.requester_id::text
FROM public.equipment_requests AS r
ON CONFLICT (reference_key) DO NOTHING;

INSERT INTO public.trust_point_transactions (user_id, xp_delta, points_delta, reason, reference_key)
SELECT DISTINCT l.owner_id, 100, 100, 'first_listing', 'first_listing:' || l.owner_id::text
FROM public.equipment_listings AS l
ON CONFLICT (reference_key) DO NOTHING;

INSERT INTO public.trust_point_transactions (user_id, xp_delta, points_delta, reason, reference_key)
SELECT DISTINCT r.requester_id, 150, 150, 'on_time_return_milestone', 'first_on_time_return:' || r.requester_id::text
FROM public.equipment_requests AS r
JOIN public.equipment_transactions AS t USING (request_id)
WHERE t.transaction_status = 'returned'
ON CONFLICT (reference_key) DO NOTHING;

-- =============================================================================
-- 5. Level 2 onboarding gate for paid rentals & XP/Trust Point awards
-- =============================================================================
CREATE OR REPLACE FUNCTION public.enforce_level2_for_paid_rentals()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    owner_xp integer := 0;
BEGIN
    IF NEW.offer_type IN ('rent', 'both') THEN
        PERFORM public.ensure_resident_wallet(NEW.owner_id);
        SELECT xp INTO owner_xp
        FROM public.resident_wallets
        WHERE user_id = NEW.owner_id;

        IF coalesce(owner_xp, 0) < 150 THEN
            RAISE EXCEPTION 'Reach Level 2 (150 EXP) to publish paid rentals. Publish a free borrow listing or complete a borrow first.'
                USING ERRCODE = '42501';
        END IF;
    END IF;
    RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.enforce_level2_for_paid_rentals() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS enforce_level2_for_paid_rentals ON public.equipment_listings;
CREATE TRIGGER enforce_level2_for_paid_rentals
    BEFORE INSERT OR UPDATE OF offer_type ON public.equipment_listings
    FOR EACH ROW EXECUTE FUNCTION public.enforce_level2_for_paid_rentals();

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
        resident, 100, 'first_listing', 'first_listing:' || resident::text
    );
    PERFORM public.award_resident_xp_and_points(
        resident, 20, 'listing_bonus', 'listing_created:' || result::text
    );

    RETURN result;
END;
$$;

REVOKE ALL ON FUNCTION public.create_equipment_listing(text, text, text, numeric, bigint, text, numeric, double precision, double precision) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_equipment_listing(text, text, text, numeric, bigint, text, numeric, double precision, double precision) TO authenticated;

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
        resident, 100, 'first_borrow', 'first_borrow:' || resident::text, request
    );

    RETURN request;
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
            target_user_id, 50, 'id_verified', 'id_verified:' || target_user_id::text
        );
    END IF;
END;
$$;

-- =============================================================================
-- 6. Early return request, lender-only confirmation, discounts & settlement
-- =============================================================================
CREATE OR REPLACE FUNCTION public.request_early_return(
    target_request_id bigint,
    note text DEFAULT NULL,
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
    handover public.equipment_transactions%ROWTYPE;
    cleaned_note text := NULLIF(btrim(coalesce(note, '')), '');
    cleaned_photo text := NULLIF(btrim(coalesce(proof_photo_path, '')), '');
BEGIN
    IF resident IS NULL THEN
        RAISE EXCEPTION 'Active verified resident required' USING ERRCODE = '42501';
    END IF;

    IF cleaned_note IS NOT NULL AND char_length(cleaned_note) > 300 THEN
        RAISE EXCEPTION 'Early return note must be 300 characters or fewer' USING ERRCODE = '22023';
    END IF;

    IF cleaned_photo IS NOT NULL AND cleaned_photo NOT LIKE (target_request_id::text || '/borrower\_%') ESCAPE '\' THEN
        RAISE EXCEPTION 'Invalid return proof photo path' USING ERRCODE = '22023';
    END IF;

    SELECT * INTO STRICT booking
    FROM public.equipment_requests
    WHERE request_id = target_request_id
    FOR SHARE;

    IF booking.requester_id IS DISTINCT FROM resident THEN
        RAISE EXCEPTION 'Only the borrower can request an early return' USING ERRCODE = '42501';
    END IF;

    SELECT * INTO STRICT handover
    FROM public.equipment_transactions
    WHERE request_id = target_request_id
    FOR UPDATE;

    IF handover.transaction_status <> 'released' THEN
        RAISE EXCEPTION 'Early return can only be requested while the item is released' USING ERRCODE = '22023';
    END IF;

    UPDATE public.equipment_transactions
    SET early_return_requested_at = COALESCE(early_return_requested_at, CURRENT_TIMESTAMP),
        early_return_note = COALESCE(cleaned_note, early_return_note),
        borrower_return_photo_path = COALESCE(cleaned_photo, borrower_return_photo_path)
    WHERE request_id = target_request_id;
END;
$$;

REVOKE ALL ON FUNCTION public.request_early_return(bigint, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.request_early_return(bigint, text, text) TO authenticated;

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

    -- Lock wallets in ascending user_id order to avoid deadlocks.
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

    -- Credit lender rental earnings to on-app balance.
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

    -- Credit refundable deposit back to borrower's on-app balance.
    -- Trust Points deposits (deposit_is_refundable = false) are non-refundable.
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

    -- Award EXP and Trust Points on return.
    IF CURRENT_TIMESTAMP <= handover.return_due_at THEN
        PERFORM public.award_resident_xp_and_points(
            booking.requester_id,
            150,
            'on_time_return_milestone',
            'first_on_time_return:' || booking.requester_id::text,
            target_request_id
        );
        PERFORM public.award_resident_xp_and_points(
            booking.requester_id,
            40,
            'on_time_return',
            'on_time_return:' || target_request_id::text,
            target_request_id
        );
    END IF;

    PERFORM public.award_resident_xp_and_points(
        listing.owner_id,
        25,
        'completed_lend',
        'completed_lend:' || target_request_id::text,
        target_request_id
    );
END;
$$;

REVOKE ALL ON FUNCTION public.confirm_equipment_return(bigint, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.confirm_equipment_return(bigint, text) TO authenticated;

CREATE OR REPLACE FUNCTION public.advance_equipment_request(target_request_id bigint, action text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
SET lock_timeout = '5s'
AS $$
DECLARE
    booking public.equipment_requests%ROWTYPE;
    listing public.equipment_listings%ROWTYPE;
    handover public.equipment_transactions%ROWTYPE;
    local_today date := (CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Manila')::date;
    borrower_xp integer := 0;
    tier_discount smallint := 0;
    orig_deposit numeric(10, 2);
    orig_rental numeric(12, 2);
    final_deposit numeric(10, 2);
    final_rental numeric(12, 2);
    platform_fee numeric(10, 2);
BEGIN
    IF action = 'return' THEN
        PERFORM public.confirm_equipment_return(target_request_id, NULL);
        RETURN;
    END IF;

    SELECT * INTO STRICT booking FROM public.equipment_requests
    WHERE request_id = target_request_id FOR UPDATE;
    SELECT * INTO STRICT listing FROM public.equipment_listings
    WHERE listing_id = booking.listing_id FOR SHARE;
    IF listing.owner_id IS DISTINCT FROM public.active_resident_id() THEN
        RAISE EXCEPTION 'Only the active listing owner can perform this action' USING ERRCODE = '42501';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('hulam.equipment_calendar:' || listing.listing_id::text, 0));

    IF action = 'approve' THEN
        IF booking.request_status = 'approved' AND EXISTS (SELECT FROM public.equipment_transactions WHERE request_id = target_request_id) THEN
            RETURN;
        END IF;
        IF booking.request_status IN ('declined', 'cancelled') OR (booking.request_status = 'pending' AND
            (booking.requested_end_date < local_today OR NOT public.borrow_listing_is_reviewed(listing.listing_id))) THEN
            RAISE EXCEPTION 'This request cannot be approved';
        END IF;
        IF booking.request_type = 'rent' AND listing.rate_unit <> 'day' THEN
            RAISE EXCEPTION 'Rental approval requires a daily rate';
        END IF;

        UPDATE public.equipment_requests
        SET request_status = 'approved', decided_at = CURRENT_TIMESTAMP
        WHERE request_id = target_request_id AND request_status = 'pending';

        PERFORM public.ensure_resident_wallet(booking.requester_id);
        SELECT xp INTO borrower_xp FROM public.resident_wallets WHERE user_id = booking.requester_id;
        SELECT lvl.discount_percent INTO tier_discount FROM public.hulam_level_for_xp(coalesce(borrower_xp, 0)) AS lvl;
        tier_discount := coalesce(tier_discount, 0);

        orig_deposit := greatest(coalesce(listing.deposit_amount, 100.00), 100.00);
        orig_rental := CASE
            WHEN booking.request_type = 'rent'
                THEN listing.rental_rate * (booking.requested_end_date - booking.requested_start_date + 1)
            ELSE NULL
        END;

        final_deposit := round(orig_deposit * (100 - tier_discount) / 100.0, 2);
        final_rental := CASE
            WHEN orig_rental IS NOT NULL THEN round(orig_rental * (100 - tier_discount) / 100.0, 2)
            ELSE NULL
        END;
        platform_fee := public.compute_hulam_service_fee(booking.request_type, final_rental);

        INSERT INTO public.equipment_transactions (
            request_id,
            request_type,
            return_due_at,
            agreed_rental_fee,
            deposit_amount,
            service_fee,
            payment_method,
            payment_status,
            discount_percent,
            original_deposit_amount,
            original_rental_fee
        )
        VALUES (
            target_request_id,
            booking.request_type,
            (booking.requested_end_date + time '23:59') AT TIME ZONE 'Asia/Manila',
            final_rental,
            final_deposit,
            platform_fee,
            'paymongo',
            'unpaid',
            tier_discount,
            orig_deposit,
            orig_rental
        );
        RETURN;
    END IF;

    SELECT * INTO STRICT handover FROM public.equipment_transactions
    WHERE request_id = target_request_id FOR UPDATE;

    IF action = 'confirm_deposit' THEN
        RAISE EXCEPTION 'Deposits must be settled via PayMongo GCash, On-App Balance, or Trust Points' USING ERRCODE = '22023';
    ELSIF action = 'release' THEN
        IF handover.transaction_status = 'released' THEN RETURN; END IF;
        IF handover.transaction_status <> 'awaiting_release' OR handover.deposit_confirmed_at IS NULL
            OR local_today < booking.requested_start_date OR CURRENT_TIMESTAMP > handover.return_due_at THEN
            RAISE EXCEPTION 'Deposit must be settled and released within the booking dates';
        END IF;
        IF EXISTS (
            SELECT 1 FROM public.equipment_transactions t
            JOIN public.equipment_requests r USING (request_id)
            WHERE r.listing_id = listing.listing_id AND t.transaction_status = 'released'
        ) THEN
            RAISE EXCEPTION 'The previous borrower has not returned this equipment';
        END IF;
        UPDATE public.equipment_transactions
        SET transaction_status = 'released', released_at = CURRENT_TIMESTAMP
        WHERE request_id = target_request_id;
    ELSE
        RAISE EXCEPTION 'Unknown owner action' USING ERRCODE = '22023';
    END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.settle_booking_payment(
    target_request_id bigint,
    use_trust_points_for_deposit boolean DEFAULT false,
    use_wallet_balance boolean DEFAULT false
)
RETURNS TABLE (
    payment_status text,
    deposit_confirmed boolean,
    remaining_payable numeric
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
SET lock_timeout = '5s'
AS $$
DECLARE
    resident bigint := public.active_resident_id();
    booking public.equipment_requests%ROWTYPE;
    handover public.equipment_transactions%ROWTYPE;
    wallet public.resident_wallets%ROWTYPE;
    pts_needed integer := 0;
    used_pts boolean := false;
    new_deposit numeric(10, 2);
    remaining_cash numeric(12, 2);
BEGIN
    IF resident IS NULL THEN
        RAISE EXCEPTION 'Active verified resident required' USING ERRCODE = '42501';
    END IF;

    IF NOT use_trust_points_for_deposit AND NOT use_wallet_balance THEN
        RAISE EXCEPTION 'Select Trust Points or On-App Balance to settle payment' USING ERRCODE = '22023';
    END IF;

    SELECT * INTO STRICT booking
    FROM public.equipment_requests
    WHERE request_id = target_request_id
    FOR SHARE;

    IF booking.requester_id IS DISTINCT FROM resident THEN
        RAISE EXCEPTION 'Only the borrower can settle this booking' USING ERRCODE = '42501';
    END IF;

    SELECT * INTO STRICT handover
    FROM public.equipment_transactions
    WHERE request_id = target_request_id
    FOR UPDATE;

    IF handover.transaction_status <> 'awaiting_release'
       OR handover.deposit_confirmed_at IS NOT NULL
       OR handover.payment_status = 'paid' THEN
        RAISE EXCEPTION 'This booking deposit is already settled' USING ERRCODE = '22023';
    END IF;

    PERFORM public.ensure_resident_wallet(resident);
    SELECT * INTO STRICT wallet
    FROM public.resident_wallets
    WHERE user_id = resident
    FOR UPDATE;

    new_deposit := coalesce(handover.deposit_amount, 0.00);
    used_pts := handover.trust_points_used > 0;

    IF use_trust_points_for_deposit THEN
        IF handover.trust_points_used > 0 OR new_deposit <= 0 THEN
            RAISE EXCEPTION 'Trust Points have already been applied to this deposit' USING ERRCODE = '22023';
        END IF;
        pts_needed := ceil(new_deposit)::integer;
        IF wallet.trust_points < pts_needed THEN
            RAISE EXCEPTION 'Not enough Trust Points for this deposit' USING ERRCODE = '22023';
        END IF;

        UPDATE public.resident_wallets
        SET trust_points = trust_points - pts_needed,
            updated_at = CURRENT_TIMESTAMP
        WHERE user_id = resident;

        INSERT INTO public.trust_point_transactions (
            user_id, xp_delta, points_delta, reason, request_id
        )
        VALUES (
            resident, 0, -pts_needed, 'deposit_spent', target_request_id
        );

        new_deposit := 0.00;
        used_pts := true;

        UPDATE public.equipment_transactions
        SET deposit_amount = 0.00,
            trust_points_used = pts_needed,
            deposit_is_refundable = false,
            paymongo_checkout_id = NULL,
            paymongo_checkout_url = NULL,
            paymongo_checkout_claimed_at = NULL,
            payment_status = 'unpaid'
        WHERE request_id = target_request_id;
    END IF;

    remaining_cash := new_deposit
        + coalesce(handover.agreed_rental_fee, 0.00)
        + coalesce(handover.service_fee, 0.00);

    IF remaining_cash <= 0 THEN
        UPDATE public.equipment_transactions
        SET payment_status = 'paid',
            payment_method = 'trust_points',
            deposit_confirmed_at = CURRENT_TIMESTAMP,
            paid_at = CURRENT_TIMESTAMP
        WHERE request_id = target_request_id;

        RETURN QUERY SELECT 'paid'::text, true, 0.00::numeric;
        RETURN;
    END IF;

    IF use_wallet_balance THEN
        SELECT * INTO STRICT wallet
        FROM public.resident_wallets
        WHERE user_id = resident;

        IF wallet.balance_php < remaining_cash THEN
            RAISE EXCEPTION 'Insufficient on-app balance' USING ERRCODE = '22023';
        END IF;

        UPDATE public.resident_wallets
        SET balance_php = balance_php - remaining_cash,
            updated_at = CURRENT_TIMESTAMP
        WHERE user_id = resident;

        INSERT INTO public.wallet_transactions (
            user_id, amount_php, entry_type, description, request_id
        )
        VALUES (
            resident,
            -remaining_cash,
            'booking_payment',
            'Booking payment for request #' || target_request_id::text,
            target_request_id
        );

        UPDATE public.equipment_transactions
        SET payment_status = 'paid',
            payment_method = CASE WHEN used_pts THEN 'trust_points_and_wallet' ELSE 'wallet' END,
            deposit_confirmed_at = CURRENT_TIMESTAMP,
            paid_at = CURRENT_TIMESTAMP
        WHERE request_id = target_request_id;

        RETURN QUERY SELECT 'paid'::text, true, 0.00::numeric;
        RETURN;
    END IF;

    RETURN QUERY SELECT 'unpaid'::text, false, remaining_cash;
END;
$$;

REVOKE ALL ON FUNCTION public.settle_booking_payment(bigint, boolean, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.settle_booking_payment(bigint, boolean, boolean) TO authenticated;

-- =============================================================================
-- 7. Resident wallet summary & activity RPCs
-- =============================================================================
CREATE OR REPLACE FUNCTION public.get_my_wallet_summary()
RETURNS TABLE (
    user_id bigint,
    xp integer,
    trust_points integer,
    balance_php numeric,
    level integer,
    level_title text,
    discount_percent smallint,
    floor_xp integer,
    next_level_xp integer,
    can_publish_paid_rentals boolean
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    resident bigint;
    w public.resident_wallets%ROWTYPE;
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

    PERFORM public.ensure_resident_wallet(resident);
    SELECT * INTO STRICT w FROM public.resident_wallets WHERE resident_wallets.user_id = resident;

    RETURN QUERY
    SELECT
        w.user_id,
        w.xp,
        w.trust_points,
        w.balance_php,
        lvl.level,
        lvl.level_title,
        lvl.discount_percent,
        lvl.floor_xp,
        lvl.next_level_xp,
        lvl.level >= 2
    FROM public.hulam_level_for_xp(w.xp) AS lvl;
END;
$$;

REVOKE ALL ON FUNCTION public.get_my_wallet_summary() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_my_wallet_summary() TO authenticated;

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
                WHEN 'id_verified' THEN 'Barangay ID verified (+50 EXP & Trust Points)'
                WHEN 'first_listing' THEN 'First listing milestone (+100 EXP & Trust Points)'
                WHEN 'listing_bonus' THEN 'Published a listing (+20 EXP & Trust Points)'
                WHEN 'first_borrow' THEN 'First borrow milestone (+100 EXP & Trust Points)'
                WHEN 'on_time_return_milestone' THEN 'First on-time return milestone (+150 EXP & Trust Points)'
                WHEN 'on_time_return' THEN 'On-time return (+40 EXP & Trust Points)'
                WHEN 'completed_lend' THEN 'Completed lend (+25 EXP & Trust Points)'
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

REVOKE ALL ON FUNCTION public.get_my_wallet_activity(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_my_wallet_activity(integer) TO authenticated;

COMMIT;
