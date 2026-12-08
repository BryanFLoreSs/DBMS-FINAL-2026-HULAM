# Early Return Workflow, Trust Points & On-App Balance Design

**Date:** 2026-12-08
**Scope:** Supabase PostgreSQL schema & RPCs, Supabase Storage (`return-proofs`), Flutter mobile app (`mobile/lib/`), PayMongo checkout compatibility

---

## 1. Intent & Why

HULAM is a Barangay 10 peer-to-peer tool and equipment sharing app. Right now:
- Borrowers have no way to signal an early return or attach photo proof, even though early returns free remaining calendar dates.
- Gamification (`Neighbor Journey`) computes EXP, levels, and badges purely on the client without persisted rewards or economic utility.
- Residents have no on-app balance to receive rental earnings or deposit refunds, and new accounts can immediately publish paid rentals without establishing community trust first.

This design unifies three connected capabilities:
1. **Early Return Request + Lender-Only Confirmation + Optional Proof Photo** so handbacks are transparent and verifiable while preserving lender authority.
2. **EXP Levels, Trust Points, Tier Discounts & On-App Balance** so trustworthy neighbors earn percentage discounts on deposits and rental fees as they level up, earn spendable Trust Points alongside EXP to cover non-refundable deposits, and hold an on-app peso balance.
3. **Level 2 Onboarding Gate for Paid Rentals** so new accounts start by sharing/borrowing for free (still protected by HULAM's deposit, deadline, and Barangay 10 mediation policies) before unlocking paid rental listings at Level 2.

---

## 2. Goals, Non-Goals & Anti-Goals

### Goals
- Allow borrowers on an active (`released`) booking to submit an **early return request** with an optional note and optional proof photo.
- Ensure **only the lender (listing owner)** can confirm the item is returned, with an optional lender proof photo, transitioning the transaction to `returned` and freeing remaining calendar dates.
- Track **EXP** (for Level/Tier progression) and **Trust Points** (earned alongside EXP, spendable as a **non-refundable** deposit at `1 pt = ₱1`) plus **On-App Balance (`balance_php`)** in Supabase with auditable append-only ledgers.
- Apply **per-level percentage discounts** on both deposit and rental fee when a booking is approved (`Level 1: 0%`, `Level 2: 5%`, `Level 3: 10%`, `Level 4: 15%`).
- Allow borrowers to settle approved bookings via **Trust Points** (non-refundable deposit), **On-App Balance**, or **PayMongo GCash**.
- Credit the lender's on-app balance with rental earnings when return is confirmed, and credit refundable cash/balance deposits back to the borrower's on-app balance (never refunding Trust Points deposits).
- Enforce a **Level 2 onboarding gate** so Level 1 residents can only publish `borrow` (free) listings; `rent` and `both` unlock at Level 2 (`>= 150 EXP`).

### Non-Goals
- Automated external bank/GCash cash-out withdrawals from on-app balance (in-person Barangay 10 settlement or future payout integration remains out of scope for now).
- Partial multi-instrument split checkout between PayMongo GCash and On-App Balance in a single payment step (users choose one settlement method per payment step: Trust Points deposit coverage + Balance/PayMongo for any remainder, or full Balance, or full PayMongo).
- Modifying the Day 1 / Day 2 documentation or admin-web analytics beyond reading the new columns gracefully.

### Anti-Goals
- **Spending Trust Points must never demote a user's Level or discount tier.** EXP is monotonically non-decreasing; Trust Points are a separate spendable currency earned alongside EXP.
- **Borrowers must never be able to self-confirm a return.** Early return is a request only; `transaction_status = 'returned'` remains strictly lender-only.
- **No client-only enforcement.** Level 2 rental gating, tier discount calculation, Trust Points deduction, wallet debits/credits, and lender-only return confirmation must all be enforced in `SECURITY DEFINER` Postgres functions under row-level locks.

---

## 3. Constraints

- **Lock hierarchy** (from `20261206000000_pessimistic_locking_hardening.sql`):
  1. `equipment_requests` (`FOR UPDATE` / `FOR SHARE`)
  2. `equipment_listings` (`FOR UPDATE` / `FOR SHARE`)
  3. `pg_advisory_xact_lock('hulam.equipment_calendar:' || listing_id)`
  4. `equipment_transactions` (`FOR UPDATE`)
  5. `user_accounts` / `resident_wallets` (`FOR UPDATE`, ordered by `user_id` ascending when locking two wallets to prevent deadlocks!)
- All new RPCs must set `SECURITY DEFINER`, `SET search_path = pg_catalog, public, pg_temp`, and `SET lock_timeout = '5s'`.
- All new tables must have RLS enabled, `REVOKE ALL` from `PUBLIC`/`anon`/`authenticated`, and explicit minimal `GRANT`s + policies.
- Return deadline remains **11:59 PM `Asia/Manila`** on the last booked day.
- Existing `equipment_transactions` rows and `create-paymongo-checkout` Edge Function must continue working cleanly with backward-compatible defaults.

---

## 4. Approaches Considered

### Approach A (Selected): Full DB-Enforced Trust Economy & Early Return Flow
Single cohesive Supabase migration adding:
- Early return fields + `return-proofs` private storage bucket + borrower `request_early_return` RPC + lender `confirm_equipment_return` (and backward-compatible `advance_equipment_request('return')`).
- `resident_wallets` (`xp`, `trust_points`, `balance_php`) + append-only `trust_point_transactions` and `wallet_transactions` ledgers, backfilled from existing resident activity so current users keep their earned progress.
- Server-side tier discount snapshot on approval (`deposit_amount`, `agreed_rental_fee`, `discount_percent`, `deposit_payment_method`), plus `settle_booking_with_wallet_or_points` RPC alongside PayMongo GCash.
- Server-side Level 2 gate in `create_equipment_listing` and listing updates.
- **Why chosen:** Enforces every business rule atomically in Postgres, makes on-app balance immediately usable for bookings and earnings, and aligns with HULAM's existing `SECURITY DEFINER` RPC architecture.

### Approach B (Not Selected): Earnings-Only Wallet Without Booking Settlement
Same DB-backed early return, Level 2 gate, and Trust Points deposit, but on-app balance is display-only (cannot be spent on bookings).
- **Why rejected:** Leaves earned on-app balance unusable inside the app, whereas Approach A closes the loop cleanly with one extra settlement RPC.

---

## 5. Detailed Design

### 5.1 Early Return Request & Optional Proof Photo

#### Storage Bucket
- Private bucket `return-proofs` (5 MB limit, `image/jpeg`, `image/png`, `image/webp`).
- Path convention: `<request_id>/borrower_<timestamp>.jpg` or `<request_id>/lender_<timestamp>.jpg`.
- RLS policies via `SECURITY DEFINER` helpers:
  - `INSERT`: active resident who is the borrower (for `borrower_*` prefix) or lender (for `lender_*` prefix) of `<request_id>` while `transaction_status = 'released'`.
  - `SELECT`: borrower, lender, or active administrator/moderator for `<request_id>`.

#### Schema Changes on `equipment_transactions`
- `early_return_requested_at timestamptz`
- `early_return_note text` (optional, trimmed, max 300 chars)
- `borrower_return_photo_path text` (optional)
- `lender_return_photo_path text` (optional)
- `discount_percent smallint NOT NULL DEFAULT 0 CHECK (discount_percent BETWEEN 0 AND 50)`
- `original_deposit_amount numeric(10, 2)`
- `original_rental_fee numeric(12, 2)`
- `trust_points_used integer NOT NULL DEFAULT 0 CHECK (trust_points_used >= 0)`
- `deposit_is_refundable boolean NOT NULL DEFAULT true` (set to `false` when deposit is covered by Trust Points)

#### RPCs
1. `request_early_return(target_request_id bigint, note text DEFAULT NULL, proof_photo_path text DEFAULT NULL) RETURNS void`
   - Verifies caller is the active resident borrower (`booking.requester_id = active_resident_id()`).
   - Locks `equipment_requests` (`FOR SHARE`) and `equipment_transactions` (`FOR UPDATE`).
   - Requires `transaction_status = 'released'`.
   - Sets `early_return_requested_at = COALESCE(early_return_requested_at, CURRENT_TIMESTAMP)`, updates `early_return_note` and `borrower_return_photo_path` (if provided).
   - Does **not** change `transaction_status` (remains `'released'` until lender confirms).

2. `confirm_equipment_return(target_request_id bigint, proof_photo_path text DEFAULT NULL) RETURNS void`
   - Lender-only (`listing.owner_id = active_resident_id()`).
   - Follows lock hierarchy: `equipment_requests` -> `equipment_listings` -> calendar advisory lock -> `equipment_transactions` -> `resident_wallets` (locked in ascending `user_id` order).
   - Requires `transaction_status = 'released'` (idempotent if already `'returned'`).
   - Sets `transaction_status = 'returned'`, `returned_at = CURRENT_TIMESTAMP`, `lender_return_photo_path = COALESCE(proof_photo_path, lender_return_photo_path)`.
   - Shrinks `equipment_calendar.occupied_dates` to `daterange(requested_start_date, least(local_today, requested_end_date), '[]')`.
   - **Settlement on return:**
     - If `request_type = 'rent'` and `agreed_rental_fee > 0`: credits lender's `resident_wallets.balance_php` with `agreed_rental_fee` and logs `wallet_transactions` (`type = 'rental_earning'`).
     - If `deposit_is_refundable = true` and `deposit_amount > 0`: credits borrower's `resident_wallets.balance_php` with `deposit_amount` and logs `wallet_transactions` (`type = 'deposit_refund'`).
     - If `deposit_is_refundable = false` (paid with Trust Points): no refund is issued.
   - **Rewards on return:**
     - Awards EXP + Trust Points to borrower (if returned on or before `return_due_at`: `+40 EXP` & `+40 Trust Points`, plus first-time on-time return milestone `+150 EXP` & `+150 Trust Points`) and to lender (`+25 EXP` & `+25 Trust Points` for completing a lend).
   - `advance_equipment_request(target_request_id, 'return')` delegates directly to `confirm_equipment_return(target_request_id, NULL)` for full backward compatibility.

#### Mobile UI (`resident_handover_pass.dart` & `resident_request_history.dart`)
- **Borrower view while `released`:**
  - Shows a **Request early return** button (or **Early return requested** badge + ability to attach/update optional proof photo if already requested).
  - Opens a clean bottom sheet with optional short note and optional **Add proof photo (Camera / Gallery)**.
- **Lender view while `released`:**
  - If `early_return_requested_at != null`, displays a highlighted banner ("Borrower requested early return" + timestamp + note + tappable proof photo preview if attached).
  - **Confirm item returned** opens a confirmation sheet where the lender can optionally attach their own proof photo before confirming.
- **Returned view (both roles):**
  - Displays attached borrower/lender proof photo thumbnail(s) (if any) and deposit settlement note (refunded to On-App Balance vs. non-refundable Trust Points deposit).

---

### 5.2 EXP Levels, Trust Points, Tier Discounts & On-App Balance

#### Level Tiers & Discounts (Helper function `hulam_level_for_xp(xp integer)`)
| Level | Title | EXP Range | Deposit & Rental Fee Discount | Paid Rentals (`rent`/`both`) |
|---|---|---|---|---|
| 1 | New Neighbor | 0 – 149 | **0%** | Locked (free borrow only) |
| 2 | Active Sharer | 150 – 349 | **5%** | Unlocked |
| 3 | Community Builder | 350 – 499 | **10%** | Unlocked |
| 4 | Barangay Champion | 500+ | **15%** | Unlocked |

*(Builder note: Exact helper returns `(level, title, discount_percent, floor_xp, next_level_xp)` so SQL and Flutter stay 100% consistent.)*

#### Earning EXP + Trust Points Together
Whenever a resident earns EXP, they earn **equal Trust Points** into `resident_wallets.trust_points` (and an entry in `trust_point_transactions`):
- Verify Barangay ID (`review_resident_verification` -> `'verified'`): **+50 EXP, +50 Trust Points** (one-time)
- Publish first listing (`create_equipment_listing`): **+100 EXP, +100 Trust Points** (one-time) + **+20 EXP, +20 Trust Points** per listing created
- Send first borrow/rent request (`request_equipment_listing`): **+100 EXP, +100 Trust Points** (one-time)
- Complete on-time return (`confirm_equipment_return` where `returned_at <= return_due_at`): **+150 EXP, +150 Trust Points** (one-time milestone) + **+40 EXP, +40 Trust Points** per on-time return
- Lender completes a lend (`confirm_equipment_return`): **+25 EXP, +25 Trust Points** per completed lend
- Backfill on migration: existing residents get their `resident_wallets` row initialized from their existing verified status, listings, requests, and completed returns so nobody loses progress.

#### Schema: Wallets & Ledgers
- `resident_wallets`:
  - `user_id bigint PRIMARY KEY REFERENCES user_accounts(user_id) ON DELETE CASCADE`
  - `xp integer NOT NULL DEFAULT 0 CHECK (xp >= 0)`
  - `trust_points integer NOT NULL DEFAULT 0 CHECK (trust_points >= 0)`
  - `balance_php numeric(12, 2) NOT NULL DEFAULT 0.00 CHECK (balance_php >= 0)`
  - `updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP`
- `trust_point_transactions`:
  - `entry_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY`
  - `user_id bigint NOT NULL REFERENCES user_accounts(user_id) ON DELETE CASCADE`
  - `xp_delta integer NOT NULL DEFAULT 0`
  - `points_delta integer NOT NULL`
  - `reason text NOT NULL` (e.g. `'id_verified'`, `'first_listing'`, `'listing_bonus'`, `'first_borrow'`, `'on_time_return_milestone'`, `'on_time_return'`, `'completed_lend'`, `'deposit_spent'`)
  - `reference_key text UNIQUE` (for idempotent one-time milestones & per-booking awards)
  - `request_id bigint REFERENCES equipment_requests(request_id) ON DELETE SET NULL`
  - `created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP`
- `wallet_transactions`:
  - `entry_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY`
  - `user_id bigint NOT NULL REFERENCES user_accounts(user_id) ON DELETE CASCADE`
  - `amount_php numeric(12, 2) NOT NULL`
  - `entry_type text NOT NULL CHECK (entry_type IN ('rental_earning', 'deposit_refund', 'booking_payment', 'adjustment'))`
  - `description text NOT NULL`
  - `request_id bigint REFERENCES equipment_requests(request_id) ON DELETE SET NULL`
  - `created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP`

#### Discount Application & Booking Settlement
- On `advance_equipment_request(..., 'approve')`:
  - Looks up borrower's `resident_wallets.xp` -> computes `discount_percent` (`0 / 5 / 10 / 15`).
  - Snapshots `original_deposit_amount` and `original_rental_fee`.
  - Applies `discount_percent` to `deposit_amount` (`round(orig * (100 - disc) / 100, 2)`) and `agreed_rental_fee` (`round(orig * (100 - disc) / 100, 2)`).
  - Computes `service_fee` on the discounted `agreed_rental_fee`.
- On **Step 2 (Payment)** (`settle_booking_payment(target_request_id bigint, use_trust_points_for_deposit boolean, use_wallet_balance boolean)`):
  - Borrower-only, locks `equipment_requests` -> `equipment_transactions` -> `resident_wallets`.
  - Requires `transaction_status = 'awaiting_release'` and `deposit_confirmed_at IS NULL`.
  - If `use_trust_points_for_deposit = true`:
    - Required points = `ceil(deposit_amount)::integer` (`1 pt = ₱1`).
    - Verifies `wallet.trust_points >= required_points`, deducts them (non-refundable), logs `trust_point_transactions` (`points_delta = -required_points`, `reason = 'deposit_spent'`), and marks `deposit_is_refundable = false`, `trust_points_used = required_points`.
    - Remaining cash due = `agreed_rental_fee + service_fee` (which is `₱0` for free borrows!).
  - If remaining cash due is `₱0`: marks `payment_status = 'paid'`, `payment_method = 'trust_points'`, `deposit_confirmed_at = CURRENT_TIMESTAMP` immediately!
  - If `use_wallet_balance = true` and remaining cash due `> 0`:
    - Verifies `wallet.balance_php >= remaining_cash_due`, deducts `balance_php`, logs `wallet_transactions` (`entry_type = 'booking_payment'`), and marks `payment_status = 'paid'`, `payment_method = CASE WHEN use_trust_points_for_deposit THEN 'trust_points_and_wallet' ELSE 'wallet' END`, `deposit_confirmed_at = CURRENT_TIMESTAMP`.
  - Otherwise (PayMongo GCash): existing `create-paymongo-checkout` Edge Function charges the discounted `deposit_amount` (or `0` if already covered by Trust Points? Wait — if borrower wants Trust Points deposit + PayMongo for rental fee, we can either deduct Trust Points inside `settle_booking_payment` and reduce `deposit_amount` to `0` before PayMongo, or require full settlement via Balance / PayMongo. Let's support **Trust Points for deposit + PayMongo for rental fee** cleanly by deducting Trust Points via `apply_trust_points_deposit` or letting `settle_booking_payment` mark `trust_points_used` & `deposit_is_refundable = false` and set `deposit_amount = 0` when rental fee still needs PayMongo!).
  - **Call made:** When `use_trust_points_for_deposit = true` on a paid rental where the borrower doesn't pay the rental fee from On-App Balance, `settle_booking_payment` deducts the Trust Points, records `trust_points_used` & `deposit_is_refundable = false`, sets remaining `deposit_amount = 0`, and leaves `payment_status = 'unpaid'` so PayMongo GCash collects only the remaining `agreed_rental_fee + service_fee`.

---

### 5.3 Level 2 Onboarding Gate for Paid Rentals

- In `create_equipment_listing` (and any listing update RPC that changes `offer_type`):
  - Reads `resident_wallets.xp` for `active_resident_id()`.
  - If `offer IN ('rent', 'both')` and `xp < 150` (Level 1): raises `ERRCODE = '42501'` with message `'Reach Level 2 (150 EXP) to publish paid rentals. Start by sharing a free borrow listing or completing a borrow.'`
  - Level 1 residents can publish `offer_type = 'borrow'` listings normally, and those bookings still use the full HULAM deposit, 11:59 PM deadline, rating, and Barangay 10 mediation policy.
- In Flutter (`resident_owner_listings.dart`):
  - Fetches the resident's wallet/level (`get_my_wallet_summary` RPC).
  - If Level 1, disables/locks the `Rent` and `Borrow or Rent` segmented options with a clear inline helper explaining how much EXP is left to unlock Level 2 (`150 EXP`) while noting that free borrow listings remain fully covered by HULAM's deposit and return policy.

---

### 5.4 Mobile Profile & Wallet UI
- In `resident_profile.dart` & `resident_achievements.dart`:
  - Add a **Wallet & Trust Points Card** showing:
    - **On-App Balance** (`₱X.XX`)
    - **Trust Points** (`X pts` — spendable as non-refundable deposit, `1 pt = ₱1`)
    - **Current Tier Discount** (`Level X · Y% off deposits & rentals`)
    - Tappable **Activity History** sheet showing recent `wallet_transactions` and `trust_point_transactions`.
  - Update `HulamNeighborJourneyCard` to display persisted `xp`, `trust_points`, current level discount badge, and Level 2 paid-rental unlock status.

---

## 6. Left to the Builder
- Exact migration timestamp filename under `supabase/migrations/`.
- Exact Flutter widget layout, spacing, dark-mode contrast tokens, and accessibility semantics following `resident_theme.dart` and `docs/frontend-ux-ui.md`.
- Unit/widget tests for discount math, Level 2 gating, early return UI states, and wallet/Trust Points card rendering.
