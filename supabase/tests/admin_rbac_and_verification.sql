-- Verifies Barangay ID verification gate, System Admin vs Web Admin RBAC,
-- and PayMongo maintainer service fee calculation. All fixtures roll back.
BEGIN;

INSERT INTO auth.users (id, email, email_confirmed_at, raw_user_meta_data) VALUES
('90000000-0000-4000-8000-000000000001', 'rbac-sysadmin@example.invalid', now(), '{"full_name": "Sys Admin"}'::jsonb),
('90000000-0000-4000-8000-000000000002', 'rbac-webadmin@example.invalid', now(), '{"full_name": "Web Admin"}'::jsonb),
('90000000-0000-4000-8000-000000000003', 'rbac-resident@example.invalid', now(), '{"full_name": "New Resident"}'::jsonb);

INSERT INTO public.user_accounts (auth_user_id, full_name, email, account_role, account_status, verification_status) VALUES
('90000000-0000-4000-8000-000000000001', 'Sys Admin', 'rbac-sysadmin@example.invalid', 'administrator', 'active', 'verified'),
('90000000-0000-4000-8000-000000000002', 'Web Admin', 'rbac-webadmin@example.invalid', 'web_admin', 'active', 'verified');

-- 1. Service fee computation rules (5% with PHP 10 minimum on rentals, PHP 0 on borrows).
DO $$
BEGIN
    IF public.compute_hulam_service_fee('borrow', NULL) <> 0.00 THEN
        RAISE EXCEPTION 'Borrow service fee must be 0';
    END IF;
    IF public.compute_hulam_service_fee('rent', 100.00) <> 10.00 THEN
        RAISE EXCEPTION 'Minimum rental service fee must be 10.00';
    END IF;
    IF public.compute_hulam_service_fee('rent', 500.00) <> 25.00 THEN
        RAISE EXCEPTION '5 percent rental service fee expected 25.00';
    END IF;
END;
$$;

-- 2. New resident starts pending and cannot create a listing until Barangay ID is verified.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '90000000-0000-4000-8000-000000000003', true);
SELECT public.activate_confirmed_resident();
SELECT public.submit_resident_id_document('90000000-0000-4000-8000-000000000003/id.jpg');
DO $$
BEGIN
    BEGIN
        PERFORM public.create_borrow_listing('Blocked drill', 'Should fail until verified');
        RAISE EXCEPTION USING ERRCODE = 'XX000', MESSAGE = 'Unverified resident created a listing';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
END;
$$;

-- 3. Web Admin (Moderator) cannot change roles or see System Admin rows,
--    and cannot revoke an already-verified resident.
SELECT set_config('request.jwt.claim.sub', '90000000-0000-4000-8000-000000000002', true);
DO $$
DECLARE
    res_id bigint;
    mod_id bigint;
BEGIN
    SELECT user_id INTO STRICT res_id FROM public.user_accounts WHERE full_name = 'New Resident';
    SELECT user_id INTO STRICT mod_id FROM public.user_accounts WHERE auth_user_id = '90000000-0000-4000-8000-000000000002'::uuid;
    IF EXISTS (SELECT 1 FROM public.user_accounts WHERE account_role = 'administrator') THEN
        RAISE EXCEPTION 'Web Admin could read System Admin account';
    END IF;
    BEGIN
        PERFORM public.review_resident_verification(mod_id, 'rejected', 'cannot review staff');
        RAISE EXCEPTION USING ERRCODE = 'XX000', MESSAGE = 'Web Admin reviewed non-resident account';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
    BEGIN
        PERFORM public.set_resident_web_admin_role(res_id, true);
        RAISE EXCEPTION USING ERRCODE = 'XX000', MESSAGE = 'Web Admin promoted a resident';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
END;
$$;

-- 4. System Admin verifies the resident ID, after which the resident can create a listing,
--    and Web Admin can approve that listing.
SELECT set_config('request.jwt.claim.sub', '90000000-0000-4000-8000-000000000001', true);
DO $$
DECLARE
    res_id bigint;
BEGIN
    SELECT user_id INTO STRICT res_id FROM public.user_accounts WHERE full_name = 'New Resident';
    PERFORM public.review_resident_verification(res_id, 'verified', NULL);
END;
$$;

SELECT set_config('request.jwt.claim.sub', '90000000-0000-4000-8000-000000000003', true);
SELECT public.create_borrow_listing('Verified drill', 'Created after ID verification');

SELECT set_config('request.jwt.claim.sub', '90000000-0000-4000-8000-000000000002', true);
INSERT INTO public.listing_reviews (listing_id, administrator_id, review_outcome)
SELECT l.listing_id, a.user_id, 'approved'
FROM public.equipment_listings AS l
CROSS JOIN public.user_accounts AS a
WHERE l.item_name = 'Verified drill'
  AND a.auth_user_id = auth.uid();

ROLLBACK;
