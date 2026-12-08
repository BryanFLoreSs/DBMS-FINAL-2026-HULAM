-- Verifies 20261210000000_push_device_tokens.sql.
-- Runs inside BEGIN ... ROLLBACK so nothing is persisted.

BEGIN;

DO $$
DECLARE
    v_a_auth uuid := gen_random_uuid();
    v_b_auth uuid := gen_random_uuid();
    v_a_id bigint;
    v_b_id bigint;
    v_owner bigint;
    v_count bigint;
    v_failed boolean;
BEGIN
    INSERT INTO auth.users (id, email, email_confirmed_at) VALUES
        (v_a_auth, 'push_a@hulam.local', now()),
        (v_b_auth, 'push_b@hulam.local', now());

    INSERT INTO public.user_accounts (auth_user_id, full_name, email, account_role, account_status, verification_status)
    VALUES (v_a_auth, 'Push A', 'push_a@hulam.local', 'resident', 'active', 'verified')
    RETURNING user_id INTO v_a_id;
    INSERT INTO public.user_accounts (auth_user_id, full_name, email, account_role, account_status, verification_status)
    VALUES (v_b_auth, 'Push B', 'push_b@hulam.local', 'resident', 'active', 'verified')
    RETURNING user_id INTO v_b_id;

    -- 1. Resident A registers a token.
    PERFORM set_config('request.jwt.claim.sub', v_a_auth::text, true);
    EXECUTE 'SET LOCAL ROLE authenticated';
    PERFORM public.register_push_device_token('  token-shared  ', 'android');

    -- 2. Clients cannot read or write the table directly.
    v_failed := false;
    BEGIN
        PERFORM 1 FROM public.push_device_tokens;
    EXCEPTION WHEN insufficient_privilege THEN
        v_failed := true;
    END;
    IF NOT v_failed THEN
        RAISE EXCEPTION 'authenticated could read push_device_tokens directly';
    END IF;

    -- 3. Invalid platform is rejected.
    v_failed := false;
    BEGIN
        PERFORM public.register_push_device_token('token-x', 'windows');
    EXCEPTION WHEN invalid_parameter_value THEN
        v_failed := true;
    END;
    IF NOT v_failed THEN
        RAISE EXCEPTION 'Invalid platform was accepted';
    END IF;

    EXECUTE 'RESET ROLE';
    SELECT user_id INTO v_owner FROM public.push_device_tokens WHERE token = 'token-shared';
    IF v_owner IS DISTINCT FROM v_a_id THEN
        RAISE EXCEPTION 'Token not registered to resident A (got %)', v_owner;
    END IF;

    -- 4. Resident B cannot unregister A's token.
    PERFORM set_config('request.jwt.claim.sub', v_b_auth::text, true);
    EXECUTE 'SET LOCAL ROLE authenticated';
    PERFORM public.unregister_push_device_token('token-shared');
    EXECUTE 'RESET ROLE';
    SELECT count(*) INTO v_count FROM public.push_device_tokens WHERE token = 'token-shared';
    IF v_count <> 1 THEN
        RAISE EXCEPTION 'Resident B removed resident A''s token';
    END IF;

    -- 5. Signing in as B on the same phone moves the token to B.
    EXECUTE 'SET LOCAL ROLE authenticated';
    PERFORM public.register_push_device_token('token-shared', 'ios');
    EXECUTE 'RESET ROLE';
    SELECT user_id INTO v_owner FROM public.push_device_tokens WHERE token = 'token-shared';
    IF v_owner IS DISTINCT FROM v_b_id THEN
        RAISE EXCEPTION 'Token did not move to resident B';
    END IF;

    -- 6. B unregisters on sign-out.
    EXECUTE 'SET LOCAL ROLE authenticated';
    PERFORM public.unregister_push_device_token('token-shared');
    EXECUTE 'RESET ROLE';
    SELECT count(*) INTO v_count FROM public.push_device_tokens;
    IF v_count <> 0 THEN
        RAISE EXCEPTION 'Token was not unregistered';
    END IF;

    -- 7. Notification inserts still succeed with no Vault/pg_net configured.
    PERFORM public.enqueue_notification(
        v_a_id, 'user', 'system', 'Push test', 'Dispatch trigger is a no-op here.'
    );
    SELECT count(*) INTO v_count FROM public.notifications
    WHERE recipient_user_id = v_a_id AND title = 'Push test';
    IF v_count <> 1 THEN
        RAISE EXCEPTION 'Notification insert failed with push trigger attached';
    END IF;

    -- 8. Anonymous callers cannot register.
    PERFORM set_config('request.jwt.claim.sub', '', true);
    EXECUTE 'SET LOCAL ROLE anon';
    v_failed := false;
    BEGIN
        PERFORM public.register_push_device_token('token-anon', 'android');
    EXCEPTION WHEN insufficient_privilege THEN
        v_failed := true;
    END;
    EXECUTE 'RESET ROLE';
    IF NOT v_failed THEN
        RAISE EXCEPTION 'anon could register a push token';
    END IF;
END;
$$;

ROLLBACK;
