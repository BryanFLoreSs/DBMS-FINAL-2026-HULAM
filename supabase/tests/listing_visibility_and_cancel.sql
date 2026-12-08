-- Run after the schema migrations with psql -v ON_ERROR_STOP=1.
-- Verifies owner listing visibility toggling (set_my_listing_status) and
-- borrower cancellation of pending requests (cancel_equipment_request).
-- All fixtures roll back, including when the script is repeated.
BEGIN;

INSERT INTO auth.users (id, email, email_confirmed_at, raw_user_meta_data) VALUES
('80000000-0000-4000-8000-000000000001', 'vis-owner@example.invalid', now(), '{"full_name": "Vis Owner"}'::jsonb),
('80000000-0000-4000-8000-000000000002', 'vis-borrower@example.invalid', now(), '{"full_name": "Vis Borrower"}'::jsonb),
('80000000-0000-4000-8000-000000000003', 'vis-other@example.invalid', now(), '{"full_name": "Vis Other"}'::jsonb);

SELECT set_config('request.jwt.claim.sub', '80000000-0000-4000-8000-000000000001', true);
SELECT public.activate_confirmed_resident();
UPDATE public.user_accounts SET verification_status = 'verified';
SELECT public.create_equipment_listing('Visibility saw', 'Circular saw', 'borrow', NULL);

SELECT set_config('request.jwt.claim.sub', '80000000-0000-4000-8000-000000000002', true);
SELECT public.activate_confirmed_resident();

SELECT set_config('request.jwt.claim.sub', '80000000-0000-4000-8000-000000000003', true);
SELECT public.activate_confirmed_resident();
UPDATE public.user_accounts SET verification_status = 'verified';

INSERT INTO public.user_accounts (full_name, email, account_role)
VALUES ('Vis Admin', 'vis-admin@example.invalid', 'administrator');

INSERT INTO public.listing_reviews (listing_id, administrator_id, review_outcome)
SELECT l.listing_id, a.user_id, 'approved'
FROM public.equipment_listings AS l
CROSS JOIN public.user_accounts AS a
WHERE l.item_name = 'Visibility saw'
  AND a.email = 'vis-admin@example.invalid';

SET LOCAL ROLE authenticated;
DO $$
DECLARE
    owner_sub CONSTANT text := '80000000-0000-4000-8000-000000000001';
    borrower_sub CONSTANT text := '80000000-0000-4000-8000-000000000002';
    other_sub CONSTANT text := '80000000-0000-4000-8000-000000000003';
    today date := (now() AT TIME ZONE 'Asia/Manila')::date;
    item bigint;
    cancelled_booking bigint;
    approved_booking bigint;
    saved_status text;
    saved_decided_at timestamptz;
BEGIN
    -- Borrower finds active listing.
    PERFORM set_config('request.jwt.claim.sub', borrower_sub, true);
    SELECT listing_id INTO STRICT item
    FROM public.search_equipment_listings('Visibility saw', today, today, 'borrow');

    -- Non-owner cannot toggle listing visibility.
    BEGIN
        PERFORM public.set_my_listing_status(item, 'inactive');
        RAISE EXCEPTION 'Non-owner hid listing';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;

    -- Invalid visibility status rejected with 22023.
    PERFORM set_config('request.jwt.claim.sub', owner_sub, true);
    BEGIN
        PERFORM public.set_my_listing_status(item, 'archived');
        RAISE EXCEPTION 'Invalid listing status accepted';
    EXCEPTION WHEN invalid_parameter_value THEN NULL;
    END;

    -- Owner hides listing: hidden from Explore search and rejected on request.
    PERFORM public.set_my_listing_status(item, 'inactive');

    PERFORM set_config('request.jwt.claim.sub', borrower_sub, true);
    IF EXISTS (
        SELECT 1 FROM public.search_equipment_listings('Visibility saw', today, today, 'borrow')
    ) THEN
        RAISE EXCEPTION 'Hidden listing remained searchable';
    END IF;
    BEGIN
        PERFORM public.request_equipment_listing(item, today, today, 'borrow');
        RAISE EXCEPTION USING ERRCODE = 'XX000', MESSAGE = 'Borrower requested a hidden listing';
    EXCEPTION WHEN SQLSTATE 'P0001' THEN NULL;
    END;

    -- Owner unhides listing: visible in search again.
    PERFORM set_config('request.jwt.claim.sub', owner_sub, true);
    PERFORM public.set_my_listing_status(item, 'active');

    PERFORM set_config('request.jwt.claim.sub', borrower_sub, true);
    IF NOT EXISTS (
        SELECT 1 FROM public.search_equipment_listings('Visibility saw', today, today, 'borrow')
    ) THEN
        RAISE EXCEPTION 'Reactivated listing did not reappear in search';
    END IF;

    -- Borrower creates a pending request.
    cancelled_booking := public.request_equipment_listing(item, today, today, 'borrow');

    -- Neither owner nor unrelated resident can cancel borrower's request.
    PERFORM set_config('request.jwt.claim.sub', owner_sub, true);
    BEGIN
        PERFORM public.cancel_equipment_request(cancelled_booking);
        RAISE EXCEPTION 'Owner cancelled borrower request';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;

    PERFORM set_config('request.jwt.claim.sub', other_sub, true);
    BEGIN
        PERFORM public.cancel_equipment_request(cancelled_booking);
        RAISE EXCEPTION 'Other resident cancelled borrower request';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;

    -- Borrower cancels their pending request.
    PERFORM set_config('request.jwt.claim.sub', borrower_sub, true);
    PERFORM public.cancel_equipment_request(cancelled_booking);

    SELECT request_status, decided_at INTO STRICT saved_status, saved_decided_at
    FROM public.equipment_requests
    WHERE request_id = cancelled_booking;
    IF saved_status <> 'cancelled' OR saved_decided_at IS NULL THEN
        RAISE EXCEPTION 'Expected cancelled status with decided_at, got % / %', saved_status, saved_decided_at;
    END IF;

    -- Repeat cancel fails.
    BEGIN
        PERFORM public.cancel_equipment_request(cancelled_booking);
        RAISE EXCEPTION 'Repeated cancel succeeded';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;

    -- Owner cannot approve or decline a cancelled request.
    PERFORM set_config('request.jwt.claim.sub', owner_sub, true);
    BEGIN
        PERFORM public.advance_equipment_request(cancelled_booking, 'approve');
        RAISE EXCEPTION USING ERRCODE = 'XX000', MESSAGE = 'Owner approved cancelled request';
    EXCEPTION WHEN raise_exception THEN NULL;
    END;
    BEGIN
        PERFORM public.decline_equipment_request(cancelled_booking);
        RAISE EXCEPTION 'Owner declined cancelled request';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;

    -- Borrower submits a new request on the same dates, owner approves it, then cancel fails.
    PERFORM set_config('request.jwt.claim.sub', borrower_sub, true);
    approved_booking := public.request_equipment_listing(item, today, today, 'borrow');

    PERFORM set_config('request.jwt.claim.sub', owner_sub, true);
    PERFORM public.advance_equipment_request(approved_booking, 'approve');

    PERFORM set_config('request.jwt.claim.sub', borrower_sub, true);
    BEGIN
        PERFORM public.cancel_equipment_request(approved_booking);
        RAISE EXCEPTION 'Borrower cancelled approved request';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
END;
$$;
RESET ROLE;

ROLLBACK;
