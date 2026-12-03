-- System Admin (administrator-only) account details (including email & registration date)
-- and safe hard-deletion for accounts with no listing, request, or review history.
-- web_admin and residents are strictly denied (SQLSTATE 42501).

BEGIN;

CREATE OR REPLACE FUNCTION public.admin_list_resident_accounts(
    page_limit integer DEFAULT 200,
    page_offset integer DEFAULT 0
)
RETURNS TABLE (
    user_id bigint,
    full_name text,
    email text,
    account_role text,
    account_status text,
    verification_status text,
    id_document_path text,
    verification_notes text,
    registered_at timestamptz,
    listing_count bigint,
    request_count bigint
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
BEGIN
    IF NOT public.is_active_hulam_administrator() THEN
        RAISE EXCEPTION 'Administrator access required' USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT
        ua.user_id,
        ua.full_name,
        COALESCE(au.email::text, ua.email) AS email,
        ua.account_role,
        ua.account_status,
        ua.verification_status,
        ua.id_document_path,
        ua.verification_notes,
        ua.registered_at,
        (SELECT count(*) FROM public.equipment_listings el WHERE el.owner_id = ua.user_id) AS listing_count,
        (SELECT count(*) FROM public.equipment_requests er WHERE er.requester_id = ua.user_id) AS request_count
    FROM public.user_accounts ua
    LEFT JOIN auth.users au ON au.id = ua.auth_user_id
    WHERE ua.account_role IN ('resident', 'web_admin')
    ORDER BY ua.user_id DESC
    LIMIT GREATEST(1, LEAST(COALESCE(page_limit, 200), 500))
    OFFSET GREATEST(0, COALESCE(page_offset, 0));
END;
$$;

REVOKE ALL ON FUNCTION public.admin_list_resident_accounts(integer, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_resident_accounts(integer, integer) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_delete_resident_account(target_user_id bigint)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
    v_auth_user_id uuid;
    v_role text;
BEGIN
    IF NOT public.is_active_hulam_administrator() THEN
        RAISE EXCEPTION 'Administrator access required' USING ERRCODE = '42501';
    END IF;

    SELECT ua.auth_user_id, ua.account_role
    INTO v_auth_user_id, v_role
    FROM public.user_accounts ua
    WHERE ua.user_id = target_user_id
    FOR UPDATE;

    IF NOT FOUND OR v_role NOT IN ('resident', 'web_admin') THEN
        RAISE EXCEPTION 'Resident or Web Admin account not found' USING ERRCODE = 'P0002';
    END IF;

    IF EXISTS (SELECT 1 FROM public.equipment_listings WHERE owner_id = target_user_id)
       OR EXISTS (SELECT 1 FROM public.equipment_requests WHERE requester_id = target_user_id)
       OR EXISTS (SELECT 1 FROM public.listing_reviews WHERE administrator_id = target_user_id) THEN
        RAISE EXCEPTION 'Cannot delete account with existing listings, requests, or review history. Deactivate the account instead.'
            USING ERRCODE = '23503';
    END IF;

    DELETE FROM public.user_accounts WHERE user_id = target_user_id;

    IF v_auth_user_id IS NOT NULL THEN
        DELETE FROM auth.users WHERE id = v_auth_user_id;
    END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_delete_resident_account(bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_delete_resident_account(bigint) TO authenticated;

COMMIT;
