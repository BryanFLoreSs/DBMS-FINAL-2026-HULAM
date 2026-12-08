-- Run in an isolated database after the schema migrations.
BEGIN;

INSERT INTO auth.users (id, email)
VALUES
    ('453831b0-1580-4efe-bd04-c8c43171c930', 'active@example.invalid'),
    ('0b2f4b15-5ed6-42a9-9b7c-685a3d7e0c99', 'inactive@example.invalid');

INSERT INTO public.user_accounts (full_name, email, auth_user_id, account_status)
VALUES
    ('Active', 'active@example.invalid', '453831b0-1580-4efe-bd04-c8c43171c930', 'active'),
    ('Inactive', 'inactive@example.invalid', '0b2f4b15-5ed6-42a9-9b7c-685a3d7e0c99', 'inactive');

INSERT INTO public.equipment_listings (owner_id, item_name, description, offer_type)
SELECT user_id, full_name || ' drill', 'Fixture', 'borrow'
FROM public.user_accounts WHERE email IN ('active@example.invalid', 'inactive@example.invalid');

-- An owner and requester share one booking. An inactive participant and an
-- unrelated active account must both be denied access.
INSERT INTO auth.users (id, email) VALUES
    ('e03f29b6-6403-4a6f-ad22-065c70b171f5', 'borrower@example.invalid'),
    ('fab40a83-175c-4771-9c3b-09d9c4d166af', 'unrelated@example.invalid');

INSERT INTO public.user_accounts (full_name, email, auth_user_id) VALUES
    ('Borrower', 'borrower@example.invalid', 'e03f29b6-6403-4a6f-ad22-065c70b171f5'),
    ('Unrelated', 'unrelated@example.invalid', 'fab40a83-175c-4771-9c3b-09d9c4d166af');

WITH request AS (
    INSERT INTO public.equipment_requests (
        listing_id, requester_id, request_type, requested_start_date,
        requested_end_date, request_status, decided_at
    )
    SELECT listing_id, user_id, 'borrow', DATE '2030-01-05',
        DATE '2030-01-05', 'approved', CURRENT_TIMESTAMP
    FROM public.equipment_listings CROSS JOIN public.user_accounts
    WHERE item_name = 'Active drill' AND email = 'borrower@example.invalid'
    RETURNING request_id
)
INSERT INTO public.equipment_transactions (request_id, request_type, return_due_at)
SELECT request_id, 'borrow', TIMESTAMPTZ '2030-01-05 17:00+08' FROM request;

INSERT INTO public.equipment_requests (
    listing_id, requester_id, request_type, requested_start_date, requested_end_date
)
SELECT listing_id, user_id, 'borrow', DATE '2030-01-07', DATE '2030-01-07'
FROM public.equipment_listings CROSS JOIN public.user_accounts
WHERE item_name = 'Active drill' AND email = 'borrower@example.invalid';

INSERT INTO auth.users (id, email) VALUES
    ('63d49b40-deac-46fd-ba91-d1969998a712', 'admin@example.invalid'),
    ('e16d2c74-e865-42f3-b74f-68c3a4a363ad', 'inactive-admin@example.invalid');

INSERT INTO public.user_accounts (full_name, email, auth_user_id, account_role, account_status)
VALUES
    ('Admin', 'admin@example.invalid', '63d49b40-deac-46fd-ba91-d1969998a712', 'administrator', 'active'),
    ('Inactive admin', 'inactive-admin@example.invalid', 'e16d2c74-e865-42f3-b74f-68c3a4a363ad', 'administrator', 'inactive');

INSERT INTO public.listing_reviews (listing_id, administrator_id, review_outcome)
SELECT listing_id, user_id, 'approved'
FROM public.equipment_listings CROSS JOIN public.user_accounts
WHERE item_name = 'Active drill' AND email = 'admin@example.invalid';

