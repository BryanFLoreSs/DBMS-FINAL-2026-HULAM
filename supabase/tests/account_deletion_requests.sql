-- Verifies 20261209000000_account_deletion_requests.sql.
-- Runs inside BEGIN ... ROLLBACK so nothing is persisted.

BEGIN;

DO $$
DECLARE
    v_admin_auth uuid := gen_random_uuid();
    v_new_auth uuid := gen_random_uuid();
    v_owner_auth uuid := gen_random_uuid();
    v_other_auth uuid := gen_random_uuid();
    v_admin_id bigint;
    v_new_id bigint;
    v_owner_id bigint;
    v_other_id bigint;
    v_req bigint;
    v_req_again bigint;
    v_owner_req bigint;
    v_other_req bigint;
    v_status text;
    v_count bigint;
BEGIN
    INSERT INTO auth.users (id, email, email_confirmed_at) VALUES
        (v_admin_auth, 'del_admin@hulam.local', now()),
        (v_new_auth, 'del_new@hulam.local', now()),
        (v_owner_auth, 'del_owner@hulam.local', now()),
        (v_other_auth, 'del_other@hulam.local', now());

    INSERT INTO public.user_accounts (auth_user_id, full_name, email, account_role, account_status, verification_status)
    VALUES (v_admin_auth, 'Del Admin', 'del_admin@hulam.local', 'administrator', 'active', 'verified')
    RETURNING user_id INTO v_admin_id;
    -- Unverified residents must also be able to ask for deletion.
    INSERT INTO public.user_accounts (auth_user_id, full_name, email, account_role, account_status, verification_status)
    VALUES (v_new_auth, 'Del New', 'del_new@hulam.local', 'resident', 'active', 'pending')
    RETURNING user_id INTO v_new_id;
    INSERT INTO public.user_accounts (auth_user_id, full_name, email, account_role, account_status, verification_status)
    VALUES (v_owner_auth, 'Del Owner', 'del_owner@hulam.local', 'resident', 'active', 'verified')
    RETURNING user_id INTO v_owner_id;
    INSERT INTO public.user_accounts (auth_user_id, full_name, email, account_role, account_status, verification_status)
    VALUES (v_other_auth, 'Del Other', 'del_other@hulam.local', 'resident', 'active', 'verified')
    RETURNING user_id INTO v_other_id;

    -- Owner has history, so approval must deactivate instead of delete.
    INSERT INTO public.equipment_listings (owner_id, item_name, description, offer_type, deposit_amount)
    VALUES (v_owner_id, 'Deletion Test Ladder', 'Seeded', 'borrow', 100.00);

    -- 1. Resident requests deletion; a second tap returns the same request.
    PERFORM set_config('request.jwt.claim.sub', v_new_auth::text, true);
    EXECUTE 'SET LOCAL ROLE authenticated';
    v_req := public.request_my_account_deletion('  No longer living here  ');
    v_req_again := public.request_my_account_deletion(NULL);
    IF v_req IS NULL OR v_req <> v_req_again THEN
        RAISE EXCEPTION 'Repeat request should return the open request: % vs %', v_req, v_req_again;
    END IF;
    SELECT status INTO v_status FROM public.get_my_account_deletion_request();
    IF v_status <> 'pending' THEN
        RAISE EXCEPTION 'Expected pending, got %', v_status;
    END IF;

    -- 2. Residents cannot read the table or use admin functions.
    BEGIN
        SELECT count(*) INTO v_count FROM public.account_deletion_requests;
        RAISE EXCEPTION 'Direct table read should be denied';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
    BEGIN
        PERFORM public.admin_resolve_account_deletion_request(v_req, true, NULL);
        RAISE EXCEPTION 'Resident resolved a deletion request';
    EXCEPTION WHEN SQLSTATE '42501' THEN NULL;
    END;
    BEGIN
        PERFORM * FROM public.admin_list_account_deletion_requests();
        RAISE EXCEPTION 'Resident listed deletion requests';
    EXCEPTION WHEN SQLSTATE '42501' THEN NULL;
    END;

    -- 3. Another resident cannot see or cancel someone else's request.
    PERFORM set_config('request.jwt.claim.sub', v_other_auth::text, true);
    SELECT count(*) INTO v_count FROM public.get_my_account_deletion_request();
    IF v_count <> 0 THEN
        RAISE EXCEPTION 'Other resident saw a request that is not theirs';
    END IF;
    PERFORM public.cancel_my_account_deletion_request();
    v_other_req := public.request_my_account_deletion(NULL);
    PERFORM public.cancel_my_account_deletion_request();
    SELECT status INTO v_status FROM public.get_my_account_deletion_request();
    IF v_status <> 'cancelled' THEN
        RAISE EXCEPTION 'Expected cancelled, got %', v_status;
    END IF;

    PERFORM set_config('request.jwt.claim.sub', v_owner_auth::text, true);
    v_owner_req := public.request_my_account_deletion(NULL);
    EXECUTE 'RESET ROLE';

    SELECT status INTO v_status FROM public.account_deletion_requests WHERE request_id = v_req;
    IF v_status <> 'pending' THEN
        RAISE EXCEPTION 'Other resident changed a request that is not theirs: %', v_status;
    END IF;
    SELECT count(*) INTO v_count FROM public.notifications
    WHERE audience = 'administrators' AND title = 'Account deletion requested';
    IF v_count <> 3 THEN
        RAISE EXCEPTION 'Expected 3 admin notifications, got %', v_count;
    END IF;

    -- 4. Administrator: approve with no history deletes the account and auth user.
    PERFORM set_config('request.jwt.claim.sub', v_admin_auth::text, true);
    EXECUTE 'SET LOCAL ROLE authenticated';
    SELECT count(*) INTO v_count FROM public.admin_list_account_deletion_requests() WHERE status = 'pending';
    IF v_count <> 2 THEN
        RAISE EXCEPTION 'Expected 2 pending requests for admin, got %', v_count;
    END IF;
    v_status := public.admin_resolve_account_deletion_request(v_req, true, NULL);
    IF v_status <> 'deleted' THEN
        RAISE EXCEPTION 'Expected deleted, got %', v_status;
    END IF;

    -- 5. Approve with history deactivates.
    v_status := public.admin_resolve_account_deletion_request(v_owner_req, true, 'Has listing history');
    IF v_status <> 'deactivated' THEN
        RAISE EXCEPTION 'Expected deactivated, got %', v_status;
    END IF;

    -- 6. A resolved request cannot be resolved again.
    BEGIN
        PERFORM public.admin_resolve_account_deletion_request(v_owner_req, false, NULL);
        RAISE EXCEPTION 'Resolved request was resolved twice';
    EXCEPTION WHEN SQLSTATE 'P0002' THEN NULL;
    END;
    EXECUTE 'RESET ROLE';

    IF EXISTS (SELECT 1 FROM public.user_accounts WHERE user_id = v_new_id)
       OR EXISTS (SELECT 1 FROM auth.users WHERE id = v_new_auth) THEN
        RAISE EXCEPTION 'Approved account without history was not deleted';
    END IF;
    SELECT status INTO v_status FROM public.account_deletion_requests WHERE request_id = v_req;
    IF v_status <> 'deleted' THEN
        RAISE EXCEPTION 'Audit row lost after deletion: %', v_status;
    END IF;
    SELECT account_status INTO v_status FROM public.user_accounts WHERE user_id = v_owner_id;
    IF v_status <> 'inactive' THEN
        RAISE EXCEPTION 'Account with history should be inactive, got %', v_status;
    END IF;

    RAISE NOTICE 'account_deletion_requests: all checks passed';
END;
$$;

ROLLBACK;
