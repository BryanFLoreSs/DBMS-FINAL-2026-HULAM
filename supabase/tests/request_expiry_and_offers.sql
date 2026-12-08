-- Verifies the notification email queue, request expiry, and freed-date
-- offers (hold, accept, decline, timeout, void).
BEGIN;

INSERT INTO auth.users (id, email, email_confirmed_at, raw_user_meta_data) VALUES
('92000000-0000-4000-8000-000000000001', 'exp-mod@example.invalid', now(), '{"full_name": "Exp Moderator"}'::jsonb),
('92000000-0000-4000-8000-000000000002', 'exp-owner@example.invalid', now(), '{"full_name": "Exp Owner"}'::jsonb),
('92000000-0000-4000-8000-000000000003', 'exp-b1@example.invalid', now(), '{"full_name": "Exp Borrower One"}'::jsonb),
('92000000-0000-4000-8000-000000000004', 'exp-b2@example.invalid', now(), '{"full_name": "Exp Borrower Two"}'::jsonb),
('92000000-0000-4000-8000-000000000005', 'exp-b3@example.invalid', now(), '{"full_name": "Exp Borrower Three"}'::jsonb);

INSERT INTO public.user_accounts (auth_user_id, full_name, email, account_role, account_status, verification_status) VALUES
('92000000-0000-4000-8000-000000000001', 'Exp Moderator', 'exp-mod@example.invalid', 'web_admin', 'active', 'verified'),
('92000000-0000-4000-8000-000000000002', 'Exp Owner', 'exp-owner@example.invalid', 'resident', 'active', 'verified'),
('92000000-0000-4000-8000-000000000003', 'Exp Borrower One', 'exp-b1@example.invalid', 'resident', 'active', 'verified'),
('92000000-0000-4000-8000-000000000004', 'Exp Borrower Two', 'exp-b2@example.invalid', 'resident', 'active', 'verified'),
('92000000-0000-4000-8000-000000000005', 'Exp Borrower Three', 'exp-b3@example.invalid', 'resident', 'active', 'verified');

-- ---------------------------------------------------------------------------
-- 1. Email queue.
-- ---------------------------------------------------------------------------
DO $$
DECLARE
    b1 bigint;
    n_status text;
    n_action text;
    claimed integer;
    claimed_email text;
BEGIN
    SELECT user_id INTO STRICT b1 FROM public.user_accounts WHERE email = 'exp-b1@example.invalid';

    PERFORM public.enqueue_notification(b1, 'user', 'schedule', 'Queued title', 'Queued body',
        NULL, 'respond_date_offer', '{}'::jsonb, NULL, true);
    SELECT email_status, action_type INTO n_status, n_action
    FROM public.notifications WHERE recipient_user_id = b1 AND title = 'Queued title';
    IF n_status IS DISTINCT FROM 'queued' OR n_action IS DISTINCT FROM 'respond_date_offer' THEN
        RAISE EXCEPTION '1a: expected queued/respond_date_offer, got %/%', n_status, n_action;
    END IF;

    PERFORM public.enqueue_notification(b1, 'user', 'schedule', 'Plain title', 'Plain body',
        NULL, 'request_new_dates', '{}'::jsonb, NULL);
    SELECT email_status INTO n_status
    FROM public.notifications WHERE recipient_user_id = b1 AND title = 'Plain title';
    IF n_status IS DISTINCT FROM 'not_requested' THEN
        RAISE EXCEPTION '1b: expected not_requested, got %', n_status;
    END IF;

    SELECT count(*), max(c.email) INTO claimed, claimed_email FROM public.claim_queued_emails(10) c;
    IF claimed <> 1 OR claimed_email IS DISTINCT FROM 'exp-b1@example.invalid' THEN
        RAISE EXCEPTION '1c: expected 1 claimed row for b1, got % (%)', claimed, claimed_email;
    END IF;
    IF (SELECT email_status FROM public.notifications WHERE recipient_user_id = b1 AND title = 'Queued title') <> 'sending' THEN
        RAISE EXCEPTION '1d: claimed row not marked sending';
    END IF;
    SELECT count(*) INTO claimed FROM public.claim_queued_emails(10);
    IF claimed <> 0 THEN
        RAISE EXCEPTION '1e: second claim returned % rows', claimed;
    END IF;

    IF has_function_privilege('authenticated', 'public.claim_queued_emails(integer)', 'EXECUTE') THEN
        RAISE EXCEPTION '1f: authenticated can execute claim_queued_emails';
    END IF;
