# HULAM Admin & Moderator Web Revamp + Business & System Performance Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Split HULAM's web app into strictly isolated **Admin** (business analytics, system health/APM, account governance) and **Moderator** (listing review, Barangay ID verification, handover watchlist) portals backed by hardened PostgreSQL RLS/RPCs and lightweight built-in Web + Flutter telemetry.

**Architecture:** One modular Vite + React 19 app (`admin-web/`) with `React.lazy` route/bundle splitting (`/admin/*` vs. `/moderator/*`) so Moderators never download Admin UI chunks, paired with a versioned Supabase migration that closes all financial/telemetry PostgREST leaks (`42501` for `web_admin`), enables safe Moderator ID verification, adds `admin_business_analytics` + `app_telemetry_events` + `admin_system_health_summary`, and wires non-blocking telemetry into `admin-web` and `mobile/`.

**Tech Stack:** PostgreSQL / Supabase (RLS, PL/pgSQL `SECURITY DEFINER` RPCs, Storage policies), Vite 8 + React 19 + `@supabase/supabase-js` v2 (`admin-web/`), Node test runner (`node --test`), Flutter / Dart (`mobile/`).

**Spec:** [docs/superpowers/specs/2026-12-08-admin-moderator-web-revamp-design.md](../specs/2026-12-08-admin-moderator-web-revamp-design.md)

## Global Constraints

- Enforce every security boundary in PostgreSQL RLS and `SECURITY DEFINER` RPCs (`SQLSTATE 42501` on violation); never rely on UI hiding.
- Keep `account_role` database values as `'resident'`, `'web_admin'`, and `'administrator'` (display `'web_admin'` as **Moderator** in UI) for backward compatibility.
- Preserve `FOR UPDATE` pessimistic row locking and `lock_timeout = '5s'` in `review_resident_verification`.
- Keep all secrets, service-role keys, passwords, and PII out of source files, telemetry payloads, and Git.
- Telemetry must never block, crash, or surface visible errors in `admin-web` or `mobile/`.
- Preserve HULAM's Forest Green (`#193E31`) visual tokens and zero-layout-shift operational design in `admin-web/src/style.css`.
- Add database changes only as new versioned migrations in `supabase/migrations/`; never edit previously applied migrations.

## Review Focus

1. **Direct PostgREST financial leak to `web_admin`:** A `web_admin` JWT querying `equipment_transactions`, `payment_events`, or `admin_service_fee_summary()` directly must get `0` rows or `42501` (verified in Task 1).
2. **Moderator revoking an already-`verified` resident:** A `web_admin` calling `review_resident_verification` on a `verified` resident (or any `web_admin`/`administrator`) must fail with `42501` so Moderators cannot suspend active residents (verified in Task 1 & Task 2).
3. **Telemetry source spoofing & flood protection:** A `resident` calling `log_app_telemetry` with `p_source = 'web_admin'` or `'web_moderator'` must fail with `42501`, and >60 events/user/minute must silently no-op without error (verified in Task 1).
4. **Moderator URL navigation to `/admin/*`:** Navigating directly to `/admin/overview` or `/admin/health` as `web_admin` must redirect immediately to `/moderator/listings` without loading the lazy `AdminLayout` chunk (verified in Task 2 & Task 5).
5. **Offline / unauthenticated Flutter telemetry:** When `SupabaseClient` has no active session or the RPC throws a network error, `AppTelemetry` must silently swallow the failure without throwing or blocking UI (verified in Task 6).

---

### Task 1: Supabase Migration — RBAC Hardening, Moderator Queues, Business Analytics & Telemetry

**Files:**
- Create: `supabase/migrations/20261208000000_admin_moderator_split_analytics_and_telemetry.sql`
- Create: `supabase/tests/verify_admin_moderator_revamp.sql`

