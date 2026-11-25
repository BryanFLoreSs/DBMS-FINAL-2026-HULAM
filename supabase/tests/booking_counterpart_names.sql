-- Run after the schema migrations with psql -v ON_ERROR_STOP=1.
-- Booking participants can read their counterpart's full_name via
-- booking_counterpart_names(), without widening user_accounts RLS.
-- All fixtures roll back, including when the script is repeated.
BEGIN;

INSERT INTO auth.users (id, email, email_confirmed_at, raw_user_meta_data) VALUES
('60000000-0000-4000-8000-000000000001', 'cp-owner@example.invalid', now(), '{"full_name": "Elena Owner"}'::jsonb),
('60000000-0000-4000-8000-000000000002', 'cp-borrower@example.invalid', now(), '{"full_name": "Marco Borrower"}'::jsonb),
('60000000-0000-4000-8000-000000000003', 'cp-other@example.invalid', now(), '{"full_name": "Unrelated Neighbor"}'::jsonb);

SELECT set_config('request.jwt.claim.sub', '60000000-0000-4000-8000-000000000001', true);
SELECT public.activate_confirmed_resident();
UPDATE public.user_accounts SET verification_status = 'verified';
SELECT public.create_equipment_listing('Counterpart drill', 'Test equipment', 'borrow', NULL);

SELECT set_config('request.jwt.claim.sub', '60000000-0000-4000-8000-000000000002', true);
SELECT public.activate_confirmed_resident();

SELECT set_config('request.jwt.claim.sub', '60000000-0000-4000-8000-000000000003', true);
SELECT public.activate_confirmed_resident();
UPDATE public.user_accounts SET verification_status = 'verified';

INSERT INTO public.user_accounts (full_name, email, account_role)
VALUES ('Counterpart Admin', 'cp-admin@example.invalid', 'administrator');

INSERT INTO public.listing_reviews (listing_id, administrator_id, review_outcome)
SELECT l.listing_id, a.user_id, 'approved'
FROM public.equipment_listings AS l
CROSS JOIN public.user_accounts AS a
WHERE l.item_name = 'Counterpart drill' AND a.email = 'cp-admin@example.invalid';

SET LOCAL ROLE authenticated;
DO $$
DECLARE
    item bigint;
    booking bigint;
    today date := (now() AT TIME ZONE 'Asia/Manila')::date;
    found_name text;
BEGIN
    -- Borrower requests the approved listing.
    PERFORM set_config('request.jwt.claim.sub', '60000000-0000-4000-8000-000000000002', true);
    SELECT listing_id INTO STRICT item
    FROM public.search_equipment_listings('Counterpart drill', today, today, 'borrow');
    booking := public.request_equipment_listing(item, today, today, 'borrow');

    -- 1. Borrower sees owner's full name.
    SELECT counterpart_name INTO STRICT found_name
    FROM public.booking_counterpart_names(ARRAY[booking]);
    IF found_name <> 'Elena Owner' THEN
        RAISE EXCEPTION 'Expected Elena Owner for borrower, got %', found_name;
    END IF;

    -- 4. Direct user_accounts RLS remains strictly scoped to own row.
    IF (SELECT count(*) FROM public.user_accounts) <> 1 THEN
        RAISE EXCEPTION 'Borrower could read more than own user_accounts row';
    END IF;

    -- 2. Owner sees borrower's full name.
    PERFORM set_config('request.jwt.claim.sub', '60000000-0000-4000-8000-000000000001', true);
    SELECT counterpart_name INTO STRICT found_name
    FROM public.booking_counterpart_names(ARRAY[booking]);
    IF found_name <> 'Marco Borrower' THEN
        RAISE EXCEPTION 'Expected Marco Borrower for owner, got %', found_name;
    END IF;

    -- 3. Unrelated resident gets 0 rows.
    PERFORM set_config('request.jwt.claim.sub', '60000000-0000-4000-8000-000000000003', true);
    IF EXISTS (SELECT 1 FROM public.booking_counterpart_names(ARRAY[booking])) THEN
        RAISE EXCEPTION 'Unrelated resident could read counterpart name';
    END IF;
END;
$$;
RESET ROLE;

ROLLBACK;
