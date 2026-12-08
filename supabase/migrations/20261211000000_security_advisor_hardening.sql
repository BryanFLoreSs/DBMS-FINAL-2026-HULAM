-- Resolves the Supabase security advisor warnings that remain after the
-- request-expiry and push migrations.
--
-- 1. The notify_on_* trigger functions were still executable by PUBLIC, anon
--    and authenticated, so PostgREST listed them as RPC endpoints. Every other
--    trigger function in this schema is limited to postgres and service_role.
--    PostgreSQL does not check EXECUTE when a trigger fires, so revoking it
--    does not stop the notifications.
-- 2. compute_hulam_service_fee had no pinned search_path. Its body uses only
--    built-in functions, so an empty search_path is enough.
-- 3. pg_net was registered in the public schema. The extension cannot be
--    relocated, so it is dropped and created again in the extensions schema,
--    as Supabase recommends. Its functions stay in the net schema, so the
--    push trigger and cron jobs, which call net.http_post by name, keep
--    working. Only the log of past HTTP responses (net._http_response) is lost.
--    Plain PostgreSQL without pg_net (the CI database) skips this step.

REVOKE ALL ON FUNCTION public.notify_on_listing_created() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.notify_on_listing_review() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.notify_on_equipment_request_insert() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.notify_on_equipment_request_update() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.notify_on_equipment_transaction_update() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.notify_on_booking_message() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.notify_on_wallet_level_promotion() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.notify_on_account_promotion_or_id_submission() FROM PUBLIC, anon, authenticated;

ALTER FUNCTION public.compute_hulam_service_fee(text, numeric) SET search_path = '';

DO $$
BEGIN
    IF EXISTS (
        SELECT 1
        FROM pg_extension e
        JOIN pg_namespace n ON n.oid = e.extnamespace
        WHERE e.extname = 'pg_net' AND n.nspname = 'public'
    ) THEN
        CREATE SCHEMA IF NOT EXISTS extensions;
        DROP EXTENSION pg_net;
        CREATE EXTENSION pg_net WITH SCHEMA extensions;
    END IF;
END
$$;
