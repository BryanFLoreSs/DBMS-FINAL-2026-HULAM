-- Verifies 20261211010000_production_webhook_and_deletion_hardening.sql:
-- 1. PayMongo webhook rejects underpaid amounts and mismatched checkout IDs.
-- 2. Account deletion approval is blocked while equipment is released/out.
-- Runs inside BEGIN ... ROLLBACK so nothing is persisted.

BEGIN;

DO $$
DECLARE
    v_admin_auth uuid := gen_random_uuid();
    v_owner_auth uuid := gen_random_uuid();
    v_borrower_auth uuid := gen_random_uuid();
    v_admin_id bigint;
    v_owner_id bigint;
    v_borrower_id bigint;
    v_listing_id bigint;
    v_request_id bigint;
    v_tx_id bigint;
    v_claim record;
    v_wh record;
    v_status text;
    v_del_req bigint;
    v_today date := (now() AT TIME ZONE 'Asia/Manila')::date;
BEGIN
    INSERT INTO auth.users (id, email, email_confirmed_at, raw_user_meta_data) VALUES
        (v_admin_auth, 'hardening_admin@example.invalid', now(), '{"full_name":"Hardening Admin"}'::jsonb),
        (v_owner_auth, 'hardening_owner@example.invalid', now(), '{"full_name":"Hardening Owner"}'::jsonb),
        (v_borrower_auth, 'hardening_borrower@example.invalid', now(), '{"full_name":"Hardening Borrower"}'::jsonb);

    INSERT INTO public.user_accounts (auth_user_id, full_name, email, account_role, account_status, verification_status)
    VALUES (v_admin_auth, 'Hardening Admin', 'hardening_admin@example.invalid', 'administrator', 'active', 'verified')
    RETURNING user_id INTO v_admin_id;

    PERFORM set_config('request.jwt.claim.sub', v_owner_auth::text, true);
    PERFORM public.activate_confirmed_resident();
    UPDATE public.user_accounts SET verification_status = 'verified' WHERE auth_user_id = v_owner_auth
    RETURNING user_id INTO v_owner_id;
    INSERT INTO public.resident_wallets (user_id, xp)
    VALUES (v_owner_id, 150)
    ON CONFLICT (user_id) DO UPDATE SET xp = GREATEST(public.resident_wallets.xp, 150);

    v_listing_id := public.create_equipment_listing('Hardening Saw', 'Circular saw', 'rent', 150.00);

    PERFORM set_config('request.jwt.claim.sub', v_borrower_auth::text, true);
    PERFORM public.activate_confirmed_resident();
    UPDATE public.user_accounts SET verification_status = 'verified' WHERE auth_user_id = v_borrower_auth
    RETURNING user_id INTO v_borrower_id;

    INSERT INTO public.listing_reviews (listing_id, administrator_id, review_outcome)
    VALUES (v_listing_id, v_admin_id, 'approved');

    -- Borrower requests 2-day rental (today..tomorrow so release never races 23:59 Manila):
    -- deposit 100 + rental 300 + 5% fee 15 = 41500 centavos.
    PERFORM set_config('request.jwt.claim.sub', v_borrower_auth::text, true);
    v_request_id := public.request_equipment_listing(v_listing_id, v_today, v_today + 1, 'rent');

    PERFORM set_config('request.jwt.claim.sub', v_owner_auth::text, true);
    PERFORM public.advance_equipment_request(v_request_id, 'approve');

    SELECT * INTO v_claim FROM public.claim_paymongo_checkout(v_request_id, v_borrower_id);
    v_tx_id := v_claim.transaction_id;
    PERFORM public.finalize_paymongo_checkout(v_tx_id, 'cs_hardening_ok', 'https://checkout.paymongo.test/cs_hardening_ok');

    -- 1a. Mismatched checkout ID must NOT settle transaction.
    SELECT * INTO v_wh
    FROM public.record_paymongo_payment_webhook('evt_mismatch_cs', 'checkout_session.payment.paid', v_tx_id, 'cs_wrong', 41500);
    IF v_wh.updated THEN
        RAISE EXCEPTION 'Mismatched checkout_id should not settle transaction';
    END IF;
    SELECT status INTO STRICT v_status FROM public.payment_events WHERE external_event_id = 'evt_mismatch_cs';
    IF v_status <> 'checkout_mismatch' THEN
        RAISE EXCEPTION 'Expected checkout_mismatch status, got %', v_status;
    END IF;

    -- 1b. Underpaid amount must NOT settle transaction.
    SELECT * INTO v_wh
    FROM public.record_paymongo_payment_webhook('evt_underpaid', 'checkout_session.payment.paid', v_tx_id, 'cs_hardening_ok', 10000);
    IF v_wh.updated THEN
        RAISE EXCEPTION 'Underpaid webhook should not settle transaction';
    END IF;
    SELECT status INTO STRICT v_status FROM public.payment_events WHERE external_event_id = 'evt_underpaid';
    IF v_status <> 'amount_mismatch' THEN
        RAISE EXCEPTION 'Expected amount_mismatch status, got %', v_status;
    END IF;

    -- 1c. Exact amount + matching checkout ID settles transaction.
    SELECT * INTO v_wh
    FROM public.record_paymongo_payment_webhook('evt_exact_ok', 'checkout_session.payment.paid', v_tx_id, 'cs_hardening_ok', 41500);
    IF v_wh.duplicate OR NOT v_wh.updated THEN
        RAISE EXCEPTION 'Expected valid webhook to settle transaction, got %', v_wh;
    END IF;

    -- 2. Release equipment and verify account deletion approval is blocked while item is out.
    PERFORM set_config('request.jwt.claim.sub', v_owner_auth::text, true);
    PERFORM public.advance_equipment_request(v_request_id, 'release');

    PERFORM set_config('request.jwt.claim.sub', v_borrower_auth::text, true);
    EXECUTE 'SET LOCAL ROLE authenticated';
    v_del_req := public.request_my_account_deletion('Test while item out');
    EXECUTE 'RESET ROLE';

    PERFORM set_config('request.jwt.claim.sub', v_admin_auth::text, true);
    EXECUTE 'SET LOCAL ROLE authenticated';
    BEGIN
        PERFORM public.admin_resolve_account_deletion_request(v_del_req, true, NULL);
        RAISE EXCEPTION 'Deletion approval succeeded while equipment was still released';
    EXCEPTION WHEN SQLSTATE '22023' THEN NULL;
    END;
    EXECUTE 'RESET ROLE';

    -- After return, admin approval deactivates cleanly.
    PERFORM set_config('request.jwt.claim.sub', v_owner_auth::text, true);
    PERFORM public.advance_equipment_request(v_request_id, 'return');

    PERFORM set_config('request.jwt.claim.sub', v_admin_auth::text, true);
    EXECUTE 'SET LOCAL ROLE authenticated';
    v_status := public.admin_resolve_account_deletion_request(v_del_req, true, 'Returned and settled');
    IF v_status <> 'deactivated' THEN
        RAISE EXCEPTION 'Expected deactivated after return, got %', v_status;
    END IF;
    EXECUTE 'RESET ROLE';

    RAISE NOTICE 'production_hardening: all checks passed';
END;
$$;

ROLLBACK;
