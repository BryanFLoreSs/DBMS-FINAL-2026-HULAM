-- Verifies 20261212000000_wallet_withdrawals.sql.
-- Runs inside BEGIN ... ROLLBACK so nothing is persisted.

BEGIN;

DO $$
DECLARE
    v_admin_auth uuid := gen_random_uuid();
    v_res_auth uuid := gen_random_uuid();
    v_other_auth uuid := gen_random_uuid();
    v_admin_id bigint;
    v_res_id bigint;
    v_other_id bigint;
    v_wd bigint;
    v_status text;
    v_balance numeric;
    v_count bigint;
BEGIN
    INSERT INTO auth.users (id, email, email_confirmed_at) VALUES
        (v_admin_auth, 'wd_admin@hulam.local', now()),
        (v_res_auth, 'wd_res@hulam.local', now()),
        (v_other_auth, 'wd_other@hulam.local', now());

    INSERT INTO public.user_accounts (auth_user_id, full_name, email, account_role, account_status, verification_status)
    VALUES (v_admin_auth, 'WD Admin', 'wd_admin@hulam.local', 'administrator', 'active', 'verified')
    RETURNING user_id INTO v_admin_id;
    INSERT INTO public.user_accounts (auth_user_id, full_name, email, account_role, account_status, verification_status)
    VALUES (v_res_auth, 'WD Resident', 'wd_res@hulam.local', 'resident', 'active', 'verified')
    RETURNING user_id INTO v_res_id;
    INSERT INTO public.user_accounts (auth_user_id, full_name, email, account_role, account_status, verification_status)
    VALUES (v_other_auth, 'WD Other', 'wd_other@hulam.local', 'resident', 'active', 'verified')
    RETURNING user_id INTO v_other_id;

    INSERT INTO public.resident_wallets (user_id, balance_php) VALUES (v_res_id, 500.00)
    ON CONFLICT (user_id) DO UPDATE SET balance_php = 500.00;

    PERFORM set_config('request.jwt.claim.sub', v_res_auth::text, true);
    EXECUTE 'SET LOCAL ROLE authenticated';

    -- 1. Validation: minimum, over-balance, bad number.
    BEGIN
        PERFORM public.request_my_wallet_withdrawal(50, 'gcash', 'WD Resident', '09171234567');
        RAISE EXCEPTION 'Below-minimum withdrawal accepted';
    EXCEPTION WHEN SQLSTATE '22023' THEN NULL;
    END;
    BEGIN
        PERFORM public.request_my_wallet_withdrawal(600, 'gcash', 'WD Resident', '09171234567');
        RAISE EXCEPTION 'Over-balance withdrawal accepted';
    EXCEPTION WHEN SQLSTATE '22023' THEN NULL;
    END;
    BEGIN
        PERFORM public.request_my_wallet_withdrawal(100, 'gcash', 'WD Resident', '12345');
        RAISE EXCEPTION 'Bad mobile number accepted';
    EXCEPTION WHEN SQLSTATE '22023' THEN NULL;
    END;

    -- 2. Request holds the amount; +63 number is normalised.
    v_wd := public.request_my_wallet_withdrawal(200, 'GCash', 'WD Resident', '+63 917 123 4567');
    SELECT balance_php INTO v_balance FROM public.get_my_wallet_summary();
    IF v_balance <> 300 THEN
        RAISE EXCEPTION 'Expected 300 after hold, got %', v_balance;
    END IF;
    SELECT status INTO v_status FROM public.get_my_wallet_withdrawals(5) LIMIT 1;
    IF v_status <> 'pending' THEN
        RAISE EXCEPTION 'Expected pending, got %', v_status;
    END IF;

    -- 3. Only one open withdrawal at a time.
    BEGIN
        PERFORM public.request_my_wallet_withdrawal(100, 'maya', 'WD Resident', '09171234567');
        RAISE EXCEPTION 'Second open withdrawal accepted';
    EXCEPTION WHEN SQLSTATE '23505' THEN NULL;
    END;

    -- 4. Residents cannot read the table or use admin functions.
    BEGIN
        SELECT count(*) INTO v_count FROM public.wallet_withdrawal_requests;
        RAISE EXCEPTION 'Direct table read should be denied';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
    BEGIN
        PERFORM public.admin_resolve_wallet_withdrawal(v_wd, true, 'REF1', NULL);
        RAISE EXCEPTION 'Resident resolved a withdrawal';
    EXCEPTION WHEN SQLSTATE '42501' THEN NULL;
    END;

    -- 5. Another resident sees nothing and cannot cancel it.
    PERFORM set_config('request.jwt.claim.sub', v_other_auth::text, true);
    SELECT count(*) INTO v_count FROM public.get_my_wallet_withdrawals(5);
    IF v_count <> 0 THEN
        RAISE EXCEPTION 'Other resident saw a withdrawal that is not theirs';
    END IF;
    PERFORM public.cancel_my_wallet_withdrawal();

    -- 6. Cancel returns the amount.
    PERFORM set_config('request.jwt.claim.sub', v_res_auth::text, true);
    PERFORM public.cancel_my_wallet_withdrawal();
    SELECT balance_php INTO v_balance FROM public.get_my_wallet_summary();
    IF v_balance <> 500 THEN
        RAISE EXCEPTION 'Expected 500 after cancel, got %', v_balance;
    END IF;

    -- 7. Admin rejects: amount returned.
    v_wd := public.request_my_wallet_withdrawal(150, 'maya', 'WD Resident', '09171234567');
    PERFORM set_config('request.jwt.claim.sub', v_admin_auth::text, true);
    v_status := public.admin_resolve_wallet_withdrawal(v_wd, false, NULL, 'Name mismatch');
    IF v_status <> 'rejected' THEN
        RAISE EXCEPTION 'Expected rejected, got %', v_status;
    END IF;

    -- 8. Admin pays: reference required, balance stays debited.
    PERFORM set_config('request.jwt.claim.sub', v_res_auth::text, true);
    v_wd := public.request_my_wallet_withdrawal(500, 'gcash', 'WD Resident', '09171234567');
    PERFORM set_config('request.jwt.claim.sub', v_admin_auth::text, true);
    BEGIN
        PERFORM public.admin_resolve_wallet_withdrawal(v_wd, true, '  ', NULL);
        RAISE EXCEPTION 'Paid without reference accepted';
    EXCEPTION WHEN SQLSTATE '22023' THEN NULL;
    END;
    v_status := public.admin_resolve_wallet_withdrawal(v_wd, true, 'GC-0001', NULL);
    IF v_status <> 'paid' THEN
        RAISE EXCEPTION 'Expected paid, got %', v_status;
    END IF;
    SELECT count(*) INTO v_count FROM public.admin_list_wallet_withdrawals() WHERE user_id = v_res_id;
    IF v_count <> 3 THEN
        RAISE EXCEPTION 'Admin list expected 3 rows, got %', v_count;
    END IF;

    PERFORM set_config('request.jwt.claim.sub', v_res_auth::text, true);
    SELECT balance_php INTO v_balance FROM public.get_my_wallet_summary();
    IF v_balance <> 0 THEN
        RAISE EXCEPTION 'Expected 0 after payout, got %', v_balance;
    END IF;

    EXECUTE 'RESET ROLE';
    SELECT count(*) INTO v_count FROM public.wallet_transactions
    WHERE user_id = v_res_id AND entry_type IN ('withdrawal', 'withdrawal_reversal');
    IF v_count <> 5 THEN
        RAISE EXCEPTION 'Expected 5 ledger rows (3 holds, 2 reversals), got %', v_count;
    END IF;

    RAISE NOTICE 'wallet_withdrawals: all checks passed';
END;
$$;

ROLLBACK;
