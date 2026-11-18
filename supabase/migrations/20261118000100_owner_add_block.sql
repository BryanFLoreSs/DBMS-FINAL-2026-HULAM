BEGIN;
CREATE FUNCTION public.add_equipment_block(target_listing bigint, start_on date, end_on date) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp
AS $$
BEGIN
    PERFORM 1 FROM public.equipment_listings
    WHERE listing_id = target_listing AND owner_id = public.active_resident_id() FOR SHARE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Only the active owner can block dates' USING ERRCODE = '42501'; END IF;
    IF start_on IS NULL OR end_on IS NULL OR NOT isfinite(start_on) OR NOT isfinite(end_on) OR start_on > end_on THEN
        RAISE EXCEPTION 'Choose valid dates' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('hulam.equipment_calendar:' || target_listing::text, 0));
    IF EXISTS (SELECT FROM public.equipment_availability WHERE listing_id = target_listing
        AND blocked_start_date = start_on AND blocked_end_date = end_on) THEN RETURN; END IF;
    INSERT INTO public.equipment_availability(listing_id,blocked_start_date,blocked_end_date)
    VALUES (target_listing,start_on,end_on);
END;
$$;
REVOKE ALL ON FUNCTION public.add_equipment_block(bigint,date,date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.add_equipment_block(bigint,date,date) TO authenticated;
COMMIT;
