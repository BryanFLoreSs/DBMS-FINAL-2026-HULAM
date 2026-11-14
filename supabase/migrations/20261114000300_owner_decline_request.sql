BEGIN;

-- The calendar trigger uses unqualified application relation names.
ALTER FUNCTION public.sync_request_calendar()
    SET search_path = pg_catalog, public, pg_temp;

CREATE FUNCTION public.decline_equipment_request(target_request_id bigint)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
    UPDATE public.equipment_requests AS request
    SET request_status = 'declined', decided_at = statement_timestamp()
    FROM public.equipment_listings AS listing, public.user_accounts AS account
    WHERE request.request_id = target_request_id
      AND request.request_status = 'pending'
      AND request.listing_id = listing.listing_id
      AND listing.owner_id = account.user_id
      AND account.auth_user_id = (SELECT auth.uid())
      AND account.account_status = 'active';

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Request cannot be declined' USING ERRCODE = '42501';
    END IF;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.decline_equipment_request(bigint)
    FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.decline_equipment_request(bigint)
    TO authenticated;

COMMIT;
