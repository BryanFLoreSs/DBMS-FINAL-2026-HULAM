-- Grant read access to user_accounts.avatar_path and allow active residents
-- to update their display name (full_name).

BEGIN;

GRANT SELECT (avatar_path)
    ON public.user_accounts TO authenticated;

CREATE OR REPLACE FUNCTION public.update_my_display_name(new_full_name text)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
SET lock_timeout = '5s'
AS $$
DECLARE
    caller_id bigint := public.signed_in_active_resident_id();
    cleaned text := btrim(regexp_replace(coalesce(new_full_name, ''), '\s+', ' ', 'g'));
BEGIN
    IF caller_id IS NULL THEN
        RAISE EXCEPTION 'Active resident account required' USING ERRCODE = '42501';
    END IF;

    IF coalesce(new_full_name, '') ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'Display name contains invalid characters' USING ERRCODE = '22023';
    END IF;

    IF cleaned = '' OR char_length(cleaned) < 2 THEN
        RAISE EXCEPTION 'Display name must be at least 2 characters' USING ERRCODE = '22023';
    END IF;

    IF char_length(cleaned) > 120 THEN
        RAISE EXCEPTION 'Display name must be 120 characters or fewer' USING ERRCODE = '22023';
    END IF;

    PERFORM 1
    FROM public.user_accounts
    WHERE user_id = caller_id
    FOR UPDATE;

    UPDATE public.user_accounts
    SET full_name = cleaned
    WHERE user_id = caller_id;

    RETURN cleaned;
END;
$$;

REVOKE ALL ON FUNCTION public.update_my_display_name(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_my_display_name(text) TO authenticated;

COMMIT;