END;
$$;

-- Shared fixture: the owner creates listings and the moderator approves them.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '92000000-0000-4000-8000-000000000002', true);
SELECT public.create_borrow_listing('Expiry Ladder', 'Ladder for expiry tests');
SELECT public.create_borrow_listing('Offer Drill', 'Drill for offer tests');
SELECT public.create_borrow_listing('Edge Saw', 'Saw for edge-case offer tests');
SELECT public.create_borrow_listing('Blocked Mixer', 'Mixer for blocked accept tests');
SELECT public.create_borrow_listing('Lonely Pump', 'Pump with no next booking');
RESET ROLE;

INSERT INTO public.listing_reviews (listing_id, administrator_id, review_outcome)
SELECT l.listing_id, ua.user_id, 'approved'
FROM public.equipment_listings l
CROSS JOIN public.user_accounts ua
WHERE l.item_name IN ('Expiry Ladder', 'Offer Drill', 'Edge Saw', 'Blocked Mixer', 'Lonely Pump')
  AND ua.email = 'exp-mod@example.invalid';

-- ---------------------------------------------------------------------------
-- 2. Request expiry.
-- ---------------------------------------------------------------------------
DO $$
DECLARE
    today date := (CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Manila')::date;
    ladder bigint;
    b1 bigint;
    past_req bigint;
    today_req bigint;
    future_req bigint;
    expired_count integer;
BEGIN
    SELECT listing_id INTO STRICT ladder FROM public.equipment_listings WHERE item_name = 'Expiry Ladder';
    SELECT user_id INTO STRICT b1 FROM public.user_accounts WHERE email = 'exp-b1@example.invalid';

    INSERT INTO public.equipment_requests (listing_id, requester_id, request_type, requested_start_date, requested_end_date, submitted_at)
    VALUES (ladder, b1, 'borrow', today - 2, today + 1, now() - interval '3 days')
    RETURNING request_id INTO past_req;
    INSERT INTO public.equipment_requests (listing_id, requester_id, request_type, requested_start_date, requested_end_date)
    VALUES (ladder, b1, 'borrow', today, today + 1)
    RETURNING request_id INTO today_req;
    INSERT INTO public.equipment_requests (listing_id, requester_id, request_type, requested_start_date, requested_end_date)
    VALUES (ladder, b1, 'borrow', today + 4, today + 5)
    RETURNING request_id INTO future_req;

    expired_count := public.expire_stale_requests();
    IF expired_count <> 1 THEN
        RAISE EXCEPTION '2a: expected 1 expired request, got %', expired_count;
    END IF;
    IF (SELECT request_status FROM public.equipment_requests WHERE request_id = past_req) <> 'expired'
        OR (SELECT decided_at FROM public.equipment_requests WHERE request_id = past_req) IS NULL THEN
        RAISE EXCEPTION '2b: past-start request not expired with decided_at';
    END IF;
    IF (SELECT count(*) FROM public.equipment_requests
        WHERE request_id IN (today_req, future_req) AND request_status = 'pending') <> 2 THEN
        RAISE EXCEPTION '2c: today/future requests should stay pending';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM public.notifications
        WHERE recipient_user_id = b1
          AND title = 'Request expired: Expiry Ladder'
          AND action_type = 'request_new_dates'
          AND (action_payload ->> 'listing_id')::bigint = ladder
          AND (action_payload ->> 'request_id')::bigint = past_req
          AND email_status = 'queued'
    ) THEN
        RAISE EXCEPTION '2d: borrower did not get a queued expiry notification';
    END IF;

    IF has_function_privilege('authenticated', 'public.expire_stale_requests()', 'EXECUTE') THEN
        RAISE EXCEPTION '2e: authenticated can execute expire_stale_requests';
    END IF;

    PERFORM set_config('hulam.test_expired_req', past_req::text, false);
