# HULAM Resident App (Flutter) — Requirements

## Summary

HULAM is a Barangay 10 (Malaybalay City, Bukidnon) tool and equipment borrowing and rental system. This requirements document scopes a UX/UI pass on the existing **Flutter/Dart Android resident app**, adding a **guided handover and deposit tracker** across all core resident journeys (sign-in, explore/request, owner listings, and booking/return tracking) so a first-time adult resident can complete a full borrow/lend cycle independently without changing the existing Supabase backend.

## Problem framing

### Problem statement
An everyday Barangay 10 adult resident using HULAM on Android needs a clear, step-by-step way to track and complete equipment handovers (from approval and in-person deposit confirmation through pickup and return) across the resident app, because booking statuses and next actions currently feel cluttered or ambiguous—making it easy for first-time neighbors to get stuck, miss the deposit step, or lose track of return deadlines.

### Primary user snapshot
- **Who they are:** An adult resident of Barangay 10, Malaybalay City, Bukidnon, with mixed tech comfort, using a mid-range Android phone. They can both lend their own tools/equipment and borrow or rent from neighbors under a single account.
- **Context:** Quick mobile check-ins on cellular data or spotty Wi-Fi, including outdoors during face-to-face handovers.
- **Jobs to get done:** Track active handovers clearly; browse and request available equipment without date conflicts; list and manage their own tools, rates, photos, and blocked dates; sign in and review request history.
- **Frustrations and worries:** Lending out valuable tools without clear proof of deposit, pickup, and return; confusing or cluttered status states; double-submitting or losing state on weak connections; landing on blank Day 1 screens without guidance.

### Key scenarios
1. **First-time neighbor opens HULAM:** *Trigger:* A resident signs in for the first time with no listings or requests yet. *Outcome:* They see a friendly empty state explaining how HULAM works and one clear starting action to browse available items or post their first tool.
2. **Borrowing for a weekend task:** *Trigger:* A resident needs a tool or event item for specific dates. *Outcome:* They filter by dates, category, and borrow/rent offer type, submit a request without accidental duplicates, and clearly see that they are waiting on the owner's decision.
3. **In-person deposit and pickup handover:** *Trigger:* The owner approves a request and meets the borrower outside for handover. *Outcome:* Both sides see that the deposit is settled in person, who acts next (owner confirms deposit receipt), and that **Release item** unlocks only after deposit confirmation—working reliably even on spotty mobile data.
4. **Return or overdue check-in:** *Trigger:* The 11:59 PM Asia/Manila return deadline approaches or passes. *Outcome:* Both borrower and owner see high-contrast text-and-icon status (including overdue highlighting), and when the owner records the return, remaining dates free up cleanly.

### How might we
1. How might we make every stage of a booking (pending, approved/awaiting deposit, ready for pickup, released, overdue, returned) immediately clear so both borrower and owner always know whose turn it is?
2. How might we build trust around in-person deposits and handovers without adding online payment complexity or changing the existing Supabase backend?
3. How might we help a first-time Barangay 10 resident move smoothly across sign-in, browsing, listing, and handover tracking without needing outside help?
4. How might we keep every screen calm, resilient, and readable outdoors on mid-range Android phones—even when connections drop or dates conflict?

## Problem

- **Pain:** Booking and handover states (pending, deposit confirmation, pickup/release, return, overdue) currently feel unclear or cluttered.
- **For whom:** Everyday Barangay 10 adult residents using the Flutter Android app as both borrowers/renters and equipment owners.
- **How they cope today:** Relying on existing screens where status transitions and next actions are harder to scan at a glance, or asking for help to know what happens next.
- **Why now:** Preparing the resident app for real neighborhood usability and final demonstration, with a guided handover and deposit tracker unifying all core resident journeys.

## Goals and success metrics

- **Primary goal:** A first-time Barangay 10 resident can complete a full borrow/lend cycle (sign-in → browse/request or list → approve → confirm deposit → release → return) without asking for help.
- **Measurable signals:**
  - Zero confusion about who acts next at each booking stage (borrower vs. owner).
  - Zero accidental duplicate requests or unrecoverable errors on spotty connections.
  - Full compliance with accessibility checks (no horizontal scrolling, large tap targets, text + icon status badges, screen-reader labels).
  - 100% compatibility with existing Supabase migrations, RLS policies, and RPCs.

