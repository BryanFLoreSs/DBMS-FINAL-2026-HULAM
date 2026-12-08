-- Notification email queue and the action types used by request expiry and
-- freed-date offers.
--
-- 1. notifications.email_status gains 'queued' (waiting for delivery) and
--    'sending' (claimed by the delivery function).
-- 2. notifications.action_type gains 'request_new_dates' and
--    'respond_date_offer'.
-- 3. enqueue_notification gains p_send_email (default false). When true the
--    notification is inserted as 'queued' so deliver-queued-emails sends it.
-- 4. claim_queued_emails(p_limit) atomically hands queued rows to the
--    delivery function. Only service_role may call it.

-- 1 + 2. Replace the email_status and action_type CHECK constraints.
DO $$
DECLARE
    constraint_name text;
BEGIN
    FOR constraint_name IN
        SELECT c.conname
        FROM pg_constraint AS c
        JOIN pg_class AS t ON t.oid = c.conrelid
        JOIN pg_namespace AS n ON n.oid = t.relnamespace
        WHERE n.nspname = 'public'
          AND t.relname = 'notifications'
          AND c.contype = 'c'
          AND (pg_get_constraintdef(c.oid) ILIKE '%email_status%'
               OR pg_get_constraintdef(c.oid) ILIKE '%action_type%')
    LOOP
        EXECUTE format('ALTER TABLE public.notifications DROP CONSTRAINT %I', constraint_name);
    END LOOP;
END $$;

ALTER TABLE public.notifications
    ADD CONSTRAINT notifications_email_status_check
    CHECK (email_status IN ('not_requested', 'queued', 'sending', 'sent', 'failed', 'skipped')),
    ADD CONSTRAINT notifications_action_type_check
    CHECK (
        action_type IS NULL
        OR action_type IN (
            'auto_arrange_dates',
            'open_schedule',
            'open_chat',
            'open_listing',
            'open_requests',
            'open_inbox',
            'open_profile',
            'open_explore',
            'open_verification',
            'request_new_dates',
            'respond_date_offer'
        )
    );

CREATE INDEX IF NOT EXISTS notifications_email_queued_idx
    ON public.notifications (created_at)
    WHERE email_status = 'queued';

-- 3. enqueue_notification with p_send_email. Drop the 9-argument version so
--    existing 9-argument calls resolve to the new function unambiguously.
DROP FUNCTION IF EXISTS public.enqueue_notification(bigint, text, text, text, text, text, text, jsonb, bigint);

CREATE FUNCTION public.enqueue_notification(
    p_recipient_user_id bigint,
    p_audience text,
    p_category text,
    p_title text,
    p_body text,
    p_action_path text DEFAULT NULL,
    p_action_type text DEFAULT NULL,
    p_action_payload jsonb DEFAULT '{}'::jsonb,
    p_created_by bigint DEFAULT NULL,
    p_send_email boolean DEFAULT false
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    v_title text := left(btrim(coalesce(p_title, '')), 140);
    v_body text := left(btrim(coalesce(p_body, '')), 2000);
    v_path text := NULLIF(left(btrim(coalesce(p_action_path, '')), 160), '');
BEGIN
    IF v_title = '' OR v_body = '' THEN
        RETURN;
    END IF;

    IF p_audience = 'user' AND p_recipient_user_id IS NULL THEN
        RETURN;
    END IF;

    INSERT INTO public.notifications (
        recipient_user_id,
        audience,
        category,
        title,
        body,
        action_path,
        action_type,
        action_payload,
        created_by,
        email_status
    )
    VALUES (
        CASE WHEN p_audience = 'user' THEN p_recipient_user_id ELSE NULL END,
        p_audience,
        p_category,
        v_title,
        v_body,
        v_path,
        p_action_type,
        coalesce(p_action_payload, '{}'::jsonb),
        p_created_by,
        CASE WHEN coalesce(p_send_email, false) AND p_audience = 'user'
            THEN 'queued' ELSE 'not_requested' END
    );
END;
$$;

REVOKE ALL ON FUNCTION public.enqueue_notification(bigint, text, text, text, text, text, text, jsonb, bigint, boolean)
    FROM PUBLIC, anon, authenticated;

-- 4. Claim queued emails for delivery.
CREATE OR REPLACE FUNCTION public.claim_queued_emails(p_limit integer DEFAULT 50)
RETURNS TABLE (
    notification_id bigint,
    title text,
    body text,
    category text,
    full_name text,
    email text
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
BEGIN
    RETURN QUERY
    WITH picked AS (
        SELECT n.notification_id
        FROM public.notifications AS n
        WHERE n.email_status = 'queued'
        ORDER BY n.created_at, n.notification_id
        LIMIT greatest(1, least(coalesce(p_limit, 50), 200))
        FOR UPDATE SKIP LOCKED
    ),
    claimed AS (
        UPDATE public.notifications AS n
        SET email_status = 'sending'
        FROM picked
        WHERE n.notification_id = picked.notification_id
        RETURNING n.notification_id, n.title, n.body, n.category, n.recipient_user_id
    )
    SELECT c.notification_id, c.title, c.body, c.category, ua.full_name, ua.email
    FROM claimed AS c
    LEFT JOIN public.user_accounts AS ua ON ua.user_id = c.recipient_user_id;
END;
$$;

REVOKE ALL ON FUNCTION public.claim_queued_emails(integer) FROM PUBLIC, anon, authenticated;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN
        GRANT EXECUTE ON FUNCTION public.claim_queued_emails(integer) TO service_role;
    END IF;
END $$;
