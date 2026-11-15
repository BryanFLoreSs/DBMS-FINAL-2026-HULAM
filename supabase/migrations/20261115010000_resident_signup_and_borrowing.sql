BEGIN;

CREATE FUNCTION public.activate_confirmed_resident() RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    resident_email text;
    resident_name text;
BEGIN
    SELECT lower(btrim(email)), nullif(btrim(raw_user_meta_data ->> 'full_name'), '')
    INTO resident_email, resident_name
    FROM auth.users
    WHERE id = auth.uid() AND email_confirmed_at IS NOT NULL;

    IF resident_email IS NULL OR resident_email = '' THEN
        RAISE EXCEPTION 'Confirm your email before activating your profile' USING ERRCODE = '42501';
    END IF;

    INSERT INTO public.user_accounts (auth_user_id, email, full_name, account_role)
    VALUES (auth.uid(), resident_email, coalesce(left(resident_name, 120), split_part(resident_email, '@', 1)), 'resident')
    ON CONFLICT DO NOTHING;
END;
$$;

CREATE FUNCTION public.active_resident_id() RETURNS bigint
LANGUAGE sql STABLE SET search_path = pg_catalog, public, pg_temp
AS $$
    SELECT user_id FROM public.user_accounts
    WHERE auth_user_id = auth.uid() AND account_role = 'resident' AND account_status = 'active'
$$;

CREATE FUNCTION public.create_borrow_listing(equipment_name text, equipment_description text) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    resident bigint := public.active_resident_id();
    new_listing bigint;
BEGIN
    IF resident IS NULL THEN
        RAISE EXCEPTION 'An active resident profile is required' USING ERRCODE = '42501';
    END IF;
    IF nullif(btrim(equipment_name), '') IS NULL OR nullif(btrim(equipment_description), '') IS NULL THEN
        RAISE EXCEPTION 'Enter an equipment name and description' USING ERRCODE = '22023';
    END IF;
    INSERT INTO public.equipment_listings (owner_id, item_name, description, offer_type)
    VALUES (resident, btrim(equipment_name), btrim(equipment_description), 'borrow')
    RETURNING listing_id INTO new_listing;
    RETURN new_listing;
END;
$$;

CREATE FUNCTION public.borrow_listing_is_reviewed(target_listing bigint) RETURNS boolean
LANGUAGE sql STABLE SET search_path = pg_catalog, public, pg_temp
AS $$
    SELECT coalesce((
        SELECT review_outcome = 'approved' FROM public.listing_reviews
        WHERE listing_id = target_listing
        ORDER BY reviewed_at DESC, review_id DESC LIMIT 1
    ), false)
$$;

CREATE FUNCTION public.search_borrow_listings(search_text text, start_on date, end_on date)
RETURNS TABLE (listing_id bigint, item_name text, description text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp
AS $$
    SELECT listing.listing_id, listing.item_name, listing.description
    FROM public.equipment_listings AS listing
    WHERE start_on IS NOT NULL AND end_on IS NOT NULL AND start_on <= end_on
        AND isfinite(start_on) AND isfinite(end_on)
        AND listing.owner_id <> public.active_resident_id()
        AND listing.listing_status = 'active' AND listing.offer_type IN ('borrow', 'both')
        AND public.borrow_listing_is_reviewed(listing.listing_id)
        AND strpos(lower(listing.item_name || ' ' || listing.description), lower(coalesce(btrim(search_text), ''))) > 0
        AND NOT EXISTS (
            SELECT 1 FROM public.equipment_calendar AS calendar
            WHERE calendar.listing_id = listing.listing_id
              AND calendar.occupied_dates && CASE WHEN start_on <= end_on
                  THEN daterange(start_on, end_on, '[]') END
        )
    ORDER BY listing.item_name, listing.listing_id LIMIT 50
$$;

CREATE FUNCTION public.request_borrow_listing(target_listing bigint, start_on date, end_on date)
RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    resident bigint := public.active_resident_id();
    request bigint;
BEGIN
    IF resident IS NULL THEN
        RAISE EXCEPTION 'An active resident profile is required' USING ERRCODE = '42501';
    END IF;
    IF start_on IS NULL OR end_on IS NULL OR NOT isfinite(start_on) OR NOT isfinite(end_on) OR start_on > end_on THEN
        RAISE EXCEPTION 'Choose a valid date range' USING ERRCODE = '22023';
    END IF;

    PERFORM 1 FROM public.equipment_listings
    WHERE listing_id = target_listing AND owner_id <> resident
      AND listing_status = 'active' AND offer_type IN ('borrow', 'both')
    FOR SHARE;
    IF NOT FOUND OR NOT public.borrow_listing_is_reviewed(target_listing) THEN
        RAISE EXCEPTION 'This listing is no longer available' USING ERRCODE = 'P0001';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended('hulam.equipment_calendar:' || target_listing::text, 0));

    SELECT request_id INTO request FROM public.equipment_requests
    WHERE listing_id = target_listing AND requester_id = resident AND request_type = 'borrow'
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
    ) VALUES (target_listing, resident, 'borrow', start_on, end_on)
    RETURNING request_id INTO request;
    RETURN request;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.active_resident_id(), public.borrow_listing_is_reviewed(bigint)
    FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.activate_confirmed_resident(), public.create_borrow_listing(text, text),
    public.search_borrow_listings(text, date, date), public.request_borrow_listing(bigint, date, date)
    FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.activate_confirmed_resident(), public.create_borrow_listing(text, text),
    public.search_borrow_listings(text, date, date), public.request_borrow_listing(bigint, date, date)
    TO authenticated;

COMMIT;
