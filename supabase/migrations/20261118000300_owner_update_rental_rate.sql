BEGIN;

-- The existing listing UPDATE policy limits this grant to the active owner.
-- Keep the offer and rate unit as they were configured for the listing.
GRANT UPDATE (rental_rate) ON public.equipment_listings TO authenticated;

COMMIT;
