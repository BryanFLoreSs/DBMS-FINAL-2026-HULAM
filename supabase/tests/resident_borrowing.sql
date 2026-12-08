BEGIN;

INSERT INTO auth.users (id, email, email_confirmed_at) VALUES
    ('10000000-0000-4000-8000-000000000001', 'signup-owner@example.invalid', now()),
    ('10000000-0000-4000-8000-000000000002', 'signup-borrower@example.invalid', now()),
    ('10000000-0000-4000-8000-000000000003', 'unconfirmed@example.invalid', NULL);

DO $$
BEGIN
    IF EXISTS (SELECT FROM public.user_accounts WHERE email = 'unconfirmed@example.invalid') THEN
        RAISE EXCEPTION 'An unconfirmed Auth signup created an application profile';
    END IF;
END;
$$;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '10000000-0000-4000-8000-000000000003', true);
DO $$
BEGIN
    BEGIN
        PERFORM public.activate_confirmed_resident();
        RAISE EXCEPTION 'Unconfirmed account was activated';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
END;
$$;

SELECT set_config('request.jwt.claim.sub', '10000000-0000-4000-8000-000000000001', true);
SELECT public.activate_confirmed_resident();
SELECT public.activate_confirmed_resident();
RESET ROLE;
UPDATE public.user_accounts SET verification_status = 'verified' WHERE email = 'signup-owner@example.invalid';
SET LOCAL ROLE authenticated;
SELECT public.create_borrow_listing('Sample ladder', 'Aluminum ladder');

SELECT set_config('request.jwt.claim.sub', '10000000-0000-4000-8000-000000000002', true);
SELECT public.activate_confirmed_resident();
RESET ROLE;
UPDATE public.user_accounts SET verification_status = 'verified' WHERE email = 'signup-borrower@example.invalid';
SET LOCAL ROLE authenticated;
DO $$
BEGIN
    IF EXISTS (SELECT FROM public.search_borrow_listings('', DATE '2030-01-10', DATE '2030-01-10')) THEN
        RAISE EXCEPTION 'Unreviewed listing appeared in the catalog';
    END IF;
    IF EXISTS (SELECT FROM public.equipment_listings WHERE item_name = 'Sample ladder') THEN
        RAISE EXCEPTION 'Direct table reads exposed another resident''s unreviewed listing';
    END IF;
END;
$$;

RESET ROLE;
INSERT INTO public.user_accounts (full_name, email, account_role)
VALUES ('Sample reviewer', 'signup-reviewer@example.invalid', 'administrator');
INSERT INTO public.listing_reviews (listing_id, administrator_id, review_outcome)
SELECT listing_id, user_id, 'approved'
FROM public.equipment_listings CROSS JOIN public.user_accounts
WHERE item_name = 'Sample ladder' AND email = 'signup-reviewer@example.invalid';

INSERT INTO public.equipment_availability (listing_id, blocked_start_date, blocked_end_date)
SELECT listing_id, DATE '2030-01-11', DATE '2030-01-12'
FROM public.equipment_listings WHERE item_name = 'Sample ladder';

SET LOCAL ROLE authenticated;
DO $$
DECLARE
    listing bigint;
    request bigint;
BEGIN
    SELECT listing_id INTO STRICT listing
    FROM public.search_borrow_listings('Aluminum', DATE '2030-01-10', DATE '2030-01-10');
    BEGIN
        INSERT INTO public.equipment_requests
            (listing_id, requester_id, request_type, requested_start_date, requested_end_date)
        SELECT listing, user_id, 'borrow', DATE '2030-01-11', DATE '2030-01-11'
        FROM public.user_accounts WHERE auth_user_id = auth.uid();
        RAISE EXCEPTION 'Direct request inserts bypassed the booking checks';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
    IF EXISTS (SELECT FROM public.search_borrow_listings('ladder', DATE '2030-01-10', DATE '2030-01-11')) THEN
        RAISE EXCEPTION 'A range sharing the start of a date block appeared available';
    END IF;
    BEGIN
        PERFORM public.request_borrow_listing(listing, DATE '2030-01-10', DATE '2030-01-11');
        RAISE EXCEPTION USING ERRCODE = 'XX000', MESSAGE = 'Booked a blocked boundary date';
    EXCEPTION WHEN raise_exception THEN NULL;
    END;

    request := public.request_borrow_listing(listing, DATE '2030-01-10', DATE '2030-01-10');
    IF request <> public.request_borrow_listing(listing, DATE '2030-01-10', DATE '2030-01-10')
        OR NOT EXISTS (SELECT FROM public.equipment_requests WHERE request_id = request AND request_status = 'pending') THEN
        RAISE EXCEPTION 'Expected one visible pending same-day request';
    END IF;
END;
$$;

ROLLBACK;
