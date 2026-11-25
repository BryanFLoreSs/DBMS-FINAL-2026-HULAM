BEGIN;

DO $$
DECLARE
    constraint_name text;
BEGIN
    FOR constraint_name IN
        SELECT con.conname
        FROM pg_constraint AS con
        WHERE con.conrelid = 'public.equipment_requests'::regclass
          AND con.contype = 'c'
          AND pg_get_constraintdef(con.oid) LIKE '%request_status%'
    LOOP
        EXECUTE format(
            'ALTER TABLE public.equipment_requests DROP CONSTRAINT %I',
            constraint_name
        );
    END LOOP;
END;
$$;

ALTER TABLE public.equipment_requests
    ADD CONSTRAINT equipment_requests_status_check
        CHECK (request_status IN ('pending', 'approved', 'declined', 'cancelled')),
    ADD CONSTRAINT equipment_requests_decided_at_check
        CHECK (
            (request_status = 'pending' AND decided_at IS NULL)
            OR (
                request_status IN ('approved', 'declined', 'cancelled')
                AND decided_at IS NOT NULL
                AND decided_at >= submitted_at
            )
        );

CREATE OR REPLACE FUNCTION public.advance_equipment_request(target_request_id bigint, action text) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    booking public.equipment_requests%ROWTYPE;
    listing public.equipment_listings%ROWTYPE;
    handover public.equipment_transactions%ROWTYPE;
    local_today date := (CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Manila')::date;
BEGIN
    SELECT * INTO STRICT booking FROM public.equipment_requests
    WHERE request_id = target_request_id FOR UPDATE;
    SELECT * INTO STRICT listing FROM public.equipment_listings
    WHERE listing_id = booking.listing_id FOR SHARE;
    IF listing.owner_id IS DISTINCT FROM public.active_resident_id() THEN
        RAISE EXCEPTION 'Only the active listing owner can perform this action' USING ERRCODE = '42501';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('hulam.equipment_calendar:' || listing.listing_id::text, 0));
    IF action = 'approve' THEN
        IF booking.request_status = 'approved' AND EXISTS (SELECT FROM public.equipment_transactions WHERE request_id = target_request_id) THEN RETURN; END IF;
        IF booking.request_status IN ('declined', 'cancelled') OR (booking.request_status = 'pending' AND
            (booking.requested_end_date < local_today OR NOT public.borrow_listing_is_reviewed(listing.listing_id))) THEN
            RAISE EXCEPTION 'This request cannot be approved';
        END IF;
        IF booking.request_type = 'rent' AND listing.rate_unit <> 'day' THEN
            RAISE EXCEPTION 'Rental approval requires a daily rate';
        END IF;
        UPDATE public.equipment_requests SET request_status = 'approved', decided_at = CURRENT_TIMESTAMP
        WHERE request_id = target_request_id AND request_status = 'pending';
        INSERT INTO public.equipment_transactions (request_id, request_type, return_due_at, agreed_rental_fee)
        VALUES (target_request_id, booking.request_type,
            (booking.requested_end_date + time '23:59') AT TIME ZONE 'Asia/Manila',
            CASE WHEN booking.request_type = 'rent' THEN listing.rental_rate *
                (booking.requested_end_date - booking.requested_start_date + 1) END);
        RETURN;
    END IF;
    SELECT * INTO STRICT handover FROM public.equipment_transactions
    WHERE request_id = target_request_id FOR UPDATE;
    IF action = 'confirm_deposit' THEN
        IF handover.deposit_confirmed_at IS NOT NULL THEN RETURN; END IF;
        IF handover.transaction_status <> 'awaiting_release' THEN RAISE EXCEPTION 'Pickup has already occurred'; END IF;
        UPDATE public.equipment_transactions SET deposit_confirmed_at = CURRENT_TIMESTAMP WHERE request_id = target_request_id;
    ELSIF action = 'release' THEN
        IF handover.transaction_status = 'released' THEN RETURN; END IF;
        IF handover.transaction_status <> 'awaiting_release' OR handover.deposit_confirmed_at IS NULL
            OR local_today < booking.requested_start_date OR CURRENT_TIMESTAMP > handover.return_due_at THEN
            RAISE EXCEPTION 'Confirm the deposit and release within the booking dates';
        END IF;
        IF EXISTS (SELECT 1 FROM public.equipment_transactions t JOIN public.equipment_requests r USING (request_id)
            WHERE r.listing_id = listing.listing_id AND t.transaction_status = 'released') THEN
            RAISE EXCEPTION 'The previous borrower has not returned this equipment';
        END IF;
        UPDATE public.equipment_transactions SET transaction_status = 'released', released_at = CURRENT_TIMESTAMP
        WHERE request_id = target_request_id;
    ELSIF action = 'return' THEN
        IF handover.transaction_status = 'returned' THEN RETURN; END IF;
        IF handover.transaction_status <> 'released' THEN RAISE EXCEPTION 'Release the equipment before recording its return'; END IF;
        UPDATE public.equipment_transactions SET transaction_status = 'returned', returned_at = CURRENT_TIMESTAMP
        WHERE request_id = target_request_id;
        UPDATE public.equipment_calendar SET occupied_dates = daterange(booking.requested_start_date,
            least(local_today, booking.requested_end_date), '[]') WHERE request_id = target_request_id;
    ELSE
        RAISE EXCEPTION 'Unknown owner action' USING ERRCODE = '22023';
    END IF;
END;
$$;

CREATE FUNCTION public.cancel_equipment_request(target_request_id bigint)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    resident bigint := public.active_resident_id();
BEGIN
    IF resident IS NULL THEN
        RAISE EXCEPTION 'Active resident required' USING ERRCODE = '42501';
    END IF;

    UPDATE public.equipment_requests
    SET request_status = 'cancelled',
        decided_at = GREATEST(statement_timestamp(), submitted_at)
    WHERE request_id = target_request_id
      AND requester_id = resident
      AND request_status = 'pending';

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Request cannot be cancelled' USING ERRCODE = '42501';
    END IF;
END;
$$;

CREATE FUNCTION public.set_my_listing_status(target_listing bigint, new_status text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    resident bigint := public.active_resident_id();
BEGIN
    IF resident IS NULL THEN
        RAISE EXCEPTION 'Active resident required' USING ERRCODE = '42501';
    END IF;

    IF new_status IS NULL OR new_status NOT IN ('active', 'inactive') THEN
        RAISE EXCEPTION 'Choose active or inactive visibility' USING ERRCODE = '22023';
    END IF;

    UPDATE public.equipment_listings
    SET listing_status = new_status
    WHERE listing_id = target_listing
      AND owner_id = resident;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Only the listing owner can change visibility' USING ERRCODE = '42501';
    END IF;
END;
$$;

REVOKE ALL ON FUNCTION
    public.cancel_equipment_request(bigint),
    public.set_my_listing_status(bigint, text)
FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION
    public.cancel_equipment_request(bigint),
    public.set_my_listing_status(bigint, text)
TO authenticated;

COMMIT;
