-- Run after the schema migrations with psql -v ON_ERROR_STOP=1.
-- Verifies pessimistic locking configuration, PayMongo checkout claim/webhook
-- serialization, and privilege boundaries.
-- All fixtures roll back cleanly.
BEGIN;

-- 1. Verify lock_timeout=5s is configured on all locked RPCs.
DO $$
DECLARE
    fn_sig text;
    expected_fns text[] := ARRAY[
        'public.advance_equipment_request(bigint, text)',
        'public.request_equipment_listing(bigint, date, date, text)',
        'public.add_equipment_block(bigint, date, date)',
        'public.admin_delete_resident_account(bigint)',
        'public.cancel_equipment_request(bigint)',
        'public.decline_equipment_request(bigint)',
        'public.set_my_listing_status(bigint, text)',
        'public.submit_borrower_rating(bigint, integer, text)',
        'public.submit_resident_id_document(text)',
        'public.review_resident_verification(bigint, text, text)',
        'public.set_resident_account_status(bigint, text)',
        'public.set_resident_web_admin_role(bigint, boolean)',
        'public.claim_paymongo_checkout(bigint, bigint)',
        'public.finalize_paymongo_checkout(bigint, text, text)',
        'public.release_paymongo_checkout_claim(bigint)',
        'public.record_paymongo_payment_webhook(text, text, bigint, text, integer)'
    ];
    cfg text[];
BEGIN
    FOREACH fn_sig IN ARRAY expected_fns LOOP
        SELECT proconfig INTO cfg
        FROM pg_proc
        WHERE oid = fn_sig::regprocedure;

        IF cfg IS NULL OR NOT ('lock_timeout=5s' = ANY(cfg)) THEN
            RAISE EXCEPTION 'Missing lock_timeout=5s on % (got %)', fn_sig, cfg;
        END IF;
    END LOOP;
END;
$$;

-- 2. Create test residents, admin, listing, and approved booking.
INSERT INTO auth.users (id, email, email_confirmed_at, raw_user_meta_data) VALUES
('91000000-0000-4000-8000-000000000001', 'lock-owner@example.invalid', now(), '{"full_name": "Lock Owner"}'::jsonb),
('91000000-0000-4000-8000-000000000002', 'lock-borrower@example.invalid', now(), '{"full_name": "Lock Borrower"}'::jsonb);

SELECT set_config('request.jwt.claim.sub', '91000000-0000-4000-8000-000000000001', true);
SELECT public.activate_confirmed_resident();
UPDATE public.user_accounts SET verification_status = 'verified' WHERE email = 'lock-owner@example.invalid';
-- Paid rentals require Level 2 (150 EXP) since 20261208020000.
INSERT INTO public.resident_wallets (user_id, xp)
SELECT user_id, 150 FROM public.user_accounts
WHERE auth_user_id = current_setting('request.jwt.claim.sub')::uuid
ON CONFLICT (user_id) DO UPDATE SET xp = GREATEST(public.resident_wallets.xp, 150);
SELECT public.create_equipment_listing('Lock Test Drill', 'Cordless drill', 'rent', 150.00);

SELECT set_config('request.jwt.claim.sub', '91000000-0000-4000-8000-000000000002', true);
SELECT public.activate_confirmed_resident();
UPDATE public.user_accounts SET verification_status = 'verified' WHERE email = 'lock-borrower@example.invalid';

INSERT INTO public.user_accounts (full_name, email, account_role)
VALUES ('Lock Admin', 'lock-admin@example.invalid', 'administrator');

INSERT INTO public.listing_reviews (listing_id, administrator_id, review_outcome)
SELECT l.listing_id, a.user_id, 'approved'
FROM public.equipment_listings AS l
CROSS JOIN public.user_accounts AS a
WHERE l.item_name = 'Lock Test Drill'
  AND a.email = 'lock-admin@example.invalid';

-- 3. Verify authenticated users cannot call service-role-only PayMongo RPCs.
SET LOCAL ROLE authenticated;
DO $$
BEGIN
    BEGIN
        PERFORM * FROM public.claim_paymongo_checkout(1, 1);
        RAISE EXCEPTION 'authenticated called claim_paymongo_checkout';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;

    BEGIN
        PERFORM public.finalize_paymongo_checkout(1, 'cs_1', 'https://example.invalid');
        RAISE EXCEPTION 'authenticated called finalize_paymongo_checkout';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;

    BEGIN
        PERFORM public.release_paymongo_checkout_claim(1);
        RAISE EXCEPTION 'authenticated called release_paymongo_checkout_claim';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;

    BEGIN
        PERFORM * FROM public.record_paymongo_payment_webhook('evt_1', 'checkout_session.payment.paid', 1, 'cs_1', 10000);
        RAISE EXCEPTION 'authenticated called record_paymongo_payment_webhook';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
END;
$$;
RESET ROLE;

-- 4. Exercise PayMongo claim -> in_progress -> release -> claim -> finalize -> reuse -> webhook -> already_paid.
DO $$
DECLARE
    owner_sub CONSTANT text := '91000000-0000-4000-8000-000000000001';
    borrower_sub CONSTANT text := '91000000-0000-4000-8000-000000000002';
    today date := (now() AT TIME ZONE 'Asia/Manila')::date;
    v_listing_id bigint;
    v_borrower_id bigint;
    v_owner_id bigint;
    v_request_id bigint;
    v_tx_id bigint;
    v_claim record;
    v_wh record;
    v_payment_status text;
    v_deposit_confirmed timestamptz;
