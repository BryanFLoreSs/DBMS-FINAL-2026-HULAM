# Admin RBAC Verification, Automated Checks, and Demo Readiness Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Verify the `administrator` (System Admin) vs `web_admin` (Web-only Admin) RBAC boundaries end-to-end, add lightweight unit/RLS verification checks, ensure `admin-web` is cleanly deployed on Vercel, and close out remaining pre-demo checklist items (`#41`, `#46`, backup & restore).

**Architecture:** Database-enforced RBAC lives in `supabase/migrations/20261125000400_admin_rbac_web_admin.sql` via `is_active_hulam_administrator()` (System Admin) and `is_active_hulam_web_or_system_admin()` (System or Web Admin). `admin-web/src/main.jsx` mirrors these permissions in navigation and table actions, while Supabase RLS and `SECURITY DEFINER` RPCs (`set_resident_account_status`, `set_resident_web_admin_role`) enforce them server-side.

**Tech Stack:** Supabase Postgres (RLS + PL/pgSQL RPCs), Vite + React (`admin-web/`), Node test runner / Vitest, Vercel, `supabase` CLI.

**Spec:**
- `supabase/migrations/20261125000400_admin_rbac_web_admin.sql`
- `admin-web/src/main.jsx`
- `docs/project-completion-checklist.md`

## Global Constraints

- Never store passwords, tokens, service-role keys, or database backups in source files, Markdown, or Git.
- Enforce permissions in Supabase RLS and `SECURITY DEFINER` RPCs; treat UI tab/button hiding in `admin-web` strictly as navigation control.
- Keep `development` as the base branch; stage only intended files and verify `cd admin-web && npm run build` after any UI edit.
- `administrator` = System Admin (full access: Accounts, Listings, Transactions, and `Make Web Admin` / `Revoke Web Admin`).
- `web_admin` = Web-only Admin (Listings review & Transactions monitoring only; no Accounts access, no role changes).

## Review Focus

1. **Privilege escalation by `web_admin`:** Calling `set_resident_account_status` or `set_resident_web_admin_role` directly via PostgREST as a `web_admin` JWT must fail with SQLSTATE `42501`.
2. **Account visibility leak to `web_admin`:** Querying `user_accounts` as a `web_admin` must never return `administrator` or `web_admin` rows (only `resident` rows needed for owner/borrower names on Listings and Transactions).
3. **Self-lockout / System Admin protection:** `set_resident_web_admin_role` must never modify `account_role = 'administrator'` rows (`P0002`).
4. **Deactivated `web_admin`:** When a `web_admin` has `account_status = 'inactive'`, `is_active_hulam_web_or_system_admin()` must return `false` and `admin-web` must show "Administrator access required".
5. **Inline reject validation:** Clicking `Reject` in `admin-web` Listings with an empty or whitespace-only note must block submission and display `"Enter a reason to reject."` without calling Supabase.

---

### Task 1: Add Database RBAC Verification Script (SQL / Supabase)

**Files:**
- Create: `supabase/tests/verify_admin_rbac.sql`

**Interfaces:**
- Tests: `public.is_active_hulam_administrator()`, `public.is_active_hulam_web_or_system_admin()`, `public.set_resident_account_status(bigint, text)`, `public.set_resident_web_admin_role(bigint, boolean)`, `public.listing_reviews` INSERT/SELECT, `public.user_accounts` SELECT.

- [ ] **Step 1: Write `supabase/tests/verify_admin_rbac.sql` inside a `BEGIN; ... ROLLBACK;` transaction**

Include assertions (`DO $$ ... RAISE EXCEPTION ... END $$;`) that simulate `request.jwt.claims` (`sub`) for:
1. A **resident** (`account_role = 'resident'`): both `is_active_hulam_administrator()` and `is_active_hulam_web_or_system_admin()` return `false`; calling `set_resident_web_admin_role` raises `42501`.
2. A **web_admin** (`account_role = 'web_admin', account_status = 'active'`): `is_active_hulam_administrator()` is `false`, `is_active_hulam_web_or_system_admin()` is `true`; calling `set_resident_account_status` or `set_resident_web_admin_role` raises `42501`; `SELECT` on `user_accounts` hides `administrator` and `web_admin` rows; inserting into `listing_reviews` with `administrator_id = web_admin.user_id` succeeds.
3. An **administrator** (`account_role = 'administrator', account_status = 'active'`): `set_resident_web_admin_role(resident_id, true)` promotes to `'web_admin'`, and `set_resident_web_admin_role(sys_admin_id, false)` raises `P0002` (protected).

