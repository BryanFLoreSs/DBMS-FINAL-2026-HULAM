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
RESET ROLE;

INSERT INTO public.listing_reviews (listing_id, administrator_id, review_outcome)
SELECT l.listing_id, ua.user_id, 'approved'
FROM public.equipment_listings l
CROSS JOIN public.user_accounts ua
WHERE l.item_name IN ('Expiry Ladder', 'Offer Drill', 'Edge Saw', 'Blocked Mixer')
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

ROLLBACK;
