BEGIN;

CREATE FUNCTION public.my_listing_review_statuses()
RETURNS TABLE (
    listing_id bigint,
    review_outcome text,
    notes text,
    reviewed_at timestamptz
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
    SELECT
        listing.listing_id,
        coalesce(latest.review_outcome, 'pending') AS review_outcome,
        latest.notes,
        latest.reviewed_at
    FROM public.equipment_listings AS listing
    LEFT JOIN LATERAL (
        SELECT review.review_outcome, review.notes, review.reviewed_at
        FROM public.listing_reviews AS review
        WHERE review.listing_id = listing.listing_id
        ORDER BY review.reviewed_at DESC, review.review_id DESC
        LIMIT 1
    ) AS latest ON true
    WHERE listing.owner_id = public.active_resident_id()
    ORDER BY listing.listing_id;
$$;

REVOKE ALL ON FUNCTION public.my_listing_review_statuses() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.my_listing_review_statuses() TO authenticated;

COMMIT;
