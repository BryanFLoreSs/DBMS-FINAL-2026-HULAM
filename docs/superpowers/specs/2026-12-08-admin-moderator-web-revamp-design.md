# HULAM Admin & Moderator Web Revamp + Business & System Performance Design

**Date:** 2026-12-08  
**Branch base:** `development`  
**Scope:** Full project — Supabase RBAC/analytics/telemetry migrations, revamped modular `admin-web/` with isolated Admin and Moderator portals, and lightweight Web + Flutter telemetry hooks.

---

## 1. Intent & Why

Today, `admin-web/` is a single ~2,000-line file (`admin-web/src/main.jsx`) that serves both `administrator` (System Admin) and `web_admin` (acting as a moderator) through the same flat table UI. While basic role checks exist in Postgres (`20261125000400_admin_rbac_web_admin.sql`), two major gaps remain:

1. **No clear operational vs. business separation:** System Admins have no dedicated business intelligence view (revenue trends, rental GMV, deposit flow, category demand, verification funnel, overdue risk, or moderator throughput), while `web_admin` users still have database-level read access to platform fee summaries (`admin_service_fee_summary`) and `payment_events`, yet cannot help with Barangay ID verification.
2. **No App & Web Performance visibility (APM / System Health):** Neither the Flutter mobile app nor `admin-web` reports runtime errors, API latency, or service health, leaving administrators blind to crashes, slow screens, or PayMongo webhook failures.

This revamp separates **Admin** (business performance, system health, governance) from **Moderator** (fast day-to-day queues) with strict database-enforced security boundaries and zero third-party telemetry dependencies.

---

## 2. Goals, Non-Goals, and Anti-Goals

### Goals
- **Strict Admin vs. Moderator separation** in both UX and PostgreSQL RLS/RPCs.
- **Business Performance Dashboard (Admin-only):** Revenue & 5% service fees, paid rental GMV, PayMongo deposit volume, time-series trends, resident signup-to-verified funnel, borrow vs. rent mix, category demand, top owners, overdue rate, borrower ratings, and moderator throughput/turnaround.
- **System Health & App/Web Performance (Admin-only):** Live Supabase service probes (DB latency, Auth, Storage, PayMongo webhook health) plus built-in telemetry (`app_telemetry_events`) collecting sanitized errors and timings from both `admin-web` and the Flutter mobile app.
- **Queue-First Moderator Workspace:** Listing review queue, Resident Barangay ID verification queue, and active/overdue transaction watchlist — with zero access to platform financials, telemetry, or account governance.
- **Modular, maintainable `admin-web/` codebase** aligned with HULAM’s Forest Green (`#193E31`) design tokens.

### Non-Goals
- **No deposit refund / owner payout ledger** in this phase (PayMongo payout/refund workflows require separate financial settlement rules).
- **No third-party APM/SaaS integrations** (e.g., Sentry, PostHog, Datadog).
- **No changes to resident booking, chat, or PayMongo checkout business rules** in the Flutter app (only adding non-blocking telemetry hooks).
- **No breaking rename of the `web_admin` database enum/check value** — keep `account_role = 'web_admin'` in Postgres and present it as **Moderator** in the UI so existing migrations, tests, and accounts remain intact.

### Anti-Goals
- **Security by UI hiding:** Never rely on hiding tabs or routes to protect business analytics, payment events, telemetry, or account controls. Every restricted read/write must fail with SQLSTATE `42501` in PostgreSQL for `web_admin` and `resident` JWTs.
- **Telemetry breaking UX:** Telemetry logging must never block, slow down, or throw visible errors in the Flutter app or web dashboard, and must never log passwords, tokens, emails, or Barangay ID images.
- **Deployment drift:** Avoid duplicating auth/Supabase/UI code across two separate frontend repositories.

---

## 3. Constraints

- **Database & Security (`AGENTS.md`):**
  - All schema/RLS/RPC changes must be added as new versioned migrations in `supabase/migrations/` (never edit previously applied migrations).
  - Preserve pessimistic row locking (`FOR UPDATE`) established in `20261206000000_pessimistic_locking_hardening.sql` when updating `review_resident_verification`.
  - Keep all secrets, service-role keys, and credentials out of source files and Git; clients use the Supabase publishable key + user JWT over HTTPS.
- **Tech Stack:**
  - `admin-web/`: Vite 8 + React 19 + `@supabase/supabase-js` v2, deployed on Vercel (`admin-web` root directory).
  - `mobile/`: Flutter / Dart Android app using `supabase_flutter`.
