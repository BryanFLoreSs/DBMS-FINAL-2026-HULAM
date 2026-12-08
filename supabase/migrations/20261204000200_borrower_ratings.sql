-- Owner-to-borrower ratings after completed (returned) transactions.

BEGIN;

CREATE TABLE IF NOT EXISTS public.borrower_ratings (
    rating_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    request_id bigint NOT NULL UNIQUE REFERENCES public.equipment_requests (request_id) ON DELETE CASCADE,
    borrower_id bigint NOT NULL REFERENCES public.user_accounts (user_id) ON DELETE CASCADE,
    owner_id bigint NOT NULL REFERENCES public.user_accounts (user_id) ON DELETE CASCADE,
    rating smallint NOT NULL CHECK (rating BETWEEN 1 AND 5),
    comment text CHECK (comment IS NULL OR char_length(btrim(comment)) <= 500),
    created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CHECK (borrower_id <> owner_id)
);

CREATE INDEX IF NOT EXISTS borrower_ratings_borrower_idx
    ON public.borrower_ratings (borrower_id, created_at DESC);

ALTER TABLE public.borrower_ratings ENABLE ROW LEVEL SECURITY;

GRANT SELECT ON public.borrower_ratings TO authenticated;

CREATE POLICY borrower_ratings_participant_or_admin_read ON public.borrower_ratings
    FOR SELECT TO authenticated
    USING (
        borrower_id = (SELECT public.signed_in_active_resident_id())
        OR owner_id = (SELECT public.signed_in_active_resident_id())
        OR (SELECT public.is_active_hulam_web_or_system_admin())
    );

-- Submit a 1-5 star rating for the borrower after the item is returned.
CREATE OR REPLACE FUNCTION public.submit_borrower_rating(
    target_request_id bigint,
    target_rating integer,
    target_comment text DEFAULT NULL
)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    caller_id bigint := public.active_resident_id();
    booking public.equipment_requests%ROWTYPE;
    listing public.equipment_listings%ROWTYPE;
    handover public.equipment_transactions%ROWTYPE;
    cleaned_comment text := NULLIF(btrim(coalesce(target_comment, '')), '');
    new_rating_id bigint;
BEGIN
    IF caller_id IS NULL THEN
        RAISE EXCEPTION 'Active verified resident account required' USING ERRCODE = '42501';
    END IF;

    IF target_rating IS NULL OR target_rating < 1 OR target_rating > 5 THEN
        RAISE EXCEPTION 'Rating must be between 1 and 5 stars' USING ERRCODE = '22023';
    END IF;

    IF cleaned_comment IS NOT NULL AND char_length(cleaned_comment) > 500 THEN
        RAISE EXCEPTION 'Comment must be 500 characters or fewer' USING ERRCODE = '22023';
    END IF;

    SELECT * INTO STRICT booking
    FROM public.equipment_requests
    WHERE request_id = target_request_id;

    SELECT * INTO STRICT listing
    FROM public.equipment_listings
    WHERE listing_id = booking.listing_id;

    IF listing.owner_id IS DISTINCT FROM caller_id THEN
        RAISE EXCEPTION 'Only the listing owner can rate the borrower' USING ERRCODE = '42501';
    END IF;

    SELECT * INTO STRICT handover
    FROM public.equipment_transactions
    WHERE request_id = target_request_id;

    IF handover.transaction_status <> 'returned' THEN
        RAISE EXCEPTION 'You can rate the borrower once the item has been returned'
            USING ERRCODE = '22023';
    END IF;

    IF EXISTS (SELECT 1 FROM public.borrower_ratings WHERE request_id = target_request_id) THEN
        RAISE EXCEPTION 'You have already rated the borrower for this booking'
            USING ERRCODE = '23505';
    END IF;

    INSERT INTO public.borrower_ratings (
        request_id,
        borrower_id,
        owner_id,
        rating,
        comment
    )
    VALUES (
        target_request_id,
        booking.requester_id,
        caller_id,
        target_rating::smallint,
        cleaned_comment
    )
    RETURNING rating_id INTO new_rating_id;

    RETURN new_rating_id;
END;
$$;

REVOKE ALL ON FUNCTION public.submit_borrower_rating(bigint, integer, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_borrower_rating(bigint, integer, text) TO authenticated;

-- Fetch the rating left on a single booking (visible to owner or borrower).
CREATE OR REPLACE FUNCTION public.get_booking_borrower_rating(target_request_id bigint)
RETURNS TABLE (
    rating smallint,
    comment text,
    created_at timestamptz
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
    SELECT r.rating, r.comment, r.created_at
    FROM public.borrower_ratings AS r
    WHERE r.request_id = target_request_id
      AND (
          r.owner_id = public.signed_in_active_resident_id()
          OR r.borrower_id = public.signed_in_active_resident_id()
          OR public.is_active_hulam_web_or_system_admin()
      )
    LIMIT 1
$$;

REVOKE ALL ON FUNCTION public.get_booking_borrower_rating(bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_booking_borrower_rating(bigint) TO authenticated;

-- Aggregate rating summary for the signed-in borrower (or a specific borrower).
CREATE OR REPLACE FUNCTION public.get_borrower_rating_summary(
    target_borrower_id bigint DEFAULT NULL
)
RETURNS TABLE (
    average_rating numeric,
    rating_count bigint
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
    SELECT
        round(avg(r.rating)::numeric, 2) AS average_rating,
        count(*)::bigint AS rating_count
    FROM public.borrower_ratings AS r
    WHERE r.borrower_id = coalesce(target_borrower_id, public.signed_in_active_resident_id())
$$;

REVOKE ALL ON FUNCTION public.get_borrower_rating_summary(bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_borrower_rating_summary(bigint) TO authenticated;

-- Batch borrower rating summaries for an owner's incoming requests list.
CREATE OR REPLACE FUNCTION public.booking_borrower_ratings(target_request_ids bigint[])
RETURNS TABLE (
    request_id bigint,
    borrower_avg_rating numeric,
    borrower_rating_count bigint,
    booking_rating smallint
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
    SELECT
        req.request_id,
        agg.avg_rating AS borrower_avg_rating,
        coalesce(agg.cnt, 0)::bigint AS borrower_rating_count,
        existing.rating AS booking_rating
    FROM public.equipment_requests AS req
    JOIN public.equipment_listings AS listing
        ON listing.listing_id = req.listing_id
    LEFT JOIN LATERAL (
        SELECT
            round(avg(br.rating)::numeric, 2) AS avg_rating,
            count(*)::bigint AS cnt
        FROM public.borrower_ratings AS br
        WHERE br.borrower_id = req.requester_id
    ) AS agg ON true
    LEFT JOIN public.borrower_ratings AS existing
        ON existing.request_id = req.request_id
    WHERE req.request_id = ANY(coalesce(target_request_ids, ARRAY[]::bigint[]))
      AND (
          listing.owner_id = public.signed_in_active_resident_id()
          OR req.requester_id = public.signed_in_active_resident_id()
      )
$$;

REVOKE ALL ON FUNCTION public.booking_borrower_ratings(bigint[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.booking_borrower_ratings(bigint[]) TO authenticated;

COMMIT;
