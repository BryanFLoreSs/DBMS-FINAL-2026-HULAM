BEGIN;

GRANT SELECT ON public.equipment_availability TO authenticated;

CREATE POLICY owner_read_blocked_dates ON public.equipment_availability
    FOR SELECT TO authenticated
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
