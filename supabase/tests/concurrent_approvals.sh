#!/usr/bin/env bash
# Run against a disposable database after applying the HULAM migrations.
set -euo pipefail
connection=()
if [[ -n ${DATABASE_URL:-} ]]; then
  connection=("$DATABASE_URL")
fi

psql ${connection[@]+"${connection[@]}"} -X -q -v ON_ERROR_STOP=1 <<'SQL'
INSERT INTO user_accounts (full_name, email)
VALUES ('Concurrency owner', 'concurrency-owner@example.invalid'),
       ('Concurrency borrower', 'concurrency-borrower@example.invalid');

INSERT INTO equipment_listings (owner_id, item_name, description, offer_type)
SELECT user_id, 'Concurrency drill', 'Isolated test fixture', 'borrow'
FROM user_accounts WHERE email = 'concurrency-owner@example.invalid';

INSERT INTO equipment_requests (
    listing_id, requester_id, request_type, requested_start_date, requested_end_date
)
SELECT listing_id, user_id, 'borrow', start_date, start_date + 1
FROM equipment_listings CROSS JOIN user_accounts
CROSS JOIN (VALUES (DATE '2030-01-05'), (DATE '2030-01-06')) AS dates(start_date)
WHERE item_name = 'Concurrency drill' AND email = 'concurrency-borrower@example.invalid';
SQL

approve() {
  psql ${connection[@]+"${connection[@]}"} -X -q -v ON_ERROR_STOP=1 -v start_date="$1" <<'SQL'
\set VERBOSITY verbose
UPDATE equipment_requests AS request
SET request_status = 'approved', decided_at = statement_timestamp()
FROM equipment_listings AS listing
WHERE request.listing_id = listing.listing_id
  AND listing.item_name = 'Concurrency drill'
  AND request.requested_start_date = :'start_date'::date;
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
