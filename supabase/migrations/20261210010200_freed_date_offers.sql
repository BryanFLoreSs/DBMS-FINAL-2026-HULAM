-- Freed-date offers.
--
-- When a lender confirms an early return, the days from today to the end of
-- that booking are offered first to the next borrower in line on the same
-- listing. Those days are held for them (nobody else can request, be
-- approved for, or block them) until they accept, decline, or the offer
-- times out (3 hours, capped at the end of the day in Asia/Manila).
-- Accepting moves their booking earlier and keeps its length.

-- 1. Offers.
CREATE TABLE public.date_offers (
    offer_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    listing_id bigint NOT NULL REFERENCES public.equipment_listings (listing_id) ON DELETE CASCADE,
    source_request_id bigint NOT NULL REFERENCES public.equipment_requests (request_id) ON DELETE CASCADE,
    target_request_id bigint NOT NULL REFERENCES public.equipment_requests (request_id) ON DELETE CASCADE,
    recipient_user_id bigint NOT NULL REFERENCES public.user_accounts (user_id) ON DELETE CASCADE,
    freed_start date NOT NULL,
    freed_end date NOT NULL,
    offer_status text NOT NULL DEFAULT 'open'
        CHECK (offer_status IN ('open', 'accepted', 'declined', 'expired', 'void')),
    expires_at timestamptz NOT NULL,
    created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
    responded_at timestamptz,
    CHECK (freed_end >= freed_start),
    CHECK (source_request_id <> target_request_id),
    CHECK ((offer_status = 'open') = (responded_at IS NULL))
);

CREATE UNIQUE INDEX date_offers_one_open_per_listing
    ON public.date_offers (listing_id) WHERE offer_status = 'open';
CREATE INDEX date_offers_target_open_idx
    ON public.date_offers (target_request_id) WHERE offer_status = 'open';
CREATE INDEX date_offers_open_expiry_idx
    ON public.date_offers (expires_at) WHERE offer_status = 'open';

ALTER TABLE public.date_offers ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.date_offers FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.date_offers TO authenticated;

CREATE POLICY date_offers_recipient_or_owner_read ON public.date_offers
    FOR SELECT TO authenticated
    USING (
        -- user_accounts RLS only exposes the caller's own row (same pattern
        -- as participant_read_requests).
        recipient_user_id IN (SELECT user_id FROM public.user_accounts)
        OR listing_id IN (
            SELECT listing_id FROM public.equipment_listings
            WHERE owner_id IN (SELECT user_id FROM public.user_accounts)
        )
    );

-- 2. Calendar holds: a calendar row may now belong to an open offer. Holds
--    count as reservations, so the existing exclusion constraints keep every
--    other booking and owner block off the held days.
ALTER TABLE public.equipment_calendar
    ADD COLUMN offer_id bigint UNIQUE
        REFERENCES public.date_offers (offer_id) ON DELETE CASCADE;

ALTER TABLE public.equipment_calendar
    DROP CONSTRAINT approved_reservations_do_not_overlap,
    DROP CONSTRAINT reservations_do_not_overlap_owner_blocks;

DO $$
DECLARE
    constraint_name text;
BEGIN
    FOR constraint_name IN
        SELECT con.conname
        FROM pg_constraint AS con
        WHERE con.conrelid = 'public.equipment_calendar'::regclass
          AND con.contype = 'c'
          AND pg_get_constraintdef(con.oid) LIKE '%availability_id IS NULL%'
    LOOP
        EXECUTE format('ALTER TABLE public.equipment_calendar DROP CONSTRAINT %I', constraint_name);
    END LOOP;
END;
$$;

ALTER TABLE public.equipment_calendar DROP COLUMN is_reservation;
ALTER TABLE public.equipment_calendar
    ADD COLUMN is_reservation boolean
        GENERATED ALWAYS AS (request_id IS NOT NULL OR offer_id IS NOT NULL) STORED NOT NULL;

