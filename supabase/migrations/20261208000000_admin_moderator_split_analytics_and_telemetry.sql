-- Admin vs. Moderator RBAC hardening, Moderator queues, Business Analytics RPC,
-- and built-in App/Web Telemetry + System Health monitoring.

BEGIN;

-- =============================================================================
-- A. Tighten Admin-Only Financial, Payment & Transaction Access
-- =============================================================================

-- 1. Restrict admin_service_fee_summary() to System Administrators only (42501 otherwise).
DROP FUNCTION IF EXISTS public.admin_service_fee_summary();
CREATE FUNCTION public.admin_service_fee_summary()
RETURNS TABLE (
    collected_service_fees numeric,
    pending_service_fees numeric,
    paid_rental_volume numeric,
    paid_transaction_count bigint
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
BEGIN
    IF NOT public.is_active_hulam_administrator() THEN
        RAISE EXCEPTION 'System administrator access required' USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT
        coalesce(sum(CASE WHEN et.payment_status = 'paid' THEN et.service_fee ELSE 0 END), 0)::numeric AS collected_service_fees,
        coalesce(sum(CASE WHEN et.payment_status IN ('unpaid', 'pending') AND et.transaction_status <> 'returned' THEN et.service_fee ELSE 0 END), 0)::numeric AS pending_service_fees,
        coalesce(sum(CASE WHEN et.payment_status = 'paid' THEN coalesce(et.agreed_rental_fee, 0) ELSE 0 END), 0)::numeric AS paid_rental_volume,
        count(*) FILTER (WHERE et.payment_status = 'paid') AS paid_transaction_count
    FROM public.equipment_transactions et;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_service_fee_summary() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_service_fee_summary() TO authenticated;

-- 2. Restrict payment_events and equipment_transactions direct SELECT to System Administrators only.
ALTER POLICY administrator_read_payment_events ON public.payment_events
    USING ((SELECT public.is_active_hulam_administrator()));

ALTER POLICY administrator_read_transactions ON public.equipment_transactions
    USING ((SELECT public.is_active_hulam_administrator()));

-- Close indirect leak through participant_read_transactions + administrator_read_requests:
-- participant_read_transactions must check direct requester/owner participation, not generic request visibility.
CREATE OR REPLACE FUNCTION public.is_booking_participant(target_request_id bigint)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM public.equipment_requests er
        JOIN public.equipment_listings el ON el.listing_id = er.listing_id
        JOIN public.user_accounts ua ON ua.auth_user_id = (SELECT auth.uid())
        WHERE er.request_id = target_request_id
          AND ua.account_status = 'active'
          AND (er.requester_id = ua.user_id OR el.owner_id = ua.user_id)
    )
$$;

