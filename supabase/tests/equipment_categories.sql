-- Run after the schema migrations with psql -v ON_ERROR_STOP=1.
-- Active residents read active categories, create/update listing categories,
-- and filter search_equipment_listings by category while inactive categories stay rejected.
-- All fixtures roll back, including when the script is repeated.
BEGIN;

INSERT INTO auth.users (id, email, email_confirmed_at, raw_user_meta_data) VALUES
('70000000-0000-4000-8000-000000000001', 'cat-owner@example.invalid', now(), '{"full_name": "Cat Owner"}'::jsonb),
('70000000-0000-4000-8000-000000000002', 'cat-borrower@example.invalid', now(), '{"full_name": "Cat Borrower"}'::jsonb);

SELECT set_config('request.jwt.claim.sub', '70000000-0000-4000-8000-000000000001', true);
SELECT public.activate_confirmed_resident();

SELECT set_config('request.jwt.claim.sub', '70000000-0000-4000-8000-000000000002', true);
SELECT public.activate_confirmed_resident();
UPDATE public.user_accounts SET verification_status = 'verified';

INSERT INTO public.user_accounts (full_name, email, account_role)
VALUES ('Cat Admin', 'cat-admin@example.invalid', 'administrator');

INSERT INTO public.equipment_categories (category_name, description, category_status)
VALUES ('Archived test category', 'Inactive test row', 'inactive');

SELECT set_config(
    'hulam.test_archived_cat_id',
    category_id::text,
    true
)
FROM public.equipment_categories
WHERE category_name = 'Archived test category';

SET LOCAL ROLE authenticated;
DO $$
DECLARE
    power_tools_id bigint;
    ladders_id bigint;
    archived_id bigint := current_setting('hulam.test_archived_cat_id')::bigint;
    categorized_listing bigint;
    uncategorized_listing bigint;
    updated_count integer;
    saved_category bigint;
BEGIN
    -- 1. Active resident sees active seeded categories, never inactive rows.
    PERFORM set_config('request.jwt.claim.sub', '70000000-0000-4000-8000-000000000002', true);
    IF (SELECT count(*) FROM public.equipment_categories) < 6 THEN
        RAISE EXCEPTION 'Expected at least 6 active seeded categories';
    END IF;
    IF EXISTS (
        SELECT 1
        FROM public.equipment_categories
        WHERE category_name = 'Archived test category'
    ) THEN
        RAISE EXCEPTION 'Inactive category must not be readable by residents';
    END IF;

    SELECT category_id INTO STRICT power_tools_id
    FROM public.equipment_categories
    WHERE category_name = 'Power tools';

    SELECT category_id INTO STRICT ladders_id
    FROM public.equipment_categories
    WHERE category_name = 'Ladders';

    -- 2. Owner creates categorized (5-arg) and uncategorized (4-arg) listings.
    PERFORM set_config('request.jwt.claim.sub', '70000000-0000-4000-8000-000000000001', true);
    categorized_listing := public.create_equipment_listing(
        'Category hammer',
        'Framed hammer',
        'borrow',
        NULL,
        power_tools_id
    );
    uncategorized_listing := public.create_equipment_listing(
        'Category tarp',
        'Blue tarp',
        'borrow',
        NULL
    );

    -- Creating with an inactive category fails with 22023.
    BEGIN
        PERFORM public.create_equipment_listing(
            'Category archived',
            'Should fail',
            'borrow',
            NULL,
            archived_id
        );
        RAISE EXCEPTION 'Inactive category creation should have failed';
    EXCEPTION
        WHEN SQLSTATE '22023' THEN NULL;
    END;

    -- 3. Owner updates category_id to another active category.
    UPDATE public.equipment_listings
    SET category_id = ladders_id
    WHERE listing_id = categorized_listing;
    GET DIAGNOSTICS updated_count = ROW_COUNT;
    IF updated_count <> 1 THEN
        RAISE EXCEPTION 'Owner should update 1 listing category, updated %', updated_count;
    END IF;

    SELECT category_id INTO STRICT saved_category
    FROM public.equipment_listings
    WHERE listing_id = categorized_listing;
    IF saved_category <> ladders_id THEN
        RAISE EXCEPTION 'Expected updated category %, got %', ladders_id, saved_category;
    END IF;

    -- Updating to an inactive category fails with 22023.
    BEGIN
        UPDATE public.equipment_listings
        SET category_id = archived_id
        WHERE listing_id = categorized_listing;
        RAISE EXCEPTION 'Inactive category update should have failed';
    EXCEPTION
        WHEN SQLSTATE '22023' THEN NULL;
    END;

    -- Non-owner cannot update another owner's listing category_id.
    PERFORM set_config('request.jwt.claim.sub', '70000000-0000-4000-8000-000000000002', true);
    UPDATE public.equipment_listings
    SET category_id = power_tools_id
    WHERE listing_id = categorized_listing;
    GET DIAGNOSTICS updated_count = ROW_COUNT;
    IF updated_count <> 0 THEN
        RAISE EXCEPTION 'Non-owner updated % rows of listing category', updated_count;
    END IF;
