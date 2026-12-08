BEGIN;
CREATE FUNCTION public.search_equipment_listings(search_text text, start_on date, end_on date, mode text)
RETURNS TABLE (listing_id bigint, item_name text, description text, rental_rate numeric, rate_unit text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp
AS $$
    SELECT listing.listing_id, listing.item_name, listing.description, listing.rental_rate, listing.rate_unit
    FROM public.equipment_listings AS listing
    WHERE start_on IS NOT NULL AND end_on IS NOT NULL AND start_on <= end_on
        AND isfinite(start_on) AND isfinite(end_on)
        AND listing.owner_id <> public.active_resident_id()
        AND listing.listing_status = 'active' AND listing.offer_type IN (mode, 'both')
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

CREATE FUNCTION public.request_equipment_listing(target_listing bigint, start_on date, end_on date, mode text)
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
    IF mode IS NULL OR mode NOT IN ('borrow','rent') THEN RAISE EXCEPTION 'Choose borrowing or rental'; END IF;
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
    RETURN request;
END;
$$;


CREATE FUNCTION public.create_equipment_listing(equipment_name text, equipment_description text, offer text, daily_rate numeric) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog,public,pg_temp
AS $$
DECLARE result bigint;
BEGIN
    IF public.active_resident_id() IS NULL THEN RAISE EXCEPTION 'Active resident required' USING ERRCODE='42501'; END IF;
    INSERT INTO public.equipment_listings(owner_id,item_name,description,offer_type,rental_rate,rate_unit)
    VALUES (public.active_resident_id(),btrim(equipment_name),btrim(equipment_description),offer,
        CASE WHEN offer <> 'borrow' THEN daily_rate END, CASE WHEN offer <> 'borrow' THEN 'day' END)
    RETURNING listing_id INTO result;
    RETURN result;
END;
$$;
REVOKE ALL ON FUNCTION public.search_equipment_listings(text,date,date,text), public.request_equipment_listing(bigint,date,date,text), public.create_equipment_listing(text,text,text,numeric) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.search_equipment_listings(text,date,date,text), public.request_equipment_listing(bigint,date,date,text), public.create_equipment_listing(text,text,text,numeric) TO authenticated;

COMMIT;
