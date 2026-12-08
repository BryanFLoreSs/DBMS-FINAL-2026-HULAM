-- Responding to freed-date offers: accept, decline, timeout, and voiding an
-- offer whose target booking changed for another reason.

-- 1. Accept: move the target booking to start on the freed day, same length.
CREATE OR REPLACE FUNCTION public.accept_date_offer(p_offer_id bigint)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
SET lock_timeout = '5s'
AS $$
DECLARE
    resident bigint := public.active_resident_id();
    o public.date_offers%ROWTYPE;
    booking public.equipment_requests%ROWTYPE;
    listing public.equipment_listings%ROWTYPE;
    handover public.equipment_transactions%ROWTYPE;
    new_start date;
    new_end date;
    borrower_name text;
BEGIN
    IF resident IS NULL THEN
        RAISE EXCEPTION 'Active resident required' USING ERRCODE = '42501';
    END IF;

    SELECT * INTO o FROM public.date_offers WHERE offer_id = p_offer_id FOR UPDATE;
    IF NOT FOUND OR o.recipient_user_id IS DISTINCT FROM resident THEN
        RAISE EXCEPTION 'Offer not found' USING ERRCODE = '42501';
    END IF;
    IF o.offer_status <> 'open' THEN
        RAISE EXCEPTION 'This offer is no longer open' USING ERRCODE = '22023';
    END IF;
    IF o.expires_at <= CURRENT_TIMESTAMP THEN
        RAISE EXCEPTION 'This offer has expired' USING ERRCODE = '22023';
    END IF;

    -- Lock hierarchy: equipment_requests -> equipment_listings -> calendar lock -> equipment_transactions
    SELECT * INTO STRICT booking FROM public.equipment_requests
    WHERE request_id = o.target_request_id FOR UPDATE;
    SELECT * INTO STRICT listing FROM public.equipment_listings
    WHERE listing_id = o.listing_id FOR SHARE;
    PERFORM pg_advisory_xact_lock(hashtextextended('hulam.equipment_calendar:' || listing.listing_id::text, 0));

    IF booking.request_status NOT IN ('pending', 'approved') THEN
        RAISE EXCEPTION 'This offer is no longer open' USING ERRCODE = '22023';
    END IF;

    IF booking.request_status = 'approved' THEN
        SELECT * INTO handover FROM public.equipment_transactions
        WHERE request_id = booking.request_id FOR UPDATE;
        IF NOT FOUND OR handover.transaction_status <> 'awaiting_release' THEN
            RAISE EXCEPTION 'This offer is no longer open' USING ERRCODE = '22023';
        END IF;
    END IF;

    new_start := o.freed_start;
    new_end := new_start + (booking.requested_end_date - booking.requested_start_date);

    DELETE FROM public.equipment_calendar WHERE offer_id = o.offer_id;

    IF EXISTS (
        SELECT 1 FROM public.equipment_calendar AS cal
        WHERE cal.listing_id = listing.listing_id
          AND cal.occupied_dates && daterange(new_start, new_end, '[]')
          AND cal.request_id IS DISTINCT FROM booking.request_id
    ) THEN
        RAISE EXCEPTION 'Selected dates overlap an existing booking or blocked date'
            USING ERRCODE = '23P01';
    END IF;

    -- Mark accepted first so the void trigger ignores the date change below.
    UPDATE public.date_offers
    SET offer_status = 'accepted', responded_at = CURRENT_TIMESTAMP
    WHERE offer_id = o.offer_id;

    IF booking.request_status = 'approved' THEN
        UPDATE public.equipment_transactions
        SET return_due_at = (new_end + time '23:59') AT TIME ZONE 'Asia/Manila'
        WHERE request_id = booking.request_id;
    END IF;

    -- The borrower chose these dates: skip the "owner updated your schedule" notice.
    PERFORM set_config('hulam.offer_accept', 'on', true);
    UPDATE public.equipment_requests
    SET requested_start_date = new_start,
        requested_end_date = new_end
    WHERE request_id = booking.request_id;
    PERFORM set_config('hulam.offer_accept', 'off', true);

    SELECT full_name INTO borrower_name FROM public.user_accounts WHERE user_id = resident;
    borrower_name := coalesce(borrower_name, 'The borrower');

    PERFORM public.enqueue_notification(
        listing.owner_id,
        'user',
        'schedule',
        borrower_name || ' moved their booking',
        borrower_name || ' accepted the early dates '
            || public.format_hulam_date_range(new_start, new_end)
            || ' for ' || listing.item_name || '.',
        NULL,
        'open_schedule',
        jsonb_build_object(
            'offer_id', o.offer_id,
            'request_id', booking.request_id,
            'listing_id', listing.listing_id,
            'listing_name', listing.item_name
        ),
        resident,
        true
    );
