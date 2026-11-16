BEGIN;

CREATE FUNCTION public.approve_equipment_request(target_request_id bigint)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    status text;
BEGIN
    SELECT request.request_status INTO status
    FROM public.equipment_requests AS request
    JOIN public.equipment_listings AS listing USING (listing_id)
    WHERE request.request_id = target_request_id
      AND listing.owner_id = public.active_resident_id()
    FOR UPDATE OF request;

    IF NOT FOUND OR status = 'declined' THEN
        RAISE EXCEPTION 'Request cannot be approved' USING ERRCODE = '42501';
    END IF;
    IF status = 'approved' THEN
        RETURN;
    END IF;

    -- The existing calendar trigger creates the reservation and rejects
    -- approved reservations or owner blocks that overlap either date.
    UPDATE public.equipment_requests
    SET request_status = 'approved', decided_at = statement_timestamp()
    WHERE request_id = target_request_id;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.approve_equipment_request(bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.approve_equipment_request(bigint) TO authenticated;

COMMIT;
