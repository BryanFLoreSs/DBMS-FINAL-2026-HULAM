# Request expiry and freed-date offers — design

Date: 2026-12-08
Status: draft, awaiting approval

## Why

Two gaps in the booking flow:

1. A pending request whose dates pass without an owner decision stays
   `pending` forever. The borrower is never told, so they keep waiting for
   an item they can no longer get on the dates they asked for.
2. When a borrower returns an item early, the remaining days silently open
   up. The person already waiting next in line for that item is never told
   they could get it sooner.

The goal is to close the loop for borrowers: tell them when a request dies,
and give the next person in line first chance at an item that comes back
early, asking their permission before changing anything.

## Goals

- Pending requests whose start date has passed become `expired`, and the
  borrower is told (in-app + email) with a way to request new dates.
- When an early return frees days starting today, the next borrower in line
  gets an exclusive, time-limited offer (in-app + email) to move their
  booking earlier.
- The booking changes only if that borrower taps **Accept** in the app.
- While the offer is open, nobody else can book or be approved for the held
  dates.

## Non-goals

- Phone push notifications (no FCM/APNs in the app today; separate project).
- Letting borrowers cancel approved bookings (needs a deposit refund flow).
- Offering to a third, fourth… person after a decline/timeout.
- Extending a booking (start earlier, same end). Accepting moves the booking.

## Anti-goals (would be a failure even if it "works")

- Two bookings on the same item on the same day (double-booking).
- A booking whose dates change without its borrower saying yes.
- A paid rental whose price silently changes.
- Emails that can be used to accept without being signed in.

## Decisions

| Decision | Choice | By |
|---|---|---|
| Accept behaviour | Move booking earlier, same number of days | User |
| Channels | In-app notification + email | User |
| Where logic lives | SQL functions + `pg_cron` jobs (Approach A) | User |
| When a request expires | Still `pending` after its start date has passed (Manila time) | Claude, user can change |
| Who is "next" | Earliest booking on the listing starting after today that is `pending`, or `approved` with handover still `awaiting_release` | Claude |
| Hold window | 3 hours, capped at end of today (Manila) | Claude |
| After decline/timeout | Hold removed; dates open to everyone | Claude |

## Approaches considered

- **A. Database jobs (picked).** Rules live in SQL next to
  `advance_equipment_request`, `owner_reschedule_booking` and
  `confirm_equipment_return`, using the same advisory calendar lock.
  `pg_cron` runs them; `pg_net` hands queued emails to an edge function.
  Keeps one source of truth for availability.
- **B. Scheduler edge function.** TypeScript on a timer with service-role
  access. Splits booking rules across SQL and TS, which can drift on what
  "free" means. Rejected.
- **C. Lazy expiry on app open.** No timer; emails late or never. Rejected.

## How it works today (relevant facts)

- `equipment_requests.request_status ∈ {pending, approved, declined, cancelled}`;
  non-pending statuses require `decided_at`.
- Only `approved` requests occupy `equipment_calendar`
  (`sync_request_calendar` trigger). Calendar rows are either a request or an
  owner block; GiST exclusion constraints stop overlaps.
- `request_equipment_listing` rejects dates overlapping the calendar.
- `confirm_equipment_return` (latest in
  `20261208030000_rebalance_trust_points_earnings.sql`) shrinks the returned
  booking's calendar row to `[start, least(today, end)]`, so **today stays
  occupied** by the returned booking.
- `owner_reschedule_booking` moves pending or approved-not-yet-released
  bookings; paid rentals may only move to a same-length range.
- `enqueue_notification` inserts in-app notifications only.
  `notifications.email_status ∈ {not_requested, sent, failed, skipped}`.
- `send-notification-email` sends via Resend but only for admin callers
  (requires an admin JWT).

## Design

### Part 1 — Request expiry

1. Allow `'expired'` in `equipment_requests.request_status` and in the
   `decided_at` consistency check.
2. `expire_stale_requests()` (SECURITY DEFINER, not granted to clients):
   sets `request_status = 'expired', decided_at = now()` for pending requests
   with `requested_start_date < today (Asia/Manila)`; locks rows
   `FOR UPDATE SKIP LOCKED`.
3. The existing request-status notification trigger gets an `expired`
   branch: notify the requester — title "Request expired: <item>", body
   "The owner didn't respond before <dates>. Pick new dates to try again.",
   action `request_new_dates` with `listing_id`; email queued.
4. `pg_cron` runs it daily at 00:05 Asia/Manila (`5 16 * * *` UTC).
5. Guards: `advance_equipment_request` (approve), `cancel_equipment_request`,
   `owner_reschedule_booking` treat `expired` like `declined/cancelled`.
6. Mobile and admin web show an "Expired" status label wherever request
   statuses are mapped.

### Part 2 — Freed-date offers

