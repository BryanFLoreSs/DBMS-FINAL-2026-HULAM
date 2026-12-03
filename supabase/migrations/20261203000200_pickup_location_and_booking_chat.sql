-- Item pickup location (voluntary owner-entered landmark/address)
-- and participant-only in-app booking chat (booking_messages).

BEGIN;

-- 1. Pickup location on equipment_listings
ALTER TABLE public.equipment_listings
    ADD COLUMN IF NOT EXISTS pickup_location text
        CHECK (pickup_location IS NULL OR char_length(btrim(pickup_location)) <= 200);

GRANT UPDATE (pickup_location) ON public.equipment_listings TO authenticated;

DROP FUNCTION IF EXISTS public.create_equipment_listing(text, text, text, numeric, bigint);
CREATE FUNCTION public.create_equipment_listing(
    equipment_name text,
    equipment_description text,
    offer text,
    daily_rate numeric,
    target_category_id bigint DEFAULT NULL,
    target_pickup_location text DEFAULT NULL
)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    result bigint;
    cleaned_location text := NULLIF(btrim(coalesce(target_pickup_location, '')), '');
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
        rate_unit,
        pickup_location
    )
    VALUES (
        public.active_resident_id(),
        target_category_id,
        btrim(equipment_name),
        btrim(equipment_description),
        offer,
        CASE WHEN offer <> 'borrow' THEN daily_rate END,
        CASE WHEN offer <> 'borrow' THEN 'day' END,
        cleaned_location
    )
    RETURNING listing_id INTO result;

    RETURN result;
END;
$$;

REVOKE ALL ON FUNCTION public.create_equipment_listing(text, text, text, numeric, bigint, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_equipment_listing(text, text, text, numeric, bigint, text) TO authenticated;

DROP FUNCTION IF EXISTS public.search_equipment_listings(text, date, date, text, bigint);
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
    category_name text,
    pickup_location text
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
        category.category_name,
        listing.pickup_location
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
          lower(
              listing.item_name || ' ' || listing.description || ' ' ||
              coalesce(listing.pickup_location, '')
          ),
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

REVOKE ALL ON FUNCTION public.search_equipment_listings(text, date, date, text, bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.search_equipment_listings(text, date, date, text, bigint) TO authenticated;

-- 2. Participant-only booking chat
CREATE TABLE IF NOT EXISTS public.booking_messages (
    message_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    request_id bigint NOT NULL REFERENCES public.equipment_requests (request_id) ON DELETE CASCADE,
    sender_id bigint NOT NULL REFERENCES public.user_accounts (user_id),
    body text NOT NULL CHECK (btrim(body) <> '' AND char_length(body) <= 1000),
    created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS booking_messages_request_created_idx
    ON public.booking_messages (request_id, created_at, message_id);

ALTER TABLE public.booking_messages ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.booking_messages FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.list_booking_messages(target_request_id bigint)
RETURNS TABLE (
    message_id bigint,
    request_id bigint,
    sender_id bigint,
    sender_name text,
    is_mine boolean,
    body text,
    created_at timestamptz
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    caller_id bigint;
    allowed boolean;
BEGIN
    SELECT ua.user_id
    INTO caller_id
    FROM public.user_accounts ua
    WHERE ua.auth_user_id = auth.uid()
      AND ua.account_status = 'active';

    IF caller_id IS NULL THEN
        RAISE EXCEPTION 'Active account required' USING ERRCODE = '42501';
    END IF;

    SELECT EXISTS (
        SELECT 1
        FROM public.equipment_requests er
        JOIN public.equipment_listings el ON el.listing_id = er.listing_id
        WHERE er.request_id = target_request_id
          AND (er.requester_id = caller_id OR el.owner_id = caller_id)
    ) OR public.is_active_hulam_web_or_system_admin()
    INTO allowed;

    IF NOT allowed THEN
        RAISE EXCEPTION 'Not authorized to view messages for this booking' USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT
        bm.message_id,
        bm.request_id,
        bm.sender_id,
        ua.full_name AS sender_name,
        (bm.sender_id = caller_id) AS is_mine,
        bm.body,
        bm.created_at
    FROM public.booking_messages bm
    JOIN public.user_accounts ua ON ua.user_id = bm.sender_id
    WHERE bm.request_id = target_request_id
    ORDER BY bm.created_at ASC, bm.message_id ASC
    LIMIT 200;
END;
$$;

REVOKE ALL ON FUNCTION public.list_booking_messages(bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_booking_messages(bigint) TO authenticated;

CREATE OR REPLACE FUNCTION public.send_booking_message(
    target_request_id bigint,
    message_body text
)
RETURNS TABLE (
    message_id bigint,
    request_id bigint,
    sender_id bigint,
    sender_name text,
    is_mine boolean,
    body text,
    created_at timestamptz
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    caller_id bigint;
    caller_name text;
    cleaned text := btrim(coalesce(message_body, ''));
    is_participant boolean;
    inserted public.booking_messages%ROWTYPE;
BEGIN
    IF cleaned = '' OR char_length(cleaned) > 1000 THEN
        RAISE EXCEPTION 'Message must be between 1 and 1000 characters' USING ERRCODE = '22023';
    END IF;

    SELECT ua.user_id, ua.full_name
    INTO caller_id, caller_name
    FROM public.user_accounts ua
    WHERE ua.auth_user_id = auth.uid()
      AND ua.account_status = 'active';

    IF caller_id IS NULL THEN
        RAISE EXCEPTION 'Active account required' USING ERRCODE = '42501';
    END IF;

    SELECT EXISTS (
        SELECT 1
        FROM public.equipment_requests er
        JOIN public.equipment_listings el ON el.listing_id = er.listing_id
        WHERE er.request_id = target_request_id
          AND (er.requester_id = caller_id OR el.owner_id = caller_id)
    )
    INTO is_participant;

    IF NOT is_participant THEN
        RAISE EXCEPTION 'Only booking participants can send messages' USING ERRCODE = '42501';
    END IF;

    INSERT INTO public.booking_messages (request_id, sender_id, body)
    VALUES (target_request_id, caller_id, cleaned)
    RETURNING * INTO inserted;

    RETURN QUERY
    SELECT
        inserted.message_id,
        inserted.request_id,
        inserted.sender_id,
        caller_name,
        true,
        inserted.body,
        inserted.created_at;
END;
$$;

REVOKE ALL ON FUNCTION public.send_booking_message(bigint, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.send_booking_message(bigint, text) TO authenticated;

COMMIT;
