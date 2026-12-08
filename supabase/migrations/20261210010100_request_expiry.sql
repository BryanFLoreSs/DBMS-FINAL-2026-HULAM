-- Request expiry.
--
-- A request still 'pending' after its start date (Asia/Manila) becomes
-- 'expired'. A daily pg_cron job (see the scheduled-jobs migration) calls
-- expire_stale_requests(). The borrower gets an in-app notice and an email
-- with a "Pick new dates" action. Expired requests can never be approved.

-- 1. Allow 'expired' in the status and decided_at checks.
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
        EXECUTE format('ALTER TABLE public.equipment_requests DROP CONSTRAINT %I', constraint_name);
    END LOOP;
END;
$$;

ALTER TABLE public.equipment_requests
    ADD CONSTRAINT equipment_requests_status_check
        CHECK (request_status IN ('pending', 'approved', 'declined', 'cancelled', 'expired')),
    ADD CONSTRAINT equipment_requests_decided_at_check
        CHECK (
            (request_status = 'pending' AND decided_at IS NULL)
            OR (
                request_status IN ('approved', 'declined', 'cancelled', 'expired')
                AND decided_at IS NOT NULL
                AND decided_at >= submitted_at
            )
        );

-- 2. Job function: expire pending requests whose start date has passed.
CREATE OR REPLACE FUNCTION public.expire_stale_requests()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
SET lock_timeout = '5s'
AS $$
DECLARE
    local_today date := (CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Manila')::date;
    expired_count integer;
BEGIN
    WITH stale AS (
        SELECT er.request_id
        FROM public.equipment_requests AS er
        WHERE er.request_status = 'pending'
          AND er.requested_start_date < local_today
        FOR UPDATE SKIP LOCKED
    )
    UPDATE public.equipment_requests AS er
    SET request_status = 'expired',
        decided_at = GREATEST(statement_timestamp(), er.submitted_at)
    FROM stale
    WHERE er.request_id = stale.request_id;

    GET DIAGNOSTICS expired_count = ROW_COUNT;
    RETURN expired_count;
END;
$$;

REVOKE ALL ON FUNCTION public.expire_stale_requests() FROM PUBLIC, anon, authenticated;

-- 3. Tell the borrower their request expired.
CREATE OR REPLACE FUNCTION public.notify_on_request_expired()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    v_owner_id bigint;
    v_item_name text;
BEGIN
    SELECT el.owner_id, el.item_name
    INTO v_owner_id, v_item_name
    FROM public.equipment_listings AS el
    WHERE el.listing_id = NEW.listing_id;

    PERFORM public.enqueue_notification(
        NEW.requester_id,
        'user',
        'booking_request',
        'Request expired: ' || coalesce(v_item_name, 'your item'),
        'The owner didn''t respond before '
            || public.format_hulam_date_range(NEW.requested_start_date, NEW.requested_end_date)
            || '. Pick new dates to try again.',
        NULL,
        'request_new_dates',
        jsonb_build_object(
            'request_id', NEW.request_id,
            'listing_id', NEW.listing_id,
            'listing_name', v_item_name
        ),
        v_owner_id,
        true
    );
    RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.notify_on_request_expired() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_notify_on_request_expired ON public.equipment_requests;
CREATE TRIGGER trg_notify_on_request_expired
    AFTER UPDATE OF request_status ON public.equipment_requests
    FOR EACH ROW
    WHEN (NEW.request_status = 'expired' AND OLD.request_status IS DISTINCT FROM 'expired')
    EXECUTE FUNCTION public.notify_on_request_expired();

-- 4. advance_equipment_request: identical to
--    20261208020000_early_return_trust_points_and_wallet.sql except that the
--    approve guard also rejects 'expired'.
CREATE OR REPLACE FUNCTION public.advance_equipment_request(target_request_id bigint, action text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
SET lock_timeout = '5s'
AS $$
DECLARE
    booking public.equipment_requests%ROWTYPE;
    listing public.equipment_listings%ROWTYPE;
    handover public.equipment_transactions%ROWTYPE;
    local_today date := (CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Manila')::date;
    borrower_xp integer := 0;
    tier_discount smallint := 0;
    orig_deposit numeric(10, 2);
    orig_rental numeric(12, 2);
    final_deposit numeric(10, 2);
    final_rental numeric(12, 2);
    platform_fee numeric(10, 2);
BEGIN
    IF action = 'return' THEN
        PERFORM public.confirm_equipment_return(target_request_id, NULL);
        RETURN;
    END IF;

    SELECT * INTO STRICT booking FROM public.equipment_requests
    WHERE request_id = target_request_id FOR UPDATE;
    SELECT * INTO STRICT listing FROM public.equipment_listings
    WHERE listing_id = booking.listing_id FOR SHARE;
    IF listing.owner_id IS DISTINCT FROM public.active_resident_id() THEN
        RAISE EXCEPTION 'Only the active listing owner can perform this action' USING ERRCODE = '42501';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('hulam.equipment_calendar:' || listing.listing_id::text, 0));

    IF action = 'approve' THEN
        IF booking.request_status = 'approved' AND EXISTS (SELECT FROM public.equipment_transactions WHERE request_id = target_request_id) THEN
            RETURN;
        END IF;
        IF booking.request_status IN ('declined', 'cancelled', 'expired') OR (booking.request_status = 'pending' AND
            (booking.requested_end_date < local_today OR NOT public.borrow_listing_is_reviewed(listing.listing_id))) THEN
            RAISE EXCEPTION 'This request cannot be approved';
        END IF;
        IF booking.request_type = 'rent' AND listing.rate_unit <> 'day' THEN
            RAISE EXCEPTION 'Rental approval requires a daily rate';
        END IF;

        UPDATE public.equipment_requests
        SET request_status = 'approved', decided_at = CURRENT_TIMESTAMP
        WHERE request_id = target_request_id AND request_status = 'pending';

        PERFORM public.ensure_resident_wallet(booking.requester_id);
        SELECT xp INTO borrower_xp FROM public.resident_wallets WHERE user_id = booking.requester_id;
        SELECT lvl.discount_percent INTO tier_discount FROM public.hulam_level_for_xp(coalesce(borrower_xp, 0)) AS lvl;
        tier_discount := coalesce(tier_discount, 0);

        orig_deposit := greatest(coalesce(listing.deposit_amount, 100.00), 100.00);
        orig_rental := CASE
            WHEN booking.request_type = 'rent'
                THEN listing.rental_rate * (booking.requested_end_date - booking.requested_start_date + 1)
            ELSE NULL
        END;

        final_deposit := round(orig_deposit * (100 - tier_discount) / 100.0, 2);
        final_rental := CASE
            WHEN orig_rental IS NOT NULL THEN round(orig_rental * (100 - tier_discount) / 100.0, 2)
            ELSE NULL
        END;
        platform_fee := public.compute_hulam_service_fee(booking.request_type, final_rental);

        INSERT INTO public.equipment_transactions (
            request_id,
            request_type,
            return_due_at,
            agreed_rental_fee,
            deposit_amount,
            service_fee,
            payment_method,
            payment_status,
            discount_percent,
            original_deposit_amount,
            original_rental_fee
        )
        VALUES (
            target_request_id,
            booking.request_type,
            (booking.requested_end_date + time '23:59') AT TIME ZONE 'Asia/Manila',
            final_rental,
            final_deposit,
            platform_fee,
            'paymongo',
            'unpaid',
            tier_discount,
            orig_deposit,
            orig_rental
        );
        RETURN;
    END IF;

    SELECT * INTO STRICT handover FROM public.equipment_transactions
    WHERE request_id = target_request_id FOR UPDATE;

    IF action = 'confirm_deposit' THEN
        RAISE EXCEPTION 'Deposits must be settled via PayMongo GCash, On-App Balance, or Trust Points' USING ERRCODE = '22023';
    ELSIF action = 'release' THEN
        IF handover.transaction_status = 'released' THEN RETURN; END IF;
        IF handover.transaction_status <> 'awaiting_release' OR handover.deposit_confirmed_at IS NULL
            OR local_today < booking.requested_start_date OR CURRENT_TIMESTAMP > handover.return_due_at THEN
            RAISE EXCEPTION 'Deposit must be settled and released within the booking dates';
        END IF;
        IF EXISTS (
            SELECT 1 FROM public.equipment_transactions t
            JOIN public.equipment_requests r USING (request_id)
            WHERE r.listing_id = listing.listing_id AND t.transaction_status = 'released'
        ) THEN
            RAISE EXCEPTION 'The previous borrower has not returned this equipment';
        END IF;
        UPDATE public.equipment_transactions
        SET transaction_status = 'released', released_at = CURRENT_TIMESTAMP
        WHERE request_id = target_request_id;
    ELSE
        RAISE EXCEPTION 'Unknown owner action' USING ERRCODE = '22023';
    END IF;
END;
$$;
