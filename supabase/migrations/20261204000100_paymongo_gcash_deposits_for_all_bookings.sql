-- Require PayMongo GCash refundable deposits (min ₱100, default ₱100)
-- for both free borrows and paid rentals, and enforce PayMongo-only deposit settlement.

BEGIN;

-- 1. Refundable deposit column on listings (owner-set, default ₱100, min ₱100)
ALTER TABLE public.equipment_listings
    ADD COLUMN IF NOT EXISTS deposit_amount numeric(10, 2) NOT NULL DEFAULT 100.00
        CHECK (deposit_amount >= 100.00);

GRANT SELECT (deposit_amount), UPDATE (deposit_amount)
    ON public.equipment_listings TO authenticated;

-- 2. Snapshot refundable deposit on each approved transaction
ALTER TABLE public.equipment_transactions
    ADD COLUMN IF NOT EXISTS deposit_amount numeric(10, 2) NOT NULL DEFAULT 100.00
        CHECK (deposit_amount >= 0.00);

GRANT SELECT (deposit_amount)
    ON public.equipment_transactions TO authenticated;

-- Upgrade any still-awaiting free borrows without a confirmed deposit so
-- borrowers can settle the deposit via PayMongo GCash.
UPDATE public.equipment_transactions
SET payment_status = 'unpaid',
    payment_method = 'paymongo'
WHERE transaction_status = 'awaiting_release'
  AND deposit_confirmed_at IS NULL
  AND payment_status = 'waived';

-- 3. Update create_equipment_listing to accept target_deposit_amount (default ₱100)
DROP FUNCTION IF EXISTS public.create_equipment_listing(text, text, text, numeric, bigint, text);
CREATE FUNCTION public.create_equipment_listing(
    equipment_name text,
    equipment_description text,
    offer text,
    daily_rate numeric,
    target_category_id bigint DEFAULT NULL,
    target_pickup_location text DEFAULT NULL,
    target_deposit_amount numeric DEFAULT 100.00
)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    result bigint;
    cleaned_location text := NULLIF(btrim(coalesce(target_pickup_location, '')), '');
    resolved_deposit numeric(10, 2) := round(coalesce(target_deposit_amount, 100.00), 2);
BEGIN
    IF public.active_resident_id() IS NULL THEN
        RAISE EXCEPTION 'Active resident required' USING ERRCODE = '42501';
    END IF;

    IF resolved_deposit < 100.00 THEN
        RAISE EXCEPTION 'Refundable deposit must be at least ₱100 for PayMongo GCash'
            USING ERRCODE = '22023';
    END IF;

    INSERT INTO public.equipment_listings (
        owner_id,
        category_id,
        item_name,
        description,
        offer_type,
        rental_rate,
        rate_unit,
        pickup_location,
        deposit_amount
    )
    VALUES (
        public.active_resident_id(),
        target_category_id,
        btrim(equipment_name),
        btrim(equipment_description),
        offer,
        CASE WHEN offer <> 'borrow' THEN daily_rate END,
        CASE WHEN offer <> 'borrow' THEN 'day' END,
        cleaned_location,
        resolved_deposit
    )
    RETURNING listing_id INTO result;

    RETURN result;
END;
$$;

REVOKE ALL ON FUNCTION public.create_equipment_listing(text, text, text, numeric, bigint, text, numeric) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_equipment_listing(text, text, text, numeric, bigint, text, numeric) TO authenticated;

-- 4. Update search_equipment_listings to include deposit_amount
DROP FUNCTION IF EXISTS public.search_equipment_listings(text, date, date, text, bigint);
CREATE FUNCTION public.search_equipment_listings(
    search_text text,
    start_on date,
    end_on date,
    mode text,
    target_category_id bigint DEFAULT NULL
)
RETURNS TABLE (
    listing_id bigint,
    item_name text,
    description text,
    rental_rate numeric,
    rate_unit text,
    category_id bigint,
    category_name text,
    pickup_location text,
    deposit_amount numeric
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
    SELECT
        listing.listing_id,
        listing.item_name,
        listing.description,
        listing.rental_rate,
        listing.rate_unit,
        category.category_id,
        category.category_name,
        listing.pickup_location,
        listing.deposit_amount
    FROM public.equipment_listings AS listing
    LEFT JOIN public.equipment_categories AS category
        ON category.category_id = listing.category_id
       AND category.category_status = 'active'
    WHERE start_on IS NOT NULL
      AND end_on IS NOT NULL
      AND start_on <= end_on
      AND isfinite(start_on)
      AND isfinite(end_on)
      AND listing.owner_id <> public.signed_in_active_resident_id()
      AND listing.listing_status = 'active'
      AND listing.offer_type IN (mode, 'both')
      AND public.borrow_listing_is_reviewed(listing.listing_id)
      AND (target_category_id IS NULL OR category.category_id = target_category_id)
      AND strpos(
          lower(
              listing.item_name || ' ' || listing.description || ' ' ||
              coalesce(listing.pickup_location, '')
          ),
          lower(coalesce(btrim(search_text), ''))
      ) > 0
      AND NOT EXISTS (
          SELECT 1
          FROM public.equipment_calendar AS calendar
          WHERE calendar.listing_id = listing.listing_id
            AND calendar.occupied_dates && CASE
                WHEN start_on <= end_on THEN daterange(start_on, end_on, '[]')
            END
      )
    ORDER BY listing.item_name, listing.listing_id
    LIMIT 50
$$;

REVOKE ALL ON FUNCTION public.search_equipment_listings(text, date, date, text, bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.search_equipment_listings(text, date, date, text, bigint) TO authenticated;

-- 5. Update advance_equipment_request: snapshot deposit_amount, require PayMongo GCash for all bookings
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
        IF booking.request_status IN ('declined', 'cancelled') OR (booking.request_status = 'pending' AND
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
            deposit_amount, service_fee, payment_method, payment_status
        )
        VALUES (
            target_request_id,
            booking.request_type,
            (booking.requested_end_date + time '23:59') AT TIME ZONE 'Asia/Manila',
            rental_total,
            greatest(coalesce(listing.deposit_amount, 100.00), 100.00),
            platform_fee,
            'paymongo',
            'unpaid'
        );
        RETURN;
    END IF;
    SELECT * INTO STRICT handover FROM public.equipment_transactions
    WHERE request_id = target_request_id FOR UPDATE;
    IF action = 'confirm_deposit' THEN
        RAISE EXCEPTION 'Deposits must be settled via PayMongo GCash' USING ERRCODE = '22023';
    ELSIF action = 'release' THEN
        IF handover.transaction_status = 'released' THEN RETURN; END IF;
        IF handover.transaction_status <> 'awaiting_release' OR handover.deposit_confirmed_at IS NULL
            OR local_today < booking.requested_start_date OR CURRENT_TIMESTAMP > handover.return_due_at THEN
            RAISE EXCEPTION 'Deposit must be paid via PayMongo GCash and released within the booking dates';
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

COMMIT;