-- Paid rentals require Level 2 (150 EXP) since 20261208020000.
INSERT INTO public.resident_wallets (user_id, xp)
SELECT owner_id, 150 FROM public.equipment_listings WHERE item_name = 'Active drill'
ON CONFLICT (user_id) DO UPDATE SET xp = GREATEST(public.resident_wallets.xp, 150);

UPDATE public.equipment_listings
SET offer_type = 'both', rental_rate = 100, rate_unit = 'day'
WHERE item_name = 'Active drill';

INSERT INTO public.equipment_availability (listing_id, blocked_start_date, blocked_end_date)
SELECT listing_id, DATE '2030-01-09', DATE '2030-01-09'
FROM public.equipment_listings;

UPDATE public.user_accounts SET verification_status = 'verified';
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '453831b0-1580-4efe-bd04-c8c43171c930', true);
DO $$
BEGIN
    IF (SELECT count(full_name) FROM public.user_accounts) <> 1
        OR (SELECT full_name FROM public.user_accounts) <> 'Active' THEN
        RAISE EXCEPTION 'Expected only the active signed-in profile';
    END IF;

    IF EXISTS (SELECT 1 FROM public.listing_reviews) THEN
        RAISE EXCEPTION 'A resident could read administrator review records';
    END IF;

    BEGIN
        INSERT INTO public.listing_reviews (listing_id, administrator_id, review_outcome)
        SELECT listing_id, user_id, 'approved'
        FROM public.equipment_listings CROSS JOIN public.user_accounts;
        RAISE EXCEPTION 'Expected a resident review submission to be denied';
    EXCEPTION WHEN insufficient_privilege OR check_violation THEN
        NULL;
    END;

    BEGIN
        PERFORM public.set_resident_account_status(
            (SELECT user_id FROM public.user_accounts), 'inactive'
        );
        RAISE EXCEPTION 'Resident could change account status';
    EXCEPTION WHEN insufficient_privilege THEN
        NULL;
    END;

    IF (SELECT count(*) FROM public.equipment_availability) <> 1
        OR NOT EXISTS (
            SELECT 1 FROM public.equipment_availability JOIN public.equipment_listings USING (listing_id)
            WHERE item_name = 'Active drill'
        ) THEN
        RAISE EXCEPTION 'Expected only the owner blocked dates';
    END IF;

    DELETE FROM public.equipment_availability;
    IF NOT FOUND OR EXISTS (SELECT 1 FROM public.equipment_availability) THEN
        RAISE EXCEPTION 'Expected the owner to remove their own block';
    END IF;

    UPDATE public.equipment_listings SET description = 'Updated', rental_rate = 125.50;
    IF (SELECT count(*) FROM public.equipment_listings) <> 1
        OR NOT EXISTS (
            SELECT 1 FROM public.equipment_listings
            WHERE item_name = 'Active drill' AND description = 'Updated'
                AND rental_rate = 125.50 AND rate_unit = 'day'
        ) THEN
        RAISE EXCEPTION 'Expected access to the signed-in owner listing only';
    END IF;

    IF (SELECT count(*) FROM public.equipment_requests) <> 2
        OR (SELECT count(*) FROM public.equipment_transactions) <> 1 THEN
        RAISE EXCEPTION 'Expected owners to read their booking and transaction';
    END IF;

    BEGIN
        UPDATE public.equipment_requests SET request_status = 'declined';
        RAISE EXCEPTION 'Expected direct request updates to be denied';
    EXCEPTION WHEN insufficient_privilege THEN
        NULL;
    END;

    PERFORM public.decline_equipment_request((
        SELECT request_id FROM public.equipment_requests
        WHERE request_status = 'pending'
    ));
    IF NOT EXISTS (
        SELECT 1 FROM public.equipment_requests
        WHERE request_status = 'declined' AND decided_at IS NOT NULL
    ) THEN
        RAISE EXCEPTION 'Expected the listing owner to decline a pending request';
    END IF;

    BEGIN
        UPDATE public.user_accounts SET account_role = 'administrator';
        RAISE EXCEPTION 'Resident was able to change roles';
    EXCEPTION WHEN insufficient_privilege THEN
        NULL;
    END;

    -- Avatar path persistence & readback.
    PERFORM public.update_my_avatar_path(
        (SELECT user_id FROM public.user_accounts)::text || '/avatar_test.webp'
    );
    IF (SELECT avatar_path FROM public.user_accounts) IS DISTINCT FROM
        ((SELECT user_id FROM public.user_accounts)::text || '/avatar_test.webp') THEN
        RAISE EXCEPTION 'Expected avatar_path to persist and be readable';
    END IF;
    PERFORM public.update_my_avatar_path(NULL);
    IF (SELECT avatar_path FROM public.user_accounts) IS NOT NULL THEN
        RAISE EXCEPTION 'Expected avatar_path to clear to NULL';
    END IF;

    -- Display name update & validation.
    -- Separate statements: a single IF expression would read full_name from a
    -- snapshot taken before the function's UPDATE ran.
    IF public.update_my_display_name('  Active   Resident  ') <> 'Active Resident' THEN
        RAISE EXCEPTION 'Expected update_my_display_name to return the normalized name';
    END IF;
    IF (SELECT full_name FROM public.user_accounts) <> 'Active Resident' THEN
        RAISE EXCEPTION 'Expected update_my_display_name to persist full_name';
    END IF;

    BEGIN
        PERFORM public.update_my_display_name('');
        RAISE EXCEPTION 'Empty display name should be rejected';
    EXCEPTION WHEN invalid_parameter_value THEN
        NULL;
    END;

    BEGIN
        PERFORM public.update_my_display_name('A');
        RAISE EXCEPTION 'Single-character display name should be rejected';
    EXCEPTION WHEN invalid_parameter_value THEN
        NULL;
    END;

    BEGIN
        PERFORM public.update_my_display_name(repeat('x', 121));
        RAISE EXCEPTION 'Overlong display name should be rejected';
    EXCEPTION WHEN invalid_parameter_value THEN
        NULL;
    END;

    PERFORM public.update_my_display_name('Active');
