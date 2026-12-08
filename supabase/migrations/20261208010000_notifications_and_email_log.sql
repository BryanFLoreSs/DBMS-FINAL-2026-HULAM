-- In-app notifications and Resend email delivery log for HULAM Admin,
-- Moderator, and Resident important updates.

BEGIN;

CREATE TABLE IF NOT EXISTS public.notifications (
    notification_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    recipient_user_id bigint REFERENCES public.user_accounts (user_id) ON DELETE CASCADE,
    audience text NOT NULL DEFAULT 'user'
        CHECK (audience IN ('user', 'administrators', 'moderators', 'all_residents')),
    category text NOT NULL DEFAULT 'announcement'
        CHECK (category IN ('id_verification', 'listing_review', 'overdue_alert', 'payment', 'announcement', 'system')),
    title text NOT NULL CHECK (btrim(title) <> '' AND char_length(title) <= 140),
    body text NOT NULL CHECK (btrim(body) <> '' AND char_length(body) <= 2000),
    action_path text CHECK (action_path IS NULL OR char_length(action_path) <= 160),
    email_status text NOT NULL DEFAULT 'not_requested'
        CHECK (email_status IN ('not_requested', 'sent', 'failed', 'skipped')),
    email_error text CHECK (email_error IS NULL OR char_length(email_error) <= 500),
    read_at timestamptz,
    created_by bigint REFERENCES public.user_accounts (user_id) ON DELETE SET NULL,
    created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CHECK (
        (audience = 'user' AND recipient_user_id IS NOT NULL)
        OR (audience <> 'user' AND recipient_user_id IS NULL)
    )
);

CREATE INDEX IF NOT EXISTS notifications_recipient_created_idx
    ON public.notifications (recipient_user_id, created_at DESC);

CREATE INDEX IF NOT EXISTS notifications_audience_created_idx
    ON public.notifications (audience, created_at DESC);

CREATE TABLE IF NOT EXISTS public.notification_reads (
    notification_id bigint NOT NULL REFERENCES public.notifications (notification_id) ON DELETE CASCADE,
    user_id bigint NOT NULL REFERENCES public.user_accounts (user_id) ON DELETE CASCADE,
    read_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (notification_id, user_id)
);

ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notification_reads ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.notifications FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.notification_reads FROM PUBLIC, anon, authenticated;

GRANT SELECT ON TABLE public.notifications TO authenticated;
GRANT SELECT ON TABLE public.notification_reads TO authenticated;

CREATE POLICY notifications_read_own_or_admin ON public.notifications
    FOR SELECT TO authenticated
    USING (
        public.is_active_hulam_administrator()
        OR recipient_user_id IN (
            SELECT user_id FROM public.user_accounts
            WHERE auth_user_id = (SELECT auth.uid()) AND account_status = 'active'
        )
        OR (
            audience = 'moderators'
            AND public.is_active_hulam_web_or_system_admin()
        )
        OR (
            audience = 'all_residents'
            AND EXISTS (
                SELECT 1 FROM public.user_accounts
                WHERE auth_user_id = (SELECT auth.uid()) AND account_status = 'active'
            )
        )
    );

CREATE POLICY notification_reads_own ON public.notification_reads
    FOR SELECT TO authenticated
    USING (
        user_id IN (
            SELECT user_id FROM public.user_accounts
            WHERE auth_user_id = (SELECT auth.uid()) AND account_status = 'active'
        )
    );