- **Visual System:**
  - Preserve HULAM’s Forest Green (`#193E31`), light canvas (`#F4F6F4`), high-contrast ink (`#121C17`), and disciplined zero-layout-shift operational styling from `admin-web/src/style.css`.

---

## 4. Approaches Considered

### Approach A (Selected — Hardened): Single Modular Web App with Code-Split Portals + Built-in Supabase Telemetry
- **Architecture:** Modularize `admin-web/` into distinct lazy-loaded (`React.lazy`) portals: `/admin/*` (`administrator`) and `/moderator/*` (`web_admin`, also accessible to `administrator` if needed). Enforce all boundaries in Supabase RLS + `SECURITY DEFINER` RPCs. Store lightweight app/web telemetry in Supabase (`app_telemetry_events`).
- **Security Profile (Why Selected):**
  - Real authorization lives in PostgreSQL RLS/RPCs, so direct PostgREST calls from a `web_admin` JWT are rejected with `42501`.
  - `React.lazy` code-splitting ensures a Moderator’s browser never downloads Admin Portal JS chunks.
  - Built-in Supabase telemetry keeps all operational/error data inside the project’s own database with zero third-party data sharing or extra DSN/API keys.
  - Single deployment eliminates security-patch drift between two frontend codebases.
- **Trade-offs:** Telemetry is lighter than Sentry (tracks error counts, messages, route/screen, and latency rather than full source-mapped stack replays), which is well-suited for HULAM’s operations and classroom/production demo.

### Approach B (Rejected): Two Separate Web Deployments (`admin-web/` + `moderator-web/`) + External APM (Sentry)
- **Architecture:** Separate Vite apps and Vercel deployments for Admin and Moderators, plus Sentry SDKs in Flutter and React.
- **Trade-offs:** Provides physical domain isolation and deeper crash stack traces, but doubles deployment/maintenance overhead, duplicates auth and UI components (risking security-fix drift), and sends error telemetry to an external third-party service with extra keys to manage.

---

## 5. System Design

### 5.1 Database & RBAC Layer (`supabase/migrations/`)

Add a new migration (e.g. `20261208000000_admin_moderator_split_analytics_and_telemetry.sql`) with four cohesive parts:

#### A. Tighten Admin-Only Financial, Payment & Transaction Access
- **`public.admin_service_fee_summary()`:** Change guard from `is_active_hulam_web_or_system_admin()` to `is_active_hulam_administrator()`, raising `42501` if called by non-administrators (convert to `plpgsql` `SECURITY DEFINER` so unauthorized callers get an explicit `42501` error rather than an empty row).
- **`public.payment_events` RLS policy (`administrator_read_payment_events`):** Restrict `SELECT` to `public.is_active_hulam_administrator()` only.
- **`public.equipment_transactions` RLS policy (`administrator_read_transactions`):** Restrict `SELECT` to `public.is_active_hulam_administrator()` only so `web_admin` JWTs cannot query raw financial columns (`service_fee`, `agreed_rental_fee`, `deposit_amount`) directly via PostgREST.
- **`public.moderator_list_watchlist(page_limit integer DEFAULT 200, page_offset integer DEFAULT 0)`:** `SECURITY DEFINER` RPC guarded by `is_active_hulam_web_or_system_admin()`. Returns operational handover fields only (`transaction_id`, `request_id`, `listing_id`, `item_name`, `borrower_name`, `owner_name`, `request_type`, `requested_start_date`, `requested_end_date`, `transaction_status`, `payment_status`, `released_at`, `return_due_at`, `returned_at`) — explicitly omitting `service_fee`, `agreed_rental_fee`, and `deposit_amount`.

