BEGIN;

-- The trigger locks the reviewer row while checking its role.
ALTER FUNCTION public.require_listing_review_administrator()
    SECURITY DEFINER;
ALTER FUNCTION public.require_listing_review_administrator()
    SET search_path = pg_catalog, public, pg_temp;

GRANT INSERT (listing_id, administrator_id, review_outcome, notes)
    ON public.listing_reviews TO authenticated;

CREATE POLICY administrator_submit_own_review ON public.listing_reviews
    FOR INSERT TO authenticated
    WITH CHECK (
        administrator_id IN (
            SELECT user_id FROM public.user_accounts
            WHERE auth_user_id = (SELECT auth.uid())
              AND account_role = 'administrator'
              AND account_status = 'active'
        )
    );

COMMIT;