END;
$$;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '92000000-0000-4000-8000-000000000002', true);
DO $$
BEGIN
    BEGIN
        PERFORM public.advance_equipment_request(current_setting('hulam.test_expired_req')::bigint, 'approve');
        RAISE EXCEPTION '2f: expired request was approved';
    EXCEPTION WHEN OTHERS THEN
        IF SQLERRM <> 'This request cannot be approved' THEN
            RAISE EXCEPTION '2f: unexpected approve error: %', SQLERRM;
        END IF;
    END;
    BEGIN
        PERFORM public.owner_reschedule_booking(current_setting('hulam.test_expired_req')::bigint,
            (CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Manila')::date + 10,
            (CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Manila')::date + 11);
        RAISE EXCEPTION '2g: expired request was rescheduled';
    EXCEPTION WHEN OTHERS THEN
        IF SQLERRM LIKE '2g:%' THEN RAISE; END IF;
    END;
END;
$$;

SELECT set_config('request.jwt.claim.sub', '92000000-0000-4000-8000-000000000003', true);
DO $$
BEGIN
    BEGIN
        PERFORM public.cancel_equipment_request(current_setting('hulam.test_expired_req')::bigint);
        RAISE EXCEPTION '2h: expired request was cancelled';
    EXCEPTION WHEN OTHERS THEN
        IF SQLERRM LIKE '2h:%' THEN RAISE; END IF;
    END;
END;
$$;
RESET ROLE;

-- ---------------------------------------------------------------------------
-- 3. Freed-date offers: creation on early return and the hold.
-- ---------------------------------------------------------------------------
-- Test helper: create a booking in a given state directly.
CREATE FUNCTION pg_temp.make_booking(p_item text, p_email text, p_start_offset integer, p_end_offset integer, p_state text)
RETURNS bigint
LANGUAGE plpgsql AS $$
DECLARE
    today date := (CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Manila')::date;
    v_listing bigint;
    v_user bigint;
    v_req bigint;
BEGIN
    SELECT listing_id INTO STRICT v_listing FROM public.equipment_listings WHERE item_name = p_item;
    SELECT user_id INTO STRICT v_user FROM public.user_accounts WHERE email = p_email;
    IF p_state = 'pending' THEN
        INSERT INTO public.equipment_requests (listing_id, requester_id, request_type, requested_start_date, requested_end_date)
        VALUES (v_listing, v_user, 'borrow', today + p_start_offset, today + p_end_offset)
        RETURNING request_id INTO v_req;
        RETURN v_req;
    END IF;
    INSERT INTO public.equipment_requests (listing_id, requester_id, request_type, requested_start_date, requested_end_date,
        request_status, submitted_at, decided_at)
    VALUES (v_listing, v_user, 'borrow', today + p_start_offset, today + p_end_offset,
        'approved', now() - interval '10 days', now() - interval '9 days')
    RETURNING request_id INTO v_req;
    INSERT INTO public.equipment_transactions (request_id, request_type, return_due_at, transaction_status, released_at)
    VALUES (v_req, 'borrow', ((today + p_end_offset) + time '23:59') AT TIME ZONE 'Asia/Manila',
        CASE WHEN p_state = 'released' THEN 'released' ELSE 'awaiting_release' END,
        CASE WHEN p_state = 'released' THEN now() - interval '8 days' END);
    RETURN v_req;
END;
$$;

SELECT set_config('hulam.t3_b1', pg_temp.make_booking('Offer Drill', 'exp-b1@example.invalid', -1, 3, 'released')::text, false);
SELECT set_config('hulam.t3_b2', pg_temp.make_booking('Offer Drill', 'exp-b2@example.invalid', 5, 7, 'awaiting')::text, false);
SELECT set_config('hulam.t3_b3', pg_temp.make_booking('Offer Drill', 'exp-b3@example.invalid', 9, 9, 'pending')::text, false);
SELECT set_config('hulam.t3_drill', (SELECT listing_id::text FROM public.equipment_listings WHERE item_name = 'Offer Drill'), false);

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '92000000-0000-4000-8000-000000000002', true);
SELECT public.confirm_equipment_return(current_setting('hulam.t3_b1')::bigint);
RESET ROLE;

DO $$
DECLARE
    today date := (CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Manila')::date;
    o public.date_offers%ROWTYPE;
    b2 bigint;
    owner_id bigint;
BEGIN
    SELECT user_id INTO STRICT b2 FROM public.user_accounts WHERE email = 'exp-b2@example.invalid';
    SELECT user_id INTO STRICT owner_id FROM public.user_accounts WHERE email = 'exp-owner@example.invalid';
    SELECT * INTO STRICT o FROM public.date_offers WHERE listing_id = current_setting('hulam.t3_drill')::bigint;
    IF o.offer_status <> 'open' OR o.recipient_user_id <> b2
        OR o.target_request_id <> current_setting('hulam.t3_b2')::bigint
        OR o.source_request_id <> current_setting('hulam.t3_b1')::bigint
        OR o.freed_start <> today OR o.freed_end <> today + 3
        OR o.expires_at > now() + interval '3 hours' OR o.expires_at <= now() THEN
        RAISE EXCEPTION '3a: unexpected offer %', row_to_json(o);
    END IF;
    IF (SELECT occupied_dates FROM public.equipment_calendar WHERE request_id = current_setting('hulam.t3_b1')::bigint)
        <> daterange(today - 1, today - 1, '[]') THEN
        RAISE EXCEPTION '3b: returned booking calendar row not shrunk to yesterday';
    END IF;
    IF (SELECT occupied_dates FROM public.equipment_calendar WHERE offer_id = o.offer_id)
        IS DISTINCT FROM daterange(today, today + 3, '[]') THEN
        RAISE EXCEPTION '3c: hold row missing or wrong';
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM public.notifications
        WHERE recipient_user_id = b2 AND action_type = 'respond_date_offer'
          AND (action_payload ->> 'offer_id')::bigint = o.offer_id
          AND email_status = 'queued'
          AND title = 'Offer Drill is available early'
    ) THEN
        RAISE EXCEPTION '3d: recipient offer notification missing';
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM public.notifications
        WHERE recipient_user_id = owner_id AND title = 'Early-return offer sent'
          AND email_status = 'not_requested'
    ) THEN
        RAISE EXCEPTION '3e: owner offer notice missing';
    END IF;
    PERFORM set_config('hulam.t3_offer', o.offer_id::text, false);
END;
$$;

SET LOCAL ROLE authenticated;
-- B3 cannot request held dates; owner cannot block them.
SELECT set_config('request.jwt.claim.sub', '92000000-0000-4000-8000-000000000005', true);
DO $$
BEGIN
    BEGIN
        PERFORM public.request_equipment_listing(current_setting('hulam.t3_drill')::bigint,
            (CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Manila')::date,
            (CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Manila')::date, 'borrow');
        RAISE EXCEPTION '3f: held date was requestable';
    EXCEPTION WHEN OTHERS THEN
        IF SQLERRM <> 'This item is unavailable on those dates' THEN
            RAISE EXCEPTION '3f: unexpected error: %', SQLERRM;
        END IF;
    END;
    IF (SELECT count(*) FROM public.date_offers) <> 0 THEN
        RAISE EXCEPTION '3g: non-recipient can see offers';
    END IF;
    IF (SELECT count(*) FROM public.get_my_date_offer(current_setting('hulam.t3_offer')::bigint)) <> 0 THEN
        RAISE EXCEPTION '3h: non-recipient can read offer details';
    END IF;
END;
$$;

SELECT set_config('request.jwt.claim.sub', '92000000-0000-4000-8000-000000000002', true);
DO $$
BEGIN
    BEGIN
        PERFORM public.add_equipment_block(current_setting('hulam.t3_drill')::bigint,
            (CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Manila')::date,
            (CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Manila')::date);
        RAISE EXCEPTION '3i: owner blocked a held date';
    EXCEPTION WHEN OTHERS THEN
        IF SQLERRM LIKE '3i:%' THEN RAISE; END IF;
    END;
    IF (SELECT count(*) FROM public.date_offers) <> 1 THEN
        RAISE EXCEPTION '3j: owner cannot see the offer';
    END IF;
END;
$$;

SELECT set_config('request.jwt.claim.sub', '92000000-0000-4000-8000-000000000004', true);
DO $$
DECLARE
    today date := (CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Manila')::date;
    d record;
BEGIN
    IF (SELECT count(*) FROM public.date_offers) <> 1 THEN
        RAISE EXCEPTION '3k: recipient cannot see the offer';
    END IF;
    SELECT * INTO STRICT d FROM public.get_my_date_offer(current_setting('hulam.t3_offer')::bigint);
    IF d.offer_status <> 'open' OR d.new_start <> today OR d.new_end <> today + 2
        OR d.old_start <> today + 5 OR d.old_end <> today + 7 OR d.listing_name <> 'Offer Drill' THEN
        RAISE EXCEPTION '3l: unexpected offer details %', row_to_json(d);
    END IF;
END;
$$;
RESET ROLE;

-- Edge cases on 'Edge Saw' and 'Lonely Pump'.
-- A: returned on its last day, next booking exists -> hold just today.
SELECT set_config('hulam.t3_a', pg_temp.make_booking('Edge Saw', 'exp-b1@example.invalid', -2, 0, 'released')::text, false);
SELECT set_config('hulam.t3_p', pg_temp.make_booking('Edge Saw', 'exp-b3@example.invalid', 3, 3, 'pending')::text, false);
-- C: ended yesterday, returned late -> no offer.
SELECT set_config('hulam.t3_c', pg_temp.make_booking('Edge Saw', 'exp-b2@example.invalid', -5, -3, 'released')::text, false);
-- L: nothing after it on its listing -> no offer, still shrunk.
SELECT set_config('hulam.t3_l', pg_temp.make_booking('Lonely Pump', 'exp-b1@example.invalid', -1, 2, 'released')::text, false);

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '92000000-0000-4000-8000-000000000002', true);
SELECT public.confirm_equipment_return(current_setting('hulam.t3_a')::bigint);
SELECT public.confirm_equipment_return(current_setting('hulam.t3_c')::bigint);
SELECT public.confirm_equipment_return(current_setting('hulam.t3_l')::bigint);
RESET ROLE;

DO $$
DECLARE
    today date := (CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Manila')::date;
    saw bigint;
    o public.date_offers%ROWTYPE;
BEGIN
    SELECT listing_id INTO STRICT saw FROM public.equipment_listings WHERE item_name = 'Edge Saw';
    SELECT * INTO STRICT o FROM public.date_offers WHERE listing_id = saw;
    IF o.source_request_id <> current_setting('hulam.t3_a')::bigint
        OR o.target_request_id <> current_setting('hulam.t3_p')::bigint
        OR o.freed_start <> today OR o.freed_end <> today THEN
        RAISE EXCEPTION '3m: last-day return offer wrong %', row_to_json(o);
    END IF;
    IF (SELECT occupied_dates FROM public.equipment_calendar WHERE request_id = current_setting('hulam.t3_c')::bigint)
        <> daterange(today - 5, today - 3, '[]') THEN
        RAISE EXCEPTION '3n: late return changed the calendar';
    END IF;
    IF EXISTS (SELECT 1 FROM public.date_offers WHERE source_request_id = current_setting('hulam.t3_c')::bigint) THEN
        RAISE EXCEPTION '3o: late return created an offer';
    END IF;
    IF EXISTS (SELECT 1 FROM public.date_offers WHERE source_request_id = current_setting('hulam.t3_l')::bigint) THEN
        RAISE EXCEPTION '3p: offer created with no next booking';
    END IF;
    IF (SELECT occupied_dates FROM public.equipment_calendar WHERE request_id = current_setting('hulam.t3_l')::bigint)
        <> daterange(today - 1, today - 1, '[]') THEN
        RAISE EXCEPTION '3q: no-next return not shrunk to yesterday';
    END IF;
    -- Clear A's offer so the same-day case can run on this listing.
    DELETE FROM public.date_offers WHERE offer_id = o.offer_id;
END;
$$;

-- E: started today and returned today -> its calendar row is removed.
SELECT set_config('hulam.t3_e', pg_temp.make_booking('Edge Saw', 'exp-b2@example.invalid', 0, 1, 'released')::text, false);
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '92000000-0000-4000-8000-000000000002', true);
SELECT public.confirm_equipment_return(current_setting('hulam.t3_e')::bigint);
RESET ROLE;

DO $$
DECLARE
    today date := (CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Manila')::date;
    o public.date_offers%ROWTYPE;
BEGIN
    IF EXISTS (SELECT 1 FROM public.equipment_calendar WHERE request_id = current_setting('hulam.t3_e')::bigint) THEN
        RAISE EXCEPTION '3r: same-day return left a calendar row';
    END IF;
    SELECT * INTO STRICT o FROM public.date_offers WHERE source_request_id = current_setting('hulam.t3_e')::bigint;
    IF (SELECT occupied_dates FROM public.equipment_calendar WHERE offer_id = o.offer_id)
        IS DISTINCT FROM daterange(today, today + 1, '[]') THEN
        RAISE EXCEPTION '3s: same-day return hold wrong';
    END IF;
END;
$$;

ROLLBACK;
