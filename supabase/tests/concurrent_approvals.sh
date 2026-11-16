#!/usr/bin/env bash
# Run against a disposable database after applying the HULAM migrations.
set -euo pipefail
connection=()
if [[ -n ${DATABASE_URL:-} ]]; then
  connection=("$DATABASE_URL")
fi

psql ${connection[@]+"${connection[@]}"} -X -q -v ON_ERROR_STOP=1 <<'SQL'
INSERT INTO auth.users (id, email) VALUES
    ('20000000-0000-4000-8000-000000000001', 'concurrency-owner@example.invalid'),
    ('20000000-0000-4000-8000-000000000002', 'concurrency-borrower@example.invalid');
INSERT INTO user_accounts (auth_user_id, full_name, email)
SELECT id, email, email FROM auth.users WHERE email LIKE 'concurrency-%@example.invalid';

INSERT INTO equipment_listings (owner_id, item_name, description, offer_type)
SELECT user_id, 'Concurrency drill', 'Isolated test fixture', 'borrow'
FROM user_accounts WHERE email = 'concurrency-owner@example.invalid';

INSERT INTO equipment_requests (
    listing_id, requester_id, request_type, requested_start_date, requested_end_date
)
SELECT listing_id, user_id, 'borrow', start_date, start_date + 1
FROM equipment_listings CROSS JOIN user_accounts
CROSS JOIN (VALUES (DATE '2030-01-05'), (DATE '2030-01-06'), (DATE '2030-01-10')) AS dates(start_date)
WHERE item_name = 'Concurrency drill' AND email = 'concurrency-borrower@example.invalid';

INSERT INTO equipment_availability (listing_id, blocked_start_date, blocked_end_date)
SELECT listing_id, DATE '2030-01-11', DATE '2030-01-11'
FROM equipment_listings WHERE item_name = 'Concurrency drill';

SELECT set_config('hulam.blocked_request_id', request_id::text, false)
FROM equipment_requests JOIN equipment_listings USING (listing_id)
WHERE item_name = 'Concurrency drill' AND requested_start_date = DATE '2030-01-10';

SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000002', false);
DO $$
BEGIN
    BEGIN
        PERFORM public.approve_equipment_request(current_setting('hulam.blocked_request_id')::bigint);
        RAISE EXCEPTION 'Unauthorized borrower could approve';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
END;
$$;
SELECT set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000001', false);
DO $$
BEGIN
    BEGIN
        PERFORM public.approve_equipment_request(current_setting('hulam.blocked_request_id')::bigint);
        RAISE EXCEPTION 'A block on the end date did not prevent approval';
    EXCEPTION WHEN exclusion_violation THEN NULL;
    END;
END;
$$;
SQL

approve() {
  psql ${connection[@]+"${connection[@]}"} -X -q -v ON_ERROR_STOP=1 -v start_date="$1" <<'SQL'
\set VERBOSITY verbose
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000001', false);
SELECT public.approve_equipment_request(request_id)
FROM equipment_requests JOIN equipment_listings USING (listing_id)
WHERE item_name = 'Concurrency drill' AND requested_start_date = :'start_date'::date;
SQL
}

scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

approve 2030-01-05 >"$scratch/first" 2>&1 &
first_pid=$!
approve 2030-01-06 >"$scratch/second" 2>&1 &
second_pid=$!
first=0
second=0
wait "$first_pid" || first=$?
wait "$second_pid" || second=$?

if (( first == 0 && second != 0 )); then
  failed="$scratch/second"
elif (( second == 0 && first != 0 )); then
  failed="$scratch/first"
else
  cat "$scratch/first" "$scratch/second" >&2
  echo 'Expected exactly one approval to succeed' >&2
  exit 1
fi

grep -Eq '23P01.*approved_reservations_do_not_overlap' "$failed" || {
  cat "$failed" >&2
  exit 1
}

approved=$(psql ${connection[@]+"${connection[@]}"} -X -At -v ON_ERROR_STOP=1 -c "
SELECT count(*) FROM equipment_requests AS request
JOIN equipment_listings AS listing USING (listing_id)
WHERE listing.item_name = 'Concurrency drill'
  AND request.request_status = 'approved';
")
test "$approved" = 1
echo 'Exactly one overlapping approval committed.'
