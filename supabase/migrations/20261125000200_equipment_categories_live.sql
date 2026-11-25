BEGIN;

INSERT INTO public.equipment_categories (category_name, description, category_status)
SELECT seed.category_name, seed.description, 'active'
FROM (VALUES
    ('Power tools', 'Drills, saws, grinders, and powered equipment'),
    ('Garden equipment', 'Grass cutters, mowers, trimmers, shovels, and yard tools'),
    ('Ladders', 'Step ladders, extension ladders, and scaffolding'),
    ('Events & furniture', 'Folding tables, chairs, tents, canopies, and speakers'),
    ('Hand tools', 'Hammers, wrenches, screwdrivers, and toolboxes'),
    ('Other equipment', 'Household, repair, and utility items')
) AS seed (category_name, description)
WHERE NOT EXISTS (
    SELECT 1
    FROM public.equipment_categories AS existing
    WHERE lower(btrim(existing.category_name)) = lower(btrim(seed.category_name))
);

GRANT SELECT (category_id, category_name, description, category_status)
ON public.equipment_categories TO authenticated;

CREATE POLICY active_users_read_active_categories
ON public.equipment_categories
FOR SELECT
TO authenticated
USING (
    category_status = 'active'
    AND EXISTS (
        SELECT 1
        FROM public.user_accounts
        WHERE auth_user_id = (SELECT auth.uid())
          AND account_status = 'active'
    )
);

GRANT UPDATE (category_id) ON public.equipment_listings TO authenticated;

CREATE FUNCTION public.require_active_equipment_category()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
BEGIN
    IF NEW.category_id IS NOT NULL
       AND (TG_OP = 'INSERT' OR NEW.category_id IS DISTINCT FROM OLD.category_id)
       AND NOT EXISTS (
           SELECT 1
           FROM public.equipment_categories AS category
           WHERE category.category_id = NEW.category_id
             AND category.category_status = 'active'
       ) THEN
        RAISE EXCEPTION 'Choose an active equipment category' USING ERRCODE = '22023';
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER require_active_equipment_category
BEFORE INSERT OR UPDATE OF category_id ON public.equipment_listings
FOR EACH ROW
EXECUTE FUNCTION public.require_active_equipment_category();

DROP FUNCTION public.create_equipment_listing(text, text, text, numeric);
CREATE FUNCTION public.create_equipment_listing(
    equipment_name text,
    equipment_description text,
    offer text,
    daily_rate numeric,
    target_category_id bigint DEFAULT NULL
)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    result bigint;
BEGIN
    IF public.active_resident_id() IS NULL THEN
        RAISE EXCEPTION 'Active resident required' USING ERRCODE = '42501';
    END IF;

    INSERT INTO public.equipment_listings (
        owner_id,
        category_id,
        item_name,
        description,
        offer_type,
        rental_rate,
        rate_unit
    )
    VALUES (
        public.active_resident_id(),
        target_category_id,
        btrim(equipment_name),
        btrim(equipment_description),
        offer,
        CASE WHEN offer <> 'borrow' THEN daily_rate END,
        CASE WHEN offer <> 'borrow' THEN 'day' END
    )
    RETURNING listing_id INTO result;

    RETURN result;
END;
$$;

DROP FUNCTION public.search_equipment_listings(text, date, date, text);
CREATE FUNCTION public.search_equipment_listings(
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
      AND listing.owner_id <> public.active_resident_id()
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

REVOKE ALL ON FUNCTION
    public.create_equipment_listing(text, text, text, numeric, bigint),
    public.search_equipment_listings(text, date, date, text, bigint),
    public.require_active_equipment_category()
FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION
    public.create_equipment_listing(text, text, text, numeric, bigint),
    public.search_equipment_listings(text, date, date, text, bigint)
TO authenticated;

COMMIT;
