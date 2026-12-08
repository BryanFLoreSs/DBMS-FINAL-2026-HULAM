-- Run after the schema migrations with psql -v ON_ERROR_STOP=1.
-- Covers owner workflow transitions and listing writes that must be rejected.
-- All fixtures roll back, including when the script is repeated.
BEGIN;
INSERT INTO auth.users(id,email,email_confirmed_at) VALUES
('30000000-0000-4000-8000-000000000001','transition-owner@example.invalid',now()),
('30000000-0000-4000-8000-000000000002','transition-borrower@example.invalid',now()),
('30000000-0000-4000-8000-000000000003','transition-other@example.invalid',now());
SELECT set_config('request.jwt.claim.sub','30000000-0000-4000-8000-000000000001',true);
SELECT public.activate_confirmed_resident();
UPDATE public.user_accounts SET verification_status = 'verified';
-- Paid rentals require Level 2 (150 EXP) since 20261208020000.
INSERT INTO public.resident_wallets (user_id, xp)
SELECT user_id, 150 FROM public.user_accounts
WHERE auth_user_id = current_setting('request.jwt.claim.sub')::uuid
ON CONFLICT (user_id) DO UPDATE SET xp = GREATEST(public.resident_wallets.xp, 150);
SELECT public.create_equipment_listing('Transition ladder','Test equipment','both',100);
SELECT set_config('request.jwt.claim.sub','30000000-0000-4000-8000-000000000002',true);
SELECT public.activate_confirmed_resident();
SELECT set_config('request.jwt.claim.sub','30000000-0000-4000-8000-000000000003',true);
SELECT public.activate_confirmed_resident();
UPDATE public.user_accounts SET verification_status = 'verified';
INSERT INTO public.user_accounts(full_name,email,account_role) VALUES ('Reviewer','transition-admin@example.invalid','administrator');
INSERT INTO public.listing_reviews(listing_id,administrator_id,review_outcome)
SELECT listing_id,user_id,'approved' FROM public.equipment_listings CROSS JOIN public.user_accounts
WHERE item_name='Transition ladder' AND email='transition-admin@example.invalid';
SET LOCAL ROLE authenticated;
DO $$
DECLARE
    owner_sub CONSTANT text := '30000000-0000-4000-8000-000000000001';
    borrower_sub CONSTANT text := '30000000-0000-4000-8000-000000000002';
    other_sub CONSTANT text := '30000000-0000-4000-8000-000000000003';
    item bigint;
    active_booking bigint;
    declined_booking bigint;
    step text;
    changed integer;
    today date := (now() AT TIME ZONE 'Asia/Manila')::date;
BEGIN
    PERFORM set_config('request.jwt.claim.sub',borrower_sub,true);
    SELECT listing_id INTO STRICT item FROM public.search_equipment_listings('Transition ladder',today,today+1,'rent');
    active_booking := public.request_equipment_listing(item,today,today+1,'rent');
    PERFORM set_config('request.jwt.claim.sub',other_sub,true);
    declined_booking := public.request_equipment_listing(item,today+8,today+8,'borrow');

    -- A declined request cannot be approved afterwards.
    PERFORM set_config('request.jwt.claim.sub',owner_sub,true);
    PERFORM public.decline_equipment_request(declined_booking);
    BEGIN
        PERFORM public.advance_equipment_request(declined_booking,'approve');
        RAISE EXCEPTION USING ERRCODE='XX000', MESSAGE='Owner approved a declined request';
    EXCEPTION WHEN raise_exception THEN NULL;
    END;

    PERFORM public.advance_equipment_request(active_booking,'approve');

    -- An approved request can no longer be declined.
    BEGIN
        PERFORM public.decline_equipment_request(active_booking);
        RAISE EXCEPTION USING ERRCODE='XX000', MESSAGE='Owner declined an approved request';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;

    BEGIN
        PERFORM public.advance_equipment_request(active_booking,'cancel');
        RAISE EXCEPTION USING ERRCODE='XX000', MESSAGE='Unknown owner action was accepted';
    EXCEPTION WHEN invalid_parameter_value THEN NULL;
    END;

    -- Only the listing owner can move a transaction forward.
    FOREACH step IN ARRAY ARRAY['confirm_deposit','release','return'] LOOP
        PERFORM set_config('request.jwt.claim.sub',borrower_sub,true);
        BEGIN
            PERFORM public.advance_equipment_request(active_booking,step);
            RAISE EXCEPTION USING ERRCODE='XX000', MESSAGE='Borrower performed owner action ' || step;
        EXCEPTION WHEN insufficient_privilege THEN NULL;
        END;
        PERFORM set_config('request.jwt.claim.sub',other_sub,true);
        BEGIN
            PERFORM public.advance_equipment_request(active_booking,step);
            RAISE EXCEPTION USING ERRCODE='XX000', MESSAGE='Unrelated resident performed owner action ' || step;
        EXCEPTION WHEN insufficient_privilege THEN NULL;
        END;
    END LOOP;

    -- Manual deposit confirmation is rejected because deposits must settle via PayMongo GCash.
    PERFORM set_config('request.jwt.claim.sub',owner_sub,true);
    BEGIN
        PERFORM public.advance_equipment_request(active_booking,'confirm_deposit');
        RAISE EXCEPTION USING ERRCODE='XX000', MESSAGE='Owner manually confirmed deposit';
    EXCEPTION WHEN invalid_parameter_value THEN NULL;
    END;
    PERFORM set_config('hulam.test_transition_item',item::text,true);
    PERFORM set_config('hulam.test_transition_booking',active_booking::text,true);