## Users

### Primary user
- **Everyday Barangay 10 adult resident (Android):** Mixed tech comfort; uses one account to both lend equipment (owner) and borrow/rent equipment (borrower/renter).

### Secondary users
- **Barangay 10 administrator:** Manages account status, reviews listings before publication, and monitors transactions via the separate web admin dashboard (out of scope for this UI pass, though admin review status and account deactivation affect what residents see in-app).

### Roles and permissions
- **Owner:** Creates/edits own listings, photos, daily ₱ rates, and blocked dates; approves/declines incoming requests for own listings; confirms in-person deposit; records item release and return.
- **Borrower / renter:** Browses admin-approved available listings; submits requests for non-owned items; tracks own request and handover status.
- **Deactivated resident:** Cannot list, request, or manage equipment (enforced by Supabase RLS/RPCs).

### Context of use
- Mid-range Android smartphones, portrait orientation.
- Short, task-focused sessions on cellular data or spotty Wi-Fi, including outdoor lighting during in-person handovers.

## Core jobs (ranked)

1. **Track an active booking cleanly from approval → deposit → pickup → return** (guided handover & deposit tracker, including overdue clarity).
2. **Find available equipment fast** by dates, category, and borrow/rent type, and submit a request without date conflicts.
3. **Post and manage own equipment listings**, photos, daily ₱ rates, and blocked dates, and decide on incoming requests.
4. **Sign in, recover access, and understand HULAM on Day 1** with clear empty states and history.

## Scope

### Must have
- Guided handover and deposit tracker across active bookings (clear stage progression, "whose turn is next", in-person deposit note, Release locked until deposit is confirmed, overdue highlighting).
- Cohesive UX/UI coverage across all four core resident journeys: sign-in, explore/request, owner listings, and booking/return tracking.
- Friendly Day 1 empty states explaining how HULAM works with one clear starting action (browse available items or post a first tool).
- Resilience for spotty connections: duplicate-submit prevention, plain-language errors, and retry actions.
- Accessibility: large tap targets, high-contrast text + icon status badges (never color-only), no horizontal scrolling, screen-reader labels on icons.

### Should have
- Smooth visual alignment with HULAM's existing Flutter theme and marketplace refresh.
- Clear explanation of admin review status on newly posted owner listings (hidden until approved, rejection reason shown if rejected).

### Won't have (this version)
- In-app online payment processing (deposits and rental fees remain face-to-face, confirmed in-app).
- Push notifications (residents check status updates inside the app).
- Changes to the admin web dashboard (`admin-web/`).
- iOS release target (Android remains the primary target).
- Breaking Supabase schema or RPC changes.

## Content and data

- **Entities (existing Supabase schema):** `user_accounts`, `equipment_listings`, `listing_photos` (private Supabase Storage), `equipment_availability` (owner-blocked dates), `equipment_requests`, `equipment_transactions`, `equipment_categories`, `listing_reviews`.
- **Enforced business rules:**
  - Listings stay hidden from other residents until admin-approved; rejected listings carry a written reason.
  - Requested dates and blocked dates are inclusive; same-day requests are allowed; self-requests are blocked.
  - Owner approval atomically creates the transaction and calculates the agreed rental fee from the daily ₱ rate and booked days.
  - Owner must confirm in-person deposit receipt before recording item release.
  - Return deadline is **11:59 PM Asia/Manila** on the last booked day; overdue starts after that; early return frees dates after the return day.
- **Sensitive data:** Resident auth credentials (Supabase Auth), private storage photos (authorized reads only), personal booking history (participants and active admins only).

## Platform and integrations

- **Platform:** Flutter / Dart mobile app targeting Android (`mobile/`).
- **Backend:** Hosted Supabase (Auth, PostgreSQL Data API, RPCs, private Storage) over HTTPS with publishable key.
- **Offline / connectivity:** Online-first over HTTPS with graceful handling of dropped/slow mobile connections (loading states, duplicate-submit locks, plain-language error messages, and retry actions).

## Constraints

- **Hard deadline: December 7, 2026** (13 days from November 24, 2026). Prioritize key screens and reuse existing Flutter flows where possible.
- Must stay 100% compatible with the existing 20 Supabase migrations, RLS policies, and RPCs (no breaking database changes).
- Must follow [HULAM repository instructions](AGENTS.md) and pass `dart format`, `flutter analyze`, and `flutter test`.
- Keep Android as the primary target for classroom demonstration and Barangay 10 use.