- [ ] **Step 2: Run the verification script against an isolated/local DB or Supabase SQL editor and confirm zero errors (`ROLLBACK` leaves data untouched)**

- [ ] **Step 3: Commit**

```bash
git add supabase/tests/verify_admin_rbac.sql
git commit -m "Add transactional SQL verification script for admin RBAC"
```

---

### Task 2: Add `admin-web` Pure Helper & RBAC UI Unit Tests

**Files:**
- Modify: `admin-web/package.json` (add `"test": "node --test src/*.test.mjs"` if zero extra deps desired, or Vitest)
- Extract/export pure helpers in `admin-web/src/admin_helpers.js` (`reviewOf`, `offerLabel`, `canManageAccounts`, `canReviewListings`, `filterAccounts`, `filterTransactions`)
- Modify: `admin-web/src/main.jsx` (import helpers from `./admin_helpers.js`)
- Create: `admin-web/src/admin_helpers.test.mjs`

**Interfaces:**
- `canManageAccounts(role: string): boolean` -> `role === 'administrator'`
- `canReviewListings(role: string): boolean` -> `role === 'administrator' || role === 'web_admin'`
- `filterAccounts(rows: Array, filter: 'all' | 'web_admin' | 'active' | 'inactive'): Array`

- [ ] **Step 1: Write failing tests in `admin-web/src/admin_helpers.test.mjs`**

Test `canManageAccounts('administrator') === true`, `canManageAccounts('web_admin') === false`, `canManageAccounts('resident') === false`, `canReviewListings('web_admin') === true`, and `filterAccounts` with `'web_admin'`, `'active'`, `'inactive'`, and `'all'`.

- [ ] **Step 2: Run `cd admin-web && node --test src/admin_helpers.test.mjs` to verify it fails**

Expected: FAIL (`Cannot find module './admin_helpers.js'`).

- [ ] **Step 3: Create `admin-web/src/admin_helpers.js` and wire into `admin-web/src/main.jsx`**

- [ ] **Step 4: Run `cd admin-web && npm test && npm run build` to verify tests and Vite production build pass**

Expected: All tests PASS, `vite build` exits `0`.

- [ ] **Step 5: Commit**

```bash
git add admin-web/package.json admin-web/src/admin_helpers.js admin-web/src/admin_helpers.test.mjs admin-web/src/main.jsx
git commit -m "Add unit tests for admin-web RBAC and filter helpers"
```

---

### Task 3: Live RBAC & Vercel Deployment Verification

**Files:**
- None (operational verification in Vercel + hosted Supabase + browser)

- [ ] **Step 1: Verify Vercel auto-deploy / Deploy Hook**
  - Confirm Vercel **Settings → General → Root Directory** is `admin-web` and **Settings → Git → Production Branch** is `development` (or trigger your `development` Deploy Hook) so commit `13f7b8c` is live.
- [ ] **Step 2: Test System Admin (`administrator`) live**
  - Sign in on the live Vercel URL. Verify header shows `System Admin`, **Accounts** tab is visible, **Web Admins** filter works, and promote one test resident to **Web Admin** (`Make Web Admin`).
- [ ] **Step 3: Test Web-only Admin (`web_admin`) live**
  - Sign in as that promoted test account. Verify header shows `Web Admin`, **Accounts** tab is hidden, and **Listings** (1-click `Approve` / inline `Reject`) and **Transactions** work.
- [ ] **Step 4: Revoke test `web_admin` role**
  - Sign back in as System Admin and click **Revoke Web Admin** on the test account so sample data stays clean.

---

### Task 4: Database Backup, Restore Drill & Close Open Checklist Issues (`#41`, `#46`)

**Files:**
- Modify: `docs/workflow-wireframes.md` (if any remaining open decision notes need recording)
- Modify: `docs/project-completion-checklist.md` (check off verified items)

- [ ] **Step 1: Export dated schema + data backup outside Git**

Run `supabase db dump` to a local encrypted/offline folder outside the repository before the classroom demo, and verify a test restore in an isolated database.

- [ ] **Step 2: Review & close `#46` and `#41` with team confirmation**

Record any remaining group decisions (account onboarding eligibility, category ownership, deposit amount/refund notes) and update `docs/project-completion-checklist.md`.

- [ ] **Step 3: Commit documentation updates**

```bash
git add docs/project-completion-checklist.md docs/workflow-wireframes.md
git commit -m "Update completion checklist after RBAC and pre-demo verification"
```
