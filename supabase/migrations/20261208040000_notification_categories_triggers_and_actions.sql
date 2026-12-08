-- Expand in-app notifications with categories (listings, bookings, schedule,
-- messages, promotions), actionable payloads, unread counter RPC, and
-- automatic database triggers for key HULAM lifecycle events.

BEGIN;

-- 1. Expand notifications.category and add action_type / action_payload.
DO $$
DECLARE
    constraint_name text;
BEGIN
    SELECT c.conname INTO constraint_name
    FROM pg_constraint AS c
    JOIN pg_class AS t ON t.oid = c.conrelid
    JOIN pg_namespace AS n ON n.oid = t.relnamespace
    WHERE n.nspname = 'public'
      AND t.relname = 'notifications'
      AND c.contype = 'c'
      AND pg_get_constraintdef(c.oid) ILIKE '%category%';

    IF constraint_name IS NOT NULL THEN
        EXECUTE format('ALTER TABLE public.notifications DROP CONSTRAINT %I', constraint_name);
    END IF;
END $$;

ALTER TABLE public.notifications
    ADD CONSTRAINT notifications_category_check
    CHECK (
        category IN (
            'id_verification',
            'listing_review',
            'booking_request',
            'schedule',
            'message',
            'promotion',
            'overdue_alert',
            'payment',
            'announcement',
            'system'
        )
    );

ALTER TABLE public.notifications
    ADD COLUMN IF NOT EXISTS action_type text
        CHECK (
            action_type IS NULL
            OR action_type IN (
                'auto_arrange_dates',
                'open_schedule',
                'open_chat',
                'open_listing',
                'open_requests',
                'open_inbox',
                'open_profile',
                'open_explore',
                'open_verification'
            )
        ),
    ADD COLUMN IF NOT EXISTS action_payload jsonb NOT NULL DEFAULT '{}'::jsonb
        CHECK (jsonb_typeof(action_payload) = 'object');

