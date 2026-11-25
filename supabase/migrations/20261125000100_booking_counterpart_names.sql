BEGIN;

CREATE FUNCTION public.booking_counterpart_names(target_request_ids bigint[])
RETURNS TABLE (
    request_id bigint,
    counterpart_name text
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
    WITH caller AS (
        SELECT public.active_resident_id() AS user_id
    )
    SELECT
        req.request_id,
        CASE
            WHEN req.requester_id = caller.user_id THEN owner_acct.full_name
            ELSE requester_acct.full_name
        END AS counterpart_name
    FROM public.equipment_requests AS req
    JOIN public.equipment_listings AS listing ON listing.listing_id = req.listing_id
    JOIN public.user_accounts AS owner_acct ON owner_acct.user_id = listing.owner_id
    JOIN public.user_accounts AS requester_acct ON requester_acct.user_id = req.requester_id
    CROSS JOIN caller
    WHERE caller.user_id IS NOT NULL
      AND req.request_id = ANY (coalesce(target_request_ids, ARRAY[]::bigint[]))
      AND (req.requester_id = caller.user_id OR listing.owner_id = caller.user_id)
    ORDER BY req.request_id;
$$;

REVOKE ALL ON FUNCTION public.booking_counterpart_names(bigint[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.booking_counterpart_names(bigint[]) TO authenticated;

COMMIT;