END;
$$;

SELECT set_config('request.jwt.claim.sub', '0b2f4b15-5ed6-42a9-9b7c-685a3d7e0c99', true);
DO $$
BEGIN
    IF EXISTS (SELECT user_id FROM public.user_accounts)
        OR EXISTS (SELECT 1 FROM public.equipment_listings)
        OR EXISTS (SELECT 1 FROM public.equipment_requests)
        OR EXISTS (SELECT 1 FROM public.equipment_transactions) THEN
        RAISE EXCEPTION 'An inactive account could read profile records';
    END IF;

    BEGIN
        PERFORM public.update_my_display_name('Blocked Name');
        RAISE EXCEPTION 'An inactive account could update display name';
    EXCEPTION WHEN insufficient_privilege THEN
        NULL;
    END;
END;
$$;

SELECT set_config('request.jwt.claim.sub', 'e03f29b6-6403-4a6f-ad22-065c70b171f5', true);
DO $$
BEGIN
    IF (SELECT count(*) FROM public.equipment_requests) <> 2
        OR (SELECT count(*) FROM public.equipment_transactions) <> 1 THEN
        RAISE EXCEPTION 'Expected requesters to read their booking and transaction';
    END IF;
    IF EXISTS (SELECT 1 FROM public.equipment_availability) THEN
        RAISE EXCEPTION 'A requester could read another owner blocked dates';
    END IF;
    BEGIN
        PERFORM public.decline_equipment_request((
            SELECT request_id FROM public.equipment_requests
            WHERE request_status = 'approved'
        ));
        RAISE EXCEPTION 'Expected the requester to be unable to decline';
    EXCEPTION WHEN insufficient_privilege THEN
        NULL;
    END;
END;
$$;

