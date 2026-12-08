-- Return only direct booking/transaction items between the two participants
-- (borrower and owner) of a given booking chat request.

BEGIN;

CREATE OR REPLACE FUNCTION public.list_direct_booking_items(target_request_id bigint)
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
    pickup_location text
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
        el.pickup_location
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