## Brand and tone

- **Personality:** Neighborly, trustworthy, calm, plain-spoken.
- **Must never feel:** Corporate, cluttered, intimidating, or ambiguous.
- **Copy and formatting:** Plain, friendly English with Philippine peso (`₱`) currency and `Asia/Manila` date/time formatting.
- **References (liked / disliked):** Clean, approachable neighborhood utility (not overly dense enterprise tables or noisy e-commerce promos).
- **Competitors / analogies:** Informal barangay word-of-mouth/Facebook group lending (high friction, no clear handover record) and general marketplaces like Carousell (too commercial/noisy for a small barangay community).

## Lifecycle

- **Onboarding / Day 1:** Resident signs up/in with email; when listings or bookings are empty, friendly empty states explain how HULAM works with one clear next action (browse or post).
- **Returning use:** Resident lands quickly on active bookings/handovers, catalog browsing, or owner listings with session restoration.
- **Notifications:** In-app status visibility only (no push notifications in this version).
- **Account and data deletion:** Handled outside the resident app (admin deactivates accounts in the admin dashboard; full retention/deletion policy remains a group decision).

## Edge cases and states

- **Empty states:** Friendly explanation + single primary CTA for empty catalog search, zero owner listings, and zero requests.
- **Network errors & retries:** Plain-language failure messages with explicit retry actions; zero silent failures.
- **Duplicate submissions:** Disable/lock action buttons while requests or handover transitions are in flight.
- **Date conflicts & stale availability:** Clear plain-language message when dates become unavailable or overlap an approved booking/owner block.
- **Deposit gate:** Explicitly explain that deposit is handled in person, identify who acts next (owner confirms), and keep **Release item** locked until deposit confirmation succeeds.
- **Overdue returns:** High-contrast overdue badge (text + icon) visible to both owner and borrower once past 11:59 PM Asia/Manila on the last booked day.
- **Accessibility:** Large tap targets, no horizontal overflow on narrow Android screens, screen-reader semantics on icons and status indicators.

## Assumptions (signed off)

1. **No push notifications in this version** — residents check handover and request status inside the app.
2. **Flutter Android resident app only** — admin web dashboard and iOS release are out of scope for this pass.
3. **Account deletion and deposit amounts/refund terms stay outside the app** — admin handles account deactivation, and neighbors agree on deposit amounts/refunds in person while the app tracks confirmation.

## Open questions

- Final group policy documentation (for project handoff, not blocking UI design): account eligibility/onboarding authority, category ownership, blocked-date changes around existing reservations, record retention, and standard deposit amount/refund guidelines.

## Decision log

| Decision | Options considered | Chosen | Why |
|---|---|---|---|
| Workflow goal | Redesign existing flows / New feature / Fix specific screens / Lock wireframes | Add a guided handover & deposit tracker across all core resident journeys | Directly solves the #1 pain point (unclear/cluttered booking & handover states) while keeping the full resident experience cohesive |
| Primary user & context | Everyday Barangay 10 adults / Tech-savvy youth / Owners only | Everyday Barangay 10 adults on Android in quick outdoor/spotty-Wi-Fi sessions | Ensures plain language, outdoor readability, and zero-help usability for mixed tech comfort |
| Payment & deposit handling | In-app online payments / In-app deposit amount entry / In-person deposit with confirmation gate | In-person deposit with clear in-app confirmation gate locking Release | Matches existing Supabase RPCs and barangay face-to-face norms without adding payment gateway complexity |
| Backend compatibility | Stay compatible with existing 20 migrations / Small schema updates / Design-only | Stay compatible with existing 20 Supabase migrations & RPCs | Avoids backend risk and keeps the Flutter app ready for demo |
| Tone & language | Neighborly & calm / Crisp marketplace / Utilitarian; English vs. bilingual | Neighborly, trustworthy, calm plain English with ₱ and Asia/Manila time | Welcoming and easy to scan for all adult residents |
| Day 1 & error resilience | Friendly empty states / Walkthrough / Minimal; retry + duplicate locks | Friendly empty states + duplicate-submit protection + retry + high-contrast accessible badges | Prevents first-time drop-off and protects handovers on spotty mobile data |