**Interfaces:**
- Consumes: `public.user_accounts`, `public.equipment_listings`, `public.equipment_categories`, `public.equipment_requests`, `public.equipment_transactions`, `public.listing_reviews`, `public.borrower_ratings`, `public.payment_events`, `storage.objects`, `public.is_active_hulam_administrator()`, `public.is_active_hulam_web_or_system_admin()`.
- Produces:
  - Hardened policies: `administrator_read_payment_events` (`administrator` only), `administrator_read_transactions` (`administrator` only), `resident_or_admin_read_id` (`owner` or `web_admin`/`administrator`).
  - Hardened RPC: `public.admin_service_fee_summary()` (`administrator` only, raises `42501`).
  - Hardened RPC: `public.review_resident_verification(target_user_id bigint, decision text, notes text DEFAULT NULL)` (`web_admin` allowed only on `account_role = 'resident' AND verification_status IN ('pending', 'rejected')`; preserves `FOR UPDATE` + `lock_timeout = '5s'`).
  - New RPC: `public.moderator_list_verification_queue(page_limit integer DEFAULT 200, page_offset integer DEFAULT 0)` -> `TABLE (user_id bigint, full_name text, account_status text, verification_status text, id_document_path text, verification_notes text, registered_at timestamptz, verified_at timestamptz)`.
  - New RPC: `public.moderator_list_watchlist(page_limit integer DEFAULT 200, page_offset integer DEFAULT 0)` -> `TABLE (transaction_id bigint, request_id bigint, listing_id bigint, item_name text, borrower_name text, owner_name text, request_type text, requested_start_date date, requested_end_date date, transaction_status text, payment_status text, released_at timestamptz, return_due_at timestamptz, returned_at timestamptz)`.
  - New RPC: `public.admin_business_analytics(range_days integer DEFAULT 30)` -> `jsonb` (`revenue`, `funnel`, `marketplace`, `risk_and_trust`, `moderator_performance`).
  - New table: `public.app_telemetry_events` (RLS enabled, `SELECT` for `administrator` only, indexes on `(created_at DESC)`, `(source, event_type, created_at DESC)`, `(actor_user_id, created_at DESC)`).
  - New RPC: `public.log_app_telemetry(p_source text, p_event_type text, p_name text, p_duration_ms integer DEFAULT NULL, p_status_code text DEFAULT NULL, p_error_message text DEFAULT NULL, p_metadata jsonb DEFAULT '{}'::jsonb)` -> `void` (role-to-source check + 60/min rate guard + truncation/2KB metadata guard).
  - New RPC: `public.admin_system_health_summary(range_hours integer DEFAULT 24)` -> `jsonb` (`db_counts`, `telemetry_by_source`, `paymongo_health`, `recent_errors`).
  - New RPC: `public.admin_prune_telemetry(keep_days integer DEFAULT 30)` -> `bigint`.

- [ ] **Step 1: Write the transactional SQL verification script `supabase/tests/verify_admin_moderator_revamp.sql`**

Wrap in `BEGIN; ... ROLLBACK;`. Seed temporary `auth.users` + `user_accounts` rows (1 `administrator`, 1 `web_admin`, 1 `pending` resident, 1 `verified` resident) and assert via `SET LOCAL request.jwt.claims` + `SET LOCAL role authenticated`:
1. As `web_admin`:
   - `SELECT count(*) FROM public.equipment_transactions` = `0`.
   - `SELECT count(*) FROM public.payment_events` = `0`.
   - `SELECT count(*) FROM public.app_telemetry_events` = `0`.
   - Calling `admin_service_fee_summary()`, `admin_business_analytics(30)`, `admin_system_health_summary(24)`, `admin_prune_telemetry(30)` each raise `42501`.
   - Calling `moderator_list_verification_queue()` returns only `resident` rows (excludes `web_admin` and `administrator`).
   - Calling `moderator_list_watchlist()` succeeds.
   - Calling `review_resident_verification(pending_resident_id, 'verified', NULL)` succeeds; calling `review_resident_verification(verified_resident_id, 'rejected', 'test')` raises `42501`; calling `review_resident_verification(web_admin_id, 'rejected', 'test')` raises `42501`.
   - Calling `log_app_telemetry('web_moderator', 'page_load', '/moderator/listings', 120)` succeeds; calling with `'web_admin'` raises `42501`.
2. As `resident`:
   - Calling `log_app_telemetry('mobile_flutter', 'screen_load', 'explore', 85)` succeeds; calling with `'web_admin'` or `'web_moderator'` raises `42501`.
   - `SELECT count(*) FROM public.app_telemetry_events` = `0`.
   - Calling `log_app_telemetry` 65 times in one minute inserts at most 60 rows without raising an error.
