BEGIN;

-- Borrowers could read their own requests but not the listing behind them, so
-- request history could only show "Rental request #72". Let the active
-- resident read listings they have requested.
--
-- The check runs as SECURITY DEFINER because participant_read_requests already
-- reads equipment_listings. A listing policy that queried equipment_requests
-- directly would recurse between the two policies.
CREATE FUNCTION public.listing_requested_by_active_resident(target_listing bigint) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp
AS $$
    SELECT EXISTS (
        SELECT 1 FROM public.equipment_requests
        WHERE listing_id = target_listing AND requester_id = public.active_resident_id()
    )
$$;

REVOKE EXECUTE ON FUNCTION public.listing_requested_by_active_resident(bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.listing_requested_by_active_resident(bigint) TO authenticated;

CREATE POLICY requester_read_requested_listings ON public.equipment_listings
    FOR SELECT TO authenticated
    USING (public.listing_requested_by_active_resident(listing_id));

COMMIT;
