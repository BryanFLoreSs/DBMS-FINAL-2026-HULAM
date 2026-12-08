BEGIN;

-- Active signed-in resident regardless of Barangay ID verification status,
-- used for read-only catalog browsing so newly signed-in residents can explore
-- HULAM while their dashboard displays "Not verified".
CREATE FUNCTION public.signed_in_active_resident_id() RETURNS bigint
LANGUAGE sql STABLE SET search_path = pg_catalog, public, pg_temp
AS $$
    SELECT user_id FROM public.user_accounts
    WHERE auth_user_id = auth.uid()
      AND account_role = 'resident'
      AND account_status = 'active'
$$;

REVOKE ALL ON FUNCTION public.signed_in_active_resident_id() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.signed_in_active_resident_id() TO authenticated;

CREATE OR REPLACE FUNCTION public.search_equipment_listings(
    search_text text,
    start_on date,
    end_on date,
    mode text,
    target_category_id bigint DEFAULT NULL
)
RETURNS TABLE (
    listing_id bigint,
    item_name text,
    description text,
    rental_rate numeric,
    rate_unit text,
    category_id bigint,
    category_name text
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
    SELECT
        listing.listing_id,
        listing.item_name,
        listing.description,
        listing.rental_rate,
        listing.rate_unit,
        category.category_id,
        category.category_name
    FROM public.equipment_listings AS listing
    LEFT JOIN public.equipment_categories AS category
        ON category.category_id = listing.category_id
       AND category.category_status = 'active'
    WHERE start_on IS NOT NULL
      AND end_on IS NOT NULL
      AND start_on <= end_on
      AND isfinite(start_on)
      AND isfinite(end_on)
      AND listing.owner_id <> public.signed_in_active_resident_id()
      AND listing.listing_status = 'active'
      AND listing.offer_type IN (mode, 'both')
      AND public.borrow_listing_is_reviewed(listing.listing_id)
      AND (target_category_id IS NULL OR category.category_id = target_category_id)
      AND strpos(
          lower(listing.item_name || ' ' || listing.description),
          lower(coalesce(btrim(search_text), ''))
      ) > 0
      AND NOT EXISTS (
          SELECT 1
          FROM public.equipment_calendar AS calendar
          WHERE calendar.listing_id = listing.listing_id
            AND calendar.occupied_dates && CASE
                WHEN start_on <= end_on THEN daterange(start_on, end_on, '[]')
            END
      )
    ORDER BY listing.item_name, listing.listing_id
    LIMIT 50
$$;

CREATE OR REPLACE FUNCTION public.can_read_equipment_photo(object_name text) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog,public,pg_temp
AS $$
    SELECT public.owns_equipment_photo(object_name) OR public.is_active_hulam_web_or_system_admin()
    OR (public.signed_in_active_resident_id() IS NOT NULL AND EXISTS (
        SELECT FROM public.equipment_listings l WHERE l.listing_id::text=split_part(object_name,'/',1)
        AND l.listing_status='active' AND public.borrow_listing_is_reviewed(l.listing_id)))
$$;

COMMIT;
