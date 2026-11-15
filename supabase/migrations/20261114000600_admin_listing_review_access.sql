BEGIN;

GRANT SELECT ON public.listing_reviews TO authenticated;

CREATE POLICY administrator_read_listings ON public.equipment_listings
    FOR SELECT TO authenticated
    USING (
        EXISTS (
            SELECT 1 FROM public.user_accounts
            WHERE auth_user_id = (SELECT auth.uid())
              AND account_role = 'administrator'
              AND account_status = 'active'
        )
    );

CREATE POLICY administrator_read_listing_reviews ON public.listing_reviews
    FOR SELECT TO authenticated
    USING (
        EXISTS (
            SELECT 1 FROM public.user_accounts
            WHERE auth_user_id = (SELECT auth.uid())
              AND account_role = 'administrator'
              AND account_status = 'active'
        )
    );

COMMIT;
