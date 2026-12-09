#!/usr/bin/env bash
# Run as the database owner against a fresh disposable PostgreSQL instance.
set -euo pipefail
cd "$(dirname "$0")/.."

psql -X -v ON_ERROR_STOP=1 -f tests/bootstrap_postgres.sql
for migration in migrations/*.sql; do
  psql -X -v ON_ERROR_STOP=1 -f "$migration"
done
for test in tests/initial_schema.sql tests/account_access.sql tests/resident_borrowing.sql tests/owner_workflow.sql tests/invalid_transitions.sql tests/requester_listing_names.sql tests/owner_review_status.sql tests/booking_counterpart_names.sql tests/equipment_categories.sql tests/listing_visibility_and_cancel.sql tests/admin_rbac_and_verification.sql tests/pickup_coordinates.sql tests/pessimistic_locking.sql tests/notifications_and_triggers.sql tests/verify_admin_moderator_revamp.sql tests/account_deletion_requests.sql tests/request_expiry_and_offers.sql tests/push_device_tokens.sql tests/security_advisor_hardening.sql tests/production_hardening.sql tests/wallet_withdrawals.sql; do
  psql -X -v ON_ERROR_STOP=1 -f "$test"
done
bash tests/concurrent_approvals.sh
