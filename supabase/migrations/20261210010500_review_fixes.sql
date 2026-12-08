-- Fixes from the final review of request expiry and freed-date offers.
--
-- 1. Emails can no longer stay in 'sending' forever: a claim older than 15
--    minutes is claimed again, and each row is tried at most 5 times.
-- 2. Rate-limited or server-error sends go back to the queue
--    (release_email_for_retry) instead of failing for good.
-- 3. Lock order: accept_date_offer now locks the request before the offer,
--    and create_freed_date_offer no longer row-locks the next booking (the
--    advisory calendar lock already serialises calendar writers), so neither
--    can deadlock with reschedules, approvals or the void trigger.
-- 4. Offer deadlines capped at midnight read "midnight tonight".
-- 5. The email dispatcher waits up to 60 s for the edge function.

ALTER TABLE public.notifications
    ADD COLUMN IF NOT EXISTS email_claimed_at timestamptz,
    ADD COLUMN IF NOT EXISTS email_attempts smallint NOT NULL DEFAULT 0
        CHECK (email_attempts >= 0);

CREATE OR REPLACE FUNCTION public.claim_queued_emails(p_limit integer DEFAULT 50)
RETURNS TABLE (
    notification_id bigint,
    title text,
    body text,
    category text,
    full_name text,
    email text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
BEGIN
    -- Stale claims that already used every attempt end as failed.
    UPDATE public.notifications AS n
    SET email_status = 'failed',
        email_error = coalesce(n.email_error, 'Delivery did not finish after 5 attempts')
    WHERE n.email_status = 'sending'
      AND n.email_claimed_at < CURRENT_TIMESTAMP - interval '15 minutes'
      AND n.email_attempts >= 5;

    RETURN QUERY
    WITH picked AS (
        SELECT n.notification_id
        FROM public.notifications AS n
        WHERE n.email_attempts < 5
          AND (
              n.email_status = 'queued'
              OR (n.email_status = 'sending'
                  AND n.email_claimed_at < CURRENT_TIMESTAMP - interval '15 minutes')
          )
        ORDER BY n.created_at, n.notification_id
        LIMIT greatest(1, least(coalesce(p_limit, 50), 200))
        FOR UPDATE SKIP LOCKED
    ),
    claimed AS (
        UPDATE public.notifications AS n
        SET email_status = 'sending',
            email_claimed_at = CURRENT_TIMESTAMP,
            email_attempts = n.email_attempts + 1
        FROM picked
        WHERE n.notification_id = picked.notification_id
        RETURNING n.notification_id, n.title, n.body, n.category, n.recipient_user_id
    )
    SELECT c.notification_id, c.title, c.body, c.category, ua.full_name, ua.email
    FROM claimed AS c
    LEFT JOIN public.user_accounts AS ua ON ua.user_id = c.recipient_user_id;
END;
$$;

REVOKE ALL ON FUNCTION public.claim_queued_emails(integer) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.release_email_for_retry(p_notification_id bigint, p_error text)
RETURNS void
LANGUAGE sql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
    UPDATE public.notifications
    SET email_status = CASE WHEN email_attempts >= 5 THEN 'failed' ELSE 'queued' END,
        email_error = left(p_error, 500)
    WHERE notification_id = p_notification_id
      AND email_status = 'sending';
$$;

REVOKE ALL ON FUNCTION public.release_email_for_retry(bigint, text) FROM PUBLIC, anon, authenticated;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN
        GRANT EXECUTE ON FUNCTION public.claim_queued_emails(integer) TO service_role;
        GRANT EXECUTE ON FUNCTION public.release_email_for_retry(bigint, text) TO service_role;
    END IF;
END $$;

CREATE OR REPLACE FUNCTION public.format_offer_deadline(p_expires timestamptz)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = pg_catalog, public, pg_temp
AS $$
    SELECT CASE
        WHEN (p_expires AT TIME ZONE 'Asia/Manila')::time = time '00:00' THEN 'midnight tonight'
        ELSE to_char(p_expires AT TIME ZONE 'Asia/Manila', 'FMHH12:MI AM') || ' today'
    END
$$;

REVOKE ALL ON FUNCTION public.format_offer_deadline(timestamptz) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.create_freed_date_offer(p_returned public.equipment_requests)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    local_today date := (CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Manila')::date;
    v_freed_start date := greatest(local_today, p_returned.requested_start_date);
    v_freed_end date := p_returned.requested_end_date;
    v_next public.equipment_requests%ROWTYPE;
    v_listing public.equipment_listings%ROWTYPE;
    v_offer_id bigint;
    v_expires timestamptz;
    v_new_end date;
    v_recipient_name text;
BEGIN
    IF local_today > p_returned.requested_end_date THEN
        RETURN NULL;
    END IF;

    -- Free today onward from the returned booking.
    IF p_returned.requested_start_date < local_today THEN
        UPDATE public.equipment_calendar
        SET occupied_dates = daterange(p_returned.requested_start_date, local_today - 1, '[]')
        WHERE request_id = p_returned.request_id;
    ELSE
        DELETE FROM public.equipment_calendar WHERE request_id = p_returned.request_id;
    END IF;

    SELECT er.* INTO v_next
    FROM public.equipment_requests AS er
    LEFT JOIN public.equipment_transactions AS et ON et.request_id = er.request_id
    WHERE er.listing_id = p_returned.listing_id
      AND er.request_id <> p_returned.request_id
      AND er.requested_start_date > local_today
      AND (
          er.request_status = 'pending'
          OR (er.request_status = 'approved' AND et.transaction_status = 'awaiting_release')
      )
    ORDER BY er.requested_start_date, er.request_id
    LIMIT 1;

    IF NOT FOUND THEN
        RETURN NULL;
    END IF;

    IF EXISTS (SELECT 1 FROM public.date_offers
               WHERE listing_id = p_returned.listing_id AND offer_status = 'open') THEN
        RETURN NULL;
    END IF;

    SELECT * INTO STRICT v_listing FROM public.equipment_listings WHERE listing_id = p_returned.listing_id;

    v_expires := least(
        CURRENT_TIMESTAMP + interval '3 hours',
        ((local_today + 1)::timestamp AT TIME ZONE 'Asia/Manila')
    );
    v_new_end := v_freed_start + (v_next.requested_end_date - v_next.requested_start_date);

    INSERT INTO public.date_offers (
        listing_id, source_request_id, target_request_id, recipient_user_id,
        freed_start, freed_end, expires_at
    )
    VALUES (
        p_returned.listing_id, p_returned.request_id, v_next.request_id, v_next.requester_id,
        v_freed_start, v_freed_end, v_expires
    )
    RETURNING offer_id INTO v_offer_id;

    INSERT INTO public.equipment_calendar (listing_id, occupied_dates, offer_id)
    VALUES (p_returned.listing_id, daterange(v_freed_start, v_freed_end, '[]'), v_offer_id);

    SELECT full_name INTO v_recipient_name FROM public.user_accounts WHERE user_id = v_next.requester_id;

    PERFORM public.enqueue_notification(
        v_next.requester_id,
        'user',
        'schedule',
        v_listing.item_name || ' is available early',
        'It came back early. Move your booking from '
            || public.format_hulam_date_range(v_next.requested_start_date, v_next.requested_end_date)
            || ' to ' || public.format_hulam_date_range(v_freed_start, v_new_end)
            || '? Reply in HULAM before ' || public.format_offer_deadline(v_expires) || '.',
        NULL,
        'respond_date_offer',
        jsonb_build_object(
            'offer_id', v_offer_id,
            'request_id', v_next.request_id,
            'listing_id', p_returned.listing_id,
            'listing_name', v_listing.item_name
        ),
        v_listing.owner_id,
        true
    );

    PERFORM public.enqueue_notification(
        v_listing.owner_id,
        'user',
        'schedule',
        'Early-return offer sent',
        'We offered ' || coalesce(v_recipient_name, 'the next borrower') || ' the early dates '
            || public.format_hulam_date_range(v_freed_start, v_new_end)
            || ' for ' || v_listing.item_name || '. You''ll be notified when they reply.',
        NULL,
        'open_schedule',
        jsonb_build_object(
            'offer_id', v_offer_id,
            'request_id', v_next.request_id,
            'listing_id', p_returned.listing_id,
            'listing_name', v_listing.item_name
        ),
        NULL
    );

    RETURN v_offer_id;
END;
$$;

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

    -- Read without locking first: the lock order is equipment_requests ->
    -- equipment_listings -> calendar lock -> date_offers -> equipment_transactions,
    -- matching the void trigger (which runs while the request row is locked).
    SELECT * INTO o FROM public.date_offers WHERE offer_id = p_offer_id;
    IF NOT FOUND OR o.recipient_user_id IS DISTINCT FROM resident THEN
        RAISE EXCEPTION 'Offer not found' USING ERRCODE = '42501';
    END IF;

    SELECT * INTO STRICT booking FROM public.equipment_requests
    WHERE request_id = o.target_request_id FOR UPDATE;
    SELECT * INTO STRICT listing FROM public.equipment_listings
    WHERE listing_id = o.listing_id FOR SHARE;
    PERFORM pg_advisory_xact_lock(hashtextextended('hulam.equipment_calendar:' || listing.listing_id::text, 0));

    SELECT * INTO STRICT o FROM public.date_offers WHERE offer_id = p_offer_id FOR UPDATE;
    IF o.offer_status <> 'open' THEN
        RAISE EXCEPTION 'This offer is no longer open' USING ERRCODE = '22023';
    END IF;
    IF o.expires_at <= CURRENT_TIMESTAMP THEN
        RAISE EXCEPTION 'This offer has expired' USING ERRCODE = '22023';
    END IF;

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

CREATE OR REPLACE FUNCTION public.dispatch_queued_email_delivery()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    v_url text;
    v_secret text;
BEGIN
    IF to_regnamespace('vault') IS NULL OR to_regnamespace('net') IS NULL THEN
        RETURN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.notifications WHERE email_status = 'queued') THEN
        RETURN;
    END IF;

    EXECUTE $q$SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'hulam_functions_url' LIMIT 1$q$
        INTO v_url;
    EXECUTE $q$SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'hulam_cron_secret' LIMIT 1$q$
        INTO v_secret;
    IF v_url IS NULL OR v_secret IS NULL THEN
        RETURN;
    END IF;

    EXECUTE $q$SELECT net.http_post(url := $1, headers := $2, body := '{}'::jsonb, timeout_milliseconds := 60000)$q$
        USING rtrim(v_url, '/') || '/functions/v1/deliver-queued-emails',
              jsonb_build_object('Content-Type', 'application/json', 'x-hulam-cron-secret', v_secret);
END;
$$;
