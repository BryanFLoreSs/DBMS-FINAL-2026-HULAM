# Request Expiry and Freed-Date Offers Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Expire stale pending requests and offer early-freed dates to the next borrower first, with in-app + email notices.

**Architecture:** All booking rules live in new SQL migrations next to the existing booking RPCs and use the same advisory calendar lock. `pg_cron` runs expiry, offer timeout and email delivery; `pg_net` posts to a new `deliver-queued-emails` edge function that sends queued notification emails via Resend. Flutter adds an Expired label and two notification actions.

**Tech Stack:** PostgreSQL 17 / Supabase (plpgsql, pg_cron, pg_net, Vault), Deno edge functions, Flutter + supabase_flutter.

**Spec:** `docs/superpowers/specs/2026-12-08-request-expiry-and-freed-date-offers-design.md`

## Global Constraints

- "Today" is always `(CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Manila')::date`.
- Expiry: `pending` and `requested_start_date < today` → `expired`, `decided_at` set.
- Next booking: same listing, `requested_start_date > today`, status `pending`, or `approved` with transaction `awaiting_release`; earliest start, then lowest `request_id`; never the returned booking.
- Offer hold: `freed_start = today`, `freed_end = returned booking's requested_end_date`, `expires_at = least(now() + interval '3 hours', (today + 1)::timestamp AT TIME ZONE 'Asia/Manila')`.
- Accept moves the target booking to `[today, today + (old_end - old_start)]`; fee unchanged.
- After decline/timeout/void, the hold is deleted; no further offer.
- Lock order everywhere: `equipment_requests` → `equipment_listings` → advisory `'hulam.equipment_calendar:' || listing_id` → `equipment_transactions`.
- New RPCs: `SECURITY DEFINER`, `SET search_path = pg_catalog, public, pg_temp`, `SET lock_timeout = '5s'`, `REVOKE ALL … FROM PUBLIC, anon`; client RPCs `GRANT EXECUTE … TO authenticated`; job functions granted to nobody.
- Emails never contain an accept link; acceptance only via authenticated RPC.
- No secrets in git. `CRON_SECRET` value is generated at deploy time.
- New migrations must still apply on plain `postgres:17-alpine` (CI has no pg_cron/pg_net/vault): guard extension-dependent SQL.
- Out of scope: push notifications, cancelling approved bookings, cascading offers, extending bookings.

## Review Focus

