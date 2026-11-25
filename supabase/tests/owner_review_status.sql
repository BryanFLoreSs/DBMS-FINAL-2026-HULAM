-- Run after the schema migrations with psql -v ON_ERROR_STOP=1.
-- Owners can inspect the latest review outcome and notes for their own listings
-- via my_listing_review_statuses(), without reading listing_reviews directly.
-- All fixtures roll back, including when the script is repeated.
BEGIN;

INSERT INTO auth.users (id, email, email_confirmed_at) VALUES
('50000000-0000-4000-8000-000000000001', 'review-owner@example.invalid', now()),
('50000000-0000-4000-8000-000000000002', 'review-other@example.invalid', now());

SELECT set_config('request.jwt.claim.sub', '50000000-0000-4000-8000-000000000001', true);
SELECT public.activate_confirmed_resident();
UPDATE public.user_accounts SET verification_status = 'verified';
SELECT public.create_equipment_listing('Review status drill', 'Test equipment', 'borrow', NULL);

SELECT set_config('request.jwt.claim.sub', '50000000-0000-4000-8000-000000000002', true);
SELECT public.activate_confirmed_resident();
UPDATE public.user_accounts SET verification_status = 'verified';

INSERT INTO public.user_accounts (full_name, email, account_role)
VALUES ('Review Admin', 'review-admin@example.invalid', 'administrator');

-- 1. Unreviewed listing returns pending with NULL notes for its owner.
SET LOCAL ROLE authenticated;
DO $$
DECLARE
    row_record record;
BEGIN
    PERFORM set_config('request.jwt.claim.sub', '50000000-0000-4000-8000-000000000001', true);
    SELECT * INTO STRICT row_record FROM public.my_listing_review_statuses();
    IF row_record.review_outcome <> 'pending' OR row_record.notes IS NOT NULL THEN
        RAISE EXCEPTION 'Expected unreviewed listing to be pending with NULL notes, got % / %',
            row_record.review_outcome, row_record.notes;
    END IF;
END;
$$;
RESET ROLE;

-- 2. Admin rejects listing with written notes; owner sees rejected + notes,
--    unrelated neighbor sees 0 rows, and direct listing_reviews SELECT stays blocked.
INSERT INTO public.listing_reviews (listing_id, administrator_id, review_outcome, notes)
SELECT l.listing_id, a.user_id, 'rejected', 'Add clearer photo'
FROM public.equipment_listings AS l
CROSS JOIN public.user_accounts AS a
WHERE l.item_name = 'Review status drill' AND a.email = 'review-admin@example.invalid';

SET LOCAL ROLE authenticated;
DO $$
DECLARE
    row_record record;
BEGIN
    PERFORM set_config('request.jwt.claim.sub', '50000000-0000-4000-8000-000000000001', true);
    SELECT * INTO STRICT row_record FROM public.my_listing_review_statuses();
    IF row_record.review_outcome <> 'rejected' OR row_record.notes IS DISTINCT FROM 'Add clearer photo' THEN
        RAISE EXCEPTION 'Expected rejected with notes, got % / %',
            row_record.review_outcome, row_record.notes;
    END IF;

    IF EXISTS (SELECT 1 FROM public.listing_reviews) THEN
        RAISE EXCEPTION 'Resident owner could read listing_reviews directly';
    END IF;

    PERFORM set_config('request.jwt.claim.sub', '50000000-0000-4000-8000-000000000002', true);
    IF EXISTS (SELECT 1 FROM public.my_listing_review_statuses()) THEN
        RAISE EXCEPTION 'Unrelated resident could read another owner review status';
    END IF;
END;
$$;
RESET ROLE;

-- 3. Admin approves listing; owner now sees approved as latest status.
INSERT INTO public.listing_reviews (listing_id, administrator_id, review_outcome)
SELECT l.listing_id, a.user_id, 'approved'
FROM public.equipment_listings AS l
CROSS JOIN public.user_accounts AS a
WHERE l.item_name = 'Review status drill' AND a.email = 'review-admin@example.invalid';

SET LOCAL ROLE authenticated;
DO $$
DECLARE
    row_record record;
BEGIN
    PERFORM set_config('request.jwt.claim.sub', '50000000-0000-4000-8000-000000000001', true);
    SELECT * INTO STRICT row_record FROM public.my_listing_review_statuses();
    IF row_record.review_outcome <> 'approved' THEN
        RAISE EXCEPTION 'Expected approved as latest status, got %', row_record.review_outcome;
    END IF;
END;
$$;
RESET ROLE;

ROLLBACK;
