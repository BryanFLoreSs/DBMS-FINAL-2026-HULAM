BEGIN;

-- Owners can manage the listing fields whose meaning is already established.
-- Catalog visibility and publication actions require the group review decision.
GRANT SELECT ON public.equipment_listings TO authenticated;
GRANT UPDATE (item_name, description) ON public.equipment_listings TO authenticated;

CREATE POLICY owner_read_listings ON public.equipment_listings
    FOR SELECT TO authenticated
    USING (owner_id IN (SELECT user_id FROM public.user_accounts));

CREATE POLICY owner_update_listing_details ON public.equipment_listings
    FOR UPDATE TO authenticated
    USING (owner_id IN (SELECT user_id FROM public.user_accounts))
    WITH CHECK (owner_id IN (SELECT user_id FROM public.user_accounts));

COMMIT;
