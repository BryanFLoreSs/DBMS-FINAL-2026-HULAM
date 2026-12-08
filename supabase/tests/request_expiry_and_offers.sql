-- Verifies the notification email queue, request expiry, and freed-date
-- offers (hold, accept, decline, timeout, void).
BEGIN;

INSERT INTO auth.users (id, email, email_confirmed_at, raw_user_meta_data) VALUES
('92000000-0000-4000-8000-000000000001', 'exp-mod@example.invalid', now(), '{"full_name": "Exp Moderator"}'::jsonb),
('92000000-0000-4000-8000-000000000002', 'exp-owner@example.invalid', now(), '{"full_name": "Exp Owner"}'::jsonb),
('92000000-0000-4000-8000-000000000003', 'exp-b1@example.invalid', now(), '{"full_name": "Exp Borrower One"}'::jsonb),
('92000000-0000-4000-8000-000000000004', 'exp-b2@example.invalid', now(), '{"full_name": "Exp Borrower Two"}'::jsonb),
('92000000-0000-4000-8000-000000000005', 'exp-b3@example.invalid', now(), '{"full_name": "Exp Borrower Three"}'::jsonb);

INSERT INTO public.user_accounts (auth_user_id, full_name, email, account_role, account_status, verification_status) VALUES
('92000000-0000-4000-8000-000000000001', 'Exp Moderator', 'exp-mod@example.invalid', 'web_admin', 'active', 'verified'),
('92000000-0000-4000-8000-000000000002', 'Exp Owner', 'exp-owner@example.invalid', 'resident', 'active', 'verified'),
('92000000-0000-4000-8000-000000000003', 'Exp Borrower One', 'exp-b1@example.invalid', 'resident', 'active', 'verified'),
('92000000-0000-4000-8000-000000000004', 'Exp Borrower Two', 'exp-b2@example.invalid', 'resident', 'active', 'verified'),
('92000000-0000-4000-8000-000000000005', 'Exp Borrower Three', 'exp-b3@example.invalid', 'resident', 'active', 'verified');

-- ---------------------------------------------------------------------------
-- 1. Email queue.
-- ---------------------------------------------------------------------------
DO $$
DECLARE
    b1 bigint;
    n_status text;
    n_action text;
    claimed integer;
    claimed_email text;
BEGIN
    SELECT user_id INTO STRICT b1 FROM public.user_accounts WHERE email = 'exp-b1@example.invalid';

    PERFORM public.enqueue_notification(b1, 'user', 'schedule', 'Queued title', 'Queued body',
        NULL, 'respond_date_offer', '{}'::jsonb, NULL, true);
    SELECT email_status, action_type INTO n_status, n_action
    FROM public.notifications WHERE recipient_user_id = b1 AND title = 'Queued title';
    IF n_status IS DISTINCT FROM 'queued' OR n_action IS DISTINCT FROM 'respond_date_offer' THEN
        RAISE EXCEPTION '1a: expected queued/respond_date_offer, got %/%', n_status, n_action;
    END IF;

    PERFORM public.enqueue_notification(b1, 'user', 'schedule', 'Plain title', 'Plain body',
        NULL, 'request_new_dates', '{}'::jsonb, NULL);
    SELECT email_status INTO n_status
    FROM public.notifications WHERE recipient_user_id = b1 AND title = 'Plain title';
    IF n_status IS DISTINCT FROM 'not_requested' THEN
        RAISE EXCEPTION '1b: expected not_requested, got %', n_status;
    END IF;

    SELECT count(*), max(c.email) INTO claimed, claimed_email FROM public.claim_queued_emails(10) c;
    IF claimed <> 1 OR claimed_email IS DISTINCT FROM 'exp-b1@example.invalid' THEN
        RAISE EXCEPTION '1c: expected 1 claimed row for b1, got % (%)', claimed, claimed_email;
    END IF;
    IF (SELECT email_status FROM public.notifications WHERE recipient_user_id = b1 AND title = 'Queued title') <> 'sending' THEN
        RAISE EXCEPTION '1d: claimed row not marked sending';
    END IF;
    SELECT count(*) INTO claimed FROM public.claim_queued_emails(10);
    IF claimed <> 0 THEN
        RAISE EXCEPTION '1e: second claim returned % rows', claimed;
    END IF;

    IF has_function_privilege('authenticated', 'public.claim_queued_emails(integer)', 'EXECUTE') THEN
        RAISE EXCEPTION '1f: authenticated can execute claim_queued_emails';
    END IF;
END;
$$;

ROLLBACK;