3. As `administrator`:
   - `admin_business_analytics(30)` returns JSONB containing keys `revenue`, `funnel`, `marketplace`, `risk_and_trust`, `moderator_performance`.
   - `admin_system_health_summary(24)` returns JSONB containing keys `db_counts`, `telemetry_by_source`, `paymongo_health`, `recent_errors`.
   - `admin_prune_telemetry(30)` returns a non-negative `bigint`.

- [ ] **Step 2: Write `supabase/migrations/20261208000000_admin_moderator_split_analytics_and_telemetry.sql`**

Implement all four sections (`A` through `D`) inside a single `BEGIN; ... COMMIT;` transaction following the exact signatures, `SECURITY DEFINER`, `SET search_path = pg_catalog, public, pg_temp`, `REVOKE ALL ... FROM PUBLIC, anon`, and `GRANT EXECUTE ... TO authenticated` conventions used in existing migrations. Ensure `admin_business_analytics(range_days)` applies the exact flow-vs-snapshot definitions from Spec Section 5.1.C.

- [ ] **Step 3: Validate SQL syntax and run verification if local Supabase DB is available**

Run: `supabase status 2>/dev/null || true`
If a local Supabase Postgres instance is running, apply the migration and run `psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/verify_admin_moderator_revamp.sql` and verify zero errors. If no local DB is running, verify SQL structure with a dry-run parser check and record live DB verification in the handoff notes.

- [ ] **Step 4: Commit**

```bash
git add supabase/migrations/20261208000000_admin_moderator_split_analytics_and_telemetry.sql supabase/tests/verify_admin_moderator_revamp.sql
git commit -m "feat(db): split admin/moderator RBAC, add business analytics and telemetry"
```

---

### Task 2: `admin-web` Core Refactor — Routing Guards, Lib Modules, Telemetry Client & Shared UI

**Files:**
- Create: `admin-web/vercel.json`
- Create: `admin-web/src/lib/supabase.js`
- Create: `admin-web/src/lib/formatters.js`
- Move/Modify: `admin-web/src/admin_helpers.js` -> `admin-web/src/lib/admin_helpers.js`
- Move/Modify: `admin-web/src/admin_helpers.test.mjs` -> `admin-web/src/lib/admin_helpers.test.mjs`
- Create: `admin-web/src/lib/telemetry.js`
- Create: `admin-web/src/auth/AuthScreens.jsx`
- Create: `admin-web/src/components/SharedUi.jsx`
- Create: `admin-web/src/components/ListingPhotos.jsx`
- Create: `admin-web/src/components/ResidentIdPreviewModal.jsx`
- Create: `admin-web/src/components/Charts.jsx`
- Modify: `admin-web/package.json` (`"test": "node --test src/**/*.test.mjs"`)

**Interfaces:**
- Produces:
  - `src/lib/admin_helpers.js`: preserves all existing exports plus:
    - `canAccessAdminPortal(role: string): boolean` (`role === 'administrator'`)
    - `canAccessModeratorPortal(role: string): boolean` (`role === 'administrator' || role === 'web_admin'`)
    - `canReviewResidentId(role: string, verificationStatus: string): boolean` (`administrator` -> `true`; `web_admin` -> `verificationStatus === 'pending' || verificationStatus === 'rejected'`; else `false`)
    - `resolvePortalRoute(role: string, pathname: string): { portal: 'admin' | 'moderator' | 'denied', section: string, canonicalPath: string }`
    - `filterWatchlist(rows: Array, filter: 'all' | 'attention' | 'overdue' | 'unpaid' | 'completed', now?: Date): Array`
    - `searchWatchlist(rows: Array, query: string): Array`
    - `formatDurationMs(ms: number | null): string`, `formatPercent(numerator: number, denominator: number): string`
  - `src/lib/formatters.js`: `peso`, `manila(timestamp)`, `day(date)`, `dateRange(start, end)`, `downloadCsv(filenamePrefix, csv)`
  - `src/lib/supabase.js`: `createHulamClient()`
  - `src/lib/telemetry.js`: `initWebTelemetry(client, source)`, `trackWebTiming(client, source, name, durationMs, metadata)`, `reportWebError(client, source, name, error, metadata)`, `runLiveHealthProbes(client)`
  - `src/auth/AuthScreens.jsx`: `LoginForm`, `ResetRequestForm`, `UpdatePasswordForm`
  - `src/components/SharedUi.jsx`: `BrandMark`, `Badge`, `StatusAlert`, `ConfirmDialog`, `AnchoredPopover`, `SearchBar`, `PaginationBar`
  - `src/components/ListingPhotos.jsx`: `ListingPhotos`
  - `src/components/ResidentIdPreviewModal.jsx`: `ResidentIdPreviewModal`
  - `src/components/Charts.jsx`: `TrendChart`, `HorizontalBarChart`, `FunnelBar`