#### B. Moderator Barangay ID Verification Access
- **Storage policy (`resident_or_admin_read_id` on `storage.objects`):** Update `bucket_id = 'resident-ids'` `SELECT` policy to allow `public.owns_resident_id_object(name) OR public.is_active_hulam_web_or_system_admin()`.
- **`public.moderator_list_verification_queue(page_limit integer DEFAULT 200, page_offset integer DEFAULT 0)`:** `SECURITY DEFINER` RPC guarded by `is_active_hulam_web_or_system_admin()`. Returns only `account_role = 'resident'` rows with minimal operational columns: `user_id`, `full_name`, `account_status`, `verification_status`, `id_document_path`, `verification_notes`, `registered_at`, `verified_at`. Explicitly excludes `email`, `web_admin`, and `administrator` rows.
- **`public.review_resident_verification(target_user_id bigint, decision text, notes text DEFAULT NULL)`:** Update (preserving `FOR UPDATE` locking) so:
  - Both `administrator` and active `web_admin` can call it.
  - `web_admin` callers may only review `account_role = 'resident'` rows whose current `verification_status IN ('pending', 'rejected')`. Attempting to review a `web_admin`/`administrator` or revoke an already-`verified` resident raises `42501` (only `administrator` can revoke a verified resident, preventing moderators from suspending active residents).
  - Records `verified_by = reviewer_id` so Admin analytics can measure moderator ID verification throughput.

#### C. Admin-Only Business Performance RPC
- **`public.admin_business_analytics(range_days integer DEFAULT 30)`:** `SECURITY DEFINER` RPC returning `jsonb`, strictly guarded by `IF NOT public.is_active_hulam_administrator() THEN RAISE EXCEPTION ... USING ERRCODE = '42501'`. (`range_days <= 0` or `NULL` means all-time; otherwise filters flow metrics to `CURRENT_TIMESTAMP - make_interval(days => range_days)`.)
- **Metric definitions & window scoping (Builder/Architect calls):**
  - *Flow metrics (filtered by `range_days`):*
    - `revenue.collected_service_fees` (`paid_at`), `revenue.paid_rental_gmv` (`paid_at`), `revenue.total_deposits_settled` (sum of `deposit_amount` where `payment_status = 'paid'`, by `paid_at`), `revenue.paid_transaction_count` (`paid_at`), `revenue.trend` (daily buckets in `Asia/Manila` of `{ bucket_date, service_fees, rental_gmv, booking_count }`).
    - `marketplace`: `borrow_requests`, `rent_requests`, `requests_approved`, `requests_declined`, `requests_cancelled`, `requests_pending` (by `submitted_at`); `by_category.request_count` & `rental_gmv`; `top_owners` (top 10 by completed transactions & paid rental GMV).
    - `moderator_performance`: array of `{ user_id, full_name, account_role, listings_approved, listings_rejected, ids_verified, avg_review_hours }` — counts listing reviews by `reviewed_at`, counts `ids_verified` as `verification_status = 'verified'` rows by `verified_at`, and computes `avg_review_hours` from `equipment_listings.posted_at` to each listing's **first** `listing_reviews.reviewed_at`.
  - *Current-state snapshots (always live, unfiltered by `range_days`):*
    - `revenue.pending_service_fees` (unpaid/pending non-returned transactions), `revenue.active_deposits_held` (sum of `deposit_amount` where `payment_status = 'paid' AND transaction_status IN ('awaiting_release', 'released')`).
    - `funnel`: `total_residents`, `id_pending`, `id_verified`, `id_rejected`, `active_owners` (residents with >=1 listing), `active_borrowers` (residents with >=1 request).
    - `marketplace`: `listings_total`, `listings_pending`, `listings_approved`, `listings_rejected`, `by_category.listing_count`.
    - `risk_and_trust`: `released_count`, `overdue_count`, `unpaid_awaiting_release`, `returned_count` (within `range_days`), `avg_borrower_rating`, `total_ratings`.

#### D. Built-in App & Web Telemetry + System Health
- **Table `public.app_telemetry_events`:**
  - `event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY`
  - `source text NOT NULL CHECK (source IN ('web_admin', 'web_moderator', 'mobile_flutter'))`
  - `event_type text NOT NULL CHECK (event_type IN ('error', 'api_timing', 'page_load', 'screen_load'))`
  - `name text NOT NULL` (capped to 120 chars; e.g., route, screen, or RPC name)
  - `duration_ms integer CHECK (duration_ms IS NULL OR (duration_ms >= 0 AND duration_ms <= 600000))`
  - `status_code text` (capped to 32 chars)
  - `error_message text` (capped to 500 chars)
  - `metadata jsonb NOT NULL DEFAULT '{}'::jsonb` (capped to <= 2 KB serialized)
  - `actor_user_id bigint REFERENCES public.user_accounts (user_id) ON DELETE SET NULL`
  - `created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP`
  - Indexes on `(created_at DESC)`, `(source, event_type, created_at DESC)`, and `(actor_user_id, created_at DESC)`.
