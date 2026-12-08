BEGIN;

GRANT DELETE ON public.equipment_availability TO authenticated;

CREATE POLICY owner_remove_blocked_dates ON public.equipment_availability
    FOR DELETE TO authenticated
    USING (
        listing_id IN (
            SELECT listing_id FROM public.equipment_listings
            WHERE owner_id IN (
                SELECT user_id FROM public.user_accounts
                WHERE auth_user_id = (SELECT auth.uid())
            )
        )
    );

COMMIT;