- [ ] **Step 1: Add failing unit tests in `admin-web/src/lib/admin_helpers.test.mjs`**

Preserve all existing tests and add tests for:
- `canAccessAdminPortal('administrator') === true`, `canAccessAdminPortal('web_admin') === false`, `canAccessAdminPortal('resident') === false`.
- `canReviewResidentId('administrator', 'verified') === true`, `canReviewResidentId('web_admin', 'pending') === true`, `canReviewResidentId('web_admin', 'rejected') === true`, `canReviewResidentId('web_admin', 'verified') === false`.
- `resolvePortalRoute('web_admin', '/admin/overview')` returns `{ portal: 'moderator', section: 'listings', canonicalPath: '/moderator/listings' }`.
- `resolvePortalRoute('web_admin', '/moderator/ids')` returns `{ portal: 'moderator', section: 'ids', canonicalPath: '/moderator/ids' }`.
- `resolvePortalRoute('administrator', '/')` returns `{ portal: 'admin', section: 'overview', canonicalPath: '/admin/overview' }`.
- `resolvePortalRoute('administrator', '/moderator/watchlist')` returns `{ portal: 'moderator', section: 'watchlist', canonicalPath: '/moderator/watchlist' }`.
- `resolvePortalRoute('resident', '/admin/overview')` returns `{ portal: 'denied', section: '', canonicalPath: '/' }`.
- `filterWatchlist` and `searchWatchlist` handle flat RPC rows (`item_name`, `borrower_name`, `owner_name`, `transaction_status`, `payment_status`, `return_due_at`).

- [ ] **Step 2: Run tests to verify the new tests fail**

Run: `cd admin-web && npm test`
Expected: FAIL with missing exports (`canAccessAdminPortal`, `resolvePortalRoute`, etc.).

- [ ] **Step 3: Implement `admin-web/vercel.json`, `src/lib/*`, `src/auth/AuthScreens.jsx`, and `src/components/*`**

- `admin-web/vercel.json`: SPA rewrite `{ "rewrites": [{ "source": "/(.*)", "destination": "/index.html" }] }`.
- `src/lib/admin_helpers.js`: implement the new RBAC, route-resolution, watchlist filter/search, and metric formatting helpers.
- `src/lib/telemetry.js`: attach global error/rejection listeners with 60s in-memory deduplication by `name + message`, silently catch all RPC errors, and implement `runLiveHealthProbes(client)` measuring live DB ping (`equipment_categories` `head: true`), Auth (`getSession`), Storage (`equipment-photos` `list(limit: 1)`), and PayMongo latest `payment_events` check.
- Extract `AuthScreens.jsx`, `SharedUi.jsx`, `ListingPhotos.jsx`, `ResidentIdPreviewModal.jsx` (updated to accept `canDecide` boolean so Moderators cannot revoke already-verified IDs), and create lightweight accessible SVG/CSS `Charts.jsx`.

- [ ] **Step 4: Run unit tests to verify they pass**

Run: `cd admin-web && npm test`
Expected: All tests PASS.

- [ ] **Step 5: Commit**

```bash
git add admin-web/vercel.json admin-web/package.json admin-web/src/lib/ admin-web/src/auth/ admin-web/src/components/
git rm -f admin-web/src/admin_helpers.js admin-web/src/admin_helpers.test.mjs 2>/dev/null || true
git commit -m "refactor(admin-web): extract shared lib, routing guards, telemetry, and UI components"
```

---

### Task 3: Moderator Workspace Portal (`/moderator/*`)

**Files:**
- Create: `admin-web/src/portals/moderator/ModeratorLayout.jsx`
- Create: `admin-web/src/portals/moderator/ListingQueueView.jsx`
- Create: `admin-web/src/portals/moderator/IdQueueView.jsx`
- Create: `admin-web/src/portals/moderator/WatchlistView.jsx`