REVOKE ALL ON FUNCTION public.is_booking_participant(bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_booking_participant(bigint) TO authenticated;

ALTER POLICY participant_read_transactions ON public.equipment_transactions
    USING ((SELECT public.is_booking_participant(request_id)));

-- 3. Scoped Moderator Watchlist RPC (omits service_fee, agreed_rental_fee, deposit_amount).
CREATE OR REPLACE FUNCTION public.moderator_list_watchlist(
    page_limit integer DEFAULT 200,
    page_offset integer DEFAULT 0
)
RETURNS TABLE (
    transaction_id bigint,
    request_id bigint,
    listing_id bigint,
    item_name text,
    borrower_name text,
    owner_name text,
    request_type text,
    requested_start_date date,
    requested_end_date date,
    transaction_status text,
    payment_status text,
    released_at timestamptz,
    return_due_at timestamptz,
    returned_at timestamptz
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
BEGIN
    IF NOT public.is_active_hulam_web_or_system_admin() THEN
        RAISE EXCEPTION 'Moderator or administrator access required' USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT
        et.transaction_id,
        et.request_id,
        el.listing_id,
        el.item_name,
        borrower.full_name AS borrower_name,
        owner.full_name AS owner_name,
        er.request_type,
        er.requested_start_date,
        er.requested_end_date,
        et.transaction_status,
        et.payment_status,
        et.released_at,
        et.return_due_at,
        et.returned_at
    FROM public.equipment_transactions et
    JOIN public.equipment_requests er ON er.request_id = et.request_id
    JOIN public.equipment_listings el ON el.listing_id = er.listing_id
    JOIN public.user_accounts borrower ON borrower.user_id = er.requester_id
    JOIN public.user_accounts owner ON owner.user_id = el.owner_id
    ORDER BY et.transaction_id DESC
    LIMIT GREATEST(1, LEAST(COALESCE(page_limit, 200), 500))
    OFFSET GREATEST(0, COALESCE(page_offset, 0));
END;
$$;

REVOKE ALL ON FUNCTION public.moderator_list_watchlist(integer, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.moderator_list_watchlist(integer, integer) TO authenticated;

-- =============================================================================
-- B. Moderator Barangay ID Verification Access
-- =============================================================================

-- Allow active moderators (web_admin) to view resident Barangay ID documents in storage.
ALTER POLICY resident_or_admin_read_id ON storage.objects
    USING (
        bucket_id = 'resident-ids'
        AND (
            public.owns_resident_id_object(name)
            OR public.is_active_hulam_web_or_system_admin()
        )
    );

-- Scoped verification queue for Moderators (residents only, omits email and staff accounts).
CREATE OR REPLACE FUNCTION public.moderator_list_verification_queue(
    page_limit integer DEFAULT 200,
    page_offset integer DEFAULT 0
)
RETURNS TABLE (
    user_id bigint,
    full_name text,
    account_status text,
    verification_status text,
    id_document_path text,
    verification_notes text,
    registered_at timestamptz,
    verified_at timestamptz
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
BEGIN
    IF NOT public.is_active_hulam_web_or_system_admin() THEN
        RAISE EXCEPTION 'Moderator or administrator access required' USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT
        ua.user_id,
        ua.full_name,
        ua.account_status,
        ua.verification_status,
        ua.id_document_path,
        ua.verification_notes,
        ua.registered_at,
        ua.verified_at
    FROM public.user_accounts ua
    WHERE ua.account_role = 'resident'
    ORDER BY
        CASE ua.verification_status
            WHEN 'pending' THEN 0
            WHEN 'rejected' THEN 1
            ELSE 2
        END,
        ua.user_id DESC
    LIMIT GREATEST(1, LEAST(COALESCE(page_limit, 200), 500))
    OFFSET GREATEST(0, COALESCE(page_offset, 0));
END;
$$;

REVOKE ALL ON FUNCTION public.moderator_list_verification_queue(integer, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.moderator_list_verification_queue(integer, integer) TO authenticated;

-- Allow Moderators (web_admin) to verify/reject pending or rejected residents,
-- while preventing them from revoking already-verified residents or touching staff accounts.
-- Preserves FOR UPDATE pessimistic locking and lock_timeout = '5s'.
CREATE OR REPLACE FUNCTION public.review_resident_verification(
    target_user_id bigint,
    decision text,
    notes text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
SET lock_timeout = '5s'
AS $$
DECLARE
    reviewer_id bigint;
    reviewer_role text;
    target_role text;
    target_status text;
    cleaned_notes text := nullif(btrim(coalesce(notes, '')), '');
BEGIN
    SELECT user_id, account_role
    INTO reviewer_id, reviewer_role
    FROM public.user_accounts
    WHERE auth_user_id = (SELECT auth.uid())
      AND account_role IN ('administrator', 'web_admin')
      AND account_status = 'active';

    IF reviewer_id IS NULL THEN
        RAISE EXCEPTION 'Moderator or administrator access required' USING ERRCODE = '42501';
    END IF;

    IF decision NOT IN ('verified', 'rejected') THEN
        RAISE EXCEPTION 'Decision must be verified or rejected' USING ERRCODE = '22023';
    END IF;

    IF decision = 'rejected' AND cleaned_notes IS NULL THEN
        RAISE EXCEPTION 'A rejection reason is required' USING ERRCODE = '22023';
    END IF;

    SELECT account_role, verification_status
    INTO target_role, target_status
    FROM public.user_accounts
    WHERE user_id = target_user_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Resident account not found' USING ERRCODE = 'P0002';
    END IF;

    IF reviewer_role = 'web_admin' THEN
        IF target_role <> 'resident' THEN
            RAISE EXCEPTION 'Moderators can only review resident accounts' USING ERRCODE = '42501';
        END IF;
        IF target_status = 'verified' THEN
            RAISE EXCEPTION 'Only system administrators can revoke an already-verified resident' USING ERRCODE = '42501';
        END IF;
    ELSIF target_role NOT IN ('resident', 'web_admin') THEN
        RAISE EXCEPTION 'Resident account not found' USING ERRCODE = 'P0002';
    END IF;

    UPDATE public.user_accounts
    SET verification_status = decision,
        verification_notes = cleaned_notes,
        verified_at = CASE WHEN decision = 'verified' THEN CURRENT_TIMESTAMP ELSE NULL END,
        verified_by = reviewer_id
    WHERE user_id = target_user_id;
END;
$$;

REVOKE ALL ON FUNCTION public.review_resident_verification(bigint, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.review_resident_verification(bigint, text, text) TO authenticated;

-- =============================================================================
-- C. Admin-Only Business Performance Analytics RPC
-- =============================================================================

CREATE OR REPLACE FUNCTION public.admin_business_analytics(range_days integer DEFAULT 30)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    cutoff timestamptz := CASE
        WHEN range_days IS NULL OR range_days <= 0 THEN NULL
        ELSE CURRENT_TIMESTAMP - make_interval(days => range_days)
    END;
    v_revenue jsonb;
    v_funnel jsonb;
    v_marketplace jsonb;
    v_risk jsonb;
    v_moderators jsonb;
BEGIN
    IF NOT public.is_active_hulam_administrator() THEN
        RAISE EXCEPTION 'System administrator access required' USING ERRCODE = '42501';
    END IF;

    -- 1. Revenue & Trend
    WITH trend_rows AS (
        SELECT
            (et.paid_at AT TIME ZONE 'Asia/Manila')::date AS bucket_date,
            coalesce(sum(et.service_fee), 0)::numeric(12, 2) AS service_fees,
            coalesce(sum(coalesce(et.agreed_rental_fee, 0)), 0)::numeric(12, 2) AS rental_gmv,
            count(*)::bigint AS booking_count
        FROM public.equipment_transactions et
        WHERE et.payment_status = 'paid'
          AND et.paid_at IS NOT NULL
          AND (cutoff IS NULL OR et.paid_at >= cutoff)
        GROUP BY 1
        ORDER BY 1 ASC
    )
    SELECT jsonb_build_object(
        'collected_service_fees', coalesce((
            SELECT sum(et.service_fee)
            FROM public.equipment_transactions et
            WHERE et.payment_status = 'paid'
              AND (cutoff IS NULL OR coalesce(et.paid_at, CURRENT_TIMESTAMP) >= cutoff)
        ), 0),
        'pending_service_fees', coalesce((
            SELECT sum(et.service_fee)
            FROM public.equipment_transactions et
            WHERE et.payment_status IN ('unpaid', 'pending')
              AND et.transaction_status <> 'returned'
        ), 0),
        'paid_rental_gmv', coalesce((
            SELECT sum(coalesce(et.agreed_rental_fee, 0))
            FROM public.equipment_transactions et
            WHERE et.payment_status = 'paid'
              AND (cutoff IS NULL OR coalesce(et.paid_at, CURRENT_TIMESTAMP) >= cutoff)
        ), 0),
        'active_deposits_held', coalesce((
            SELECT sum(coalesce(et.deposit_amount, 0))
            FROM public.equipment_transactions et
            WHERE et.payment_status = 'paid'
              AND et.transaction_status IN ('awaiting_release', 'released')
        ), 0),
        'total_deposits_settled', coalesce((
            SELECT sum(coalesce(et.deposit_amount, 0))
            FROM public.equipment_transactions et
            WHERE et.payment_status = 'paid'
              AND (cutoff IS NULL OR coalesce(et.paid_at, CURRENT_TIMESTAMP) >= cutoff)
        ), 0),
        'paid_transaction_count', coalesce((
            SELECT count(*)
            FROM public.equipment_transactions et
            WHERE et.payment_status = 'paid'
              AND (cutoff IS NULL OR coalesce(et.paid_at, CURRENT_TIMESTAMP) >= cutoff)
        ), 0),
        'trend', coalesce((
            SELECT jsonb_agg(jsonb_build_object(
                'bucket_date', to_char(tr.bucket_date, 'YYYY-MM-DD'),
                'service_fees', tr.service_fees,
                'rental_gmv', tr.rental_gmv,
                'booking_count', tr.booking_count
            ) ORDER BY tr.bucket_date ASC)
            FROM trend_rows tr
        ), '[]'::jsonb)
    )
    INTO v_revenue;

    -- 2. Resident Funnel (live snapshots)
    SELECT jsonb_build_object(
        'total_residents', count(*) FILTER (WHERE ua.account_role = 'resident'),
        'id_pending', count(*) FILTER (WHERE ua.account_role = 'resident' AND ua.verification_status = 'pending'),
        'id_verified', count(*) FILTER (WHERE ua.account_role = 'resident' AND ua.verification_status = 'verified'),
        'id_rejected', count(*) FILTER (WHERE ua.account_role = 'resident' AND ua.verification_status = 'rejected'),
        'active_owners', (
            SELECT count(DISTINCT el.owner_id)
            FROM public.equipment_listings el
            JOIN public.user_accounts u ON u.user_id = el.owner_id
            WHERE u.account_role = 'resident'
        ),
        'active_borrowers', (
            SELECT count(DISTINCT er.requester_id)
            FROM public.equipment_requests er
            JOIN public.user_accounts u ON u.user_id = er.requester_id
            WHERE u.account_role = 'resident'
        )
    )
    INTO v_funnel
    FROM public.user_accounts ua;

    -- 3. Marketplace Supply, Demand, Categories & Top Owners
    WITH latest_reviews AS (
        SELECT DISTINCT ON (lr.listing_id)
            lr.listing_id,
            lr.review_outcome
        FROM public.listing_reviews lr
        ORDER BY lr.listing_id, lr.reviewed_at DESC, lr.review_id DESC
    ),
    cat_stats AS (
        SELECT
            ec.category_id,
            ec.category_name,
            count(DISTINCT el.listing_id)::bigint AS listing_count,
            count(DISTINCT er.request_id) FILTER (
                WHERE cutoff IS NULL OR er.submitted_at >= cutoff
            )::bigint AS request_count,
            coalesce(sum(et.agreed_rental_fee) FILTER (
                WHERE et.payment_status = 'paid'
                  AND (cutoff IS NULL OR coalesce(et.paid_at, CURRENT_TIMESTAMP) >= cutoff)
            ), 0)::numeric(12, 2) AS rental_gmv
        FROM public.equipment_categories ec
        LEFT JOIN public.equipment_listings el ON el.category_id = ec.category_id
        LEFT JOIN public.equipment_requests er ON er.listing_id = el.listing_id
        LEFT JOIN public.equipment_transactions et ON et.request_id = er.request_id
        GROUP BY ec.category_id, ec.category_name
        ORDER BY request_count DESC, listing_count DESC, ec.category_name ASC
    ),
    owner_stats AS (
        SELECT
            ua.user_id,
            ua.full_name,
            count(DISTINCT el.listing_id)::bigint AS listing_count,
            count(DISTINCT et.transaction_id) FILTER (
                WHERE et.transaction_status = 'returned'
                  AND (cutoff IS NULL OR coalesce(et.returned_at, CURRENT_TIMESTAMP) >= cutoff)
            )::bigint AS completed_count,
            coalesce(sum(et.agreed_rental_fee) FILTER (
                WHERE et.payment_status = 'paid'
                  AND (cutoff IS NULL OR coalesce(et.paid_at, CURRENT_TIMESTAMP) >= cutoff)
            ), 0)::numeric(12, 2) AS rental_gmv
        FROM public.user_accounts ua
        JOIN public.equipment_listings el ON el.owner_id = ua.user_id
        LEFT JOIN public.equipment_requests er ON er.listing_id = el.listing_id
        LEFT JOIN public.equipment_transactions et ON et.request_id = er.request_id
        GROUP BY ua.user_id, ua.full_name
        ORDER BY rental_gmv DESC, completed_count DESC, listing_count DESC
        LIMIT 10
    )
    SELECT jsonb_build_object(
        'listings_total', (SELECT count(*) FROM public.equipment_listings),
        'listings_pending', (
            SELECT count(*)
            FROM public.equipment_listings el
            LEFT JOIN latest_reviews lr ON lr.listing_id = el.listing_id
            WHERE lr.review_outcome IS NULL
        ),
        'listings_approved', (
            SELECT count(*)
            FROM public.equipment_listings el
            JOIN latest_reviews lr ON lr.listing_id = el.listing_id
            WHERE lr.review_outcome = 'approved'
        ),
        'listings_rejected', (
            SELECT count(*)
            FROM public.equipment_listings el
            JOIN latest_reviews lr ON lr.listing_id = el.listing_id
            WHERE lr.review_outcome = 'rejected'
        ),
        'borrow_requests', (
            SELECT count(*) FROM public.equipment_requests er
            WHERE er.request_type = 'borrow' AND (cutoff IS NULL OR er.submitted_at >= cutoff)
        ),
        'rent_requests', (
            SELECT count(*) FROM public.equipment_requests er
            WHERE er.request_type = 'rent' AND (cutoff IS NULL OR er.submitted_at >= cutoff)
        ),
        'requests_approved', (
            SELECT count(*) FROM public.equipment_requests er
            WHERE er.request_status = 'approved' AND (cutoff IS NULL OR er.submitted_at >= cutoff)
        ),
        'requests_declined', (
            SELECT count(*) FROM public.equipment_requests er
            WHERE er.request_status = 'declined' AND (cutoff IS NULL OR er.submitted_at >= cutoff)
        ),
        'requests_cancelled', (
            SELECT count(*) FROM public.equipment_requests er
            WHERE er.request_status = 'cancelled' AND (cutoff IS NULL OR er.submitted_at >= cutoff)
        ),
        'requests_pending', (
            SELECT count(*) FROM public.equipment_requests er
            WHERE er.request_status = 'pending' AND (cutoff IS NULL OR er.submitted_at >= cutoff)
        ),
        'by_category', coalesce((
            SELECT jsonb_agg(jsonb_build_object(
                'category_id', cs.category_id,
                'category_name', cs.category_name,
                'listing_count', cs.listing_count,
                'request_count', cs.request_count,
                'rental_gmv', cs.rental_gmv
            ))
            FROM cat_stats cs
        ), '[]'::jsonb),
        'top_owners', coalesce((
            SELECT jsonb_agg(jsonb_build_object(
                'user_id', os.user_id,
                'full_name', os.full_name,
                'listing_count', os.listing_count,
                'completed_count', os.completed_count,
                'rental_gmv', os.rental_gmv
            ))
            FROM owner_stats os
        ), '[]'::jsonb)
    )
    INTO v_marketplace;

    -- 4. Risk & Trust
    SELECT jsonb_build_object(
        'released_count', (
            SELECT count(*) FROM public.equipment_transactions et
            WHERE et.transaction_status = 'released'
        ),
        'overdue_count', (
            SELECT count(*) FROM public.equipment_transactions et
            WHERE et.transaction_status = 'released'
              AND et.return_due_at < CURRENT_TIMESTAMP
        ),
        'unpaid_awaiting_release', (
            SELECT count(*) FROM public.equipment_transactions et
            WHERE et.transaction_status = 'awaiting_release'
              AND et.payment_status <> 'paid'
        ),
        'returned_count', (
            SELECT count(*) FROM public.equipment_transactions et
            WHERE et.transaction_status = 'returned'
              AND (cutoff IS NULL OR coalesce(et.returned_at, CURRENT_TIMESTAMP) >= cutoff)
        ),
        'avg_borrower_rating', coalesce((
            SELECT round(avg(br.rating)::numeric, 2) FROM public.borrower_ratings br
        ), 0),
        'total_ratings', (
            SELECT count(*) FROM public.borrower_ratings
        )
    )
    INTO v_risk;

    -- 5. Moderator & Admin Review Performance
    WITH first_reviews AS (
        SELECT DISTINCT ON (lr.listing_id)
            lr.listing_id,
            lr.administrator_id,
            lr.reviewed_at,
            GREATEST(0, extract(epoch FROM (lr.reviewed_at - el.posted_at)) / 3600.0) AS review_hours
        FROM public.listing_reviews lr
        JOIN public.equipment_listings el ON el.listing_id = lr.listing_id
        ORDER BY lr.listing_id, lr.reviewed_at ASC, lr.review_id ASC
    ),
    staff_rows AS (
        SELECT
            ua.user_id,
            ua.full_name,
            ua.account_role,
            (
                SELECT count(*) FROM public.listing_reviews lr
                WHERE lr.administrator_id = ua.user_id
                  AND lr.review_outcome = 'approved'
                  AND (cutoff IS NULL OR lr.reviewed_at >= cutoff)
            )::bigint AS listings_approved,
            (
                SELECT count(*) FROM public.listing_reviews lr
                WHERE lr.administrator_id = ua.user_id
                  AND lr.review_outcome = 'rejected'
                  AND (cutoff IS NULL OR lr.reviewed_at >= cutoff)
            )::bigint AS listings_rejected,
            (
                SELECT count(*) FROM public.user_accounts r
                WHERE r.verified_by = ua.user_id
                  AND r.verification_status = 'verified'
                  AND (cutoff IS NULL OR coalesce(r.verified_at, CURRENT_TIMESTAMP) >= cutoff)
            )::bigint AS ids_verified,
            (
                SELECT round(avg(fr.review_hours)::numeric, 1)
                FROM first_reviews fr
                WHERE fr.administrator_id = ua.user_id
                  AND (cutoff IS NULL OR fr.reviewed_at >= cutoff)
            ) AS avg_review_hours
        FROM public.user_accounts ua
        WHERE ua.account_role IN ('administrator', 'web_admin')
    )
    SELECT coalesce(jsonb_agg(jsonb_build_object(
        'user_id', sr.user_id,
        'full_name', sr.full_name,
        'account_role', sr.account_role,
        'listings_approved', sr.listings_approved,
        'listings_rejected', sr.listings_rejected,
        'ids_verified', sr.ids_verified,
        'avg_review_hours', sr.avg_review_hours
    ) ORDER BY (sr.listings_approved + sr.listings_rejected + sr.ids_verified) DESC, sr.full_name ASC), '[]'::jsonb)
    INTO v_moderators
    FROM staff_rows sr;

    RETURN jsonb_build_object(
        'range_days', range_days,
        'generated_at', CURRENT_TIMESTAMP,
        'revenue', v_revenue,
        'funnel', v_funnel,
        'marketplace', v_marketplace,
        'risk_and_trust', v_risk,
        'moderator_performance', v_moderators
    );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_business_analytics(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_business_analytics(integer) TO authenticated;

-- =============================================================================
-- D. Built-in App & Web Telemetry + System Health
-- =============================================================================

CREATE TABLE IF NOT EXISTS public.app_telemetry_events (
    event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    source text NOT NULL CHECK (source IN ('web_admin', 'web_moderator', 'mobile_flutter')),
    event_type text NOT NULL CHECK (event_type IN ('error', 'api_timing', 'page_load', 'screen_load')),
    name text NOT NULL CHECK (btrim(name) <> '' AND char_length(name) <= 120),
    duration_ms integer CHECK (duration_ms IS NULL OR (duration_ms >= 0 AND duration_ms <= 600000)),
    status_code text CHECK (status_code IS NULL OR char_length(status_code) <= 32),
    error_message text CHECK (error_message IS NULL OR char_length(error_message) <= 500),
    metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
    actor_user_id bigint REFERENCES public.user_accounts (user_id) ON DELETE SET NULL,
    created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS app_telemetry_created_idx
    ON public.app_telemetry_events (created_at DESC);

CREATE INDEX IF NOT EXISTS app_telemetry_source_type_created_idx
    ON public.app_telemetry_events (source, event_type, created_at DESC);

CREATE INDEX IF NOT EXISTS app_telemetry_actor_created_idx
    ON public.app_telemetry_events (actor_user_id, created_at DESC);

ALTER TABLE public.app_telemetry_events ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE public.app_telemetry_events FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.app_telemetry_events TO authenticated;

DROP POLICY IF EXISTS administrator_read_telemetry ON public.app_telemetry_events;
CREATE POLICY administrator_read_telemetry ON public.app_telemetry_events
    FOR SELECT TO authenticated
    USING ((SELECT public.is_active_hulam_administrator()));

CREATE OR REPLACE FUNCTION public.log_app_telemetry(
    p_source text,
    p_event_type text,
    p_name text,
    p_duration_ms integer DEFAULT NULL,
    p_status_code text DEFAULT NULL,
    p_error_message text DEFAULT NULL,
    p_metadata jsonb DEFAULT '{}'::jsonb
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    v_actor_id bigint;
    v_role text;
    v_recent_count integer;
    v_name text := left(btrim(coalesce(p_name, '')), 120);
    v_status text := nullif(left(btrim(coalesce(p_status_code, '')), 32), '');
    v_error text := nullif(left(btrim(coalesce(p_error_message, '')), 500), '');
    v_meta jsonb := CASE
        WHEN p_metadata IS NULL OR pg_column_size(p_metadata) > 2048 THEN '{}'::jsonb
        ELSE p_metadata
    END;
    v_duration integer := CASE
        WHEN p_duration_ms IS NULL THEN NULL
        WHEN p_duration_ms < 0 THEN 0
        WHEN p_duration_ms > 600000 THEN 600000
        ELSE p_duration_ms
    END;
BEGIN
    SELECT user_id, account_role
    INTO v_actor_id, v_role
    FROM public.user_accounts
    WHERE auth_user_id = (SELECT auth.uid())
      AND account_status = 'active';

    IF v_actor_id IS NULL THEN
        RAISE EXCEPTION 'Active account required for telemetry' USING ERRCODE = '42501';
    END IF;

    IF p_source NOT IN ('web_admin', 'web_moderator', 'mobile_flutter') THEN
        RAISE EXCEPTION 'Invalid telemetry source' USING ERRCODE = '22023';
    END IF;

    IF p_event_type NOT IN ('error', 'api_timing', 'page_load', 'screen_load') THEN
        RAISE EXCEPTION 'Invalid telemetry event type' USING ERRCODE = '22023';
    END IF;

    IF v_name = '' THEN
        RAISE EXCEPTION 'Telemetry event name is required' USING ERRCODE = '22023';
    END IF;

    -- Role-to-source enforcement
    IF p_source = 'web_admin' AND v_role <> 'administrator' THEN
        RAISE EXCEPTION 'Administrator role required for web_admin telemetry' USING ERRCODE = '42501';
    END IF;

    IF p_source = 'web_moderator' AND v_role NOT IN ('administrator', 'web_admin') THEN
        RAISE EXCEPTION 'Moderator or administrator role required for web_moderator telemetry' USING ERRCODE = '42501';
    END IF;

    -- DB-level flood guard: max 60 events per user per rolling minute (silent drop).
    SELECT count(*)
    INTO v_recent_count
    FROM public.app_telemetry_events
    WHERE actor_user_id = v_actor_id
      AND created_at >= CURRENT_TIMESTAMP - interval '1 minute';

    IF v_recent_count >= 60 THEN
        RETURN;
    END IF;

    INSERT INTO public.app_telemetry_events (
        source,
        event_type,
        name,
        duration_ms,
        status_code,
        error_message,
        metadata,
        actor_user_id
    )
    VALUES (
        p_source,
        p_event_type,
        v_name,
        v_duration,
        v_status,
        v_error,
        v_meta,
        v_actor_id
    );
END;
$$;

REVOKE ALL ON FUNCTION public.log_app_telemetry(text, text, text, integer, text, text, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.log_app_telemetry(text, text, text, integer, text, text, jsonb) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_system_health_summary(range_hours integer DEFAULT 24)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    safe_hours integer := GREATEST(1, LEAST(COALESCE(range_hours, 24), 720));
    cutoff timestamptz := CURRENT_TIMESTAMP - make_interval(hours => safe_hours);
    v_db_counts jsonb;
    v_by_source jsonb;
    v_paymongo jsonb;
    v_recent_errors jsonb;
BEGIN
    IF NOT public.is_active_hulam_administrator() THEN
        RAISE EXCEPTION 'System administrator access required' USING ERRCODE = '42501';
    END IF;

    SELECT jsonb_build_object(
        'user_accounts', (SELECT count(*) FROM public.user_accounts),
        'equipment_listings', (SELECT count(*) FROM public.equipment_listings),
        'equipment_requests', (SELECT count(*) FROM public.equipment_requests),
        'equipment_transactions', (SELECT count(*) FROM public.equipment_transactions),
        'payment_events', (SELECT count(*) FROM public.payment_events),
        'app_telemetry_events', (SELECT count(*) FROM public.app_telemetry_events)
    )
    INTO v_db_counts;

    WITH source_stats AS (
        SELECT
            s.source,
            count(*) FILTER (WHERE e.event_type = 'error')::bigint AS error_count,
            count(*) FILTER (WHERE e.duration_ms IS NOT NULL)::bigint AS timing_count,
            round((percentile_cont(0.5) WITHIN GROUP (ORDER BY e.duration_ms)
                FILTER (WHERE e.duration_ms IS NOT NULL))::numeric, 0) AS p50_ms,
            round((percentile_cont(0.95) WITHIN GROUP (ORDER BY e.duration_ms)
                FILTER (WHERE e.duration_ms IS NOT NULL))::numeric, 0) AS p95_ms
        FROM (VALUES ('mobile_flutter'), ('web_admin'), ('web_moderator')) AS s(source)
        LEFT JOIN public.app_telemetry_events e
            ON e.source = s.source AND e.created_at >= cutoff
        GROUP BY s.source
        ORDER BY s.source
    )
    SELECT coalesce(jsonb_agg(jsonb_build_object(
        'source', ss.source,
        'error_count', ss.error_count,
        'timing_count', ss.timing_count,
        'p50_ms', ss.p50_ms,
        'p95_ms', ss.p95_ms
    )), '[]'::jsonb)
    INTO v_by_source
    FROM source_stats ss;

    SELECT jsonb_build_object(
        'total_events', count(*) FILTER (WHERE pe.created_at >= cutoff),
        'paid_events', count(*) FILTER (WHERE pe.created_at >= cutoff AND pe.status IN ('paid', 'succeeded')),
        'failed_events', count(*) FILTER (WHERE pe.created_at >= cutoff AND pe.status IN ('failed', 'expired', 'error')),
        'latest_event_at', max(pe.created_at)
    )
    INTO v_paymongo
    FROM public.payment_events pe;

    SELECT coalesce(jsonb_agg(jsonb_build_object(
        'event_id', re.event_id,
        'source', re.source,
        'name', re.name,
        'status_code', re.status_code,
        'error_message', re.error_message,
        'created_at', re.created_at
    )), '[]'::jsonb)
    INTO v_recent_errors
    FROM (
        SELECT event_id, source, name, status_code, error_message, created_at
        FROM public.app_telemetry_events
        WHERE event_type = 'error'
          AND created_at >= cutoff
        ORDER BY created_at DESC, event_id DESC
        LIMIT 50
    ) re;

    RETURN jsonb_build_object(
        'range_hours', safe_hours,
        'generated_at', CURRENT_TIMESTAMP,
        'db_counts', v_db_counts,
        'telemetry_by_source', v_by_source,
        'paymongo_health', v_paymongo,
        'recent_errors', v_recent_errors
    );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_system_health_summary(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_system_health_summary(integer) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_prune_telemetry(keep_days integer DEFAULT 30)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    safe_days integer := GREATEST(1, COALESCE(keep_days, 30));
    deleted_count bigint;
BEGIN
    IF NOT public.is_active_hulam_administrator() THEN
        RAISE EXCEPTION 'System administrator access required' USING ERRCODE = '42501';
    END IF;

    DELETE FROM public.app_telemetry_events
    WHERE created_at < CURRENT_TIMESTAMP - make_interval(days => safe_days);

    GET DIAGNOSTICS deleted_count = ROW_COUNT;
    RETURN deleted_count;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_prune_telemetry(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_prune_telemetry(integer) TO authenticated;

COMMIT;