- **RLS on `app_telemetry_events`:** Enabled. `SELECT` policy allows ONLY `public.is_active_hulam_administrator()`. No direct `INSERT`/`UPDATE`/`DELETE` grants to `authenticated` or `anon`.
- **Write RPC `public.log_app_telemetry(p_source text, p_event_type text, p_name text, p_duration_ms integer DEFAULT NULL, p_status_code text DEFAULT NULL, p_error_message text DEFAULT NULL, p_metadata jsonb DEFAULT '{}'::jsonb)`:**
  - `SECURITY DEFINER`, granted to `authenticated` only.
  - Resolves `actor_user_id` and `account_role` strictly from `auth.uid()` (never accepts a caller-supplied user ID).
  - **Role-to-source enforcement:** `p_source = 'web_admin'` requires `administrator`; `p_source = 'web_moderator'` requires `administrator` or `web_admin`; `p_source = 'mobile_flutter'` is allowed for any active authenticated user. Mismatches raise `42501`.
  - **DB-level flood protection:** If the caller has already logged >= 60 events in the last 60 seconds, silently return without inserting (prevents table-bloat floods without breaking client UX).
  - Truncates `name` (120), `status_code` (32), `error_message` (500), and drops `metadata` to `{}` if serialized length exceeds 2048 bytes.
- **Read RPC `public.admin_system_health_summary(range_hours integer DEFAULT 24)`:**
  - Strictly `is_active_hulam_administrator()` (`42501` otherwise).
  - Returns `jsonb` with:
    - `db_counts`: row counts for `user_accounts`, `equipment_listings`, `equipment_requests`, `equipment_transactions`, `payment_events`, `app_telemetry_events`.
    - `telemetry_by_source`: error count, timing count, `p50_ms`, `p95_ms` grouped by `source` within `range_hours`.
    - `paymongo_health`: counts of `payment_events` grouped by `status` / `event_type` within `range_hours` + latest event timestamp.
    - `recent_errors`: latest 50 `event_type = 'error'` rows (`event_id`, `source`, `name`, `status_code`, `error_message`, `created_at`).
- **Maintenance RPC `public.admin_prune_telemetry(keep_days integer DEFAULT 30)`:**
  - `is_active_hulam_administrator()` only; deletes rows older than `keep_days` (minimum 1 day) and returns deleted count.

---

### 5.2 Web Frontend Architecture (`admin-web/`)

Refactor `admin-web/src/main.jsx` into a modular structure with Vite automatic code-splitting:

```text
admin-web/src/
├── main.jsx                       # App bootstrap, auth session, role router
├── style.css                      # Shared design tokens + portal layout/chart styles
├── lib/
│   ├── supabase.js                # Supabase client init
│   ├── formatters.js              # Peso, Manila dates, CSV helpers
│   ├── admin_helpers.js           # Pure RBAC, filter, search, analytics helpers
│   └── telemetry.js               # Client error/timing reporter + live health probes
├── auth/
│   └── AuthScreens.jsx            # Login, ResetRequestForm, UpdatePasswordForm
├── components/
│   ├── SharedUi.jsx               # BrandMark, Badge, StatusAlert, ConfirmDialog, AnchoredPopover
│   ├── ListingPhotos.jsx          # PhotoThumb, ListingPhotos
│   ├── ResidentIdPreviewModal.jsx # Barangay ID modal (shared by Admin & Moderator)
│   └── Charts.jsx                 # Lightweight accessible SVG/CSS charts (trend, bar, donut/funnel)
├── portals/
│   ├── admin/                     # Lazy-loaded ONLY for account_role === 'administrator'
│   │   ├── AdminLayout.jsx        # Sidebar shell ("HULAM Admin · System Admin")
│   │   ├── BusinessOverview.jsx   # Revenue, GMV, funnel, category demand, top owners, mod scorecard
│   │   ├── SystemHealthView.jsx   # Live probes, mobile/web latency & errors, PayMongo webhook health
│   │   ├── AccountsView.jsx       # Full resident/moderator account management + CSV
│   │   ├── ListingsView.jsx       # Full listing review + CSV
│   │   └── TransactionsView.jsx   # Transaction ledger + PayMongo payment_events subtab + CSV
│   └── moderator/                 # Lazy-loaded for 'web_admin' (and accessible to 'administrator')
│       ├── ModeratorLayout.jsx    # Queue-first shell ("HULAM Moderator · Operations")
│       ├── ListingQueueView.jsx   # Pending/approved/rejected listings moderation
│       ├── IdQueueView.jsx        # Barangay ID verification queue (uses moderator_list_verification_queue)
│       └── WatchlistView.jsx      # Overdue & unpaid active transactions (no revenue summary cards)
```