-- Fetch the signed-in user's notifications with per-user read state.
CREATE OR REPLACE FUNCTION public.get_my_notifications(limit_count integer DEFAULT 30)
RETURNS TABLE (
    notification_id bigint,
    audience text,
    category text,
    title text,
    body text,
    action_path text,
    email_status text,
    is_read boolean,
    created_at timestamptz
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    v_user_id bigint;
    v_role text;
BEGIN
    SELECT ua.user_id, ua.account_role
    INTO v_user_id, v_role
    FROM public.user_accounts ua
    WHERE ua.auth_user_id = (SELECT auth.uid())
      AND ua.account_status = 'active';

    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Active account required' USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT
        n.notification_id,
        n.audience,
        n.category,
        n.title,
        n.body,
        n.action_path,
        n.email_status,
        (n.read_at IS NOT NULL OR nr.read_at IS NOT NULL) AS is_read,
        n.created_at
    FROM public.notifications n
    LEFT JOIN public.notification_reads nr
        ON nr.notification_id = n.notification_id AND nr.user_id = v_user_id
    WHERE n.recipient_user_id = v_user_id
       OR (n.audience = 'administrators' AND v_role = 'administrator')
       OR (n.audience = 'moderators' AND v_role IN ('administrator', 'web_admin'))
       OR (n.audience = 'all_residents' AND v_role = 'resident')
    ORDER BY n.created_at DESC, n.notification_id DESC
    LIMIT GREATEST(1, LEAST(COALESCE(limit_count, 30), 100));
END;
$$;

REVOKE ALL ON FUNCTION public.get_my_notifications(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_my_notifications(integer) TO authenticated;

-- Mark a single notification (or all visible notifications when NULL) as read.
CREATE OR REPLACE FUNCTION public.mark_notification_read(target_notification_id bigint DEFAULT NULL)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    v_user_id bigint;
    v_role text;
BEGIN
    SELECT ua.user_id, ua.account_role
    INTO v_user_id, v_role
    FROM public.user_accounts ua
    WHERE ua.auth_user_id = (SELECT auth.uid())
      AND ua.account_status = 'active';

    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Active account required' USING ERRCODE = '42501';
    END IF;

    IF target_notification_id IS NOT NULL THEN
        UPDATE public.notifications
        SET read_at = COALESCE(read_at, CURRENT_TIMESTAMP)
        WHERE notification_id = target_notification_id
          AND recipient_user_id = v_user_id;

        INSERT INTO public.notification_reads (notification_id, user_id)
        SELECT n.notification_id, v_user_id
        FROM public.notifications n
        WHERE n.notification_id = target_notification_id
          AND (
              n.recipient_user_id = v_user_id
              OR (n.audience = 'administrators' AND v_role = 'administrator')
              OR (n.audience = 'moderators' AND v_role IN ('administrator', 'web_admin'))
              OR (n.audience = 'all_residents' AND v_role = 'resident')
          )
        ON CONFLICT (notification_id, user_id) DO NOTHING;
    ELSE
        UPDATE public.notifications
        SET read_at = COALESCE(read_at, CURRENT_TIMESTAMP)
        WHERE recipient_user_id = v_user_id
          AND read_at IS NULL;

        INSERT INTO public.notification_reads (notification_id, user_id)
        SELECT n.notification_id, v_user_id
        FROM public.notifications n
        WHERE (
            n.recipient_user_id = v_user_id
            OR (n.audience = 'administrators' AND v_role = 'administrator')
            OR (n.audience = 'moderators' AND v_role IN ('administrator', 'web_admin'))
            OR (n.audience = 'all_residents' AND v_role = 'resident')
        )
        ON CONFLICT (notification_id, user_id) DO NOTHING;
    END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.mark_notification_read(bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mark_notification_read(bigint) TO authenticated;

-- Admin history of all sent notifications & email delivery outcomes.
CREATE OR REPLACE FUNCTION public.admin_list_sent_notifications(limit_count integer DEFAULT 100)
RETURNS TABLE (
    notification_id bigint,
    recipient_user_id bigint,
    recipient_name text,
    audience text,
    category text,
    title text,
    body text,
    email_status text,
    email_error text,
    sender_name text,
    created_at timestamptz
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
BEGIN
    IF NOT public.is_active_hulam_administrator() THEN
        RAISE EXCEPTION 'System administrator access required' USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT
        n.notification_id,
        n.recipient_user_id,
        rec.full_name AS recipient_name,
        n.audience,
        n.category,
        n.title,
        n.body,
        n.email_status,
        n.email_error,
        sender.full_name AS sender_name,
        n.created_at
    FROM public.notifications n
    LEFT JOIN public.user_accounts rec ON rec.user_id = n.recipient_user_id
    LEFT JOIN public.user_accounts sender ON sender.user_id = n.created_by
    ORDER BY n.created_at DESC, n.notification_id DESC
    LIMIT GREATEST(1, LEAST(COALESCE(limit_count, 100), 250));
END;
$$;

REVOKE ALL ON FUNCTION public.admin_list_sent_notifications(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_sent_notifications(integer) TO authenticated;

COMMIT;
