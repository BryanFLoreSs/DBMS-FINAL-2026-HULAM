-- Transactional RBAC, Business Analytics, and Telemetry verification for
-- 20261208000000_admin_moderator_split_analytics_and_telemetry.sql.
-- Runs inside BEGIN ... ROLLBACK so zero data is persisted.

BEGIN;

DO $$
DECLARE
    v_admin_auth uuid := gen_random_uuid();
    v_mod_auth uuid := gen_random_uuid();
    v_pending_res_auth uuid := gen_random_uuid();
    v_verified_res_auth uuid := gen_random_uuid();
    v_borrower_auth uuid := gen_random_uuid();
    v_admin_id bigint;
    v_mod_id bigint;
    v_pending_res_id bigint;
    v_verified_res_id bigint;
    v_borrower_id bigint;
    v_listing_id bigint;
    v_request_id bigint;
    v_tx_id bigint;
    v_count bigint;
    v_analytics jsonb;
    v_health jsonb;
    v_pruned bigint;
    v_err text;
    i integer;
BEGIN
    INSERT INTO auth.users (id, email, email_confirmed_at)
    VALUES
        (v_admin_auth, 'rbac_test_admin@hulam.local', now()),
        (v_mod_auth, 'rbac_test_mod@hulam.local', now()),
        (v_pending_res_auth, 'rbac_test_pending@hulam.local', now()),
        (v_verified_res_auth, 'rbac_test_verified@hulam.local', now()),
        (v_borrower_auth, 'rbac_test_borrower@hulam.local', now());

    INSERT INTO public.user_accounts (auth_user_id, full_name, email, account_role, account_status, verification_status)
    VALUES (v_admin_auth, 'Test SysAdmin', 'rbac_test_admin@hulam.local', 'administrator', 'active', 'verified')
    RETURNING user_id INTO v_admin_id;

    INSERT INTO public.user_accounts (auth_user_id, full_name, email, account_role, account_status, verification_status)
    VALUES (v_mod_auth, 'Test Moderator', 'rbac_test_mod@hulam.local', 'web_admin', 'active', 'verified')
    RETURNING user_id INTO v_mod_id;

    INSERT INTO public.user_accounts (auth_user_id, full_name, email, account_role, account_status, verification_status)
    VALUES (v_pending_res_auth, 'Test Pending Resident', 'rbac_test_pending@hulam.local', 'resident', 'active', 'pending')
    RETURNING user_id INTO v_pending_res_id;

    INSERT INTO public.user_accounts (auth_user_id, full_name, email, account_role, account_status, verification_status)
    VALUES (v_verified_res_auth, 'Test Verified Resident', 'rbac_test_verified@hulam.local', 'resident', 'active', 'verified')
    RETURNING user_id INTO v_verified_res_id;

    INSERT INTO public.user_accounts (auth_user_id, full_name, email, account_role, account_status, verification_status)
    VALUES (v_borrower_auth, 'Test Borrower', 'rbac_test_borrower@hulam.local', 'resident', 'active', 'verified')
    RETURNING user_id INTO v_borrower_id;

    -- Seed real listing, approved request, transaction, payment_event, and telemetry row
    -- so RLS emptiness assertions below are non-vacuous.
    -- Paid rentals require Level 2 (150 EXP) since 20261208020000.
    INSERT INTO public.resident_wallets (user_id, xp) VALUES (v_verified_res_id, 150)
    ON CONFLICT (user_id) DO UPDATE SET xp = GREATEST(public.resident_wallets.xp, 150);
    INSERT INTO public.equipment_listings (owner_id, item_name, description, offer_type, rental_rate, rate_unit, deposit_amount)
    VALUES (v_verified_res_id, 'RBAC Seed Drill', 'Seeded for RLS test', 'rent', 250.00, 'day', 100.00)
    RETURNING listing_id INTO v_listing_id;

    INSERT INTO public.equipment_requests (
        listing_id, requester_id, request_type, requested_start_date, requested_end_date, request_status, decided_at
    )
    VALUES (v_listing_id, v_borrower_id, 'rent', current_date, current_date + 1, 'approved', CURRENT_TIMESTAMP)
    RETURNING request_id INTO v_request_id;

    INSERT INTO public.equipment_transactions (
        request_id, request_type, return_due_at, agreed_rental_fee, service_fee, deposit_amount, payment_status, paid_at
    )
    VALUES (
        v_request_id, 'rent', CURRENT_TIMESTAMP + interval '2 days', 500.00, 25.00, 100.00, 'paid', CURRENT_TIMESTAMP
    )
    RETURNING transaction_id INTO v_tx_id;

    INSERT INTO public.payment_events (transaction_id, external_event_id, event_type, amount_centavos, status)
    VALUES (v_tx_id, 'evt_rbac_seed_' || v_tx_id::text, 'checkout_session.payment.paid', 62500, 'paid');

    INSERT INTO public.app_telemetry_events (source, event_type, name, duration_ms, actor_user_id)
    VALUES ('web_admin', 'page_load', '/admin/overview', 95, v_admin_id);

    -- =========================================================================
    -- 1. Simulate web_admin (Moderator)
    -- =========================================================================
    PERFORM set_config('request.jwt.claim.sub', v_mod_auth::text, true);
    PERFORM set_config('request.jwt.claims', json_build_object('sub', v_mod_auth::text, 'role', 'authenticated')::text, true);
    EXECUTE 'SET LOCAL ROLE authenticated';

    -- Must see 0 rows on direct SELECT from financial & telemetry tables (non-vacuous!)
    SELECT count(*) INTO v_count FROM public.equipment_transactions;
    IF v_count <> 0 THEN
        RAISE EXCEPTION 'web_admin leaked equipment_transactions rows: got %', v_count;
    END IF;

    SELECT count(*) INTO v_count FROM public.payment_events;
    IF v_count <> 0 THEN
        RAISE EXCEPTION 'web_admin leaked payment_events rows: got %', v_count;
    END IF;

    SELECT count(*) INTO v_count FROM public.app_telemetry_events;
    IF v_count <> 0 THEN
        RAISE EXCEPTION 'web_admin leaked app_telemetry_events rows: got %', v_count;
    END IF;

    -- Must fail with 42501 on Admin-only RPCs
    FOREACH v_err IN ARRAY ARRAY[
        'SELECT * FROM public.admin_service_fee_summary()',
        'SELECT public.admin_business_analytics(30)',
        'SELECT public.admin_system_health_summary(24)',
        'SELECT public.admin_prune_telemetry(30)'
    ] LOOP
        BEGIN
            EXECUTE v_err;
            RAISE EXCEPTION 'Expected 42501 for web_admin calling: %', v_err;
        EXCEPTION WHEN SQLSTATE '42501' THEN
            -- expected
        END;
    END LOOP;

    -- Moderator verification queue returns only residents (never web_admin/administrator)
    SELECT count(*) INTO v_count
    FROM public.moderator_list_verification_queue(500, 0) q
    WHERE q.user_id IN (v_admin_id, v_mod_id);
    IF v_count <> 0 THEN
        RAISE EXCEPTION 'moderator_list_verification_queue leaked non-resident rows';
    END IF;

    -- Moderator watchlist RPC sees seeded handover without financial columns
    SELECT count(*) INTO v_count
    FROM public.moderator_list_watchlist(100, 0) w
    WHERE w.transaction_id = v_tx_id;
    IF v_count <> 1 THEN
        RAISE EXCEPTION 'moderator_list_watchlist did not return seeded transaction';
    END IF;

    -- Moderator can verify a pending resident
    PERFORM public.review_resident_verification(v_pending_res_id, 'verified', NULL);

    -- Moderator CANNOT revoke an already-verified resident
    BEGIN
        PERFORM public.review_resident_verification(v_verified_res_id, 'rejected', 'attempt revoke');
        RAISE EXCEPTION 'Expected 42501 when web_admin tries to revoke a verified resident';
    EXCEPTION WHEN SQLSTATE '42501' THEN
        -- expected
    END;

    -- Moderator CANNOT review another web_admin
    BEGIN
        PERFORM public.review_resident_verification(v_mod_id, 'rejected', 'attempt mod');
        RAISE EXCEPTION 'Expected 42501 when web_admin tries to review a web_admin';
    EXCEPTION WHEN SQLSTATE '42501' THEN
        -- expected
    END;

    -- Moderator can log web_moderator telemetry, cannot spoof web_admin
    PERFORM public.log_app_telemetry('web_moderator', 'page_load', '/moderator/listings', 120, NULL, NULL, '{}'::jsonb);
    BEGIN
        PERFORM public.log_app_telemetry('web_admin', 'page_load', '/admin/overview', 120, NULL, NULL, '{}'::jsonb);
        RAISE EXCEPTION 'Expected 42501 when web_admin spoofs web_admin telemetry source';
    EXCEPTION WHEN SQLSTATE '42501' THEN
        -- expected
    END;

    -- =========================================================================
    -- 2. Simulate resident (borrower can still see own transaction via participant_read_transactions)
    -- =========================================================================
    EXECUTE 'RESET ROLE';
    PERFORM set_config('request.jwt.claim.sub', v_borrower_auth::text, true);
    PERFORM set_config('request.jwt.claims', json_build_object('sub', v_borrower_auth::text, 'role', 'authenticated')::text, true);
    EXECUTE 'SET LOCAL ROLE authenticated';

    SELECT count(*) INTO v_count FROM public.equipment_transactions WHERE transaction_id = v_tx_id;
    IF v_count <> 1 THEN
        RAISE EXCEPTION 'Borrower participant should still read own equipment_transactions row';
    END IF;

    PERFORM public.log_app_telemetry('mobile_flutter', 'screen_load', 'explore', 85, NULL, NULL, '{}'::jsonb);

    BEGIN
        PERFORM public.log_app_telemetry('web_moderator', 'error', 'spoof', NULL, NULL, 'err', '{}'::jsonb);
        RAISE EXCEPTION 'Expected 42501 when resident spoofs web_moderator telemetry';
    EXCEPTION WHEN SQLSTATE '42501' THEN
        -- expected
    END;

    SELECT count(*) INTO v_count FROM public.app_telemetry_events;
    IF v_count <> 0 THEN
        RAISE EXCEPTION 'resident should not read app_telemetry_events, got %', v_count;
    END IF;

    -- Flood protection: 65 calls in 1 minute must silently cap at 60 without throwing
    FOR i IN 1..64 LOOP
        PERFORM public.log_app_telemetry('mobile_flutter', 'api_timing', 'catalog_search', 50, NULL, NULL, '{}'::jsonb);
    END LOOP;

    -- =========================================================================
    -- 3. Simulate administrator (System Admin)
    -- =========================================================================
    EXECUTE 'RESET ROLE';
    PERFORM set_config('request.jwt.claim.sub', v_admin_auth::text, true);
    PERFORM set_config('request.jwt.claims', json_build_object('sub', v_admin_auth::text, 'role', 'authenticated')::text, true);
    EXECUTE 'SET LOCAL ROLE authenticated';

    SELECT count(*) INTO v_count
    FROM public.app_telemetry_events
    WHERE actor_user_id = v_borrower_id;
    IF v_count > 60 THEN
        RAISE EXCEPTION 'Telemetry flood guard failed: expected <= 60 rows, got %', v_count;
    END IF;

    v_analytics := public.admin_business_analytics(30);
    IF NOT (
        v_analytics ? 'revenue'
        AND v_analytics ? 'funnel'
        AND v_analytics ? 'marketplace'
        AND v_analytics ? 'risk_and_trust'
        AND v_analytics ? 'moderator_performance'
    ) THEN
        RAISE EXCEPTION 'admin_business_analytics missing expected keys: %', v_analytics;
    END IF;

    v_health := public.admin_system_health_summary(24);
    IF NOT (
        v_health ? 'db_counts'
        AND v_health ? 'telemetry_by_source'
        AND v_health ? 'paymongo_health'
        AND v_health ? 'recent_errors'
    ) THEN
        RAISE EXCEPTION 'admin_system_health_summary missing expected keys: %', v_health;
    END IF;

    v_pruned := public.admin_prune_telemetry(30);
    IF v_pruned < 0 THEN
        RAISE EXCEPTION 'admin_prune_telemetry returned negative count';
    END IF;

    EXECUTE 'RESET ROLE';
    RAISE NOTICE 'verify_admin_moderator_revamp.sql: ALL ASSERTIONS PASSED';
END $$;

ROLLBACK;
