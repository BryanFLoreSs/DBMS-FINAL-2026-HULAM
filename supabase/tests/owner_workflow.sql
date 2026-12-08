BEGIN;
INSERT INTO auth.users(id,email,email_confirmed_at) VALUES
('20000000-0000-4000-8000-000000000001','workflow-owner@example.invalid',now()),
('20000000-0000-4000-8000-000000000002','workflow-borrower@example.invalid',now());
SELECT set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',true);
SELECT public.activate_confirmed_resident();
UPDATE public.user_accounts SET verification_status = 'verified';
-- Paid rentals require Level 2 (150 EXP) since 20261208020000.
INSERT INTO public.resident_wallets (user_id, xp)
SELECT user_id, 150 FROM public.user_accounts
WHERE auth_user_id = current_setting('request.jwt.claim.sub')::uuid
ON CONFLICT (user_id) DO UPDATE SET xp = GREATEST(public.resident_wallets.xp, 150);
SELECT public.create_equipment_listing('Workflow drill','Test equipment','both',125.50);
SELECT set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',true);
SELECT public.activate_confirmed_resident();
UPDATE public.user_accounts SET verification_status = 'verified';
INSERT INTO public.user_accounts(full_name,email,account_role) VALUES ('Reviewer','workflow-admin@example.invalid','administrator');
INSERT INTO public.listing_reviews(listing_id,administrator_id,review_outcome)
SELECT listing_id,user_id,'approved' FROM public.equipment_listings CROSS JOIN public.user_accounts
WHERE item_name='Workflow drill' AND email='workflow-admin@example.invalid';
SET LOCAL ROLE authenticated;
DO $$
DECLARE
    item bigint;
    booking bigint;
    today date := (now() AT TIME ZONE 'Asia/Manila')::date;
BEGIN
    SELECT listing_id INTO STRICT item FROM public.search_equipment_listings('Workflow drill',today,today+2,'rent');
    booking := public.request_equipment_listing(item,today,today+2,'rent');
    BEGIN
        PERFORM public.advance_equipment_request(booking,'approve');
        RAISE EXCEPTION USING ERRCODE='XX000', MESSAGE='Borrower approved own request';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
    PERFORM set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',true);
    PERFORM public.add_equipment_block(item,today+5,today+6);
    PERFORM public.add_equipment_block(item,today+5,today+6);
    INSERT INTO storage.objects(bucket_id,name) VALUES ('equipment-photos',item::text || '/sample.jpg');
    PERFORM public.advance_equipment_request(booking,'approve');
    PERFORM public.advance_equipment_request(booking,'approve');
    BEGIN
        PERFORM public.add_equipment_block(item,today,today);
        RAISE EXCEPTION USING ERRCODE='XX000', MESSAGE='Owner blocked an approved reservation';
    EXCEPTION WHEN exclusion_violation THEN NULL;
    END;
    IF NOT EXISTS (SELECT FROM public.equipment_transactions WHERE request_id=booking
        AND agreed_rental_fee=376.50 AND deposit_amount=100.00 AND payment_status='unpaid'
        AND return_due_at=((today+2)+time '23:59') AT TIME ZONE 'Asia/Manila') THEN
        RAISE EXCEPTION 'Missing transaction or incorrect deadline';
    END IF;
    BEGIN
        PERFORM public.advance_equipment_request(booking,'confirm_deposit');
        RAISE EXCEPTION USING ERRCODE='XX000', MESSAGE='Manual deposit confirmation should be rejected';
    EXCEPTION WHEN invalid_parameter_value THEN NULL;
    END;
    BEGIN
        PERFORM public.advance_equipment_request(booking,'release');
        RAISE EXCEPTION USING ERRCODE='XX000', MESSAGE='Released without deposit';
    EXCEPTION WHEN raise_exception THEN NULL;
    END;
    BEGIN
        PERFORM public.advance_equipment_request(booking,'return');
        RAISE EXCEPTION USING ERRCODE='XX000', MESSAGE='Returned before release';
    -- confirm_equipment_return raises 22023 since 20261208020000.
    EXCEPTION WHEN invalid_parameter_value OR raise_exception THEN NULL;
    END;
    PERFORM set_config('hulam.test_workflow_item',item::text,true);
    PERFORM set_config('hulam.test_workflow_booking',booking::text,true);
END;
$$;
RESET ROLE;
UPDATE public.equipment_transactions
SET payment_status = 'paid',
    paid_at = CURRENT_TIMESTAMP,
    deposit_confirmed_at = CURRENT_TIMESTAMP
WHERE request_id = current_setting('hulam.test_workflow_booking')::bigint;
SET LOCAL ROLE authenticated;
DO $$
DECLARE
    item bigint := current_setting('hulam.test_workflow_item')::bigint;
    booking bigint := current_setting('hulam.test_workflow_booking')::bigint;
    today date := (now() AT TIME ZONE 'Asia/Manila')::date;
BEGIN
    PERFORM set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000001',true);
    PERFORM public.advance_equipment_request(booking,'release');
    PERFORM public.advance_equipment_request(booking,'release');
    PERFORM public.advance_equipment_request(booking,'return');
    PERFORM public.advance_equipment_request(booking,'return');
    PERFORM set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',true);
    IF NOT EXISTS (SELECT FROM storage.objects WHERE name=item::text || '/sample.jpg') THEN
        RAISE EXCEPTION 'Borrower cannot read reviewed listing photo';
    END IF;
    BEGIN
        INSERT INTO storage.objects(bucket_id,name) VALUES ('equipment-photos',item::text || '/forbidden.jpg');
        RAISE EXCEPTION USING ERRCODE='XX000', MESSAGE='Borrower uploaded another owner photo';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
    IF NOT EXISTS (SELECT FROM public.search_borrow_listings('Workflow drill',today+1,today+2)) THEN
        RAISE EXCEPTION 'Early return did not free later dates';
    END IF;
END;
$$;
ROLLBACK;