SELECT set_config('request.jwt.claim.sub', 'fab40a83-175c-4771-9c3b-09d9c4d166af', true);
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM public.equipment_requests)
        OR EXISTS (SELECT 1 FROM public.equipment_transactions) THEN
        RAISE EXCEPTION 'An unrelated resident could read a booking';
    END IF;
END;
$$;

SELECT set_config('request.jwt.claim.sub', '63d49b40-deac-46fd-ba91-d1969998a712', true);
DO $$
BEGIN
    IF (SELECT count(*) FROM public.equipment_requests) <> 2
        OR (SELECT count(*) FROM public.equipment_transactions) <> 1 THEN
        RAISE EXCEPTION 'Expected an active administrator to monitor bookings';
    END IF;

    PERFORM public.set_resident_account_status((
        SELECT user_id FROM public.user_accounts WHERE full_name = 'Unrelated'
    ), 'inactive');
    IF NOT EXISTS (
        SELECT 1 FROM public.user_accounts
        WHERE full_name = 'Unrelated' AND account_status = 'inactive'
    ) THEN
        RAISE EXCEPTION 'Administrator could not change resident status';
    END IF;

    UPDATE public.equipment_listings SET rental_rate = 150
    WHERE item_name = 'Active drill';
    IF FOUND THEN
        RAISE EXCEPTION 'Administrator could impersonate a listing owner';
    END IF;

    IF (SELECT count(*) FROM public.equipment_listings) <> 2
        OR (SELECT count(*) FROM public.listing_reviews) <> 1 THEN
        RAISE EXCEPTION 'Expected an active administrator to read listings and reviews';
    END IF;

    INSERT INTO public.listing_reviews (listing_id, administrator_id, review_outcome, notes)
    SELECT listing_id, user_id, 'rejected', 'Fixture review'
    FROM public.equipment_listings CROSS JOIN public.user_accounts
    WHERE item_name = 'Inactive drill' AND account_role = 'administrator';

    IF NOT EXISTS (
        SELECT 1 FROM public.listing_reviews
        WHERE review_outcome = 'rejected' AND notes = 'Fixture review'
    ) THEN
        RAISE EXCEPTION 'Expected the active administrator review to be recorded';
    END IF;

    BEGIN
        UPDATE public.equipment_transactions SET transaction_status = 'released';
        RAISE EXCEPTION 'Expected direct administrator transaction writes to be denied';
    EXCEPTION WHEN insufficient_privilege THEN
        NULL;
    END;

    BEGIN
        PERFORM public.update_my_display_name('Blocked Name');
        RAISE EXCEPTION 'Administrator should not use resident display name RPC';
    EXCEPTION WHEN insufficient_privilege THEN
        NULL;
    END;
END;
$$;

SELECT set_config('request.jwt.claim.sub', 'e16d2c74-e865-42f3-b74f-68c3a4a363ad', true);
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM public.equipment_requests)
        OR EXISTS (SELECT 1 FROM public.equipment_transactions) THEN
        RAISE EXCEPTION 'An inactive administrator could monitor bookings';
    END IF;

    IF EXISTS (SELECT 1 FROM public.equipment_listings)
        OR EXISTS (SELECT 1 FROM public.listing_reviews) THEN
        RAISE EXCEPTION 'An inactive administrator could read listings or reviews';
    END IF;
END;
$$;

RESET ROLE;
DO $$
BEGIN
    IF (SELECT count(*) FROM public.equipment_availability) <> 1
        OR (SELECT count(*) FROM public.equipment_calendar WHERE availability_id IS NOT NULL) <> 1
        OR NOT EXISTS (
            SELECT 1 FROM public.equipment_availability
            JOIN public.equipment_listings USING (listing_id)
            WHERE item_name = 'Inactive drill'
        ) THEN
        RAISE EXCEPTION 'Expected only the deleted owner block to leave the calendar';
    END IF;
END;
$$;

ROLLBACK;
