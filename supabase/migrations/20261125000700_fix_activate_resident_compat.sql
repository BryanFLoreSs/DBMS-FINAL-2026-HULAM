BEGIN;

CREATE OR REPLACE FUNCTION public.activate_confirmed_resident() RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    resident_email text;
    resident_name text;
BEGIN
    SELECT
        lower(btrim(u.email)),
        coalesce(
            nullif(btrim(u.raw_user_meta_data ->> 'full_name'), ''),
            nullif(btrim(u.raw_user_meta_data ->> 'name'), '')
        )
    INTO resident_email, resident_name
    FROM auth.users AS u
    WHERE u.id = auth.uid()
      AND (
          u.email_confirmed_at IS NOT NULL
          OR (to_jsonb(u) -> 'raw_app_meta_data' ->> 'provider') IN ('google', 'facebook')
      );

    IF resident_email IS NULL OR resident_email = '' THEN
        RAISE EXCEPTION 'Confirm your email before activating your profile' USING ERRCODE = '42501';
    END IF;

    INSERT INTO public.user_accounts (
        auth_user_id, email, full_name, account_role, verification_status
    )
    VALUES (
        auth.uid(),
        resident_email,
        coalesce(left(resident_name, 120), split_part(resident_email, '@', 1)),
        'resident',
        'pending'
    )
    ON CONFLICT DO NOTHING;
END;
$$;

COMMIT;