**Interfaces:**
- Consumes: `SharedUi.jsx`, `ListingPhotos.jsx`, `ResidentIdPreviewModal.jsx`, `src/lib/admin_helpers.js`, `src/lib/formatters.js`, `src/lib/telemetry.js`; Supabase RPCs `moderator_list_verification_queue`, `moderator_list_watchlist`, `review_resident_verification`, and `equipment_listings` + `listing_reviews` queries.
- Produces: Default export `ModeratorLayout({ client, administrator, section, onNavigate, onSignOut })` — lazy-loaded by `main.jsx`.

- [ ] **Step 1: Build `ListingQueueView.jsx`**

Queue-first listing moderation view (default filter `pending`): displays photo gallery (`ListingPhotos`), item details, owner, category, offer type, 1-click `Approve`, and inline `Reject` popover requiring a non-empty rejection reason (`"Enter a reason to reject."`). Supports `Needs review` / `Approved` / `Rejected` / `All` filters, search, and pagination.

- [ ] **Step 2: Build `IdQueueView.jsx`**

Loads resident verification rows exclusively via `client.rpc('moderator_list_verification_queue')`. Shows `Pending ID` (default), `Rejected`, `Verified`, and `All` filters + search. Opens `ResidentIdPreviewModal` for signed `resident-ids` preview. Calls `review_resident_verification`; for `web_admin` sessions, hides/disables decision buttons when `canReviewResidentId(administrator.account_role, row.verification_status)` is `false` (already verified).

- [ ] **Step 3: Build `WatchlistView.jsx`**

Loads operational handover rows exclusively via `client.rpc('moderator_list_watchlist')`. Supports `Needs attention` (default), `Overdue`, `Unpaid`, `Completed`, and `All` filters + search + pagination. Displays strictly operational columns (Ref `#`, Equipment, Borrower, Owner, Dates, Handover Status, Payment Status, Due Date) — zero revenue, service fee, or deposit totals.

- [ ] **Step 4: Build `ModeratorLayout.jsx`**

Clean queue-first shell branded `HULAM Moderator` with role subtitle (`Moderator · Operations` or `System Admin · Queue View` + "Back to Admin Portal" button when `administrator.account_role === 'administrator'`). Navigation tabs: `Listing Queue`, `ID Verification`, `Watchlist` with live pending badge counts. Calls `trackWebTiming` with `source = 'web_moderator'`.

- [ ] **Step 5: Commit**

```bash
git add admin-web/src/portals/moderator/
git commit -m "feat(admin-web): add isolated Moderator Workspace portal"
```

---

### Task 4: Admin Portal (`/admin/*`) — Business Performance, System Health & Governance

**Files:**
- Create: `admin-web/src/portals/admin/AdminLayout.jsx`
- Create: `admin-web/src/portals/admin/BusinessOverview.jsx`
- Create: `admin-web/src/portals/admin/SystemHealthView.jsx`
- Create: `admin-web/src/portals/admin/AccountsView.jsx`
- Create: `admin-web/src/portals/admin/ListingsView.jsx`
- Create: `admin-web/src/portals/admin/TransactionsView.jsx`

**Interfaces:**
- Consumes: `SharedUi.jsx`, `Charts.jsx`, `ListingPhotos.jsx`, `ResidentIdPreviewModal.jsx`, `src/lib/admin_helpers.js`, `src/lib/formatters.js`, `src/lib/telemetry.js`; Supabase RPCs `admin_business_analytics`, `admin_system_health_summary`, `admin_prune_telemetry`, `admin_list_resident_accounts`, `admin_delete_resident_account`, `set_resident_account_status`, `set_resident_web_admin_role`, `review_resident_verification`, `admin_service_fee_summary`, plus `equipment_listings`, `equipment_transactions`, `payment_events`.
- Produces: Default export `AdminLayout({ client, administrator, section, onNavigate, onSignOut })` — lazy-loaded ONLY for `account_role === 'administrator'`.

- [ ] **Step 1: Build `BusinessOverview.jsx`**

