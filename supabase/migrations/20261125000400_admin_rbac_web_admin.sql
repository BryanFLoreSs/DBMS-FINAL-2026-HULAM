BEGIN;

ALTER TABLE public.user_accounts
    DROP CONSTRAINT IF EXISTS user_accounts_account_role_check;

ALTER TABLE public.user_accounts
    ADD CONSTRAINT user_accounts_account_role_check
    CHECK (account_role IN ('resident', 'web_admin', 'administrator'));

CREATE FUNCTION public.is_active_hulam_web_or_system_admin()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
    SELECT EXISTS (
        SELECT 1 FROM public.user_accounts
        WHERE auth_user_id = (SELECT auth.uid())
          AND account_role IN ('administrator', 'web_admin')
          AND account_status = 'active'
    );
$$;

REVOKE EXECUTE ON FUNCTION public.is_active_hulam_web_or_system_admin() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_active_hulam_web_or_system_admin() TO authenticated;

-- System admins can read residents and web admins; web admins can read
-- resident names for listing and transaction moderation, without account control.
ALTER POLICY administrator_read_resident_accounts ON public.user_accounts
    USING (
        (account_role = 'resident' AND (SELECT public.is_active_hulam_web_or_system_admin()))
        OR (account_role = 'web_admin' AND (SELECT public.is_active_hulam_administrator()))
    );

-- Only system administrators can promote a resident to web_admin or revoke it.
CREATE FUNCTION public.set_resident_web_admin_role(target_user_id bigint, make_web_admin boolean)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
    IF NOT public.is_active_hulam_administrator() THEN
        RAISE EXCEPTION 'System administrator access required' USING ERRCODE = '42501';
    END IF;

    UPDATE public.user_accounts
    SET account_role = CASE WHEN make_web_admin THEN 'web_admin' ELSE 'resident' END
    WHERE user_id = target_user_id
      AND account_role IN ('resident', 'web_admin');

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Target account not found or cannot be modified' USING ERRCODE = 'P0002';
    END IF;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.set_resident_web_admin_role(bigint, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_resident_web_admin_role(bigint, boolean) TO authenticated;

ALTER POLICY administrator_read_listings ON public.equipment_listings
    USING ((SELECT public.is_active_hulam_web_or_system_admin()));

ALTER POLICY administrator_read_listing_reviews ON public.listing_reviews
    USING ((SELECT public.is_active_hulam_web_or_system_admin()));

ALTER POLICY administrator_submit_own_review ON public.listing_reviews
    WITH CHECK (
        administrator_id IN (
            SELECT user_id FROM public.user_accounts
            WHERE auth_user_id = (SELECT auth.uid())
              AND account_role IN ('administrator', 'web_admin')
              AND account_status = 'active'
        )
    );

CREATE OR REPLACE FUNCTION public.require_listing_review_administrator() RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
BEGIN
    PERFORM 1 FROM public.user_accounts
    WHERE user_id = NEW.administrator_id
      AND account_role IN ('administrator', 'web_admin')
    FOR SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Listing reviews require an administrator account'
            USING ERRCODE = 'check_violation';
    END IF;

    RETURN NEW;
END;
$$;

ALTER POLICY administrator_read_transactions ON public.equipment_transactions
    USING ((SELECT public.is_active_hulam_web_or_system_admin()));

ALTER POLICY administrator_read_requests ON public.equipment_requests
    USING ((SELECT public.is_active_hulam_web_or_system_admin()));

CREATE OR REPLACE FUNCTION public.can_read_equipment_photo(object_name text) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog,public,pg_temp
AS $$
    SELECT public.owns_equipment_photo(object_name) OR public.is_active_hulam_web_or_system_admin()
    OR (public.active_resident_id() IS NOT NULL AND EXISTS (
        SELECT FROM public.equipment_listings l WHERE l.listing_id::text=split_part(object_name,'/',1)
        AND l.listing_status='active' AND public.borrow_listing_is_reviewed(l.listing_id)))
$$;

COMMIT;
