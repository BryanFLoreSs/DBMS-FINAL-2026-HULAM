-- Verify pickup_lat and pickup_lng columns, constraints, grants, and RPCs.

BEGIN;

INSERT INTO auth.users(id, email, email_confirmed_at) VALUES
    ('90000000-0000-4000-8000-000000000001', 'coord-owner@example.invalid', now()),
    ('90000000-0000-4000-8000-000000000002', 'coord-borrower@example.invalid', now());

SELECT set_config('request.jwt.claim.sub', '90000000-0000-4000-8000-000000000001', true);
SELECT public.activate_confirmed_resident();
UPDATE public.user_accounts SET verification_status = 'verified'
WHERE auth_user_id = '90000000-0000-4000-8000-000000000001';

SELECT set_config('request.jwt.claim.sub', '90000000-0000-4000-8000-000000000002', true);
SELECT public.activate_confirmed_resident();
UPDATE public.user_accounts SET verification_status = 'verified'
WHERE auth_user_id = '90000000-0000-4000-8000-000000000002';

INSERT INTO public.user_accounts(full_name, email, account_role)
VALUES ('Coord Reviewer', 'coord-admin@example.invalid', 'administrator');

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '90000000-0000-4000-8000-000000000001', true);

DO $$
DECLARE
    pinned_id bigint;
    unpinned_id bigint;
    found_lat double precision;
    found_lng double precision;
BEGIN
    -- Valid listing with coordinates
    pinned_id := public.create_equipment_listing(
        'Coord Ladder',
        '6ft aluminum ladder',
        'borrow',
        NULL,
        NULL,
        'Barangay 10 Covered Court',
        100.00,
        10.6765,
        122.9509
    );

    SELECT pickup_lat, pickup_lng INTO STRICT found_lat, found_lng
    FROM public.equipment_listings
    WHERE listing_id = pinned_id;

    IF found_lat <> 10.6765 OR found_lng <> 122.9509 THEN
        RAISE EXCEPTION 'Expected saved coordinates (10.6765, 122.9509), got (%, %)', found_lat, found_lng;
    END IF;

    -- Valid listing without coordinates (backward compatibility)
    unpinned_id := public.create_equipment_listing(
        'Coord Wrench',
        'Adjustable wrench',
        'borrow',
        NULL
    );

    SELECT pickup_lat, pickup_lng INTO STRICT found_lat, found_lng
    FROM public.equipment_listings
    WHERE listing_id = unpinned_id;

    IF found_lat IS NOT NULL OR found_lng IS NOT NULL THEN
        RAISE EXCEPTION 'Expected NULL coordinates for unpinned listing';
    END IF;

    -- Owner can update coordinates directly
    UPDATE public.equipment_listings
    SET pickup_lat = 10.6800, pickup_lng = 122.9550
    WHERE listing_id = unpinned_id;

    -- Half-coordinate must fail
    BEGIN
        PERFORM public.create_equipment_listing(
            'Half Coord',
            'Should fail',
            'borrow',
            NULL,
            NULL,
            NULL,
            100.00,
            10.6765,
            NULL
        );
        RAISE EXCEPTION 'Expected half-coordinate insert to fail';
    EXCEPTION WHEN invalid_parameter_value THEN
        NULL;
    END;

    -- Out-of-range latitude must fail
    BEGIN
        PERFORM public.create_equipment_listing(
            'Bad Lat',
            'Should fail',
            'borrow',
            NULL,
            NULL,
            NULL,
            100.00,
            95.0,
            122.9509
        );
        RAISE EXCEPTION 'Expected out-of-range latitude to fail';
    EXCEPTION WHEN invalid_parameter_value THEN
        NULL;
    END;

    -- Out-of-range longitude must fail
    BEGIN
        PERFORM public.create_equipment_listing(
            'Bad Lng',
            'Should fail',
            'borrow',
            NULL,
            NULL,
            NULL,
            100.00,
            10.6765,
            181.0
        );
        RAISE EXCEPTION 'Expected out-of-range longitude to fail';
    EXCEPTION WHEN invalid_parameter_value THEN
        NULL;
    END;

    -- Half-coordinate table update must fail check constraint
    BEGIN
        UPDATE public.equipment_listings
        SET pickup_lat = NULL
        WHERE listing_id = unpinned_id;
        RAISE EXCEPTION 'Expected half-coordinate update to fail';
    EXCEPTION WHEN check_violation THEN
        NULL;
    END;
END
$$;

RESET ROLE;

INSERT INTO public.listing_reviews(listing_id, administrator_id, review_outcome)
SELECT listing_id, user_id, 'approved'
FROM public.equipment_listings
CROSS JOIN public.user_accounts
WHERE item_name = 'Coord Ladder'
  AND email = 'coord-admin@example.invalid';

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '90000000-0000-4000-8000-000000000002', true);

DO $$
DECLARE
    today date := (now() AT TIME ZONE 'Asia/Manila')::date;
    found_lat double precision;
    found_lng double precision;
    found_listing bigint;
    req_id bigint;
BEGIN
    SELECT listing_id, pickup_lat, pickup_lng
    INTO STRICT found_listing, found_lat, found_lng
    FROM public.search_equipment_listings('Coord Ladder', today, today, 'borrow');

    IF found_lat <> 10.6765 OR found_lng <> 122.9509 THEN
        RAISE EXCEPTION 'search_equipment_listings returned wrong coords: (%, %)', found_lat, found_lng;
    END IF;

    req_id := public.request_equipment_listing(found_listing, today, today, 'borrow');

    SELECT pickup_lat, pickup_lng INTO STRICT found_lat, found_lng
    FROM public.list_direct_booking_items(req_id)
    WHERE request_id = req_id;

    IF found_lat <> 10.6765 OR found_lng <> 122.9509 THEN
        RAISE EXCEPTION 'list_direct_booking_items returned wrong coords: (%, %)', found_lat, found_lng;
    END IF;
END
$$;

ROLLBACK;
