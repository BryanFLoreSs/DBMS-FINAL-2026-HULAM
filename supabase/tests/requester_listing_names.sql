-- Run after the schema migrations with psql -v ON_ERROR_STOP=1.
-- Borrowers can read the names of listings they requested, and nothing else.
-- All fixtures roll back, including when the script is repeated.
BEGIN;
INSERT INTO auth.users(id,email,email_confirmed_at) VALUES
('40000000-0000-4000-8000-000000000001','names-owner@example.invalid',now()),
('40000000-0000-4000-8000-000000000002','names-borrower@example.invalid',now()),
('40000000-0000-4000-8000-000000000003','names-other@example.invalid',now());
SELECT set_config('request.jwt.claim.sub','40000000-0000-4000-8000-000000000001',true);
SELECT public.activate_confirmed_resident();
UPDATE public.user_accounts SET verification_status = 'verified';
SELECT public.create_equipment_listing('Names rake','Test equipment','borrow',NULL);
SELECT public.create_equipment_listing('Names unrequested','Test equipment','borrow',NULL);
SELECT set_config('request.jwt.claim.sub','40000000-0000-4000-8000-000000000002',true);
SELECT public.activate_confirmed_resident();
SELECT set_config('request.jwt.claim.sub','40000000-0000-4000-8000-000000000003',true);
SELECT public.activate_confirmed_resident();
UPDATE public.user_accounts SET verification_status = 'verified';
INSERT INTO public.user_accounts(full_name,email,account_role) VALUES ('Reviewer','names-admin@example.invalid','administrator');
INSERT INTO public.listing_reviews(listing_id,administrator_id,review_outcome)
SELECT listing_id,user_id,'approved' FROM public.equipment_listings CROSS JOIN public.user_accounts
WHERE item_name LIKE 'Names %' AND email='names-admin@example.invalid';
SET LOCAL ROLE authenticated;
DO $$
DECLARE
    item bigint;
    booking bigint;
    today date := (now() AT TIME ZONE 'Asia/Manila')::date;
BEGIN
    PERFORM set_config('request.jwt.claim.sub','40000000-0000-4000-8000-000000000002',true);
    SELECT listing_id INTO STRICT item FROM public.search_equipment_listings('Names rake',today,today,'borrow');
    booking := public.request_equipment_listing(item,today,today,'borrow');

    IF NOT EXISTS (SELECT FROM public.equipment_requests r JOIN public.equipment_listings l USING (listing_id)
        WHERE r.request_id = booking AND l.item_name = 'Names rake') THEN
        RAISE EXCEPTION 'Borrower could not read the name of the requested listing';
    END IF;
    IF EXISTS (SELECT FROM public.equipment_listings WHERE item_name = 'Names unrequested') THEN
        RAISE EXCEPTION 'Borrower could read a listing they did not request';
    END IF;

    PERFORM set_config('request.jwt.claim.sub','40000000-0000-4000-8000-000000000003',true);
    IF EXISTS (SELECT FROM public.equipment_listings WHERE item_name LIKE 'Names %') THEN
        RAISE EXCEPTION 'An unrelated resident could read another owner listing';
    END IF;

    -- The owner keeps reading their own listings, including the unrequested one.
    PERFORM set_config('request.jwt.claim.sub','40000000-0000-4000-8000-000000000001',true);
    IF (SELECT count(*) FROM public.equipment_listings WHERE item_name LIKE 'Names %') <> 2 THEN
        RAISE EXCEPTION 'Owner lost access to their own listings';
    END IF;
END;
$$;
RESET ROLE;
DO $$
BEGIN
    IF NOT EXISTS (SELECT FROM pg_proc WHERE proname = 'sync_owner_block_calendar'
        AND 'search_path=pg_catalog, public, pg_temp' = ANY (proconfig)) THEN
        RAISE EXCEPTION 'sync_owner_block_calendar search_path is not pinned';
    END IF;
END;
$$;
ROLLBACK;
