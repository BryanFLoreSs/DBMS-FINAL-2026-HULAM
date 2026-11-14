-- Run after the schema migrations with psql -v ON_ERROR_STOP=1.
-- All fixtures roll back, including when the script is repeated.
BEGIN;

DO $$
DECLARE
    owner_id bigint;
    borrower_id bigint;
    admin_id bigint;
    tool_id bigint;
    approved_request_id bigint;
BEGIN
    INSERT INTO user_accounts (full_name, email)
    VALUES ('Sample Owner', 'owner@example.invalid') RETURNING user_id INTO owner_id;
    INSERT INTO user_accounts (full_name, email)
    VALUES ('Sample Borrower', 'borrower@example.invalid') RETURNING user_id INTO borrower_id;
    INSERT INTO user_accounts (full_name, email, account_role)
    VALUES ('Sample Admin', 'admin@example.invalid', 'administrator')
    RETURNING user_id INTO admin_id;

    INSERT INTO equipment_listings (owner_id, item_name, description, offer_type)
    VALUES (owner_id, 'Drill', 'Sample listing', 'borrow') RETURNING listing_id INTO tool_id;

    INSERT INTO listing_reviews (listing_id, administrator_id, review_outcome)
    VALUES (tool_id, admin_id, 'approved');

    INSERT INTO equipment_availability (listing_id, blocked_start_date, blocked_end_date)
    VALUES (tool_id, DATE '2030-01-10', DATE '2030-01-11');

    INSERT INTO equipment_requests
        (listing_id, requester_id, request_type, requested_start_date, requested_end_date)
    VALUES (tool_id, borrower_id, 'borrow', DATE '2030-01-05', DATE '2030-01-06')
    RETURNING request_id INTO approved_request_id;

    UPDATE equipment_requests SET request_status = 'approved', decided_at = CURRENT_TIMESTAMP
    WHERE request_id = approved_request_id;

    INSERT INTO equipment_transactions (request_id, request_type, return_due_at)
    VALUES (approved_request_id, 'borrow', TIMESTAMPTZ '2030-01-06 17:00+08');

    BEGIN
        INSERT INTO equipment_requests (
            listing_id, requester_id, request_type, requested_start_date,
            requested_end_date, request_status, decided_at
        ) VALUES (
            tool_id, borrower_id, 'borrow', DATE '2030-01-06',
            DATE '2030-01-07', 'approved', CURRENT_TIMESTAMP
        );
        RAISE EXCEPTION 'Expected a shared boundary day to conflict';
    EXCEPTION WHEN exclusion_violation THEN
        NULL;
    END;

    BEGIN
        INSERT INTO equipment_requests (
            listing_id, requester_id, request_type, requested_start_date,
            requested_end_date, request_status, decided_at
        ) VALUES (
            tool_id, borrower_id, 'borrow', DATE '2030-01-11',
            DATE '2030-01-11', 'approved', CURRENT_TIMESTAMP
        );
        RAISE EXCEPTION 'Expected approval on an owner block to fail';
    EXCEPTION WHEN exclusion_violation THEN
        NULL;
    END;

    BEGIN
        INSERT INTO equipment_transactions (request_id, request_type, return_due_at)
        VALUES (approved_request_id, 'borrow', TIMESTAMPTZ '2030-01-06 17:00+08');
        RAISE EXCEPTION 'Expected a duplicate transaction to fail';
    EXCEPTION WHEN unique_violation THEN
        NULL;
    END;

    IF has_table_privilege('anon', 'public.equipment_requests', 'SELECT')
        OR has_table_privilege('authenticated', 'public.equipment_requests', 'UPDATE') THEN
        RAISE EXCEPTION 'Unexpected client access before application policies';
    END IF;
END;
$$;

ROLLBACK;