END;
$$;
RESET ROLE;

INSERT INTO public.listing_reviews (listing_id, administrator_id, review_outcome)
SELECT l.listing_id, a.user_id, 'approved'
FROM public.equipment_listings AS l
CROSS JOIN public.user_accounts AS a
WHERE l.item_name IN ('Category hammer', 'Category tarp')
  AND a.email = 'cat-admin@example.invalid';

SET LOCAL ROLE authenticated;
DO $$
DECLARE
    power_tools_id bigint;
    ladders_id bigint;
    archived_id bigint := current_setting('hulam.test_archived_cat_id')::bigint;
    today date := (now() AT TIME ZONE 'Asia/Manila')::date;
    all_count integer;
    filtered_count integer;
    hammer_category text;
    tarp_category text;
BEGIN
    PERFORM set_config('request.jwt.claim.sub', '70000000-0000-4000-8000-000000000002', true);

    SELECT category_id INTO STRICT power_tools_id
    FROM public.equipment_categories
    WHERE category_name = 'Power tools';

    SELECT category_id INTO STRICT ladders_id
    FROM public.equipment_categories
    WHERE category_name = 'Ladders';

    -- 4. 4-arg search returns both listings and includes category_name when categorized.
    SELECT count(*) INTO all_count
    FROM public.search_equipment_listings('Category ', today, today, 'borrow');
    IF all_count <> 2 THEN
        RAISE EXCEPTION 'Expected 2 matching listings in 4-arg search, got %', all_count;
    END IF;

    SELECT category_name INTO hammer_category
    FROM public.search_equipment_listings('Category hammer', today, today, 'borrow');
    IF hammer_category <> 'Ladders' THEN
        RAISE EXCEPTION 'Expected Ladders for Category hammer, got %', hammer_category;
    END IF;

    SELECT category_name INTO tarp_category
    FROM public.search_equipment_listings('Category tarp', today, today, 'borrow');
    IF tarp_category IS NOT NULL THEN
        RAISE EXCEPTION 'Expected NULL category_name for uncategorized tarp, got %', tarp_category;
    END IF;

    -- 5. 5-arg search filters strictly to matching active category.
    SELECT count(*) INTO filtered_count
    FROM public.search_equipment_listings('Category ', today, today, 'borrow', ladders_id);
    IF filtered_count <> 1 THEN
        RAISE EXCEPTION 'Expected 1 listing in Ladders filter, got %', filtered_count;
    END IF;

    IF EXISTS (
        SELECT 1
        FROM public.search_equipment_listings('Category ', today, today, 'borrow', power_tools_id)
    ) THEN
        RAISE EXCEPTION 'Expected 0 listings in Power tools filter';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM public.search_equipment_listings('Category ', today, today, 'borrow', archived_id)
    ) THEN
        RAISE EXCEPTION 'Expected 0 listings for inactive category filter';
    END IF;
END;
$$;
RESET ROLE;

ROLLBACK;
