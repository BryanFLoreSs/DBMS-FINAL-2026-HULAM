-- Add pinned pickup coordinates (latitude/longitude) to equipment_listings
-- so owners can pin a MapLibre pickup spot and borrowers can get live GPS
-- directions to the handover point.

BEGIN;

-- 1. Pickup coordinates on equipment_listings (must be provided as a valid pair or both NULL)
ALTER TABLE public.equipment_listings
    ADD COLUMN IF NOT EXISTS pickup_lat double precision
        CHECK (pickup_lat IS NULL OR (pickup_lat >= -90 AND pickup_lat <= 90)),
    ADD COLUMN IF NOT EXISTS pickup_lng double precision
        CHECK (pickup_lng IS NULL OR (pickup_lng >= -180 AND pickup_lng <= 180));

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM pg_constraint
        WHERE conname = 'equipment_listings_pickup_coords_pair_check'
          AND conrelid = 'public.equipment_listings'::regclass
    ) THEN
        ALTER TABLE public.equipment_listings
            ADD CONSTRAINT equipment_listings_pickup_coords_pair_check
            CHECK ((pickup_lat IS NULL) = (pickup_lng IS NULL));
    END IF;
END
$$;

GRANT SELECT (pickup_lat, pickup_lng), UPDATE (pickup_lat, pickup_lng)
    ON public.equipment_listings TO authenticated;

-- 2. Update create_equipment_listing to accept optional pickup coordinates
DROP FUNCTION IF EXISTS public.create_equipment_listing(text, text, text, numeric, bigint, text, numeric);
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
AS $$
DECLARE
    result bigint;
    cleaned_location text := NULLIF(btrim(coalesce(target_pickup_location, '')), '');
    resolved_deposit numeric(10, 2) := round(coalesce(target_deposit_amount, 100.00), 2);
BEGIN
    IF public.active_resident_id() IS NULL THEN
        RAISE EXCEPTION 'Active resident required' USING ERRCODE = '42501';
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
        public.active_resident_id(),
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

    RETURN result;
END;
$$;

REVOKE ALL ON FUNCTION public.create_equipment_listing(text, text, text, numeric, bigint, text, numeric, double precision, double precision) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_equipment_listing(text, text, text, numeric, bigint, text, numeric, double precision, double precision) TO authenticated;

-- 3. Update search_equipment_listings to return pickup_lat and pickup_lng
DROP FUNCTION IF EXISTS public.search_equipment_listings(text, date, date, text, bigint);
CREATE FUNCTION public.search_equipment_listings(
    search_text text,
    start_on date,
    end_on date,
    mode text,
    target_category_id bigint DEFAULT NULL
)
RETURNS TABLE (
    listing_id bigint,
    item_name text,
    description text,
    rental_rate numeric,
    rate_unit text,
    category_id bigint,
    category_name text,
    pickup_location text,
    deposit_amount numeric,
    pickup_lat double precision,
    pickup_lng double precision
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
    SELECT
        listing.listing_id,
        listing.item_name,
        listing.description,
        listing.rental_rate,
        listing.rate_unit,
        category.category_id,
        category.category_name,
        listing.pickup_location,
        listing.deposit_amount,
        listing.pickup_lat,
        listing.pickup_lng
    FROM public.equipment_listings AS listing
    LEFT JOIN public.equipment_categories AS category
        ON category.category_id = listing.category_id
       AND category.category_status = 'active'
    WHERE start_on IS NOT NULL
      AND end_on IS NOT NULL
      AND start_on <= end_on
      AND isfinite(start_on)
      AND isfinite(end_on)
      AND listing.owner_id <> public.signed_in_active_resident_id()
      AND listing.listing_status = 'active'
      AND listing.offer_type IN (mode, 'both')
      AND public.borrow_listing_is_reviewed(listing.listing_id)
      AND (target_category_id IS NULL OR category.category_id = target_category_id)
      AND strpos(
          lower(
              listing.item_name || ' ' || listing.description || ' ' ||
              coalesce(listing.pickup_location, '')
          ),
          lower(coalesce(btrim(search_text), ''))
      ) > 0
      AND NOT EXISTS (
          SELECT 1
          FROM public.equipment_calendar AS calendar
          WHERE calendar.listing_id = listing.listing_id
            AND calendar.occupied_dates && CASE
                WHEN start_on <= end_on THEN daterange(start_on, end_on, '[]')
            END
      )
    ORDER BY listing.item_name, listing.listing_id
    LIMIT 50
$$;

REVOKE ALL ON FUNCTION public.search_equipment_listings(text, date, date, text, bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.search_equipment_listings(text, date, date, text, bigint) TO authenticated;

-- 4. Update list_direct_booking_items to return pickup_lat and pickup_lng
DROP FUNCTION IF EXISTS public.list_direct_booking_items(bigint);
CREATE FUNCTION public.list_direct_booking_items(target_request_id bigint)
RETURNS TABLE (
    request_id bigint,
    listing_id bigint,
    item_name text,
    request_type text,
    request_status text,
    transaction_status text,
    return_due_at timestamptz,
    agreed_rental_fee numeric,
    requested_start_date date,
    requested_end_date date,
    pickup_location text,
    pickup_lat double precision,
    pickup_lng double precision
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    caller_id bigint;
    v_borrower_id bigint;
    v_owner_id bigint;
BEGIN
    SELECT ua.user_id
    INTO caller_id
    FROM public.user_accounts ua
    WHERE ua.auth_user_id = auth.uid()
      AND ua.account_status = 'active';

    IF caller_id IS NULL THEN
        RAISE EXCEPTION 'Active account required' USING ERRCODE = '42501';
    END IF;

    SELECT er.requester_id, el.owner_id
    INTO v_borrower_id, v_owner_id
    FROM public.equipment_requests er
    JOIN public.equipment_listings el ON el.listing_id = er.listing_id
    WHERE er.request_id = target_request_id;

    IF v_borrower_id IS NULL OR (caller_id <> v_borrower_id AND caller_id <> v_owner_id) THEN
        RAISE EXCEPTION 'Only booking participants can view direct transactions' USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT
        er.request_id,
        el.listing_id,
        el.item_name,
        er.request_type,
        er.request_status,
        et.transaction_status,
        et.return_due_at,
        et.agreed_rental_fee,
        er.requested_start_date,
        er.requested_end_date,
        el.pickup_location,
        el.pickup_lat,
        el.pickup_lng
    FROM public.equipment_requests er
    JOIN public.equipment_listings el ON el.listing_id = er.listing_id
    LEFT JOIN public.equipment_transactions et ON et.request_id = er.request_id
    WHERE (er.requester_id = v_borrower_id AND el.owner_id = v_owner_id)
       OR (er.requester_id = v_owner_id AND el.owner_id = v_borrower_id)
    ORDER BY (er.request_id = target_request_id) DESC, er.request_id DESC
    LIMIT 30;
END;
$$;

REVOKE ALL ON FUNCTION public.list_direct_booking_items(bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_direct_booking_items(bigint) TO authenticated;

COMMIT;