Calls `client.rpc('admin_business_analytics', { range_days })` with range selector (`7d`, `30d`, `90d`, `All time`). Renders:
- Top KPI grid: Collected Service Fees (+ Pending Fees subtitle), Paid Rental GMV (+ Paid Bookings count), Active Deposits Held (+ Settled Deposits), Overdue Rate (+ Avg Borrower Rating).
- `TrendChart` for daily Service Fees / Rental GMV / Bookings.
- `HorizontalBarChart` for Category Demand (listings, requests, rental GMV) and Borrow vs. Rent split.
- `FunnelBar` for Resident Funnel (Registered -> Verified -> Active Owners / Borrowers).
- Top Owners table and Moderator Activity Scorecard (`listings_approved`, `listings_rejected`, `ids_verified`, `avg_review_hours`).

- [ ] **Step 2: Build `SystemHealthView.jsx`**

Calls `client.rpc('admin_system_health_summary', { range_hours })` (24h / 7d toggle) + `runLiveHealthProbes(client)` on load and on `Run Probes` click. Renders:
- Live Service Status cards: Supabase DB (status + ms), Auth (status + ms), Photo Storage (status + ms), PayMongo Webhooks (recent success vs. failed count + last event time).
- App & Web Telemetry table by source (`mobile_flutter`, `web_admin`, `web_moderator`): error count, timing samples, p50 ms, p95 ms.
- Database table counts grid (`user_accounts`, `equipment_listings`, `equipment_requests`, `equipment_transactions`, `payment_events`, `app_telemetry_events`).
- Filterable Recent Errors feed (`source` filter) + `Prune >30d Logs` button calling `admin_prune_telemetry(30)` with confirmation dialog.

- [ ] **Step 3: Build `AccountsView.jsx`, `ListingsView.jsx`, and `TransactionsView.jsx`**

- `AccountsView.jsx`: Full System Admin account governance (`admin_list_resident_accounts`), filters (`All`, `ID Pending`, `Moderators`, `Active`, `Inactive`), search, `ResidentIdPreviewModal`, Verify/Reject ID, `Make Moderator` / `Revoke Moderator` (calling `set_resident_web_admin_role`), Activate/Deactivate, Safe Delete (`canDeleteAccount`), and CSV export.
- `ListingsView.jsx`: Full listing review table with photos, review notes, 1-click Approve / inline Reject, filters, search, pagination, and CSV export.
- `TransactionsView.jsx`: Full transaction ledger + summary KPI bar (`admin_service_fee_summary`) + subtab toggle between `Transactions` and `PayMongo Events` (`payment_events` audit feed) + CSV export.

- [ ] **Step 4: Build `AdminLayout.jsx`**

Persistent collapsible left sidebar (`HULAM Admin · System Admin`) with navigation items: `Overview`, `System Health`, `Accounts & Team`, `Listings`, `Transactions`, plus a subtle footer link `Open Moderator Queues` (`/moderator/listings`) and `Sign out`. Calls `trackWebTiming` with `source = 'web_admin'`.

- [ ] **Step 5: Commit**

```bash
git add admin-web/src/portals/admin/
git commit -m "feat(admin-web): add Admin Portal with business analytics, system health, and governance"
```

---

### Task 5: Code-Split App Bootstrap (`main.jsx`), Styling (`style.css`) & Bundle Isolation Verification

**Files:**
- Modify: `admin-web/src/main.jsx`
- Modify: `admin-web/src/style.css`

**Interfaces:**
- Consumes: `src/lib/supabase.js`, `src/lib/admin_helpers.js` (`resolvePortalRoute`), `src/lib/telemetry.js` (`initWebTelemetry`), `src/auth/AuthScreens.jsx`, lazy imports of `src/portals/admin/AdminLayout.jsx` and `src/portals/moderator/ModeratorLayout.jsx`.

- [ ] **Step 1: Replace monolithic `admin-web/src/main.jsx` with the code-split portal router**

- Lazy-load `AdminLayout` and `ModeratorLayout` via `React.lazy`.
- Listen to `popstate` and provide `navigate(path)` using `window.history.pushState`.
- On authenticated session with `administrator` profile loaded:
  - Resolve route via `resolvePortalRoute(administrator.account_role, window.location.pathname)`.
  - If `canonicalPath !== window.location.pathname`, `window.history.replaceState(null, '', canonicalPath)` immediately.
  - Initialize telemetry (`initWebTelemetry(client, portal === 'admin' ? 'web_admin' : 'web_moderator')`).
  - Render `<Suspense>` with ONLY the resolved portal (`AdminLayout` is never mounted or imported when `role === 'web_admin'`).
