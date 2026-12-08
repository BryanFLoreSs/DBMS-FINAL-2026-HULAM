-- Resident self-service account deletion requests (Google Play requirement and
-- Data Privacy Act right to erasure).
--
-- Residents request deletion from Profile; System Administrators resolve it.
-- Accounts with no listing, request, or review history are deleted outright
-- (auth user included). Accounts with history are deactivated so other
-- residents' booking records stay intact. Clients never touch the table
-- directly: every read and write goes through the functions below.

BEGIN;

CREATE TABLE IF NOT EXISTS public.account_deletion_requests (
    request_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    -- SET NULL keeps the audit row after the account itself is deleted.
    user_id bigint REFERENCES public.user_accounts (user_id) ON DELETE SET NULL,
    requester_name text NOT NULL,
    reason text CHECK (reason IS NULL OR char_length(reason) <= 500),
    status text NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'cancelled', 'deleted', 'deactivated', 'declined')),
    admin_notes text CHECK (admin_notes IS NULL OR char_length(admin_notes) <= 500),
    requested_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
    resolved_at timestamptz,
    resolved_by bigint REFERENCES public.user_accounts (user_id) ON DELETE SET NULL
);

-- At most one open request per account.
CREATE UNIQUE INDEX IF NOT EXISTS account_deletion_requests_one_pending
    ON public.account_deletion_requests (user_id)
    WHERE status = 'pending';

ALTER TABLE public.account_deletion_requests ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.account_deletion_requests FROM PUBLIC, anon, authenticated;

-- Signed-in resident's own account id, whatever its verification state, so
-- unverified and rejected residents can also ask to be deleted.
CREATE OR REPLACE FUNCTION public.my_resident_account_id()
RETURNS bigint
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
    SELECT user_id FROM public.user_accounts
    WHERE auth_user_id = auth.uid()
      AND account_role = 'resident'
$$;

REVOKE ALL ON FUNCTION public.my_resident_account_id() FROM PUBLIC, anon, authenticated;

-- Resident: latest request (any status), or no row.
CREATE OR REPLACE FUNCTION public.get_my_account_deletion_request()
RETURNS TABLE (request_id bigint, status text, requested_at timestamptz, resolved_at timestamptz)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
    SELECT r.request_id, r.status, r.requested_at, r.resolved_at
    FROM public.account_deletion_requests r
    WHERE r.user_id = public.my_resident_account_id()
    ORDER BY r.requested_at DESC
    LIMIT 1
$$;

REVOKE ALL ON FUNCTION public.get_my_account_deletion_request() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_my_account_deletion_request() TO authenticated;

-- Resident: open a request. Repeating the call returns the open request.
CREATE OR REPLACE FUNCTION public.request_my_account_deletion(p_reason text DEFAULT NULL)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    v_user_id bigint := public.my_resident_account_id();
    v_name text;
    v_reason text := NULLIF(left(btrim(coalesce(p_reason, '')), 500), '');
    v_request_id bigint;
BEGIN
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Resident account required' USING ERRCODE = '42501';
    END IF;

    -- Serialize double taps from the same account.
    SELECT full_name INTO v_name
    FROM public.user_accounts
    WHERE user_id = v_user_id
    FOR UPDATE;

    SELECT request_id INTO v_request_id
    FROM public.account_deletion_requests
    WHERE user_id = v_user_id AND status = 'pending';

    IF v_request_id IS NOT NULL THEN
        RETURN v_request_id;
    END IF;

    INSERT INTO public.account_deletion_requests (user_id, requester_name, reason)
    VALUES (v_user_id, v_name, v_reason)
    RETURNING request_id INTO v_request_id;

    PERFORM public.enqueue_notification(
        NULL,
        'administrators',
        'system',
        'Account deletion requested',
        v_name || ' asked for their HULAM account to be deleted.',
        '/admin/accounts',
        NULL,
        jsonb_build_object('user_id', v_user_id, 'request_id', v_request_id),
        v_user_id
    );

    RETURN v_request_id;
END;
$$;

