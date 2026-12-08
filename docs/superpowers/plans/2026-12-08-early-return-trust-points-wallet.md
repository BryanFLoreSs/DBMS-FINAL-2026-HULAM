# Early Return, Trust Points & On-App Balance Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add borrower early-return requests with lender-only confirmation and optional photo proof, persist EXP levels + spendable Trust Points + On-App Balance in Supabase with per-level deposit/rental discounts, and enforce a Level 2 onboarding gate for paid rental listings.

**Architecture:** One versioned Supabase SQL migration defines the `return-proofs` private storage bucket, transaction early-return/discount columns, `resident_wallets` + append-only point/wallet ledgers, and `SECURITY DEFINER` RPCs adhering to HULAM's pessimistic lock hierarchy. The Flutter app consumes those RPCs via a dedicated `resident_wallet.dart` module, `return_proof_photos.dart` upload helper, updated `resident_achievements.dart` / `resident_profile.dart`, Level 2 gating in `resident_owner_listings.dart`, and updated Step 2 (payment) + Step 4 (early return & confirmation) flows in `resident_handover_pass.dart`.

**Tech Stack:** PostgreSQL / Supabase (RLS, Storage, PL/pgSQL RPCs), Flutter / Dart (`supabase_flutter`, `image_picker`, `flutter_test`).