#### Routing & Access Rules
- Clean client-side routing (`/admin/...` and `/moderator/...`, with `admin-web/vercel.json` SPA rewrite to `/index.html`).
- On sign-in:
  - `administrator` defaults to `/admin/overview` (and may open `/moderator/...` if they want to work queues directly).
  - `web_admin` is routed exclusively to `/moderator/listings`. Navigating to any `/admin/*` URL immediately redirects to `/moderator/listings` without loading the lazy `AdminLayout` chunk.
  - `resident` or inactive accounts see the existing `"Administrator access required"` screen.

---

### 5.3 Telemetry Instrumentation (Web + Flutter)

- **Web (`admin-web/src/lib/telemetry.js`):**
  - Attaches `window.addEventListener('error', ...)` and `window.addEventListener('unhandledrejection', ...)`.
  - Provides `trackTiming(name, durationMs, metadata)` for key Supabase RPC/table fetches and portal navigation loads.
  - Provides `runLiveHealthProbes(client)` for the System Health view: measures live round-trip latency for DB (`SELECT` ping), Auth (`getSession`), Storage (`list` check), and recent PayMongo webhook freshness.
  - Throttles duplicate errors in-memory (e.g., max 1 identical error per 60s per tab) and silently swallows telemetry failures.
- **Flutter (`mobile/lib/app_telemetry.dart`):**
  - Lightweight singleton `AppTelemetry` wired in `mobile/lib/main.dart` (`FlutterError.onError` and `PlatformDispatcher.instance.onError`) plus an optional helper `AppTelemetry.measure(name, action)` for key API flows (catalog search, booking request, PayMongo checkout).
  - Sends to `log_app_telemetry` with `source = 'mobile_flutter'` only when signed in, throttled, and strictly wrapped in `try/catch` so it can never disrupt resident UX.

---

## 6. Verification Plan

1. **Database RBAC & Security Verification (`supabase/tests/verify_admin_moderator_revamp.sql`):**
   - Runs inside `BEGIN; ... ROLLBACK;`.
   - Verifies `web_admin` receives `42501` on: `admin_business_analytics`, `admin_system_health_summary`, `admin_service_fee_summary`, `admin_prune_telemetry`, `admin_list_resident_accounts`, `admin_delete_resident_account`, `set_resident_web_admin_role`, and `0` rows on direct `SELECT` from `equipment_transactions`, `payment_events`, and `app_telemetry_events`.
   - Verifies `web_admin` succeeds on `moderator_list_watchlist()` (without financial columns), `moderator_list_verification_queue()` (returning only `resident` rows, no `web_admin`/`administrator` rows), and `review_resident_verification()` for a `pending` resident, while failing with `42501` if targeting an already-`verified` resident, `web_admin`, or `administrator`.
   - Verifies `authenticated` resident can call `log_app_telemetry('mobile_flutter', ...)` and `actor_user_id` is derived from `auth.uid()`, gets `42501` if attempting to forge `source = 'web_admin'` or `'web_moderator'`, and gets `0` rows on `SELECT` from `app_telemetry_events`.
   - Verifies `administrator` succeeds on `admin_business_analytics()`, `admin_system_health_summary()`, and `admin_prune_telemetry()`.
2. **Frontend Unit Tests & Build (`admin-web/`):**
   - `npm test` covering RBAC helpers, route guards, analytics formatting, and filter/search helpers.
   - `npm run build` verifying zero errors and confirming separate JS chunks for Admin vs. Moderator in `dist/assets/`.
3. **Mobile Static Analysis & Tests (`mobile/`):**
   - `flutter analyze` and `flutter test` after adding `app_telemetry.dart` and wiring `main.dart`.

---

## 7. Decisions Left to the Builder

- Exact SVG chart dimensions, responsive breakpoints, and tooltip styling within the `#193E31` design system.
- Exact client-side telemetry throttle/deduplication window and batching mechanics.
- Exact `admin-web/vercel.json` rewrite rules for SPA routing.
- Whether `TransactionsView` displays `payment_events` as a sub-tab or expandable audit drawer.
