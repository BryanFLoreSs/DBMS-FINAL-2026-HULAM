BEGIN;

CREATE FUNCTION public.add_listing_date_block(target_listing bigint, start_on date, end_on date)
RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    block_id bigint;
BEGIN
    PERFORM 1 FROM public.equipment_listings
    WHERE listing_id = target_listing AND owner_id = public.active_resident_id()
    FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Only the active listing owner can block dates' USING ERRCODE = '42501';
    END IF;

    IF start_on IS NULL OR end_on IS NULL OR NOT isfinite(start_on)
       OR NOT isfinite(end_on) OR start_on > end_on THEN
        RAISE EXCEPTION 'Choose a valid date range' USING ERRCODE = '22023';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended('hulam.equipment_calendar:' || target_listing::text, 0));
    SELECT availability_id INTO block_id FROM public.equipment_availability
    WHERE listing_id = target_listing AND blocked_start_date = start_on AND blocked_end_date = end_on
    ORDER BY availability_id LIMIT 1;
    IF FOUND THEN RETURN block_id; END IF;

    INSERT INTO public.equipment_availability (listing_id, blocked_start_date, blocked_end_date)
    VALUES (target_listing, start_on, end_on)
    RETURNING availability_id INTO block_id;
    RETURN block_id;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.add_listing_date_block(bigint, date, date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.add_listing_date_block(bigint, date, date) TO authenticated;

COMMIT;
