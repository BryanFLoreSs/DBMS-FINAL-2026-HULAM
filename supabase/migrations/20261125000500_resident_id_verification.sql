BEGIN;

-- Existing accounts remain verified so current residents and admins are not locked out;
-- new accounts default to 'pending' until Barangay residency ID proof is approved.
ALTER TABLE public.user_accounts
    ADD COLUMN IF NOT EXISTS verification_status text NOT NULL DEFAULT 'verified'
        CHECK (verification_status IN ('pending', 'verified', 'rejected')),
    ADD COLUMN IF NOT EXISTS id_document_path text,
    ADD COLUMN IF NOT EXISTS verification_notes text,
    ADD COLUMN IF NOT EXISTS verified_at timestamptz,
    ADD COLUMN IF NOT EXISTS verified_by bigint REFERENCES public.user_accounts (user_id);

ALTER TABLE public.user_accounts
    ALTER COLUMN verification_status SET DEFAULT 'pending';

GRANT SELECT (verification_status, id_document_path, verification_notes, verified_at)
    ON public.user_accounts TO authenticated;

CREATE OR REPLACE FUNCTION public.activate_confirmed_resident() RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    resident_email text;
    resident_name text;
BEGIN
    SELECT
        lower(btrim(email)),
        coalesce(
            nullif(btrim(raw_user_meta_data ->> 'full_name'), ''),
            nullif(btrim(raw_user_meta_data ->> 'name'), '')
        )
    INTO resident_email, resident_name
    FROM auth.users
    WHERE id = auth.uid()
      AND (
          email_confirmed_at IS NOT NULL
          OR raw_app_meta_data ->> 'provider' IN ('google', 'facebook')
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

CREATE OR REPLACE FUNCTION public.active_resident_id() RETURNS bigint
LANGUAGE sql STABLE SET search_path = pg_catalog, public, pg_temp
AS $$
    SELECT user_id FROM public.user_accounts
    WHERE auth_user_id = auth.uid()
      AND account_role = 'resident'
      AND account_status = 'active'
      AND verification_status = 'verified'
$$;

INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('resident-ids', 'resident-ids', false, 5242880, ARRAY['image/jpeg', 'image/png', 'image/webp'])
ON CONFLICT (id) DO NOTHING;

CREATE FUNCTION public.owns_resident_id_object(object_name text) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp
AS $$
    SELECT split_part(object_name, '/', 1) = (SELECT auth.uid()::text)
       AND strpos(object_name, '..') = 0
$$;

REVOKE ALL ON FUNCTION public.owns_resident_id_object(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.owns_resident_id_object(text) TO authenticated;

CREATE POLICY resident_upload_own_id ON storage.objects
    FOR INSERT TO authenticated
    WITH CHECK (bucket_id = 'resident-ids' AND public.owns_resident_id_object(name));

CREATE POLICY resident_update_own_id ON storage.objects
    FOR UPDATE TO authenticated
    USING (bucket_id = 'resident-ids' AND public.owns_resident_id_object(name))
    WITH CHECK (bucket_id = 'resident-ids' AND public.owns_resident_id_object(name));

CREATE POLICY resident_delete_own_id ON storage.objects
    FOR DELETE TO authenticated
    USING (bucket_id = 'resident-ids' AND public.owns_resident_id_object(name));

CREATE POLICY resident_or_admin_read_id ON storage.objects
    FOR SELECT TO authenticated
    USING (
        bucket_id = 'resident-ids'
        AND (public.owns_resident_id_object(name) OR public.is_active_hulam_administrator())
    );

CREATE FUNCTION public.submit_resident_id_document(document_path text) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    cleaned text := btrim(coalesce(document_path, ''));
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
    END IF;
    IF cleaned = '' OR NOT public.owns_resident_id_object(cleaned) THEN
        RAISE EXCEPTION 'Invalid Barangay ID upload path' USING ERRCODE = '22023';
    END IF;

    PERFORM public.activate_confirmed_resident();

    UPDATE public.user_accounts
    SET id_document_path = cleaned,
        verification_status = 'pending',
        verification_notes = NULL,
        verified_at = NULL,
        verified_by = NULL
    WHERE auth_user_id = auth.uid()
      AND account_role = 'resident'
      AND account_status = 'active';

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Active resident profile not found' USING ERRCODE = 'P0002';
    END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.submit_resident_id_document(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_resident_id_document(text) TO authenticated;

CREATE FUNCTION public.review_resident_verification(
    target_user_id bigint,
    decision text,
    notes text DEFAULT NULL
) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    reviewer_id bigint;
    cleaned_notes text := nullif(btrim(coalesce(notes, '')), '');
BEGIN
    SELECT user_id INTO reviewer_id
    FROM public.user_accounts
    WHERE auth_user_id = (SELECT auth.uid())
      AND account_role = 'administrator'
      AND account_status = 'active';

    IF reviewer_id IS NULL THEN
        RAISE EXCEPTION 'System administrator access required' USING ERRCODE = '42501';
    END IF;

    IF decision NOT IN ('verified', 'rejected') THEN
        RAISE EXCEPTION 'Decision must be verified or rejected' USING ERRCODE = '22023';
    END IF;

    IF decision = 'rejected' AND cleaned_notes IS NULL THEN
        RAISE EXCEPTION 'A rejection reason is required' USING ERRCODE = '22023';
    END IF;

    UPDATE public.user_accounts
    SET verification_status = decision,
        verification_notes = cleaned_notes,
        verified_at = CASE WHEN decision = 'verified' THEN CURRENT_TIMESTAMP ELSE NULL END,
        verified_by = reviewer_id
    WHERE user_id = target_user_id
      AND account_role IN ('resident', 'web_admin');

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Resident account not found' USING ERRCODE = 'P0002';
    END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.review_resident_verification(bigint, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.review_resident_verification(bigint, text, text) TO authenticated;

COMMIT;
