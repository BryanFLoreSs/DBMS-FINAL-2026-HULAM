BEGIN;

CREATE FUNCTION public.lock_equipment_calendar_listing()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = pg_catalog
AS $$
BEGIN
    -- Acquire the per-item lock before entering the exclusion index so
    -- competing inserts cannot each wait on the other's index entry.
    PERFORM pg_advisory_xact_lock(
        hashtextextended('hulam.equipment_calendar:' || NEW.listing_id::text, 0)
    );
    RETURN NEW;
END;
$$;

CREATE TRIGGER lock_equipment_calendar_listing
BEFORE INSERT ON public.equipment_calendar
FOR EACH ROW EXECUTE FUNCTION public.lock_equipment_calendar_listing();

REVOKE EXECUTE ON FUNCTION public.lock_equipment_calendar_listing()
    FROM PUBLIC, anon, authenticated;

COMMIT;