END;
$$;

REVOKE ALL ON FUNCTION public.accept_date_offer(bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.accept_date_offer(bigint) TO authenticated;

-- 2. Decline: release the hold; the days open to everyone.
CREATE OR REPLACE FUNCTION public.decline_date_offer(p_offer_id bigint)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
SET lock_timeout = '5s'
AS $$
DECLARE
    resident bigint := public.active_resident_id();
    o public.date_offers%ROWTYPE;
    item_name text;
    owner_id bigint;
    borrower_name text;
BEGIN
    IF resident IS NULL THEN
        RAISE EXCEPTION 'Active resident required' USING ERRCODE = '42501';
    END IF;

    SELECT * INTO o FROM public.date_offers WHERE offer_id = p_offer_id FOR UPDATE;
    IF NOT FOUND OR o.recipient_user_id IS DISTINCT FROM resident THEN
        RAISE EXCEPTION 'Offer not found' USING ERRCODE = '42501';
    END IF;
    IF o.offer_status <> 'open' THEN
        RAISE EXCEPTION 'This offer is no longer open' USING ERRCODE = '22023';
    END IF;

    DELETE FROM public.equipment_calendar WHERE offer_id = o.offer_id;
    UPDATE public.date_offers
    SET offer_status = 'declined', responded_at = CURRENT_TIMESTAMP
    WHERE offer_id = o.offer_id;

    SELECT el.item_name, el.owner_id INTO item_name, owner_id
    FROM public.equipment_listings AS el WHERE el.listing_id = o.listing_id;
    SELECT full_name INTO borrower_name FROM public.user_accounts WHERE user_id = resident;

    PERFORM public.enqueue_notification(
        owner_id,
        'user',
        'schedule',
        'Early dates declined',
        coalesce(borrower_name, 'The borrower') || ' kept their original dates for ' || item_name
            || '. The early dates are open to everyone now.',
        NULL,
        'open_schedule',
        jsonb_build_object('offer_id', o.offer_id, 'listing_id', o.listing_id, 'listing_name', item_name),
        resident
    );
END;
$$;

REVOKE ALL ON FUNCTION public.decline_date_offer(bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.decline_date_offer(bigint) TO authenticated;

-- 3. Job: close offers nobody answered in time.
CREATE OR REPLACE FUNCTION public.expire_date_offers()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
SET lock_timeout = '5s'
AS $$
DECLARE
    o public.date_offers%ROWTYPE;
    item_name text;
    expired_count integer := 0;
BEGIN
    FOR o IN
        SELECT * FROM public.date_offers
        WHERE offer_status = 'open' AND expires_at <= CURRENT_TIMESTAMP
        ORDER BY offer_id
        FOR UPDATE SKIP LOCKED
    LOOP
        DELETE FROM public.equipment_calendar WHERE offer_id = o.offer_id;
        UPDATE public.date_offers
        SET offer_status = 'expired', responded_at = CURRENT_TIMESTAMP
        WHERE offer_id = o.offer_id;

        SELECT el.item_name INTO item_name FROM public.equipment_listings AS el WHERE el.listing_id = o.listing_id;
        PERFORM public.enqueue_notification(
            o.recipient_user_id,
            'user',
            'schedule',
            'Offer expired: ' || item_name,
            'The early dates for ' || item_name
                || ' are now open to everyone. Your original booking is unchanged.',
            NULL,
            'open_requests',
            jsonb_build_object('offer_id', o.offer_id, 'request_id', o.target_request_id,
                'listing_id', o.listing_id, 'listing_name', item_name),
            NULL
        );
        expired_count := expired_count + 1;
    END LOOP;
    RETURN expired_count;
END;
$$;

REVOKE ALL ON FUNCTION public.expire_date_offers() FROM PUBLIC, anon, authenticated;

-- 4. Void an open offer when its target booking is cancelled, declined,
--    expired or moved by someone else.
CREATE OR REPLACE FUNCTION public.void_date_offers_for_request()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    v_offer_id bigint;
BEGIN
    FOR v_offer_id IN
        SELECT offer_id FROM public.date_offers
        WHERE target_request_id = NEW.request_id AND offer_status = 'open'
        FOR UPDATE
    LOOP
        DELETE FROM public.equipment_calendar WHERE offer_id = v_offer_id;
        UPDATE public.date_offers
        SET offer_status = 'void', responded_at = CURRENT_TIMESTAMP
        WHERE offer_id = v_offer_id;
    END LOOP;
    RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.void_date_offers_for_request() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_void_date_offers ON public.equipment_requests;
CREATE TRIGGER trg_void_date_offers
    AFTER UPDATE OF request_status, requested_start_date, requested_end_date ON public.equipment_requests
    FOR EACH ROW
    WHEN (
        NEW.request_status NOT IN ('pending', 'approved')
        OR NEW.requested_start_date IS DISTINCT FROM OLD.requested_start_date
        OR NEW.requested_end_date IS DISTINCT FROM OLD.requested_end_date
    )
    EXECUTE FUNCTION public.void_date_offers_for_request();

-- 5. notify_on_equipment_request_update: identical to
--    20261208040000_notification_categories_triggers_and_actions.sql except
--    that the "Dates arranged" notice is skipped while accept_date_offer moves
--    a booking (the borrower chose those dates themselves).
CREATE OR REPLACE FUNCTION public.notify_on_equipment_request_update()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    v_owner_id bigint;
    v_item_name text;
    v_owner_name text;
    v_requester_name text;
    v_old_dates text;
    v_new_dates text;
BEGIN
    SELECT el.owner_id, el.item_name
    INTO v_owner_id, v_item_name
    FROM public.equipment_listings el
    WHERE el.listing_id = NEW.listing_id;

    IF v_owner_id IS NULL THEN
        RETURN NEW;
    END IF;

    SELECT ua.full_name INTO v_owner_name
    FROM public.user_accounts ua
    WHERE ua.user_id = v_owner_id;

    SELECT ua.full_name INTO v_requester_name
    FROM public.user_accounts ua
    WHERE ua.user_id = NEW.requester_id;

    v_owner_name := coalesce(v_owner_name, 'The owner');
    v_requester_name := coalesce(v_requester_name, 'The borrower');
    v_old_dates := public.format_hulam_date_range(OLD.requested_start_date, OLD.requested_end_date);
    v_new_dates := public.format_hulam_date_range(NEW.requested_start_date, NEW.requested_end_date);

    IF OLD.request_status IS DISTINCT FROM NEW.request_status THEN
        IF NEW.request_status = 'approved' THEN
            PERFORM public.enqueue_notification(
                NEW.requester_id,
                'user',
                'booking_request',
                'Request approved: ' || v_item_name,
                'Your request for ' || v_new_dates || ' was approved. Complete your refundable deposit to unlock pickup.',
                NULL,
                'open_requests',
                jsonb_build_object(
                    'request_id', NEW.request_id,
                    'listing_id', NEW.listing_id,
                    'listing_name', v_item_name
                ),
                v_owner_id
            );
        ELSIF NEW.request_status = 'declined' THEN
            PERFORM public.enqueue_notification(
                NEW.requester_id,
                'user',
                'booking_request',
                'Request declined: ' || v_item_name,
                'The owner could not approve your request for ' || v_new_dates || '. Browse other available tools in Explore.',
                NULL,
                'open_explore',
                jsonb_build_object(
                    'request_id', NEW.request_id,
                    'listing_id', NEW.listing_id,
                    'listing_name', v_item_name
                ),
                v_owner_id
            );
        ELSIF NEW.request_status = 'cancelled' THEN
            PERFORM public.enqueue_notification(
                v_owner_id,
                'user',
                'booking_request',
                'Request cancelled: ' || v_item_name,
                v_requester_name || ' cancelled their request for ' || v_new_dates || '.',
                NULL,
                'open_inbox',
                jsonb_build_object(
                    'request_id', NEW.request_id,
                    'listing_id', NEW.listing_id,
                    'listing_name', v_item_name
                ),
                NEW.requester_id
            );
        END IF;
    END IF;

    IF (OLD.requested_start_date IS DISTINCT FROM NEW.requested_start_date
        OR OLD.requested_end_date IS DISTINCT FROM NEW.requested_end_date)
        AND coalesce(current_setting('hulam.offer_accept', true), '') <> 'on' THEN
        PERFORM public.enqueue_notification(
            NEW.requester_id,
            'user',
            'schedule',
            'Dates arranged: ' || v_item_name,
            v_owner_name || ' updated your schedule from ' || v_old_dates || ' to ' || v_new_dates
                || '. Tap to view or message the owner.',
            NULL,
            'open_chat',
            jsonb_build_object(
                'request_id', NEW.request_id,
                'listing_id', NEW.listing_id,
                'listing_name', v_item_name,
                'counterpart_name', v_owner_name,
                'old_start_date', OLD.requested_start_date,
                'old_end_date', OLD.requested_end_date,
                'new_start_date', NEW.requested_start_date,
                'new_end_date', NEW.requested_end_date
            ),
            v_owner_id
        );
    END IF;

    RETURN NEW;
END;
$$;