**New table `date_offers`**: `offer_id`, `listing_id`, `source_request_id`
(the returned booking), `target_request_id` (next booking),
`recipient_user_id`, `freed_start`, `freed_end`, `offer_status ∈ {open,
accepted, declined, expired, void}`, `expires_at`, `created_at`,
`responded_at`. At most one `open` offer per listing (partial unique index).
RLS: recipient and listing owner can `SELECT`; no client writes.

**Holding the dates.** Add nullable `offer_id` to `equipment_calendar`
(unique, FK, cascade). Check becomes "exactly one of request_id,
availability_id, offer_id". `is_reservation` is regenerated as
`request_id IS NOT NULL OR offer_id IS NOT NULL`, so the existing exclusion
constraints and the overlap check in `request_equipment_listing` /
`owner_reschedule_booking` / approval automatically treat a hold like a
booking. (Requires dropping and recreating the generated column and the two
exclusion constraints in one migration — no data loss; existing rows
recompute.)

**Creating an offer** — inside `confirm_equipment_return`, after the return
is recorded, when `today <= booking.requested_end_date`:
1. Shrink the returned booking's calendar row to `[start, today - 1]`, or
   delete it if it started today — so today is free.
2. Find the next booking (see Decisions). If none, stop; dates are simply free.
3. Insert the offer with `freed_start = today`,
   `freed_end = booking.requested_end_date`,
   `expires_at = least(now() + 3h, end of today Manila)`, and a calendar hold
   row over `[freed_start, freed_end]`.
4. Notify the recipient: "<item> is available early", body states the new
   dates (`today … today + length - 1`) and the deadline; action
   `respond_date_offer` with `offer_id`; email queued. Notify the owner
   in-app that the offer was sent.

**Accept** — `accept_date_offer(offer_id)`, caller must be the recipient,
offer `open` and not past `expires_at`. Same lock order as reschedule
(request → listing → advisory calendar lock → transaction). Deletes the hold,
re-validates the target booking (still pending, or approved +
`awaiting_release`), moves it to `[today, today + length - 1]`, updates
`return_due_at` for approved bookings (fee unchanged — same length), marks
the offer `accepted`. Notify owner (in-app + email): "<borrower> moved their
booking to <dates>".

**Decline** — `decline_date_offer(offer_id)`: recipient only; removes hold,
`declined`. Owner notified in-app.

**Timeout** — `expire_date_offers()` via `pg_cron` every 5 minutes: open
offers past `expires_at` → `expired`, hold removed; recipient gets an in-app
"offer expired" notice (no email).

**Void** — if the target booking is cancelled/declined/expired/rescheduled
while an offer is open, the offer becomes `void` and its hold is removed.

### Part 3 — Email delivery

1. Allow `email_status = 'queued'`. `enqueue_notification` gains
   `p_send_email boolean DEFAULT false`; when true the row is inserted as
   `queued`. (Drop and recreate the function so old 9-argument calls stay
   unambiguous.)
2. New edge function `deliver-queued-emails` (`verify_jwt = false`),
   authorised by a shared secret header `x-hulam-cron-secret` compared to a
   function secret `CRON_SECRET`. Uses the service role to claim up to 50
   `queued` rows, looks up recipient emails, sends through Resend with the
   existing branded template, sets `sent` / `failed` / `skipped`
   (`skipped` for reserved test domains, as today).
3. `pg_cron` every 2 minutes: `net.http_post` to that function with the
   secret read from Supabase Vault.
4. Emails link to the app; they never contain an accept link. Acceptance
   only happens via the authenticated RPC.

### Mobile (Flutter)

- `resident_notifications.dart`: new action types
  - `request_new_dates` → "Pick new dates", opens the listing's borrow screen.
  - `respond_date_offer` → primary "Accept", secondary "Decline", calling the
    new RPCs with loading/error/success states; disabled with "Offer closed"
    once not open.
- Request lists (`resident_request_history.dart`, borrowing/handover views):
  "Expired" status chip.
- Admin web: "Expired" label where request statuses are shown.

### Extensions and secrets (needs your OK before applying to Supabase)

- `CREATE EXTENSION pg_cron` and `pg_net` on the project.
- Vault secret `hulam_cron_secret` and edge function secret `CRON_SECRET`
  (same random value, generated at deploy; never committed).
- Deploy `deliver-queued-emails`.

## Testing

- SQL tests in `supabase/tests/` (new `request_expiry_and_offers.sql`):
  expiry only touches pending past-start requests; expired requests can't be
  approved; early return frees today; next-booking selection; hold blocks
  other requests, approvals and owner blocks; only recipient can accept or
  decline; accept moves booking with same length and keeps fee; timeout and
  void release the hold; emails queued for the right notifications.
- Flutter unit/widget tests for the new action buttons and Expired label.
- `dart format`, `flutter analyze`, existing test suites.

## Left to the builder

- Exact notification copy and the shared email template location
  (`supabase/functions/_shared/` is fine).
- Inventory of every place that maps request statuses (SQL views/RPCs, mobile,
  admin web) and adding `expired` to each.
- Whether `request_new_dates` deep-links straight to the date picker or to
  the listing detail.