-- 2. Update get_my_notifications to include action_type and action_payload.
DROP FUNCTION IF EXISTS public.get_my_notifications(integer);
CREATE FUNCTION public.get_my_notifications(limit_count integer DEFAULT 30)
RETURNS TABLE (
    notification_id bigint,
    audience text,
    category text,
    title text,
    body text,
    action_path text,
    email_status text,
    is_read boolean,
    created_at timestamptz,
    action_type text,
    action_payload jsonb
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    v_user_id bigint;
    v_role text;
BEGIN
    SELECT ua.user_id, ua.account_role
    INTO v_user_id, v_role
    FROM public.user_accounts ua
    WHERE ua.auth_user_id = (SELECT auth.uid())
      AND ua.account_status = 'active';

    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Active account required' USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT
        n.notification_id,
        n.audience,
        n.category,
        n.title,
        n.body,
        n.action_path,
        n.email_status,
        (n.read_at IS NOT NULL OR nr.read_at IS NOT NULL) AS is_read,
        n.created_at,
        n.action_type,
        n.action_payload
    FROM public.notifications n
    LEFT JOIN public.notification_reads nr
        ON nr.notification_id = n.notification_id AND nr.user_id = v_user_id
    WHERE n.recipient_user_id = v_user_id
       OR (n.audience = 'administrators' AND v_role = 'administrator')
       OR (n.audience = 'moderators' AND v_role IN ('administrator', 'web_admin'))
       OR (n.audience = 'all_residents' AND v_role = 'resident')
    ORDER BY n.created_at DESC, n.notification_id DESC
    LIMIT GREATEST(1, LEAST(COALESCE(limit_count, 30), 100));
END;
$$;

REVOKE ALL ON FUNCTION public.get_my_notifications(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_my_notifications(integer) TO authenticated;

-- 3. Unread notification count RPC for badge indicators.
CREATE OR REPLACE FUNCTION public.get_my_unread_notification_count()
RETURNS integer
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    v_user_id bigint;
    v_role text;
    v_count integer;
BEGIN
    SELECT ua.user_id, ua.account_role
    INTO v_user_id, v_role
    FROM public.user_accounts ua
    WHERE ua.auth_user_id = (SELECT auth.uid())
      AND ua.account_status = 'active';

    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Active account required' USING ERRCODE = '42501';
    END IF;

    SELECT count(*)::integer
    INTO v_count
    FROM public.notifications n
    LEFT JOIN public.notification_reads nr
        ON nr.notification_id = n.notification_id AND nr.user_id = v_user_id
    WHERE (
        n.recipient_user_id = v_user_id
        OR (n.audience = 'administrators' AND v_role = 'administrator')
        OR (n.audience = 'moderators' AND v_role IN ('administrator', 'web_admin'))
        OR (n.audience = 'all_residents' AND v_role = 'resident')
    )
      AND n.read_at IS NULL
      AND nr.read_at IS NULL;

    RETURN coalesce(v_count, 0);
END;
$$;

REVOKE ALL ON FUNCTION public.get_my_unread_notification_count() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_my_unread_notification_count() TO authenticated;

-- 4. Internal notification helper (not directly callable by clients).
CREATE OR REPLACE FUNCTION public.enqueue_notification(
    p_recipient_user_id bigint,
    p_audience text,
    p_category text,
    p_title text,
    p_body text,
    p_action_path text DEFAULT NULL,
    p_action_type text DEFAULT NULL,
    p_action_payload jsonb DEFAULT '{}'::jsonb,
    p_created_by bigint DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    v_title text := left(btrim(coalesce(p_title, '')), 140);
    v_body text := left(btrim(coalesce(p_body, '')), 2000);
    v_path text := NULLIF(left(btrim(coalesce(p_action_path, '')), 160), '');
BEGIN
    IF v_title = '' OR v_body = '' THEN
        RETURN;
    END IF;

    IF p_audience = 'user' AND p_recipient_user_id IS NULL THEN
        RETURN;
    END IF;

    INSERT INTO public.notifications (
        recipient_user_id,
        audience,
        category,
        title,
        body,
        action_path,
        action_type,
        action_payload,
        created_by
    )
    VALUES (
        CASE WHEN p_audience = 'user' THEN p_recipient_user_id ELSE NULL END,
        p_audience,
        p_category,
        v_title,
        v_body,
        v_path,
        p_action_type,
        coalesce(p_action_payload, '{}'::jsonb),
        p_created_by
    );
END;
$$;

REVOKE ALL ON FUNCTION public.enqueue_notification(bigint, text, text, text, text, text, text, jsonb, bigint)
    FROM PUBLIC, anon, authenticated;

-- Helper for short readable date labels in trigger messages.
CREATE OR REPLACE FUNCTION public.format_hulam_date_range(p_start date, p_end date)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = pg_catalog, public, pg_temp
AS $$
    SELECT CASE
        WHEN p_start IS NULL OR p_end IS NULL THEN ''
        WHEN p_start = p_end THEN to_char(p_start, 'Mon FMDD')
        ELSE to_char(p_start, 'Mon FMDD') || ' – ' || to_char(p_end, 'Mon FMDD')
    END
$$;

REVOKE ALL ON FUNCTION public.format_hulam_date_range(date, date)
    FROM PUBLIC, anon, authenticated;

-- 5. Listing created -> notify moderators.
CREATE OR REPLACE FUNCTION public.notify_on_listing_created()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    v_owner_name text;
BEGIN
    SELECT ua.full_name INTO v_owner_name
    FROM public.user_accounts ua
    WHERE ua.user_id = NEW.owner_id;

    PERFORM public.enqueue_notification(
        NULL,
        'moderators',
        'listing_review',
        'New listing waiting for review',
        coalesce(v_owner_name, 'A resident') || ' submitted "' || NEW.item_name || '" for moderation.',
        '/moderator/listings',
        'open_listing',
        jsonb_build_object(
            'listing_id', NEW.listing_id,
            'listing_name', NEW.item_name
        ),
        NEW.owner_id
    );

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_notify_on_listing_created ON public.equipment_listings;
CREATE TRIGGER trg_notify_on_listing_created
    AFTER INSERT ON public.equipment_listings
    FOR EACH ROW
    EXECUTE FUNCTION public.notify_on_listing_created();

-- 6. Listing review outcome -> notify listing owner.
CREATE OR REPLACE FUNCTION public.notify_on_listing_review()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    v_owner_id bigint;
    v_item_name text;
    v_notes text := NULLIF(btrim(coalesce(NEW.notes, '')), '');
BEGIN
    SELECT el.owner_id, el.item_name
    INTO v_owner_id, v_item_name
    FROM public.equipment_listings el
    WHERE el.listing_id = NEW.listing_id;

    IF v_owner_id IS NULL THEN
        RETURN NEW;
    END IF;

    IF NEW.review_outcome = 'approved' THEN
        PERFORM public.enqueue_notification(
            v_owner_id,
            'user',
            'listing_review',
            'Listing approved: ' || v_item_name,
            'Your equipment listing is now live on HULAM Explore for Barangay 10 neighbors.',
            NULL,
            'open_listing',
            jsonb_build_object(
                'listing_id', NEW.listing_id,
                'listing_name', v_item_name,
                'review_outcome', 'approved'
            ),
            NEW.administrator_id
        );
    ELSE
        PERFORM public.enqueue_notification(
            v_owner_id,
            'user',
            'listing_review',
            'Listing needs updates: ' || v_item_name,
            CASE
                WHEN v_notes IS NOT NULL THEN 'Moderator note: ' || v_notes
                ELSE 'Your listing was not approved yet. Open My listings to review and update it.'
            END,
            NULL,
            'open_listing',
            jsonb_build_object(
                'listing_id', NEW.listing_id,
                'listing_name', v_item_name,
                'review_outcome', 'rejected'
            ),
            NEW.administrator_id
        );
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_notify_on_listing_review ON public.listing_reviews;
CREATE TRIGGER trg_notify_on_listing_review
    AFTER INSERT ON public.listing_reviews
    FOR EACH ROW
    EXECUTE FUNCTION public.notify_on_listing_review();

-- 7. Booking requests (insert & update) -> notify owner/requester + schedule conflicts & arranged dates.
CREATE OR REPLACE FUNCTION public.notify_on_equipment_request_insert()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    v_owner_id bigint;
    v_item_name text;
    v_requester_name text;
    v_overlap_count integer := 0;
    v_pending_count integer := 0;
    v_date_label text;
BEGIN
    SELECT el.owner_id, el.item_name
    INTO v_owner_id, v_item_name
    FROM public.equipment_listings el
    WHERE el.listing_id = NEW.listing_id;

    IF v_owner_id IS NULL THEN
        RETURN NEW;
    END IF;

    SELECT ua.full_name INTO v_requester_name
    FROM public.user_accounts ua
    WHERE ua.user_id = NEW.requester_id;

    v_requester_name := coalesce(v_requester_name, 'A neighbor');
    v_date_label := public.format_hulam_date_range(NEW.requested_start_date, NEW.requested_end_date);

    SELECT count(*)::integer
    INTO v_overlap_count
    FROM public.equipment_requests er
    WHERE er.listing_id = NEW.listing_id
      AND er.request_id <> NEW.request_id
      AND er.request_status IN ('pending', 'approved')
      AND daterange(er.requested_start_date, er.requested_end_date, '[]')
          && daterange(NEW.requested_start_date, NEW.requested_end_date, '[]');

    SELECT count(*)::integer
    INTO v_pending_count
    FROM public.equipment_requests er
    WHERE er.listing_id = NEW.listing_id
      AND er.request_status = 'pending';

    IF v_overlap_count > 0 THEN
        PERFORM public.enqueue_notification(
            v_owner_id,
            'user',
            'schedule',
            'Date conflict on ' || v_item_name,
            v_requester_name || ' requested ' || v_date_label || ', overlapping '
                || v_overlap_count || ' other request(s). Tap Auto-arrange dates to organize borrowers cleanly.',
            NULL,
            'auto_arrange_dates',
            jsonb_build_object(
                'listing_id', NEW.listing_id,
                'listing_name', v_item_name,
                'request_id', NEW.request_id,
                'overlap_count', v_overlap_count,
                'pending_count', v_pending_count
            ),
            NEW.requester_id
        );
    ELSE
        PERFORM public.enqueue_notification(
            v_owner_id,
            'user',
            'booking_request',
            'New ' || CASE WHEN NEW.request_type = 'rent' THEN 'rental' ELSE 'borrow' END || ' request: ' || v_item_name,
            v_requester_name || ' requested ' || v_date_label || '. Review in Inbox or arrange your schedule.',
            NULL,
            CASE WHEN v_pending_count >= 2 THEN 'auto_arrange_dates' ELSE 'open_inbox' END,
            jsonb_build_object(
                'listing_id', NEW.listing_id,
                'listing_name', v_item_name,
                'request_id', NEW.request_id,
                'pending_count', v_pending_count
            ),
            NEW.requester_id
        );
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_notify_on_equipment_request_insert ON public.equipment_requests;
CREATE TRIGGER trg_notify_on_equipment_request_insert
    AFTER INSERT ON public.equipment_requests
    FOR EACH ROW
    EXECUTE FUNCTION public.notify_on_equipment_request_insert();

CREATE OR REPLACE FUNCTION public.notify_on_equipment_request_update()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    v_owner_id bigint;
    v_item_name text;
    v_owner_name text;
    v_requester_name text;
    v_old_dates text;
    v_new_dates text;
BEGIN
    SELECT el.owner_id, el.item_name
    INTO v_owner_id, v_item_name
    FROM public.equipment_listings el
    WHERE el.listing_id = NEW.listing_id;

    IF v_owner_id IS NULL THEN
        RETURN NEW;
    END IF;

    SELECT ua.full_name INTO v_owner_name
    FROM public.user_accounts ua
    WHERE ua.user_id = v_owner_id;

    SELECT ua.full_name INTO v_requester_name
    FROM public.user_accounts ua
    WHERE ua.user_id = NEW.requester_id;

    v_owner_name := coalesce(v_owner_name, 'The owner');
    v_requester_name := coalesce(v_requester_name, 'The borrower');
    v_old_dates := public.format_hulam_date_range(OLD.requested_start_date, OLD.requested_end_date);
    v_new_dates := public.format_hulam_date_range(NEW.requested_start_date, NEW.requested_end_date);

    IF OLD.request_status IS DISTINCT FROM NEW.request_status THEN
        IF NEW.request_status = 'approved' THEN
            PERFORM public.enqueue_notification(
                NEW.requester_id,
                'user',
                'booking_request',
                'Request approved: ' || v_item_name,
                'Your request for ' || v_new_dates || ' was approved. Complete your refundable deposit to unlock pickup.',
                NULL,
                'open_requests',
                jsonb_build_object(
                    'request_id', NEW.request_id,
                    'listing_id', NEW.listing_id,
                    'listing_name', v_item_name
                ),
                v_owner_id
            );
        ELSIF NEW.request_status = 'declined' THEN
            PERFORM public.enqueue_notification(
                NEW.requester_id,
                'user',
                'booking_request',
                'Request declined: ' || v_item_name,
                'The owner could not approve your request for ' || v_new_dates || '. Browse other available tools in Explore.',
                NULL,
                'open_explore',
                jsonb_build_object(
                    'request_id', NEW.request_id,
                    'listing_id', NEW.listing_id,
                    'listing_name', v_item_name
                ),
                v_owner_id
            );
        ELSIF NEW.request_status = 'cancelled' THEN
            PERFORM public.enqueue_notification(
                v_owner_id,
                'user',
                'booking_request',
                'Request cancelled: ' || v_item_name,
                v_requester_name || ' cancelled their request for ' || v_new_dates || '.',
                NULL,
                'open_inbox',
                jsonb_build_object(
                    'request_id', NEW.request_id,
                    'listing_id', NEW.listing_id,
                    'listing_name', v_item_name
                ),
                NEW.requester_id
            );
        END IF;
    END IF;

    IF OLD.requested_start_date IS DISTINCT FROM NEW.requested_start_date
        OR OLD.requested_end_date IS DISTINCT FROM NEW.requested_end_date THEN
        PERFORM public.enqueue_notification(
            NEW.requester_id,
            'user',
            'schedule',
            'Dates arranged: ' || v_item_name,
            v_owner_name || ' updated your schedule from ' || v_old_dates || ' to ' || v_new_dates
                || '. Tap to view or message the owner.',
            NULL,
            'open_chat',
            jsonb_build_object(
                'request_id', NEW.request_id,
                'listing_id', NEW.listing_id,
                'listing_name', v_item_name,
                'counterpart_name', v_owner_name,
                'old_start_date', OLD.requested_start_date,
                'old_end_date', OLD.requested_end_date,
                'new_start_date', NEW.requested_start_date,
                'new_end_date', NEW.requested_end_date
            ),
            v_owner_id
        );
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_notify_on_equipment_request_update ON public.equipment_requests;
CREATE TRIGGER trg_notify_on_equipment_request_update
    AFTER UPDATE OF request_status, requested_start_date, requested_end_date ON public.equipment_requests
    FOR EACH ROW
    EXECUTE FUNCTION public.notify_on_equipment_request_update();

-- 8. Transactions, payments, early return & handovers.
CREATE OR REPLACE FUNCTION public.notify_on_equipment_transaction_update()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    v_requester_id bigint;
    v_listing_id bigint;
    v_owner_id bigint;
    v_item_name text;
    v_requester_name text;
    v_due_label text;
BEGIN
    SELECT er.requester_id, er.listing_id, el.owner_id, el.item_name
    INTO v_requester_id, v_listing_id, v_owner_id, v_item_name
    FROM public.equipment_requests er
    JOIN public.equipment_listings el ON el.listing_id = er.listing_id
    WHERE er.request_id = NEW.request_id;

    IF v_owner_id IS NULL THEN
        RETURN NEW;
    END IF;

    SELECT ua.full_name INTO v_requester_name
    FROM public.user_accounts ua
    WHERE ua.user_id = v_requester_id;

    v_requester_name := coalesce(v_requester_name, 'The borrower');

    IF OLD.payment_status IS DISTINCT FROM NEW.payment_status AND NEW.payment_status = 'paid' THEN
        PERFORM public.enqueue_notification(
            v_owner_id,
            'user',
            'payment',
            'Payment received: ' || v_item_name,
            v_requester_name || ' completed payment for ' || v_item_name || '. You can now release the item at handover.',
            NULL,
            'open_inbox',
            jsonb_build_object(
                'request_id', NEW.request_id,
                'listing_id', v_listing_id,
                'listing_name', v_item_name
            ),
            v_requester_id
        );
        PERFORM public.enqueue_notification(
            v_requester_id,
            'user',
            'payment',
            'Payment confirmed: ' || v_item_name,
            'Your payment for ' || v_item_name || ' is confirmed. Coordinate pickup in your active request pass.',
            NULL,
            'open_requests',
            jsonb_build_object(
                'request_id', NEW.request_id,
                'listing_id', v_listing_id,
                'listing_name', v_item_name
            ),
            NULL
        );
    END IF;

    IF OLD.transaction_status IS DISTINCT FROM NEW.transaction_status AND NEW.transaction_status = 'released' THEN
        v_due_label := to_char(NEW.return_due_at AT TIME ZONE 'Asia/Manila', 'Mon FMDD, YYYY');
        PERFORM public.enqueue_notification(
            v_requester_id,
            'user',
            'booking_request',
            'Item released: ' || v_item_name,
            'Handover confirmed. Please return ' || v_item_name || ' on or before ' || v_due_label || '.',
            NULL,
            'open_requests',
            jsonb_build_object(
                'request_id', NEW.request_id,
                'listing_id', v_listing_id,
                'listing_name', v_item_name
            ),
            v_owner_id
        );
    END IF;

    IF OLD.early_return_requested_at IS NULL AND NEW.early_return_requested_at IS NOT NULL THEN
        PERFORM public.enqueue_notification(
            v_owner_id,
            'user',
            'booking_request',
            'Early return requested: ' || v_item_name,
            v_requester_name || ' requested an early return for ' || v_item_name || '. Review and confirm handover in Inbox.',
            NULL,
            'open_inbox',
            jsonb_build_object(
                'request_id', NEW.request_id,
                'listing_id', v_listing_id,
                'listing_name', v_item_name
            ),
            v_requester_id
        );
    END IF;

    IF OLD.transaction_status IS DISTINCT FROM NEW.transaction_status AND NEW.transaction_status = 'returned' THEN
        PERFORM public.enqueue_notification(
            v_requester_id,
            'user',
            'booking_request',
            'Return confirmed: ' || v_item_name,
            'The owner confirmed the return of ' || v_item_name || '. Your refundable deposit and Trust Points have been updated.',
            NULL,
            'open_requests',
            jsonb_build_object(
                'request_id', NEW.request_id,
                'listing_id', v_listing_id,
                'listing_name', v_item_name
            ),
            v_owner_id
        );
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_notify_on_equipment_transaction_update ON public.equipment_transactions;
CREATE TRIGGER trg_notify_on_equipment_transaction_update
    AFTER UPDATE OF payment_status, transaction_status, early_return_requested_at ON public.equipment_transactions
    FOR EACH ROW
    EXECUTE FUNCTION public.notify_on_equipment_transaction_update();

-- 9. Booking chat messages -> notify counterpart.
CREATE OR REPLACE FUNCTION public.notify_on_booking_message()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    v_requester_id bigint;
    v_owner_id bigint;
    v_listing_id bigint;
    v_item_name text;
    v_sender_name text;
    v_recipient_id bigint;
    v_preview text;
BEGIN
    SELECT er.requester_id, el.owner_id, el.listing_id, el.item_name
    INTO v_requester_id, v_owner_id, v_listing_id, v_item_name
    FROM public.equipment_requests er
    JOIN public.equipment_listings el ON el.listing_id = er.listing_id
    WHERE er.request_id = NEW.request_id;

    IF v_owner_id IS NULL THEN
        RETURN NEW;
    END IF;

    v_recipient_id := CASE
        WHEN NEW.sender_id = v_requester_id THEN v_owner_id
        ELSE v_requester_id
    END;

    IF v_recipient_id IS NULL OR v_recipient_id = NEW.sender_id THEN
        RETURN NEW;
    END IF;

    SELECT ua.full_name INTO v_sender_name
    FROM public.user_accounts ua
    WHERE ua.user_id = NEW.sender_id;

    v_sender_name := coalesce(v_sender_name, 'Neighbor');
    v_preview := CASE
        WHEN btrim(NEW.body) LIKE '[[HULAM_ITEM:%' THEN 'Shared an equipment item card'
        ELSE left(btrim(NEW.body), 180)
    END;

    PERFORM public.enqueue_notification(
        v_recipient_id,
        'user',
        'message',
        'Message from ' || v_sender_name || ' · ' || v_item_name,
        v_preview,
        NULL,
        'open_chat',
        jsonb_build_object(
            'request_id', NEW.request_id,
            'listing_id', v_listing_id,
            'listing_name', v_item_name,
            'counterpart_name', v_sender_name
        ),
        NEW.sender_id
    );

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_notify_on_booking_message ON public.booking_messages;
CREATE TRIGGER trg_notify_on_booking_message
    AFTER INSERT ON public.booking_messages
    FOR EACH ROW
    EXECUTE FUNCTION public.notify_on_booking_message();

-- 10. Promotions: XP level-ups & account role promotions + ID pending moderator alert.
CREATE OR REPLACE FUNCTION public.notify_on_wallet_level_promotion()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
DECLARE
    v_old_level integer;
    v_new_level integer;
    v_new_title text;
    v_new_discount smallint;
    v_body text;
BEGIN
    IF NEW.xp <= OLD.xp THEN
        RETURN NEW;
    END IF;

    SELECT level INTO v_old_level FROM public.hulam_level_for_xp(OLD.xp);
    SELECT level, level_title, discount_percent
    INTO v_new_level, v_new_title, v_new_discount
    FROM public.hulam_level_for_xp(NEW.xp);

    IF v_new_level > v_old_level THEN
        v_body := CASE
            WHEN v_new_level >= 2 AND v_old_level < 2 THEN
                'Paid equipment rentals are now unlocked along with a '
                    || v_new_discount || '% community fee discount!'
            ELSE
                'You unlocked a ' || v_new_discount || '% community fee discount on HULAM.'
        END;

        PERFORM public.enqueue_notification(
            NEW.user_id,
            'user',
            'promotion',
            'Promoted to Level ' || v_new_level || ': ' || v_new_title,
            v_body,
            NULL,
            'open_profile',
            jsonb_build_object(
                'level', v_new_level,
                'level_title', v_new_title,
                'discount_percent', v_new_discount
            ),
            NULL
        );
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_notify_on_wallet_level_promotion ON public.resident_wallets;
CREATE TRIGGER trg_notify_on_wallet_level_promotion
    AFTER UPDATE OF xp ON public.resident_wallets
    FOR EACH ROW
    EXECUTE FUNCTION public.notify_on_wallet_level_promotion();

CREATE OR REPLACE FUNCTION public.notify_on_account_promotion_or_id_submission()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, pg_temp
AS $$
BEGIN
    IF OLD.account_role IS DISTINCT FROM NEW.account_role
        AND NEW.account_role IN ('web_admin', 'administrator') THEN
        PERFORM public.enqueue_notification(
            NEW.user_id,
            'user',
            'promotion',
            'Account role promoted',
            'Your HULAM account has been promoted to '
                || CASE
                    WHEN NEW.account_role = 'administrator' THEN 'System Administrator'
                    ELSE 'Operations Moderator'
                END || '.',
            NULL,
            'open_profile',
            jsonb_build_object('account_role', NEW.account_role),
            NULL
        );
    END IF;

    IF OLD.verification_status IS DISTINCT FROM NEW.verification_status
        AND NEW.verification_status = 'pending' THEN
        PERFORM public.enqueue_notification(
            NULL,
            'moderators',
            'id_verification',
            'Barangay ID awaiting review',
            NEW.full_name || ' submitted a Barangay 10 ID for verification.',
            '/moderator/ids',
            'open_verification',
            jsonb_build_object('user_id', NEW.user_id),
            NEW.user_id
        );
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_notify_on_account_promotion_or_id_submission ON public.user_accounts;
CREATE TRIGGER trg_notify_on_account_promotion_or_id_submission
    AFTER UPDATE OF account_role, verification_status ON public.user_accounts
    FOR EACH ROW
    EXECUTE FUNCTION public.notify_on_account_promotion_or_id_submission();

COMMIT;