BEGIN
    SELECT listing_id INTO STRICT v_listing_id
    FROM public.equipment_listings WHERE item_name = 'Lock Test Drill';

    SELECT user_id INTO STRICT v_borrower_id
    FROM public.user_accounts WHERE email = 'lock-borrower@example.invalid';

    SELECT user_id INTO STRICT v_owner_id
    FROM public.user_accounts WHERE email = 'lock-owner@example.invalid';

    -- Borrower requests listing, owner approves it.
    PERFORM set_config('request.jwt.claim.sub', borrower_sub, true);
    v_request_id := public.request_equipment_listing(v_listing_id, today, today, 'rent');

    PERFORM set_config('request.jwt.claim.sub', owner_sub, true);
    PERFORM public.advance_equipment_request(v_request_id, 'approve');

    -- Wrong requester gets 'forbidden'.
    SELECT * INTO v_claim FROM public.claim_paymongo_checkout(v_request_id, v_owner_id);
    IF v_claim.claim_status <> 'forbidden' THEN
        RAISE EXCEPTION 'Expected forbidden, got %', v_claim.claim_status;
    END IF;

    -- First claim succeeds.
    SELECT * INTO v_claim FROM public.claim_paymongo_checkout(v_request_id, v_borrower_id);
    IF v_claim.claim_status <> 'claimed' OR v_claim.transaction_id IS NULL THEN
        RAISE EXCEPTION 'Expected claimed, got %', v_claim.claim_status;
    END IF;
    v_tx_id := v_claim.transaction_id;

    -- Concurrent second claim while in-flight returns 'in_progress'.
    SELECT * INTO v_claim FROM public.claim_paymongo_checkout(v_request_id, v_borrower_id);
    IF v_claim.claim_status <> 'in_progress' THEN
        RAISE EXCEPTION 'Expected in_progress, got %', v_claim.claim_status;
    END IF;

    -- Releasing a failed claim restores 'unpaid'.
    PERFORM public.release_paymongo_checkout_claim(v_tx_id);
    SELECT payment_status INTO STRICT v_payment_status
    FROM public.equipment_transactions WHERE transaction_id = v_tx_id;
    IF v_payment_status <> 'unpaid' THEN
        RAISE EXCEPTION 'Expected unpaid after release, got %', v_payment_status;
    END IF;

    -- Claim again and finalize with PayMongo session reference.
    SELECT * INTO v_claim FROM public.claim_paymongo_checkout(v_request_id, v_borrower_id);
    IF v_claim.claim_status <> 'claimed' THEN
        RAISE EXCEPTION 'Expected second claim to succeed, got %', v_claim.claim_status;
    END IF;

    PERFORM public.finalize_paymongo_checkout(v_tx_id, 'cs_lock_test_1', 'https://checkout.paymongo.test/cs_lock_test_1');

    -- Re-requesting checkout reuses the existing session instead of creating a duplicate.
    SELECT * INTO v_claim FROM public.claim_paymongo_checkout(v_request_id, v_borrower_id);
    IF v_claim.claim_status <> 'reuse_existing'
        OR v_claim.paymongo_checkout_id <> 'cs_lock_test_1'
        OR v_claim.paymongo_checkout_url <> 'https://checkout.paymongo.test/cs_lock_test_1' THEN
        RAISE EXCEPTION 'Expected reuse_existing, got % / %', v_claim.claim_status, v_claim.paymongo_checkout_id;
    END IF;

    -- Webhook settles payment atomically under FOR UPDATE.
    SELECT * INTO v_wh
    FROM public.record_paymongo_payment_webhook(
        'evt_lock_test_1',
        'checkout_session.payment.paid',
        NULL,
        'cs_lock_test_1',
        26000
    );
    IF v_wh.duplicate OR NOT v_wh.updated OR v_wh.resolved_transaction_id <> v_tx_id THEN
        RAISE EXCEPTION 'Expected fresh webhook settlement, got %', v_wh;
    END IF;

    SELECT payment_status, deposit_confirmed_at
    INTO STRICT v_payment_status, v_deposit_confirmed
    FROM public.equipment_transactions WHERE transaction_id = v_tx_id;
    IF v_payment_status <> 'paid' OR v_deposit_confirmed IS NULL THEN
        RAISE EXCEPTION 'Expected paid + deposit_confirmed_at, got % / %', v_payment_status, v_deposit_confirmed;
    END IF;

    -- Duplicate webhook delivery is idempotent.
    SELECT * INTO v_wh
    FROM public.record_paymongo_payment_webhook(
        'evt_lock_test_1',
        'checkout_session.payment.paid',
        v_tx_id,
        'cs_lock_test_1',
        26000
    );
    IF NOT v_wh.duplicate OR v_wh.updated THEN
        RAISE EXCEPTION 'Expected duplicate webhook no-op, got %', v_wh;
    END IF;

    -- Claiming after payment returns 'already_paid'.
    SELECT * INTO v_claim FROM public.claim_paymongo_checkout(v_request_id, v_borrower_id);
    IF v_claim.claim_status <> 'already_paid' THEN
        RAISE EXCEPTION 'Expected already_paid, got %', v_claim.claim_status;
    END IF;
END;
$$;

ROLLBACK;
