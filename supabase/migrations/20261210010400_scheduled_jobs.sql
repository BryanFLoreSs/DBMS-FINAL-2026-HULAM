-- Scheduled jobs for request expiry, offer timeout and queued email delivery.
--
-- Needs pg_cron, pg_net and Supabase Vault. Plain PostgreSQL (the CI test
-- harness) has none of them, so this migration only schedules the jobs when
-- they are available and otherwise does nothing.
--
-- Before the email job can send anything, set two Vault secrets on the
-- project (see supabase/README.md):
--   hulam_functions_url  e.g. https://<project-ref>.supabase.co
--   hulam_cron_secret    same random value as the CRON_SECRET function secret
-- Until both exist the email job is a no-op and emails stay queued.

CREATE OR REPLACE FUNCTION public.dispatch_queued_email_delivery()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    v_url text;
    v_secret text;
BEGIN
    IF to_regnamespace('vault') IS NULL OR to_regnamespace('net') IS NULL THEN
        RETURN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.notifications WHERE email_status = 'queued') THEN
        RETURN;
    END IF;

    EXECUTE $q$SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'hulam_functions_url' LIMIT 1$q$
        INTO v_url;
    EXECUTE $q$SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'hulam_cron_secret' LIMIT 1$q$
        INTO v_secret;
    IF v_url IS NULL OR v_secret IS NULL THEN
        RETURN;
    END IF;

    EXECUTE $q$SELECT net.http_post(url := $1, headers := $2, body := '{}'::jsonb)$q$
        USING rtrim(v_url, '/') || '/functions/v1/deliver-queued-emails',
              jsonb_build_object('Content-Type', 'application/json', 'x-hulam-cron-secret', v_secret);
END;
$$;

REVOKE ALL ON FUNCTION public.dispatch_queued_email_delivery() FROM PUBLIC, anon, authenticated;

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_available_extensions WHERE name = 'pg_cron')
        OR NOT EXISTS (SELECT 1 FROM pg_available_extensions WHERE name = 'pg_net')
        OR to_regnamespace('vault') IS NULL THEN
        RAISE NOTICE 'pg_cron, pg_net or vault unavailable: HULAM scheduled jobs were not created';
        RETURN;
    END IF;

    CREATE EXTENSION IF NOT EXISTS pg_cron;
    CREATE EXTENSION IF NOT EXISTS pg_net;

    PERFORM cron.unschedule(jobname) FROM cron.job
    WHERE jobname IN ('hulam-expire-stale-requests', 'hulam-expire-date-offers', 'hulam-deliver-queued-emails');

    -- 00:05 Asia/Manila (UTC+8) every day.
    PERFORM cron.schedule('hulam-expire-stale-requests', '5 16 * * *',
        'SELECT public.expire_stale_requests()');
    PERFORM cron.schedule('hulam-expire-date-offers', '*/5 * * * *',
        'SELECT public.expire_date_offers()');
    PERFORM cron.schedule('hulam-deliver-queued-emails', '*/2 * * * *',
        'SELECT public.dispatch_queued_email_delivery()');
END;
$$;
