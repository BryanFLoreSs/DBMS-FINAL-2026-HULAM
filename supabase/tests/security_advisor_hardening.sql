-- Verifies 20261211000000_security_advisor_hardening.sql.
-- Read-only checks on privileges and function settings.

DO $$
DECLARE
    v_fn text;
    v_role text;
BEGIN
    FOREACH v_fn IN ARRAY ARRAY[
        'public.notify_on_listing_created()',
        'public.notify_on_listing_review()',
        'public.notify_on_equipment_request_insert()',
        'public.notify_on_equipment_request_update()',
        'public.notify_on_equipment_transaction_update()',
        'public.notify_on_booking_message()',
        'public.notify_on_wallet_level_promotion()',
        'public.notify_on_account_promotion_or_id_submission()'
    ] LOOP
        FOREACH v_role IN ARRAY ARRAY['anon', 'authenticated'] LOOP
            IF has_function_privilege(v_role, v_fn, 'EXECUTE') THEN
                RAISE EXCEPTION '% can still execute trigger function %', v_role, v_fn;
            END IF;
        END LOOP;
    END LOOP;

    IF NOT EXISTS (
        SELECT 1 FROM pg_proc
        WHERE oid = 'public.compute_hulam_service_fee(text, numeric)'::regprocedure
          AND proconfig @> ARRAY['search_path=""']
    ) THEN
        RAISE EXCEPTION 'compute_hulam_service_fee has no pinned search_path';
    END IF;

    IF public.compute_hulam_service_fee('rent', 100) <> 10.00
        OR public.compute_hulam_service_fee('rent', 1000) <> 50.00
        OR public.compute_hulam_service_fee('borrow', 1000) <> 0.00 THEN
        RAISE EXCEPTION 'compute_hulam_service_fee results changed';
    END IF;

    IF EXISTS (
        SELECT 1 FROM pg_extension e JOIN pg_namespace n ON n.oid = e.extnamespace
        WHERE e.extname = 'pg_net' AND n.nspname = 'public'
    ) THEN
        RAISE EXCEPTION 'pg_net is still registered in the public schema';
    END IF;

    RAISE NOTICE 'security advisor hardening checks passed';
END
$$;
