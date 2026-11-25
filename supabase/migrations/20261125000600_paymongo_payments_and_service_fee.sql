BEGIN;

CREATE OR REPLACE FUNCTION public.compute_hulam_service_fee(
    req_type text,
    rental_fee numeric
) RETURNS numeric(10, 2)
LANGUAGE sql IMMUTABLE
AS $$
    SELECT CASE
        WHEN req_type = 'rent' AND coalesce(rental_fee, 0) > 0
            THEN greatest(10.00::numeric, round(rental_fee * 0.05, 2))
        ELSE 0.00::numeric
    END
$$;

ALTER TABLE public.equipment_transactions
    ADD COLUMN IF NOT EXISTS service_fee numeric(10, 2) NOT NULL DEFAULT 0.00
        CHECK (service_fee >= 0),
    ADD COLUMN IF NOT EXISTS payment_method text NOT NULL DEFAULT 'paymongo'
        CHECK (payment_method IN ('paymongo', 'in_person')),
    ADD COLUMN IF NOT EXISTS payment_status text NOT NULL DEFAULT 'unpaid'
        CHECK (payment_status IN ('unpaid', 'pending', 'paid', 'failed', 'waived')),
    ADD COLUMN IF NOT EXISTS paymongo_checkout_id text,
    ADD COLUMN IF NOT EXISTS paymongo_checkout_url text,
    ADD COLUMN IF NOT EXISTS paid_at timestamptz;

UPDATE public.equipment_transactions
SET service_fee = public.compute_hulam_service_fee(request_type, agreed_rental_fee),
    payment_status = CASE
        WHEN request_type = 'borrow' THEN 'waived'
        WHEN deposit_confirmed_at IS NOT NULL THEN 'paid'
        ELSE 'unpaid'
    END,
    paid_at = CASE
        WHEN request_type = 'rent' AND deposit_confirmed_at IS NOT NULL THEN coalesce(paid_at, deposit_confirmed_at)
        ELSE paid_at
    END;

GRANT SELECT (service_fee, payment_method, payment_status, paymongo_checkout_url, paid_at)
    ON public.equipment_transactions TO authenticated;

CREATE TABLE IF NOT EXISTS public.payment_events (
    event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    transaction_id bigint REFERENCES public.equipment_transactions (transaction_id) ON DELETE SET NULL,
    provider text NOT NULL DEFAULT 'paymongo',
    external_event_id text NOT NULL UNIQUE,
    event_type text NOT NULL,
    amount_centavos integer NOT NULL DEFAULT 0 CHECK (amount_centavos >= 0),
    status text NOT NULL,
    created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP
);

ALTER TABLE public.payment_events ENABLE ROW LEVEL SECURITY;

GRANT SELECT ON public.payment_events TO authenticated;

CREATE POLICY administrator_read_payment_events ON public.payment_events
    FOR SELECT TO authenticated
    USING ((SELECT public.is_active_hulam_web_or_system_admin()));

CREATE OR REPLACE FUNCTION public.advance_equipment_request(target_request_id bigint, action text) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    booking public.equipment_requests%ROWTYPE;
    listing public.equipment_listings%ROWTYPE;
    handover public.equipment_transactions%ROWTYPE;
    local_today date := (CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Manila')::date;
    rental_total numeric(10, 2);
    platform_fee numeric(10, 2);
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
        IF booking.request_status = 'declined' OR (booking.request_status = 'pending' AND
            (booking.requested_end_date < local_today OR NOT public.borrow_listing_is_reviewed(listing.listing_id))) THEN
            RAISE EXCEPTION 'This request cannot be approved';
        END IF;
        IF booking.request_type = 'rent' AND listing.rate_unit <> 'day' THEN
            RAISE EXCEPTION 'Rental approval requires a daily rate';
        END IF;
        UPDATE public.equipment_requests SET request_status = 'approved', decided_at = CURRENT_TIMESTAMP
        WHERE request_id = target_request_id AND request_status = 'pending';

        rental_total := CASE
            WHEN booking.request_type = 'rent'
                THEN listing.rental_rate * (booking.requested_end_date - booking.requested_start_date + 1)
            ELSE NULL
        END;
        platform_fee := public.compute_hulam_service_fee(booking.request_type, rental_total);

        INSERT INTO public.equipment_transactions (
            request_id, request_type, return_due_at, agreed_rental_fee,
            service_fee, payment_method, payment_status
        )
        VALUES (
            target_request_id,
            booking.request_type,
            (booking.requested_end_date + time '23:59') AT TIME ZONE 'Asia/Manila',
            rental_total,
            platform_fee,
            'paymongo',
            CASE WHEN booking.request_type = 'rent' THEN 'unpaid' ELSE 'waived' END
        );
        RETURN;
    END IF;
    SELECT * INTO STRICT handover FROM public.equipment_transactions
    WHERE request_id = target_request_id FOR UPDATE;
    IF action = 'confirm_deposit' THEN
        IF handover.deposit_confirmed_at IS NOT NULL THEN RETURN; END IF;
        IF handover.transaction_status <> 'awaiting_release' THEN RAISE EXCEPTION 'Pickup has already occurred'; END IF;
        UPDATE public.equipment_transactions
        SET deposit_confirmed_at = CURRENT_TIMESTAMP,
            payment_status = CASE WHEN request_type = 'rent' AND payment_status <> 'paid' THEN 'paid' ELSE payment_status END,
            paid_at = CASE WHEN request_type = 'rent' THEN coalesce(paid_at, CURRENT_TIMESTAMP) ELSE paid_at END
        WHERE request_id = target_request_id;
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

CREATE FUNCTION public.admin_service_fee_summary()
RETURNS TABLE (
    collected_service_fees numeric,
    pending_service_fees numeric,
    paid_rental_volume numeric,
    paid_transaction_count bigint
)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp
AS $$
    SELECT
        coalesce(sum(CASE WHEN payment_status = 'paid' THEN service_fee ELSE 0 END), 0)::numeric AS collected_service_fees,
        coalesce(sum(CASE WHEN payment_status IN ('unpaid', 'pending') THEN service_fee ELSE 0 END), 0)::numeric AS pending_service_fees,
        coalesce(sum(CASE WHEN payment_status = 'paid' THEN coalesce(agreed_rental_fee, 0) ELSE 0 END), 0)::numeric AS paid_rental_volume,
        count(*) FILTER (WHERE payment_status = 'paid') AS paid_transaction_count
    FROM public.equipment_transactions
    WHERE public.is_active_hulam_web_or_system_admin()
$$;

REVOKE ALL ON FUNCTION public.admin_service_fee_summary() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_service_fee_summary() TO authenticated;

COMMIT;