1. Return confirmed on the booking's last day (`today = end`) → offer holds just today; return confirmed after end → no offer, nothing changes.
2. Borrower returns on the same day it started (`start = today`) → returned booking's calendar row is deleted, not turned into an empty range (which would raise).
3. Offer accepted after `expires_at` but before the cron job runs → rejected with "This offer has expired", hold still released by the job.
4. Target booking cancelled/declined/expired/rescheduled while offer open → offer `void`, hold released, Accept later fails cleanly.
5. Owner block or another booking sits inside `[today, today+len-1]` beyond the freed range (target's own old range excluded) → accept fails with the existing overlap error and nothing changes.

Each is pinned by a test in Task 3 or Task 4.

## Running the database suite locally

```bash
docker run -d --rm --name hulam-pg -e POSTGRES_PASSWORD=hulam-ci-fixture -v "$PWD/supabase:/supabase" postgres:17-alpine && sleep 5
docker exec -u postgres -w /supabase hulam-pg bash tests/verify_postgres.sh
docker stop hulam-pg
```

Expected on success: exit 0 and `Exactly one overlapping approval committed`. Start a fresh container for each run (migrations are not idempotent).

---

### Task 1: Email queue and new notification action types

**Files:**
- Create: `supabase/migrations/20261210000000_notification_email_queue.sql`
- Create: `supabase/tests/request_expiry_and_offers.sql` (fixtures + section 1)
- Modify: `supabase/tests/verify_postgres.sh` (append the new test to the list)

**Interfaces:**
- Produces: `public.enqueue_notification(p_recipient_user_id bigint, p_audience text, p_category text, p_title text, p_body text, p_action_path text DEFAULT NULL, p_action_type text DEFAULT NULL, p_action_payload jsonb DEFAULT '{}', p_created_by bigint DEFAULT NULL, p_send_email boolean DEFAULT false) RETURNS void`; `notifications.email_status` allows `'queued'` and `'sending'`; `public.claim_queued_emails(p_limit integer) RETURNS TABLE(notification_id bigint, title text, body text, category text, full_name text, email text)` (EXECUTE granted to `service_role` only); `notifications.action_type` allows `'request_new_dates'`, `'respond_date_offer'`.

- [ ] **Step 1: Write the failing test** — fixtures: owner, borrowers B1/B2/B3 (pattern of `notifications_and_triggers.sql`, UUID prefix `92000000-…`). Section 1 asserts:
  - `enqueue_notification(b1, 'user', 'schedule', 'T', 'B', NULL, 'respond_date_offer', '{}', NULL, true)` creates a row with `email_status = 'queued'` and `action_type = 'respond_date_offer'`.
  - Calling with the old 9 args yields `email_status = 'not_requested'`.
  - Action type `'request_new_dates'` is accepted.
  - `claim_queued_emails(10)` returns the queued row with B1's email and flips it to `'sending'`; a second call returns 0 rows; `authenticated` cannot execute it.
- [ ] **Step 2: Run the suite** — Expected: FAIL (function signature / check constraint).
- [ ] **Step 3: Write the migration** — drop and recreate the `email_status` and `action_type` CHECK constraints with the added values (look up the constraint names with `pg_constraint`; drop by name via a `DO` block). `DROP FUNCTION public.enqueue_notification(bigint, text, text, text, text, text, text, jsonb, bigint)` and recreate with `p_send_email`, inserting `email_status = CASE WHEN p_send_email THEN 'queued' ELSE 'not_requested' END`. Re-apply the original grants. Add `request_new_dates`/`respond_date_offer` to `VALID_ACTION_TYPES` in `supabase/functions/send-notification-email/index.ts`.
- [ ] **Step 4: Run the suite** — Expected: PASS, all existing suites still pass.
- [ ] **Step 5: Commit** `feat(supabase): queue notification emails and add offer action types`

### Task 2: Request expiry

**Files:**
- Create: `supabase/migrations/20261210000100_request_expiry.sql`
- Modify: `supabase/tests/request_expiry_and_offers.sql` (section 2)

**Interfaces:**
- Consumes: `enqueue_notification(..., p_send_email)` from Task 1.
- Produces: `request_status` value `'expired'`; `public.expire_stale_requests() RETURNS integer` (count expired; no client grant).

- [ ] **Step 1: Write the failing test** — insert pending requests directly (as postgres) with past/today/future start dates; run `expire_stale_requests()`. Assert:
  - returns 1; only the past-start request is `expired` with `decided_at` not null; today-start and future stay `pending`.
  - B1 has a notification titled `'Request expired: ' || item`, `action_type = 'request_new_dates'`, payload has `listing_id`, `email_status = 'queued'`.
  - As owner, `advance_equipment_request(expired_id, 'approve')` raises; as B1, `cancel_equipment_request(expired_id)` raises; `owner_reschedule_booking(expired_id, …)` raises.
  - `authenticated` cannot execute `expire_stale_requests()` (`has_function_privilege` false).
- [ ] **Step 2: Run the suite** — Expected: FAIL.
- [ ] **Step 3: Write the migration**
  - Replace the `request_status` CHECK and the `decided_at` consistency CHECK on `equipment_requests` to include `'expired'` (current definitions in `20261125000300_listing_visibility_and_cancel_request.sql:24-29`).
  - `expire_stale_requests()`: `UPDATE … WHERE request_id IN (SELECT … FOR UPDATE SKIP LOCKED)`, `decided_at = GREATEST(statement_timestamp(), submitted_at)`.
  - `CREATE OR REPLACE` `notify_on_equipment_request_update()` (copy the latest body from `20261208040000_notification_categories_triggers_and_actions.sql:445-562`) adding an `ELSIF NEW.request_status = 'expired'` branch: recipient requester, category `booking_request`, title `'Request expired: ' || v_item_name`, body `'The owner didn''t respond before ' || v_new_dates || '. Pick new dates to try again.'`, action `request_new_dates`, payload `{request_id, listing_id, listing_name}`, `p_send_email => true`.
  - `CREATE OR REPLACE` `advance_equipment_request` (latest: `20261208020000_early_return_trust_points_and_wallet.sql:863`) changing only the approve guard to `IN ('declined', 'cancelled', 'expired')`. `cancel_equipment_request` and `owner_reschedule_booking` already reject non-pending/non-approved — verify by test, don't edit.
- [ ] **Step 4: Run the suite** — Expected: PASS.
- [ ] **Step 5: Commit** `feat(supabase): expire stale pending requests and notify borrowers`

### Task 3: Offer table, calendar holds, offer creation on early return

**Files:**
- Create: `supabase/migrations/20261210000200_freed_date_offers.sql`
- Modify: `supabase/tests/request_expiry_and_offers.sql` (section 3)

**Interfaces:**
- Consumes: Task 1 `enqueue_notification`.
- Produces: table `public.date_offers(offer_id bigint identity PK, listing_id bigint NOT NULL FK, source_request_id bigint NOT NULL FK, target_request_id bigint NOT NULL FK, recipient_user_id bigint NOT NULL FK user_accounts, freed_start date NOT NULL, freed_end date NOT NULL CHECK (freed_end >= freed_start), offer_status text NOT NULL DEFAULT 'open' CHECK IN ('open','accepted','declined','expired','void'), expires_at timestamptz NOT NULL, created_at timestamptz NOT NULL DEFAULT now(), responded_at timestamptz)`; unique partial index on `listing_id WHERE offer_status = 'open'`; `equipment_calendar.offer_id bigint UNIQUE REFERENCES date_offers ON DELETE CASCADE`; internal `public.create_freed_date_offer(p_returned public.equipment_requests) RETURNS bigint` (NULL when no offer); `public.get_my_date_offer(p_offer_id bigint) RETURNS TABLE(offer_id bigint, listing_name text, offer_status text, new_start date, new_end date, old_start date, old_end date, expires_at timestamptz)` granted to authenticated (recipient only).

- [ ] **Step 1: Write the failing test** — owner listing; B1 approved+released booking `[today-1, today+3]`; B2 approved `awaiting_release` `[today+5, today+7]`; B3 pending `[today+9, today+9]`. Owner calls `confirm_equipment_return(b1_req)`. Assert:
  - one `open` offer: recipient B2, target B2's request, `freed_start = today`, `freed_end = today+3`, `expires_at <= now() + 3h`.
  - calendar: B1 row is `[today-1, today-1]`; a hold row with that `offer_id` covers `[today, today+3]`.
  - B3 calling `request_equipment_listing(listing, 'borrow', today, today)` raises `'This item is unavailable on those dates'`; owner `add_equipment_block` over today raises.
  - B2 notification: `action_type = 'respond_date_offer'`, payload `offer_id`, `email_status = 'queued'`; owner gets an in-app notice (`email_status = 'not_requested'`).
  - `get_my_date_offer` as B2 returns `new_start = today`, `new_end = today+2`; as B3 returns 0 rows.
  - RLS: B3 `SELECT` on `date_offers` returns 0 rows; B2 and owner see 1.
  - Review Focus 1: separate listing, return on `today = end` → hold `[today, today]`; return after end (end = today-1, release backdated) → no offer.
  - Review Focus 2: booking with `start = today` returned today → its calendar row deleted, hold starts today.
  - No next booking → no offer, no hold, returned row still shrunk.
- [ ] **Step 2: Run the suite** — Expected: FAIL.
- [ ] **Step 3: Write the migration**
  - Create `date_offers` + RLS policies (recipient via `active_resident_id()`, owner via listing join; no insert/update/delete policies).
  - `equipment_calendar`: add `offer_id`; drop constraints `approved_reservations_do_not_overlap`, `reservations_do_not_overlap_owner_blocks`, the request/availability XOR check, and column `is_reservation`; re-add `is_reservation boolean GENERATED ALWAYS AS (request_id IS NOT NULL OR offer_id IS NOT NULL) STORED NOT NULL`, CHECK `num_nonnulls(request_id, availability_id, offer_id) = 1`, and both exclusion constraints with their original definitions (`20261113000000_initial_hulam_schema.sql:142-147`).
  - `create_freed_date_offer`: called with the calendar lock already held; returns NULL if `today > end`; shrinks/deletes the returned row; selects next booking per Global Constraints; inserts offer + hold; sends both notifications. Recipient copy: title `'<item> is available early'`, body `'It came back early. Move your booking to ' || format_hulam_date_range(new_start,new_end) || '? Reply in HULAM before ' || to_char(expires_at AT TIME ZONE 'Asia/Manila','HH12:MI AM') || '.'`, category `schedule`, `p_send_email => true`. Owner copy: title `'Early-return offer sent'`, category `schedule`, action `open_schedule`.
  - `CREATE OR REPLACE confirm_equipment_return` copying the **latest** body from `20261208030000_rebalance_trust_points_earnings.sql:330`, replacing the calendar `UPDATE` with `PERFORM public.create_freed_date_offer(booking)` when `local_today <= booking.requested_end_date`, else keep the existing shrink.
- [ ] **Step 4: Run the suite** — Expected: PASS, including `concurrent_approvals.sh`.
- [ ] **Step 5: Commit** `feat(supabase): hold early-freed dates for the next borrower`

### Task 4: Accept, decline, timeout and void

**Files:**
- Modify: `supabase/migrations/20261210000200_freed_date_offers.sql` (append)
- Modify: `supabase/tests/request_expiry_and_offers.sql` (section 4)

**Interfaces:**
- Consumes: Task 3 table/hold.
- Produces: `public.accept_date_offer(p_offer_id bigint) RETURNS void`, `public.decline_date_offer(p_offer_id bigint) RETURNS void` (authenticated); `public.expire_date_offers() RETURNS integer` (no client grant); trigger `trg_void_date_offers` on `equipment_requests` after update.

- [ ] **Step 1: Write the failing test** — reuse section 3 setup (fresh offer per case). Assert:
  - B3 `accept_date_offer` raises (not recipient). B2 accept → offer `accepted`, `responded_at` set; hold row gone; B2 request dates `[today, today+2]`; transaction `return_due_at` = `(today+2 + time '23:59') AT TIME ZONE 'Asia/Manila'`; `agreed_rental_fee` unchanged; owner notification `email_status = 'queued'`. Second accept raises.
  - Decline → `declined`, hold gone, B3 can now request today.
  - Force `expires_at = now() - interval '1 minute'`: accept raises `'This offer has expired'` (Review Focus 3); `expire_date_offers()` returns 1, status `expired`, hold gone, B2 gets in-app notice with `email_status = 'not_requested'`.
  - Review Focus 4: target pending request cancelled by its requester → offer `void`, hold gone.
  - Review Focus 5 (its own listing): owner block at `today+4` with target length 6 (pending `[today+5, today+10]`) → accept raises overlap error, offer still `open`, booking unchanged.
- [ ] **Step 2: Run the suite** — Expected: FAIL.
- [ ] **Step 3: Implement** — `accept_date_offer`: lock offer `FOR UPDATE`, then target request, listing, advisory lock, transaction; check recipient/open/not expired; delete hold; re-check target state; overlap check excluding the target's own request row (same query as `owner_reschedule_booking`); update transaction then request dates; mark accepted; notify owner (`p_send_email => true`, title `'<borrower> moved their booking'`). `decline_date_offer`: recipient + open; delete hold; mark declined; owner in-app notice. `expire_date_offers`: `FOR UPDATE SKIP LOCKED` on open past-due offers. Void trigger: when an open offer's target changes status away from pending/approved or its dates change outside `accept_date_offer` (use a transaction-local `set_config('hulam.accepting_offer', …)` flag set by accept), mark `void` and delete hold.
- [ ] **Step 4: Run the suite** — Expected: PASS.
- [ ] **Step 5: Commit** `feat(supabase): let the next borrower accept or decline freed dates`

### Task 5: Scheduled jobs and email delivery function

**Files:**
- Create: `supabase/migrations/20261210000300_scheduled_jobs.sql`
- Create: `supabase/functions/_shared/email_template.ts` (moved `escapeHtml`, `buildBrandedHtml`, `isReservedTestAddress`, `sendResendEmail`)
- Modify: `supabase/functions/send-notification-email/index.ts` (import from `_shared`, no behaviour change)
- Create: `supabase/functions/deliver-queued-emails/index.ts`
- Modify: `supabase/config.toml` (`[functions.deliver-queued-emails] verify_jwt = false`) if the file exists
- Modify: `supabase/README.md` (deploy steps for secrets)

**Interfaces:**
- Consumes: `expire_stale_requests()`, `expire_date_offers()`, `notifications.email_status = 'queued'`.
- Produces: cron jobs `hulam-expire-stale-requests` (`5 16 * * *`), `hulam-expire-date-offers` (`*/5 * * * *`), `hulam-deliver-queued-emails` (`*/2 * * * *`); Vault secrets `hulam_cron_secret`, `hulam_functions_url`.

- [ ] **Step 1: Write the migration** — whole body inside `DO $$ … $$` that returns early (with `RAISE NOTICE`) unless `pg_cron` and `pg_net` are in `pg_available_extensions` and schema `vault` exists. Inside: `CREATE EXTENSION IF NOT EXISTS pg_cron; CREATE EXTENSION IF NOT EXISTS pg_net WITH SCHEMA extensions;` then `cron.schedule(...)` for the three jobs (unschedule by name first). The email job reads both secrets from `vault.decrypted_secrets` and calls `net.http_post(url := url || '/functions/v1/deliver-queued-emails', headers := jsonb_build_object('x-hulam-cron-secret', secret, 'Content-Type','application/json'), body := '{}')`; it no-ops if either secret is missing.
- [ ] **Step 2: Run the suite** — Expected: PASS with a NOTICE that scheduling was skipped.
- [ ] **Step 3: Write `deliver-queued-emails`** — reject unless header equals `Deno.env.get('CRON_SECRET')` (401, constant-time compare). With service role, claim up to 50 rows by calling `public.claim_queued_emails(50)` (see Task 1), which atomically flips `queued` → `sending` with `FOR UPDATE SKIP LOCKED` and returns `notification_id, title, body, category, full_name, email`, so overlapping runs never double-send; per row send and update to `sent` / `failed` (with `email_error`, ≤500 chars) / `skipped` (no email or reserved test domain). Subject `[HULAM] ${title}`. Respond `{sent, failed, skipped}`.
- [ ] **Step 4: Verify** — `deno check supabase/functions/deliver-queued-emails/index.ts supabase/functions/send-notification-email/index.ts` passes (skip with a note if Deno is unavailable).
- [ ] **Step 5: Commit** `feat(supabase): schedule expiry, offer timeout and queued email delivery`

### Task 6: Mobile — Expired label and offer actions

**Files:**
- Create: `mobile/lib/resident_date_offer.dart`
- Modify: `mobile/lib/resident_notifications.dart` (labels/icons for new actions)
- Modify: `mobile/lib/resident_owner_listings.dart:~380-440` (action router)
- Modify: `mobile/lib/resident_handover_pass.dart:~79`, `mobile/lib/resident_booking_chat.dart:~243` (`'expired' => 'Expired'`)
- Test: `mobile/test/resident_date_offer_test.dart`, `mobile/test/resident_notifications_test.dart`, `mobile/test/resident_handover_pass_test.dart`

**Interfaces:**
- Consumes: RPCs `get_my_date_offer`, `accept_date_offer`, `decline_date_offer`; payload key `offer_id`.
- Produces: `class DateOfferSheet extends StatefulWidget { const DateOfferSheet({super.key, required this.client, required this.offerId}); }` and `Future<bool?> showDateOfferSheet(BuildContext context, {required SupabaseClient client, required int offerId})` (true = accepted).

- [ ] **Step 1: Write failing tests**
  - Notifications: item with `action_type: 'respond_date_offer'` shows primary label `'Review offer'`; `'request_new_dates'` shows `'Pick new dates'`.
  - Handover/chat: `request_status: 'expired'` → label `'Expired'`.
  - `DateOfferSheet` (fake RPC via an injectable `Future<Map<String,dynamic>?> Function(int)` loader and accept/decline callbacks): open offer shows old and new dates, deadline, **Accept** and **Decline**; tapping Accept shows a progress indicator then pops `true`; error from accept shows the message and keeps buttons; status not `open` shows `'This offer is closed'` and no buttons.
- [ ] **Step 2: Run** `cd mobile && flutter test test/resident_date_offer_test.dart test/resident_notifications_test.dart test/resident_handover_pass_test.dart` — Expected: FAIL.
- [ ] **Step 3: Implement** — router: `respond_date_offer` → `showDateOfferSheet` with `offer_id` from payload, then `_selectTab(1, forceRefresh: true)` on accept; `request_new_dates` → `_selectTab(0)` (Explore). Sheet uses existing Hulam theme widgets, `Semantics` labels on buttons, buttons ≥48dp.
- [ ] **Step 4: Run** the same tests — Expected: PASS. Then `dart format lib test` and `flutter analyze` — Expected: no issues.
- [ ] **Step 5: Commit** `feat(mobile): show expired requests and early-return offers`

### Task 7: Full verification and deploy hand-off

- [ ] Run the full DB suite (command above) — Expected: exit 0.
- [ ] `cd mobile && flutter test` — Expected: all pass.
- [ ] `flutter analyze` — Expected: `No issues found!`
- [ ] Update `supabase/README.md` deploy notes: generate secret, `supabase secrets set CRON_SECRET=…`, `select vault.create_secret('<same>', 'hulam_cron_secret'); select vault.create_secret('https://<ref>.supabase.co', 'hulam_functions_url');`, `supabase functions deploy deliver-queued-emails --no-verify-jwt`, `supabase db push`.
- [ ] **Stop and ask the user** before applying migrations, enabling extensions, setting secrets or deploying to the live Supabase project.