- Preserve existing password recovery (`PASSWORD_RECOVERY` / `type=recovery`) flow and `"Administrator access required"` screen for residents/inactive accounts.

- [ ] **Step 2: Update `admin-web/src/style.css` with portal shell, KPI cards, charts, and health probe styles**

Extend the existing Forest Green (`#193E31`) token system with responsive sidebar layout (`.portal-shell`, `.sidebar`, `.portal-main`), KPI stat grid (`.kpi-grid`, `.kpi-card`), chart containers (`.chart-card`, `.bar-row`, `.funnel-step`), health status pills (`.probe-grid`, `.probe-card`), and Moderator top-bar accent styling — zero horizontal overflow on desktop or mobile viewports.

- [ ] **Step 3: Run unit tests, production build, and verify code-split chunk isolation**

Run: `cd admin-web && npm test && npm run build && ls -la dist/assets/`
Expected:
- All `npm test` tests PASS.
- `vite build` exits `0`.
- `dist/assets/` contains separate JS chunks for `AdminLayout-*.js` and `ModeratorLayout-*.js` (confirming Moderators do not download Admin Portal code).

- [ ] **Step 4: Commit**

```bash
git add admin-web/src/main.jsx admin-web/src/style.css
git commit -m "feat(admin-web): wire code-split Admin and Moderator portals and refreshed UI"
```

---

### Task 6: Flutter Mobile Telemetry Integration (`mobile/`)

**Files:**
- Create: `mobile/lib/app_telemetry.dart`
- Modify: `mobile/lib/main.dart:1-57`
- Create: `mobile/test/app_telemetry_test.dart`

**Interfaces:**
- Consumes: `supabase_flutter` (`SupabaseClient`), DB RPC `public.log_app_telemetry`.
- Produces: `AppTelemetry` class with:
  - `AppTelemetry.install(SupabaseClient? client)` — wires `FlutterError.onError` and `PlatformDispatcher.instance.onError` (chaining to existing handlers).
  - `AppTelemetry.reportError(String name, Object error, {String? statusCode, Map<String, dynamic>? metadata})` — fire-and-forget, throttled (60s dedup per `name + message`), truncated, never throws.
  - `AppTelemetry.measure<T>(String name, Future<T> Function() action)` — runs `action`, logs `api_timing` duration in ms on success or `error` on throw (rethrows original error untouched).

- [ ] **Step 1: Write failing unit tests in `mobile/test/app_telemetry_test.dart`**

Test `AppTelemetry` using an injectable sender callback (`Future<void> Function(Map<String, dynamic> params)`):
1. Unauthenticated / null sender is a silent no-op (zero calls, no throw).
2. Duplicate identical errors within 60 seconds are throttled to 1 send; a different error name still sends.
3. Error messages longer than 500 characters are truncated to <= 500 characters; `p_source` is always `'mobile_flutter'`.
4. If the sender throws an exception, `reportError` and `measure` swallow the telemetry exception (while `measure` still returns the action's result or rethrows only the action's own error).

- [ ] **Step 2: Run Flutter tests to verify failure**

Run: `cd mobile && flutter test test/app_telemetry_test.dart`
Expected: FAIL (`app_telemetry.dart` not found).

- [ ] **Step 3: Implement `mobile/lib/app_telemetry.dart` and wire `AppTelemetry.install(client)` in `mobile/lib/main.dart`**

Keep `AppTelemetry` lightweight, zero extra packages, strictly non-blocking (`unawaited`), checking `client?.auth.currentSession != null` before calling `client.rpc('log_app_telemetry', params: ...)`. Wire `AppTelemetry.install(client)` in `mobile/lib/main.dart` right after `Supabase.initialize(...)` succeeds.

- [ ] **Step 4: Run static analysis and Flutter tests**

Run: `cd mobile && flutter analyze && flutter test test/app_telemetry_test.dart`
Expected: `No issues found!` and all tests PASS.

- [ ] **Step 5: Commit**

```bash
git add mobile/lib/app_telemetry.dart mobile/lib/main.dart mobile/test/app_telemetry_test.dart
git commit -m "feat(mobile): add non-blocking Flutter telemetry hooks for system health"
```