ALTER TABLE public.equipment_calendar
    ADD CONSTRAINT equipment_calendar_single_source
        CHECK (num_nonnulls(request_id, availability_id, offer_id) = 1),
    ADD CONSTRAINT approved_reservations_do_not_overlap EXCLUDE USING gist (
        listing_id WITH =, occupied_dates WITH &&
    ) WHERE (is_reservation),
    ADD CONSTRAINT reservations_do_not_overlap_owner_blocks EXCLUDE USING gist (
        listing_id WITH =, occupied_dates WITH &&, is_reservation WITH <>
    );

-- 3. Create an offer for a booking that was just returned. Callers hold the
--    listing's advisory calendar lock. Returns the offer id, or NULL when no
--    days were freed or nobody is next in line.
CREATE OR REPLACE FUNCTION public.create_freed_date_offer(p_returned public.equipment_requests)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    local_today date := (CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Manila')::date;
    v_freed_start date := greatest(local_today, p_returned.requested_start_date);
    v_freed_end date := p_returned.requested_end_date;
    v_next public.equipment_requests%ROWTYPE;
    v_listing public.equipment_listings%ROWTYPE;
    v_offer_id bigint;
    v_expires timestamptz;
    v_new_end date;
    v_recipient_name text;
BEGIN
    IF local_today > p_returned.requested_end_date THEN
        RETURN NULL;
    END IF;

    -- Free today onward from the returned booking.
    IF p_returned.requested_start_date < local_today THEN
        UPDATE public.equipment_calendar
        SET occupied_dates = daterange(p_returned.requested_start_date, local_today - 1, '[]')
        WHERE request_id = p_returned.request_id;
    ELSE
        DELETE FROM public.equipment_calendar WHERE request_id = p_returned.request_id;
    END IF;

    SELECT er.* INTO v_next
    FROM public.equipment_requests AS er
    LEFT JOIN public.equipment_transactions AS et ON et.request_id = er.request_id
    WHERE er.listing_id = p_returned.listing_id
      AND er.request_id <> p_returned.request_id
      AND er.requested_start_date > local_today
      AND (
          er.request_status = 'pending'
          OR (er.request_status = 'approved' AND et.transaction_status = 'awaiting_release')
      )
    ORDER BY er.requested_start_date, er.request_id
    LIMIT 1
    FOR UPDATE OF er;

    IF NOT FOUND THEN
        RETURN NULL;
    END IF;

    IF EXISTS (SELECT 1 FROM public.date_offers
               WHERE listing_id = p_returned.listing_id AND offer_status = 'open') THEN
        RETURN NULL;
    END IF;

    SELECT * INTO STRICT v_listing FROM public.equipment_listings WHERE listing_id = p_returned.listing_id;

    v_expires := least(
        CURRENT_TIMESTAMP + interval '3 hours',
        ((local_today + 1)::timestamp AT TIME ZONE 'Asia/Manila')
    );
    v_new_end := v_freed_start + (v_next.requested_end_date - v_next.requested_start_date);

    INSERT INTO public.date_offers (
        listing_id, source_request_id, target_request_id, recipient_user_id,
        freed_start, freed_end, expires_at
    )
    VALUES (
        p_returned.listing_id, p_returned.request_id, v_next.request_id, v_next.requester_id,
        v_freed_start, v_freed_end, v_expires
    )
    RETURNING offer_id INTO v_offer_id;

    INSERT INTO public.equipment_calendar (listing_id, occupied_dates, offer_id)
    VALUES (p_returned.listing_id, daterange(v_freed_start, v_freed_end, '[]'), v_offer_id);

    SELECT full_name INTO v_recipient_name FROM public.user_accounts WHERE user_id = v_next.requester_id;

    PERFORM public.enqueue_notification(
        v_next.requester_id,
        'user',
        'schedule',
        v_listing.item_name || ' is available early',
        'It came back early. Move your booking from '
            || public.format_hulam_date_range(v_next.requested_start_date, v_next.requested_end_date)
            || ' to ' || public.format_hulam_date_range(v_freed_start, v_new_end)
            || '? Reply in HULAM before '
            || to_char(v_expires AT TIME ZONE 'Asia/Manila', 'FMHH12:MI AM') || ' today.',
        NULL,
        'respond_date_offer',
        jsonb_build_object(
            'offer_id', v_offer_id,
            'request_id', v_next.request_id,
            'listing_id', p_returned.listing_id,
            'listing_name', v_listing.item_name
        ),
        v_listing.owner_id,
        true
    );

    PERFORM public.enqueue_notification(
        v_listing.owner_id,
        'user',
        'schedule',
        'Early-return offer sent',
        'We offered ' || coalesce(v_recipient_name, 'the next borrower') || ' the early dates '
            || public.format_hulam_date_range(v_freed_start, v_new_end)
            || ' for ' || v_listing.item_name || '. You''ll be notified when they reply.',
        NULL,
        'open_schedule',
        jsonb_build_object(
            'offer_id', v_offer_id,
            'request_id', v_next.request_id,
            'listing_id', p_returned.listing_id,
            'listing_name', v_listing.item_name
        ),
        NULL
    );

    RETURN v_offer_id;
END;
$$;

REVOKE ALL ON FUNCTION public.create_freed_date_offer(public.equipment_requests) FROM PUBLIC, anon, authenticated;

-- 4. Offer details for the recipient.
CREATE OR REPLACE FUNCTION public.get_my_date_offer(p_offer_id bigint)
RETURNS TABLE (
    offer_id bigint,
    listing_name text,
    offer_status text,
    new_start date,
    new_end date,
    old_start date,
    old_end date,
    expires_at timestamptz
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
    SELECT o.offer_id,
           el.item_name,
           CASE WHEN o.offer_status = 'open' AND o.expires_at <= CURRENT_TIMESTAMP
                THEN 'expired' ELSE o.offer_status END,
           o.freed_start,
           o.freed_start + (er.requested_end_date - er.requested_start_date),
           er.requested_start_date,
           er.requested_end_date,
           o.expires_at
    FROM public.date_offers AS o
    JOIN public.equipment_requests AS er ON er.request_id = o.target_request_id
    JOIN public.equipment_listings AS el ON el.listing_id = o.listing_id
    WHERE o.offer_id = p_offer_id
      AND o.recipient_user_id = public.active_resident_id()
$$;

REVOKE ALL ON FUNCTION public.get_my_date_offer(bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_my_date_offer(bigint) TO authenticated;

-- 5. confirm_equipment_return: identical to
--    20261208030000_rebalance_trust_points_earnings.sql except that an early
--    return frees today onward and offers those days to the next borrower.
CREATE OR REPLACE FUNCTION public.confirm_equipment_return(
    target_request_id bigint,
    proof_photo_path text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
SET lock_timeout = '5s'
AS $$
DECLARE
    resident bigint := public.active_resident_id();
    booking public.equipment_requests%ROWTYPE;
    listing public.equipment_listings%ROWTYPE;
    handover public.equipment_transactions%ROWTYPE;
    local_today date := (CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Manila')::date;
    cleaned_photo text := NULLIF(btrim(coalesce(proof_photo_path, '')), '');
    first_wallet_id bigint;
    second_wallet_id bigint;
BEGIN
    IF resident IS NULL THEN
        RAISE EXCEPTION 'Active verified resident required' USING ERRCODE = '42501';
    END IF;

    IF cleaned_photo IS NOT NULL AND cleaned_photo NOT LIKE (target_request_id::text || '/lender\_%') ESCAPE '\' THEN
        RAISE EXCEPTION 'Invalid lender return proof photo path' USING ERRCODE = '22023';
    END IF;

    SELECT * INTO STRICT booking
    FROM public.equipment_requests
    WHERE request_id = target_request_id
    FOR UPDATE;

    SELECT * INTO STRICT listing
    FROM public.equipment_listings
    WHERE listing_id = booking.listing_id
    FOR SHARE;

    IF listing.owner_id IS DISTINCT FROM resident THEN
        RAISE EXCEPTION 'Only the lender can confirm that the item is returned' USING ERRCODE = '42501';
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended('hulam.equipment_calendar:' || listing.listing_id::text, 0));

    SELECT * INTO STRICT handover
    FROM public.equipment_transactions
    WHERE request_id = target_request_id
    FOR UPDATE;

    IF handover.transaction_status = 'returned' THEN
        RETURN;
    END IF;

    IF handover.transaction_status <> 'released' THEN
        RAISE EXCEPTION 'Release the equipment before recording its return' USING ERRCODE = '22023';
    END IF;

    PERFORM public.ensure_resident_wallet(booking.requester_id);
    PERFORM public.ensure_resident_wallet(listing.owner_id);
    first_wallet_id := least(booking.requester_id, listing.owner_id);
    second_wallet_id := greatest(booking.requester_id, listing.owner_id);

    PERFORM 1 FROM public.resident_wallets WHERE user_id = first_wallet_id FOR UPDATE;
    IF second_wallet_id <> first_wallet_id THEN
        PERFORM 1 FROM public.resident_wallets WHERE user_id = second_wallet_id FOR UPDATE;
    END IF;

    UPDATE public.equipment_transactions
    SET transaction_status = 'returned',
        returned_at = CURRENT_TIMESTAMP,
        lender_return_photo_path = COALESCE(cleaned_photo, lender_return_photo_path)
    WHERE request_id = target_request_id;

    IF local_today <= booking.requested_end_date THEN
        PERFORM public.create_freed_date_offer(booking);
    ELSE
        UPDATE public.equipment_calendar
        SET occupied_dates = daterange(
            booking.requested_start_date,
            least(local_today, booking.requested_end_date),
            '[]'
        )
        WHERE request_id = target_request_id;
    END IF;

    IF handover.request_type = 'rent'
       AND coalesce(handover.agreed_rental_fee, 0) > 0
       AND handover.deposit_confirmed_at IS NOT NULL THEN
        UPDATE public.resident_wallets
        SET balance_php = balance_php + handover.agreed_rental_fee,
            updated_at = CURRENT_TIMESTAMP
        WHERE user_id = listing.owner_id;

        INSERT INTO public.wallet_transactions (
            user_id, amount_php, entry_type, description, request_id
        )
        VALUES (
            listing.owner_id,
            handover.agreed_rental_fee,
            'rental_earning',
            'Rental earning for ' || listing.item_name || ' (#' || target_request_id::text || ')',
            target_request_id
        );
    END IF;

    IF handover.deposit_is_refundable
       AND coalesce(handover.deposit_amount, 0) > 0
       AND handover.deposit_confirmed_at IS NOT NULL THEN
        UPDATE public.resident_wallets
        SET balance_php = balance_php + handover.deposit_amount,
            updated_at = CURRENT_TIMESTAMP
        WHERE user_id = booking.requester_id;

        INSERT INTO public.wallet_transactions (
            user_id, amount_php, entry_type, description, request_id
        )
        VALUES (
            booking.requester_id,
            handover.deposit_amount,
            'deposit_refund',
            'Refundable deposit returned for ' || listing.item_name || ' (#' || target_request_id::text || ')',
            target_request_id
        );
    END IF;

    IF CURRENT_TIMESTAMP <= handover.return_due_at THEN
        PERFORM public.award_resident_xp_and_points(
            booking.requester_id,
            150,
            15,
            'on_time_return_milestone',
            'first_on_time_return:' || booking.requester_id::text,
            target_request_id
        );
        PERFORM public.award_resident_xp_and_points(
            booking.requester_id,
            40,
            5,
            'on_time_return',
            'on_time_return:' || target_request_id::text,
            target_request_id
        );
    END IF;

    PERFORM public.award_resident_xp_and_points(
        listing.owner_id,
        25,
        5,
        'completed_lend',
        'completed_lend:' || target_request_id::text,
        target_request_id
    );
END;
$$;
