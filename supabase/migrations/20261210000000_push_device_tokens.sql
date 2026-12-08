-- Native (system) push notifications through Firebase Cloud Messaging.
--
-- 1. push_device_tokens stores each signed-in device's FCM token. Clients
--    never touch the table directly: they register and unregister through
--    SECURITY DEFINER RPCs that resolve the caller from auth.uid().
-- 2. Every new public.notifications row is handed to the `send-push` Edge
--    Function through pg_net. The function URL and shared secret live in
--    Supabase Vault (never in Git):
--        select vault.create_secret('https://<ref>.supabase.co/functions/v1/send-push', 'hulam_push_function_url');
--        select vault.create_secret('<random secret>', 'hulam_push_webhook_secret');
--    Until both secrets exist (or where pg_net/Vault are unavailable, such as
--    the plain PostgreSQL test harness) the dispatch trigger is a no-op, so
--    in-app notifications keep working unchanged.

BEGIN;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_available_extensions WHERE name = 'pg_net') THEN
        CREATE EXTENSION IF NOT EXISTS pg_net;
    END IF;
END;
$$;

CREATE TABLE IF NOT EXISTS public.push_device_tokens (
    token text PRIMARY KEY
        CHECK (btrim(token) <> '' AND char_length(token) <= 4096),
    user_id bigint NOT NULL REFERENCES public.user_accounts (user_id) ON DELETE CASCADE,
    platform text NOT NULL CHECK (platform IN ('android', 'ios')),
    created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS push_device_tokens_user_idx
    ON public.push_device_tokens (user_id);

ALTER TABLE public.push_device_tokens ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.push_device_tokens FROM PUBLIC, anon, authenticated;

-- Register (or move) this device's token to the signed-in active account.
-- A token moves on upsert so a shared phone only notifies whoever is signed in.
CREATE OR REPLACE FUNCTION public.register_push_device_token(
    p_token text,
    p_platform text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    v_user_id bigint;
    v_token text := btrim(coalesce(p_token, ''));
BEGIN
    SELECT ua.user_id INTO v_user_id
    FROM public.user_accounts ua
    WHERE ua.auth_user_id = (SELECT auth.uid())
      AND ua.account_status = 'active';

    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Active account required' USING ERRCODE = '42501';
    END IF;

    IF v_token = '' OR char_length(v_token) > 4096 THEN
        RAISE EXCEPTION 'Invalid device token' USING ERRCODE = '22023';
    END IF;

    IF p_platform IS NULL OR p_platform NOT IN ('android', 'ios') THEN
        RAISE EXCEPTION 'Invalid platform' USING ERRCODE = '22023';
    END IF;

    INSERT INTO public.push_device_tokens (token, user_id, platform)
    VALUES (v_token, v_user_id, p_platform)
    ON CONFLICT (token) DO UPDATE
        SET user_id = EXCLUDED.user_id,
            platform = EXCLUDED.platform,
            updated_at = CURRENT_TIMESTAMP;
END;
$$;

-- Remove this device's token from the signed-in account (used on sign-out).
CREATE OR REPLACE FUNCTION public.unregister_push_device_token(p_token text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
BEGIN
    DELETE FROM public.push_device_tokens t
    USING public.user_accounts ua
    WHERE t.token = btrim(coalesce(p_token, ''))
      AND t.user_id = ua.user_id
      AND ua.auth_user_id = (SELECT auth.uid());
END;
$$;

REVOKE ALL ON FUNCTION public.register_push_device_token(text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.unregister_push_device_token(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.register_push_device_token(text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.unregister_push_device_token(text) TO authenticated;

-- Hand each new notification to the send-push Edge Function. Failures here
-- must never block the notification insert itself.
CREATE OR REPLACE FUNCTION public.dispatch_push_notification()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    v_url text;
    v_secret text;
BEGIN
    IF to_regclass('vault.decrypted_secrets') IS NULL
       OR to_regnamespace('net') IS NULL THEN
        RETURN NEW;
    END IF;

    BEGIN
        EXECUTE $q$
            SELECT
                max(decrypted_secret) FILTER (WHERE name = 'hulam_push_function_url'),
                max(decrypted_secret) FILTER (WHERE name = 'hulam_push_webhook_secret')
            FROM vault.decrypted_secrets
            WHERE name IN ('hulam_push_function_url', 'hulam_push_webhook_secret')
        $q$ INTO v_url, v_secret;

        IF coalesce(v_url, '') = '' OR coalesce(v_secret, '') = '' THEN
            RETURN NEW;
        END IF;

        EXECUTE 'SELECT net.http_post(url := $1, body := $2, headers := $3)'
        USING
            v_url,
            jsonb_build_object('notification_id', NEW.notification_id),
            jsonb_build_object(
                'Content-Type', 'application/json',
                'x-hulam-push-secret', v_secret
            );
    EXCEPTION WHEN OTHERS THEN
        RAISE WARNING 'Push dispatch skipped for notification %: %',
            NEW.notification_id, SQLERRM;
    END;

    RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.dispatch_push_notification() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_dispatch_push_notification ON public.notifications;
CREATE TRIGGER trg_dispatch_push_notification
    AFTER INSERT ON public.notifications
    FOR EACH ROW
    EXECUTE FUNCTION public.dispatch_push_notification();

COMMIT;