END;
$$;
RESET ROLE;
UPDATE public.equipment_transactions
SET payment_status = 'paid',
    paid_at = CURRENT_TIMESTAMP,
    deposit_confirmed_at = CURRENT_TIMESTAMP
WHERE request_id = current_setting('hulam.test_transition_booking')::bigint;
SET LOCAL ROLE authenticated;
DO $$
DECLARE
    owner_sub CONSTANT text := '30000000-0000-4000-8000-000000000001';
    other_sub CONSTANT text := '30000000-0000-4000-8000-000000000003';
    item bigint := current_setting('hulam.test_transition_item')::bigint;
    active_booking bigint := current_setting('hulam.test_transition_booking')::bigint;
    changed integer;
BEGIN
    -- The deposit cannot be confirmed or altered after pickup.
    PERFORM set_config('request.jwt.claim.sub',owner_sub,true);
    PERFORM public.advance_equipment_request(active_booking,'release');
    IF NOT EXISTS (SELECT FROM public.equipment_transactions
        WHERE request_id=active_booking AND transaction_status='released') THEN
        RAISE EXCEPTION 'Expected the owner to release after the deposit';
    END IF;
    BEGIN
        UPDATE public.equipment_transactions SET deposit_confirmed_at = NULL WHERE request_id = active_booking;
        GET DIAGNOSTICS changed = ROW_COUNT;
        IF changed <> 0 THEN
            RAISE EXCEPTION USING ERRCODE='XX000', MESSAGE='Owner rewrote the deposit record directly';
        END IF;
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
    BEGIN
        PERFORM public.advance_equipment_request(active_booking,'confirm_deposit');
        RAISE EXCEPTION USING ERRCODE='XX000', MESSAGE='Owner manually confirmed deposit after pickup';
    EXCEPTION WHEN invalid_parameter_value THEN NULL;
    END;
    IF NOT EXISTS (SELECT FROM public.equipment_transactions
        WHERE request_id=active_booking AND deposit_confirmed_at IS NOT NULL) THEN
        RAISE EXCEPTION 'Deposit confirmation was lost after pickup';
    END IF;

    -- Owners change only the daily rate on their own listing.
    UPDATE public.equipment_listings SET rental_rate = 150 WHERE listing_id = item;
    GET DIAGNOSTICS changed = ROW_COUNT;
    IF changed <> 1 THEN
        RAISE EXCEPTION 'Expected the owner to update their rental rate';
    END IF;
    BEGIN
        UPDATE public.equipment_listings SET rate_unit = 'week' WHERE listing_id = item;
        RAISE EXCEPTION USING ERRCODE='XX000', MESSAGE='Owner changed the rate unit directly';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
    BEGIN
        UPDATE public.equipment_listings SET listing_status = 'active' WHERE listing_id = item;
        RAISE EXCEPTION USING ERRCODE='XX000', MESSAGE='Owner changed listing status directly';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
    PERFORM set_config('request.jwt.claim.sub',other_sub,true);
    UPDATE public.equipment_listings SET rental_rate = 1 WHERE listing_id = item;
    GET DIAGNOSTICS changed = ROW_COUNT;
    IF changed <> 0 THEN
        RAISE EXCEPTION 'An unrelated resident changed another owner rental rate';
    END IF;
END;
$$;
ROLLBACK;