REVOKE ALL ON FUNCTION public.request_my_account_deletion(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.request_my_account_deletion(text) TO authenticated;

-- Resident: withdraw an open request.
CREATE OR REPLACE FUNCTION public.cancel_my_account_deletion_request()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    v_user_id bigint := public.my_resident_account_id();
BEGIN
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Resident account required' USING ERRCODE = '42501';
    END IF;

    UPDATE public.account_deletion_requests
    SET status = 'cancelled', resolved_at = CURRENT_TIMESTAMP, resolved_by = v_user_id
    WHERE user_id = v_user_id AND status = 'pending';
END;
$$;

REVOKE ALL ON FUNCTION public.cancel_my_account_deletion_request() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cancel_my_account_deletion_request() TO authenticated;

-- Administrator: list requests, open ones first.
CREATE OR REPLACE FUNCTION public.admin_list_account_deletion_requests()
RETURNS TABLE (
    request_id bigint,
    user_id bigint,
    requester_name text,
    email text,
    reason text,
    status text,
    admin_notes text,
    requested_at timestamptz,
    resolved_at timestamptz,
    listing_count bigint,
    request_count bigint
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, auth
AS $$
BEGIN
    IF NOT public.is_active_hulam_administrator() THEN
        RAISE EXCEPTION 'Administrator access required' USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT
        r.request_id,
        r.user_id,
        r.requester_name,
        COALESCE(au.email::text, ua.email) AS email,
        r.reason,
        r.status,
        r.admin_notes,
        r.requested_at,
        r.resolved_at,
        (SELECT count(*) FROM public.equipment_listings el WHERE el.owner_id = r.user_id),
        (SELECT count(*) FROM public.equipment_requests er WHERE er.requester_id = r.user_id)
    FROM public.account_deletion_requests r
    LEFT JOIN public.user_accounts ua ON ua.user_id = r.user_id
    LEFT JOIN auth.users au ON au.id = ua.auth_user_id
    ORDER BY (r.status = 'pending') DESC, r.requested_at DESC
    LIMIT 200;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_list_account_deletion_requests() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_account_deletion_requests() TO authenticated;

-- Administrator: approve or decline. Approving deletes an account with no
-- history and deactivates one with history. Returns the final status.
CREATE OR REPLACE FUNCTION public.admin_resolve_account_deletion_request(
    p_request_id bigint,
    p_approve boolean,
    p_notes text DEFAULT NULL
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
    v_admin_id bigint;
    v_user_id bigint;
    v_auth_user_id uuid;
    v_status text;
    v_notes text := NULLIF(left(btrim(coalesce(p_notes, '')), 500), '');
    v_has_history boolean;
BEGIN
    IF NOT public.is_active_hulam_administrator() THEN
        RAISE EXCEPTION 'Administrator access required' USING ERRCODE = '42501';
    END IF;

    SELECT user_id INTO v_admin_id
    FROM public.user_accounts WHERE auth_user_id = auth.uid();

    SELECT r.user_id INTO v_user_id
    FROM public.account_deletion_requests r
    WHERE r.request_id = p_request_id AND r.status = 'pending'
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Open deletion request not found' USING ERRCODE = 'P0002';
    END IF;

    IF NOT coalesce(p_approve, false) THEN
        v_status := 'declined';
    ELSE
        SELECT ua.auth_user_id INTO v_auth_user_id
        FROM public.user_accounts ua
        WHERE ua.user_id = v_user_id
        FOR UPDATE;

        v_has_history :=
            EXISTS (SELECT 1 FROM public.equipment_listings WHERE owner_id = v_user_id)
            OR EXISTS (SELECT 1 FROM public.equipment_requests WHERE requester_id = v_user_id)
            OR EXISTS (SELECT 1 FROM public.listing_reviews WHERE administrator_id = v_user_id);

        IF v_has_history THEN
            UPDATE public.user_accounts
            SET account_status = 'inactive'
            WHERE user_id = v_user_id;
            v_status := 'deactivated';
        ELSE
            v_status := 'deleted';
        END IF;
    END IF;

    UPDATE public.account_deletion_requests
    SET status = v_status,
        admin_notes = v_notes,
        resolved_at = CURRENT_TIMESTAMP,
        resolved_by = v_admin_id
    WHERE request_id = p_request_id;

    IF v_status = 'deleted' THEN
        -- user_id on this request becomes NULL; the audit row stays.
        DELETE FROM public.user_accounts WHERE user_id = v_user_id;
        IF v_auth_user_id IS NOT NULL THEN
            DELETE FROM auth.users WHERE id = v_auth_user_id;
        END IF;
    ELSIF v_status = 'declined' THEN
        PERFORM public.enqueue_notification(
            v_user_id,
            'user',
            'system',
            'Account deletion request declined',
            coalesce(v_notes, 'Contact the barangay for details.'),
            NULL,
            'open_profile',
            jsonb_build_object('request_id', p_request_id),
            v_admin_id
        );
    END IF;

    RETURN v_status;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_resolve_account_deletion_request(bigint, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_resolve_account_deletion_request(bigint, boolean, text) TO authenticated;

COMMIT;
