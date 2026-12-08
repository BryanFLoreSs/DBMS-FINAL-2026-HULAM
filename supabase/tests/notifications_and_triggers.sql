-- Verifies categorized notifications, automatic triggers (listings, reviews,
-- booking requests, overlapping schedule conflicts, auto-arranged dates,
-- booking chat messages, XP level-up promotions), and read/unread RPCs.
BEGIN;

INSERT INTO auth.users (id, email, email_confirmed_at, raw_user_meta_data) VALUES
('91000000-0000-4000-8000-000000000001', 'notif-mod@example.invalid', now(), '{"full_name": "Notif Moderator"}'::jsonb),
('91000000-0000-4000-8000-000000000002', 'notif-owner@example.invalid', now(), '{"full_name": "Notif Owner"}'::jsonb),
('91000000-0000-4000-8000-000000000003', 'notif-b1@example.invalid', now(), '{"full_name": "Borrower One"}'::jsonb),
('91000000-0000-4000-8000-000000000004', 'notif-b2@example.invalid', now(), '{"full_name": "Borrower Two"}'::jsonb);

INSERT INTO public.user_accounts (auth_user_id, full_name, email, account_role, account_status, verification_status) VALUES
('91000000-0000-4000-8000-000000000001', 'Notif Moderator', 'notif-mod@example.invalid', 'web_admin', 'active', 'verified'),
('91000000-0000-4000-8000-000000000002', 'Notif Owner', 'notif-owner@example.invalid', 'resident', 'active', 'verified'),
('91000000-0000-4000-8000-000000000003', 'Borrower One', 'notif-b1@example.invalid', 'resident', 'active', 'verified'),
('91000000-0000-4000-8000-000000000004', 'Borrower Two', 'notif-b2@example.invalid', 'resident', 'active', 'verified');

-- 1. Owner creates a listing -> moderator receives listing_review notification.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '91000000-0000-4000-8000-000000000002', true);
SELECT public.create_borrow_listing('Pressure Washer', 'High-pressure washer for driveway');

SELECT set_config('request.jwt.claim.sub', '91000000-0000-4000-8000-000000000001', true);
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM public.get_my_notifications(20)
        WHERE category = 'listing_review' AND title = 'New listing waiting for review'
    ) THEN
        RAISE EXCEPTION 'Moderator did not receive listing_review notification';
    END IF;
END;
$$;

-- 2. Moderator approves listing -> owner receives listing_review notification with open_listing.
INSERT INTO public.listing_reviews (listing_id, administrator_id, review_outcome)
SELECT l.listing_id, ua.user_id, 'approved'
FROM public.equipment_listings l
CROSS JOIN public.user_accounts ua
WHERE l.item_name = 'Pressure Washer'
  AND ua.auth_user_id = '91000000-0000-4000-8000-000000000001'::uuid;

SELECT set_config('request.jwt.claim.sub', '91000000-0000-4000-8000-000000000002', true);
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM public.get_my_notifications(20)
        WHERE category = 'listing_review'
          AND action_type = 'open_listing'
          AND title = 'Listing approved: Pressure Washer'
    ) THEN
        RAISE EXCEPTION 'Owner did not receive listing approval notification';
    END IF;
END;
$$;

-- 3. First borrower requests dates; second overlapping borrower triggers schedule conflict + auto_arrange_dates.
SELECT set_config('request.jwt.claim.sub', '91000000-0000-4000-8000-000000000003', true);
SELECT public.request_equipment_listing(
    (SELECT listing_id FROM public.equipment_listings WHERE item_name = 'Pressure Washer'),
    'borrow',
    ((CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Manila')::date + 2),
    ((CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Manila')::date + 3)
);

SELECT set_config('request.jwt.claim.sub', '91000000-0000-4000-8000-000000000004', true);
SELECT public.request_equipment_listing(
    (SELECT listing_id FROM public.equipment_listings WHERE item_name = 'Pressure Washer'),
    'borrow',
    ((CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Manila')::date + 2),
    ((CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Manila')::date + 4)
);

SELECT set_config('request.jwt.claim.sub', '91000000-0000-4000-8000-000000000002', true);
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM public.get_my_notifications(20)
        WHERE category = 'schedule'
          AND action_type = 'auto_arrange_dates'
          AND title = 'Date conflict on Pressure Washer'
    ) THEN
        RAISE EXCEPTION 'Owner did not receive auto_arrange_dates schedule conflict notification';
    END IF;
END;
$$;

-- 4. Owner reschedules Borrower Two -> Borrower Two receives schedule notification with open_chat.
SELECT public.owner_reschedule_booking(
    (
        SELECT er.request_id
        FROM public.equipment_requests er
        JOIN public.user_accounts ua ON ua.user_id = er.requester_id
        WHERE ua.auth_user_id = '91000000-0000-4000-8000-000000000004'::uuid
        LIMIT 1
    ),
    ((CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Manila')::date + 5),
    ((CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Manila')::date + 7)
);

SELECT set_config('request.jwt.claim.sub', '91000000-0000-4000-8000-000000000004', true);
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM public.get_my_notifications(20)
        WHERE category = 'schedule'
          AND action_type = 'open_chat'
          AND title = 'Dates arranged: Pressure Washer'
    ) THEN
        RAISE EXCEPTION 'Borrower did not receive Dates arranged notification';
    END IF;
END;
$$;

-- 5. Booking chat message -> counterpart receives message notification.
SELECT public.send_booking_message(
    (
        SELECT er.request_id
        FROM public.equipment_requests er
        JOIN public.user_accounts ua ON ua.user_id = er.requester_id
        WHERE ua.auth_user_id = '91000000-0000-4000-8000-000000000004'::uuid
        LIMIT 1
    ),
    'Thanks for arranging my dates!'
);

SELECT set_config('request.jwt.claim.sub', '91000000-0000-4000-8000-000000000002', true);
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM public.get_my_notifications(20)
        WHERE category = 'message'
          AND action_type = 'open_chat'
          AND body = 'Thanks for arranging my dates!'
    ) THEN
        RAISE EXCEPTION 'Owner did not receive booking message notification';
    END IF;
END;
$$;

-- 6. Level-up promotion: awarding XP past 150 triggers promotion notification.
RESET ROLE;
DO $$
DECLARE
    b1_id bigint;
BEGIN
    SELECT user_id INTO STRICT b1_id
    FROM public.user_accounts
    WHERE auth_user_id = '91000000-0000-4000-8000-000000000003'::uuid;

    PERFORM public.award_resident_xp_and_points(
        b1_id,
        200,
        20,
        'test_level_up',
        'test_level_up:' || b1_id::text
    );
END;
$$;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '91000000-0000-4000-8000-000000000003', true);
DO $$
DECLARE
    unread_before integer;
    unread_after integer;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM public.get_my_notifications(20)
        WHERE category = 'promotion'
          AND action_type = 'open_profile'
          AND title LIKE 'Promoted to Level 2%'
    ) THEN
        RAISE EXCEPTION 'Resident did not receive Level 2 promotion notification';
    END IF;

    unread_before := public.get_my_unread_notification_count();
    IF unread_before < 1 THEN
        RAISE EXCEPTION 'Expected unread count >= 1, got %', unread_before;
    END IF;

    PERFORM public.mark_notification_read(NULL);
    unread_after := public.get_my_unread_notification_count();
    IF unread_after <> 0 THEN
        RAISE EXCEPTION 'Expected unread count 0 after mark all read, got %', unread_after;
    END IF;
END;
$$;

ROLLBACK;