**Spec:** [2026-12-08-early-return-trust-points-wallet-design.md](file:///Users/bryanflores/Documents/Development/HULAM/docs/superpowers/specs/2026-12-08-early-return-trust-points-wallet-design.md)

## Global Constraints

- Lock hierarchy across all locked RPCs: `equipment_requests` -> `equipment_listings` -> `pg_advisory_xact_lock('hulam.equipment_calendar:' || listing_id)` -> `equipment_transactions` -> `user_accounts` / `resident_wallets` (lock two wallets in ascending `user_id` order). Every locked RPC uses `SET lock_timeout = '5s'`, `SECURITY DEFINER`, and `SET search_path = pg_catalog, public, pg_temp`.
- Level tiers & discounts (`hulam_level_for_xp`): Level 1 (`0–149 EXP`, `0%`), Level 2 (`150–349 EXP`, `5%`), Level 3 (`350–499 EXP`, `10%`), Level 4 (`500+ EXP`, `15%`).
- EXP and Trust Points are separate columns: earning EXP also awards equal Trust Points; spending Trust Points (`1 pt = ₱1` as a **non-refundable** deposit) never reduces EXP or Level.
- Only the lender (listing owner) can confirm a return (`transaction_status = 'returned'`); borrower early return is a request only.
- Proof photos are optional for both borrower early-return request and lender return confirmation.
- Level 1 accounts may only publish `borrow` listings (still covered by HULAM deposit, deadline, rating, and mediation policies); `rent` and `both` unlock at Level 2 (`>= 150 EXP`).
- Preserve backward compatibility in Flutter when mocks/older environments omit new RPCs or columns.
- Do **not** commit or push without the user's explicit review and approval (per `AGENTS.md`).

## Review Focus

- **Spending Trust Points must not demote Level**: Spending 100 Trust Points on a deposit when at 150 EXP leaves the resident at Level 2 (`150 EXP`, `50 Trust Points`) — pinned in Task 1 SQL & Task 2 unit tests.
- **Non-refundable Trust Points deposit on return**: Confirming return when `deposit_is_refundable = false` must NOT refund the deposit to the borrower's On-App Balance, while still crediting lender rental earnings — pinned in Task 1 SQL & Task 4 tests.
- **Borrower cannot self-confirm return**: Calling `confirm_equipment_return` as the borrower raises `42501`; calling `request_early_return` leaves `transaction_status = 'released'` — pinned in Task 1 SQL & Task 4 tests.
- **Level 1 resident attempting to bypass UI to create/update a paid rental**: Both `create_equipment_listing` and a `BEFORE INSERT OR UPDATE` trigger on `equipment_listings` reject `offer_type IN ('rent', 'both')` when `xp < 150` — pinned in Task 1 SQL & Task 3 tests.
- **Dual-wallet deadlock & double-settlement prevention**: `confirm_equipment_return` locks `resident_wallets` in ascending `user_id` order and is idempotent on already-returned transactions; `settle_booking_payment` locks `equipment_transactions FOR UPDATE` and rejects already-confirmed deposits — pinned in Task 1 SQL.

---

### Task 1: Supabase Migration — Early Return, Proof Photos, Wallets, Trust Points, Tier Discounts & Level 2 Gate

**Files:**
- Create: `supabase/migrations/20261208020000_early_return_trust_points_and_wallet.sql`

**Interfaces:**
- Consumes: Existing tables `user_accounts`, `equipment_listings`, `equipment_requests`, `equipment_transactions`, `equipment_calendar`, and helpers `active_resident_id()`, `is_active_hulam_web_or_system_admin()`, `compute_hulam_service_fee(text, numeric)`.
- Produces:
  - Storage bucket `return-proofs` with participant-only `INSERT`/`SELECT` RLS policies.
  - Columns on `equipment_transactions`: `early_return_requested_at`, `early_return_note`, `borrower_return_photo_path`, `lender_return_photo_path`, `discount_percent`, `original_deposit_amount`, `original_rental_fee`, `trust_points_used`, `deposit_is_refundable`.
  - Tables: `resident_wallets(user_id, xp, trust_points, balance_php, updated_at)`, `trust_point_transactions`, `wallet_transactions`.
  - RPCs:
    - `hulam_level_for_xp(p_xp integer) RETURNS TABLE (level integer, level_title text, discount_percent smallint, floor_xp integer, next_level_xp integer)`
    - `get_my_wallet_summary() RETURNS TABLE (user_id bigint, xp integer, trust_points integer, balance_php numeric, level integer, level_title text, discount_percent smallint, floor_xp integer, next_level_xp integer, can_publish_paid_rentals boolean)`
    - `get_my_wallet_activity(p_limit integer DEFAULT 30) RETURNS TABLE (kind text, amount_label text, description text, created_at timestamptz, request_id bigint)`
    - `request_early_return(target_request_id bigint, note text DEFAULT NULL, proof_photo_path text DEFAULT NULL) RETURNS void`
    - `confirm_equipment_return(target_request_id bigint, proof_photo_path text DEFAULT NULL) RETURNS void`
    - `settle_booking_payment(target_request_id bigint, use_trust_points_for_deposit boolean DEFAULT false, use_wallet_balance boolean DEFAULT false) RETURNS TABLE (payment_status text, deposit_confirmed boolean, remaining_payable numeric)`
    - Updated `create_equipment_listing(...)`, `request_equipment_listing(...)`, `review_resident_verification(...)`, and `advance_equipment_request(bigint, text)`.

- [ ] **Step 1: Create `supabase/migrations/20261208020000_early_return_trust_points_and_wallet.sql`**

Implement the complete, idempotent migration inside a single `BEGIN; ... COMMIT;` transaction covering:
1. `return-proofs` bucket (`public = false`, `file_size_limit = 5242880`, JPEG/PNG/WebP) + `can_upload_return_proof(text)` and `can_read_return_proof(text)` RLS policies.
2. `ALTER TABLE public.equipment_transactions` adding all 9 columns, updating the `payment_method` check constraint to allow `('paymongo', 'in_person', 'trust_points', 'wallet', 'trust_points_and_wallet')`, and granting `SELECT` on the new columns to `authenticated`.
3. `resident_wallets`, `trust_point_transactions`, `wallet_transactions` tables with RLS enabled, `REVOKE ALL`, owner-read policies, and backfill from existing `user_accounts`, `equipment_listings`, `equipment_requests`, and `equipment_transactions`.
4. `hulam_level_for_xp`, `ensure_resident_wallet`, and `award_resident_xp_and_points` internal helpers (revoked from `PUBLIC`, `anon`, `authenticated`).
5. Trigger `enforce_level2_for_paid_rentals` on `equipment_listings` + check inside `create_equipment_listing` rejecting `'rent'` / `'both'` when `xp < 150` (`ERRCODE = '42501'`).
6. Updated `advance_equipment_request`: `'approve'` applies borrower's `discount_percent` to `deposit_amount` & `agreed_rental_fee` (snapshotting originals) and computes `service_fee` on discounted rental fee; `'return'` delegates to `confirm_equipment_return(target_request_id, NULL)`.
7. `request_early_return`, `confirm_equipment_return` (lender-only, locks wallets in ascending `user_id` order, credits lender rental earning & borrower refundable deposit, awards on-time return & completed-lend EXP + Trust Points), `settle_booking_payment`, `get_my_wallet_summary`, `get_my_wallet_activity`.
8. Update `review_resident_verification`, `request_equipment_listing`, and `create_equipment_listing` to award EXP + Trust Points via `award_resident_xp_and_points`.

- [ ] **Step 2: Validate migration SQL**

Run a syntax/structure check on `supabase/migrations/20261208020000_early_return_trust_points_and_wallet.sql` (using local `psql` / `supabase` if available, plus verifying balanced `BEGIN`/`COMMIT`, `$$` delimiters, `REVOKE`/`GRANT`, and lock order).

---

### Task 2: Flutter Wallet, Trust Points & Tier Discount Model + Profile UI

**Files:**
- Create: `mobile/lib/resident_wallet.dart`
- Modify: `mobile/lib/resident_achievements.dart`
- Modify: `mobile/lib/resident_profile.dart`
- Create: `mobile/test/resident_wallet_test.dart`
- Modify: `mobile/test/resident_achievements_test.dart`

**Interfaces:**
- Consumes: Task 1 RPCs `get_my_wallet_summary` and `get_my_wallet_activity`.
- Produces:
  - `ResidentWalletSummary` (`xp`, `trustPoints`, `balancePhp`, `level`, `levelTitle`, `discountPercent`, `floorXp`, `nextLevelXp`, `canPublishPaidRentals`, `fromRow`, `fallbackFromProgress`).
  - `WalletActivityEntry` (`kind`, `amountLabel`, `description`, `createdAt`, `requestId`).
  - `fetchResidentWalletSummary(SupabaseClient client)` -> `Future<ResidentWalletSummary?>`.
  - `HulamWalletCard` widget & `showResidentWalletHistorySheet(BuildContext, SupabaseClient, ResidentWalletSummary)`.
  - `NeighborProgress.compute(..., {int? persistedXp, int? trustPoints})` exposing `discountPercent`, `trustPoints`, and `canPublishPaidRentals`.

- [ ] **Step 1: Write failing tests in `mobile/test/resident_achievements_test.dart` and `mobile/test/resident_wallet_test.dart`**

Add tests asserting:
- Tier discount mapping: Level 1 (`0%`), Level 2 (`5%`), Level 3 (`10%`), Level 4 (`15%`).
- `canPublishPaidRentals` is `false` at Level 1 (`< 150 EXP`) and `true` at Level 2+ (`>= 150 EXP`).
- Spending Trust Points does not demote Level: `NeighborProgress.compute(..., persistedXp: 150, trustPoints: 40)` reports `level == 2`, `discountPercent == 5`, `trustPoints == 40`, `canPublishPaidRentals == true`.
- `HulamWalletCard` renders formatted On-App Balance (`₱250`), Trust Points (`120 pts`), and tier discount chip (`Level 2 · 5% off`).

- [ ] **Step 2: Run tests to verify they fail**

Run: `cd mobile && flutter test test/resident_achievements_test.dart test/resident_wallet_test.dart`
Expected: FAIL (missing `resident_wallet.dart` and new `NeighborProgress` fields).

- [ ] **Step 3: Implement `mobile/lib/resident_wallet.dart` and update `mobile/lib/resident_achievements.dart` + `mobile/lib/resident_profile.dart`**

- Update `NeighborProgress` in `resident_achievements.dart` with `discountPercent`, `trustPoints`, `canPublishPaidRentals`, optional `persistedXp` / `trustPoints` parameters, and display the tier discount + Trust Points badge inside `HulamNeighborJourneyCard`.
- Create `resident_wallet.dart` with `ResidentWalletSummary`, `WalletActivityEntry`, `fetchResidentWalletSummary`, `HulamWalletCard`, and `showResidentWalletHistorySheet`.
- Update `resident_profile.dart` to fetch `ResidentWalletSummary` alongside profile counts (gracefully falling back to computed progress if RPC is absent in mocks), render `HulamWalletCard` above `Neighbor Journey`, and pass persisted `xp` / `trustPoints` to `NeighborProgress.compute`.

- [ ] **Step 4: Run tests to verify they pass**

Run: `cd mobile && flutter test test/resident_achievements_test.dart test/resident_wallet_test.dart`
Expected: PASS.

---

### Task 3: Flutter Level 2 Onboarding Gate in Listing Editor

**Files:**
- Modify: `mobile/lib/resident_owner_listings.dart`
- Modify: `mobile/test/resident_owner_listings_test.dart`

**Interfaces:**
- Consumes: `ResidentWalletSummary`, `fetchResidentWalletSummary` from `resident_wallet.dart`.
- Produces: Level 2 lock UI in `ResidentOwnerListingsScreen` / listing editor sheet (restricting `offer_type` to `'borrow'` while Level 1, displaying remaining EXP to Level 2 and policy coverage note).

- [ ] **Step 1: Write failing widget test in `mobile/test/resident_owner_listings_test.dart`**

Add a test verifying that when a resident is Level 1 (`xp: 50`, `canPublishPaidRentals: false`), the listing editor locks paid rental options (`Rent` / `Borrow or Rent`) with an inline notice explaining the 150 EXP Level 2 requirement while allowing `Borrow` submission and noting full HULAM policy coverage; and when Level 2 (`xp: 150`, `canPublishPaidRentals: true`), paid rental options are enabled.

- [ ] **Step 2: Run test to verify it fails**

Run: `cd mobile && flutter test test/resident_owner_listings_test.dart`
Expected: FAIL (new test fails because Level 1 gate is not yet shown).

- [ ] **Step 3: Implement Level 2 onboarding gate in `mobile/lib/resident_owner_listings.dart`**

Load `ResidentWalletSummary` when opening/loading owner listings (defaulting to unlocked only when RPC is unavailable in legacy mocks, or locking when `canPublishPaidRentals == false`), disable `rent`/`both` segments for Level 1 accounts with a clear progress banner (`Reach Level 2 (150 EXP) to publish paid rentals — X EXP to go. Free borrow listings are still protected by HULAM deposit & return policies.`), and surface Postgres `42501` error text cleanly if rejected server-side.

- [ ] **Step 4: Run tests to verify they pass**

Run: `cd mobile && flutter test test/resident_owner_listings_test.dart`
Expected: PASS.

---

### Task 4: Flutter Early Return Request, Optional Proof Photos & Trust Points / Balance Settlement

**Files:**
- Create: `mobile/lib/return_proof_photos.dart`
- Modify: `mobile/lib/hulam_formatters.dart`
- Modify: `mobile/lib/resident_handover_pass.dart`
- Modify: `mobile/lib/resident_request_history.dart`
- Modify: `mobile/test/resident_handover_pass_test.dart`

**Interfaces:**
- Consumes: Task 1 RPCs (`request_early_return`, `confirm_equipment_return`, `settle_booking_payment`), `return-proofs` bucket, and `ResidentWalletSummary` from Task 2.
- Produces:
  - `kReturnProofsBucket = 'return-proofs'`, `pickAndUploadReturnProofPhoto(...)`, and `ReturnProofPhotoPreview` in `return_proof_photos.dart`.
  - Extended `HandoverPassData` fields: `earlyReturnRequestedAt`, `earlyReturnNote`, `borrowerReturnPhotoPath`, `lenderReturnPhotoPath`, `discountPercent`, `originalDepositAmount`, `originalRentalFee`, `trustPointsUsed`, `depositIsRefundable`.
  - Step 2 settlement options (Trust Points non-refundable deposit toggle, Pay with On-App Balance button, PayMongo GCash button) and Step 4 borrower early-return sheet + lender return-confirmation sheet (both with optional photo proof).

- [ ] **Step 1: Write failing tests in `mobile/test/resident_handover_pass_test.dart`**

Add tests asserting:
- Released booking for **borrower** shows `Request early return` action and never shows `Confirm item returned` / `Mark item returned`.
- Released booking with `early_return_requested_at != null` shows `Early return requested` banner for both borrower and lender (including note when present), and lender sees `Confirm item returned`.
- Approved awaiting-deposit booking displays tier discount (`5% Level 2 discount`), Trust Points non-refundable deposit option when sufficient points are available, and On-App Balance payment option when sufficient balance is available.
- Returned booking with `deposit_is_refundable == false` displays non-refundable Trust Points deposit note instead of refundable deposit note.

- [ ] **Step 2: Run tests to verify they fail**

Run: `cd mobile && flutter test test/resident_handover_pass_test.dart`
Expected: FAIL.

- [ ] **Step 3: Implement `return_proof_photos.dart` and update `hulam_formatters.dart`, `resident_handover_pass.dart`, and `resident_request_history.dart`**

- Add `return_proof_photos.dart` using `image_picker` (camera/gallery, compressed JPEG, max 5 MB) uploading to `return-proofs/<requestId>/<role>_<ts>.jpg` and signed-URL image preview with graceful error fallback.
- Update `kHandoverRequestSelect` in `hulam_formatters.dart` with the new `equipment_transactions` columns.
- Update `HandoverPassData` and `ResidentHandoverPassScreen` in `resident_handover_pass.dart`:
  - Step 2: show tier discount savings badge when `discountPercent > 0`, show borrower's Trust Points (`1 pt = ₱1`, non-refundable) & On-App Balance settlement actions calling `settle_booking_payment`, alongside PayMongo GCash.
  - Step 4 (borrower): **Request early return** button opening a bottom sheet with optional note and optional proof photo, calling `request_early_return`.
  - Step 4 (lender): highlighted **Early return requested** card (with timestamp, note, and borrower photo preview if attached) + **Confirm item returned** button opening a confirmation sheet with optional lender proof photo, calling `confirm_equipment_return`.
  - Returned state: display any attached return proof photos and clear deposit settlement copy (refunded to On-App Balance vs. non-refundable Trust Points).
- Update `resident_request_history.dart` to show an `Early return requested` cue on active cards when `earlyReturnRequestedAt != null`.

- [ ] **Step 4: Run tests to verify they pass**

Run: `cd mobile && flutter test test/resident_handover_pass_test.dart test/resident_request_history_test.dart`
Expected: PASS.

---

### Task 5: Full Verification & PayMongo Compatibility Check

**Files:**
- Verify: `supabase/functions/create-paymongo-checkout/index.ts` (confirm `deposit_amount = 0` when deposit is covered by Trust Points still produces valid PayMongo line items for `agreed_rental_fee + service_fee`)
- Verify: All Dart files in `mobile/`

- [ ] **Step 1: Check `create-paymongo-checkout/index.ts` compatibility**

Verify lines 101–160 handle `deposit_amount == 0` with `agreed_rental_fee > 0` cleanly (already skips `depositCentavos > 0` line item when 0; check `depositAmount = Number(claim.deposit_amount ?? 100)` handles `0` properly — `0 ?? 100` is `0` in JS/TS!).

- [ ] **Step 2: Run Dart formatter, static analyzer, and full Flutter test suite**

Run:
```bash
cd mobile && dart format --output=none --set-exit-if-changed lib test && flutter analyze && flutter test
```
Expected: 0 formatting diffs, 0 analyzer issues, all Flutter tests pass.
