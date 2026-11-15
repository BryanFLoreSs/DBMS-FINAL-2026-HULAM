BEGIN;

CREATE FUNCTION public.is_active_hulam_administrator()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
    SELECT EXISTS (
        SELECT 1 FROM public.user_accounts
        WHERE auth_user_id = (SELECT auth.uid())
          AND account_role = 'administrator'
          AND account_status = 'active'
    );
$$;

REVOKE EXECUTE ON FUNCTION public.is_active_hulam_administrator() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_active_hulam_administrator() TO authenticated;

CREATE POLICY administrator_read_resident_accounts ON public.user_accounts
    FOR SELECT TO authenticated
    USING (account_role = 'resident' AND (SELECT public.is_active_hulam_administrator()));

-- The RPC exposes only the resident status action. Administrator membership
-- and account linking remain separately administered.
CREATE FUNCTION public.set_resident_account_status(target_user_id bigint, new_status text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
    IF NOT public.is_active_hulam_administrator() THEN
        RAISE EXCEPTION 'Administrator access required' USING ERRCODE = '42501';
    END IF;

    UPDATE public.user_accounts
    SET account_status = new_status
    WHERE user_id = target_user_id AND account_role = 'resident';

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Resident account not found' USING ERRCODE = 'P0002';
    END IF;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.set_resident_account_status(bigint, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.set_resident_account_status(bigint, text) TO authenticated;

-- Account reads now expose more rows to administrators. Participant rules
-- must still identify the caller's account explicitly.
ALTER POLICY owner_read_listings ON public.equipment_listings
    USING (owner_id IN (
        SELECT user_id FROM public.user_accounts WHERE auth_user_id = (SELECT auth.uid())
    ));

ALTER POLICY owner_update_listing_details ON public.equipment_listings
    USING (owner_id IN (
        SELECT user_id FROM public.user_accounts WHERE auth_user_id = (SELECT auth.uid())
    ))
    WITH CHECK (owner_id IN (
        SELECT user_id FROM public.user_accounts WHERE auth_user_id = (SELECT auth.uid())
    ));

ALTER POLICY participant_read_requests ON public.equipment_requests
    USING (
        requester_id IN (
            SELECT user_id FROM public.user_accounts WHERE auth_user_id = (SELECT auth.uid())
        )
        OR listing_id IN (
            SELECT listing_id FROM public.equipment_listings
            WHERE owner_id IN (
                SELECT user_id FROM public.user_accounts WHERE auth_user_id = (SELECT auth.uid())
            )
        )
    );

COMMIT;
