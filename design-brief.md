# HULAM Resident App (Flutter) — Design Brief

*Self-contained handoff for Phase 3 (UI). Hard delivery deadline: **December 7, 2026**.*

## Product & problem statement

**Product:** HULAM is a Barangay 10 (Malaybalay City, Bukidnon) tool and equipment borrowing and rental system built in **Flutter/Dart for Android**, backed by hosted **Supabase** (20 existing migrations, RLS policies, RPCs, and private Storage). Residents use one account to list their own tools, browse admin-approved neighbor equipment, request dates, and track in-person handovers.

**Problem statement:** An everyday Barangay 10 adult resident using HULAM on Android needs a clear, step-by-step way to track and complete equipment handovers (from approval and in-person deposit confirmation through pickup and return) across the resident app, because booking statuses and next actions currently feel cluttered or ambiguous—making it easy for first-time neighbors to get stuck, miss the deposit step, or lose track of return deadlines.

## Primary user & context of use

- **Primary user:** Everyday Barangay 10 adult resident (mixed tech comfort) on a mid-range Android phone who both borrows/rents and lends equipment under one account.
- **Context:** Short mobile check-ins on cellular data or spotty Wi-Fi, frequently outdoors in bright light during face-to-face handovers.
- **Success bar:** A first-time user can complete a full borrow/lend cycle without asking for help.

## Chosen UX concept & mental model

**Hybrid (A + B): Turn-Based Handover Pass + "Needs Your Action" Activity Queue**
- **Activity Queue** surfaces every booking needing attention (*Needs Your Action* with overdue pinned first → *Waiting on Neighbor* → *History*), clearly tagged *Borrowing* or *Lending*.
- Tapping any booking opens its **Handover Pass**: a linear 4-step checklist (*Approved → In-person Deposit Confirmed → Item Released → Returned*) showing plainly whether it is *"Your turn"* or *"Waiting on neighbor"*, visibly locking **Release item** until the owner confirms in-person deposit receipt, and exposing only one primary CTA at a time.

## Condensed core flows

1. **Handover (Job 1):** Activity → tap booking → Handover Pass → Owner approves (creates transaction + daily ₱ fee) → In-person deposit note shown (Release locked) → Owner confirms deposit → Release unlocks → Owner taps **Release item** (due 11:59 PM Asia/Manila) → Overdue banner if past deadline → Owner taps **Mark returned** (frees remaining dates). Borrower sees the same pass read-only with *"Waiting on owner"*.
2. **Browse & request (Job 2):** Explore → filter by search/category/Borrow-or-Rent/dates → Item Detail → pick inclusive dates & see ₱ preview → **Send request** (duplicate-locked) → Handover Pass Step 1.
3. **Own listings (Job 3):** My Listings → **Post equipment** (details, daily ₱ rate, photos) → *Pending admin review* (hidden until approved; rejection reason shown if rejected) → Edit details/rates/photos or Manage Blocked Dates.
4. **Auth & Day 1 (Job 4):** Sign in / Sign up / Forgot password → session restores automatically; Day 1 empty screens explain HULAM with one clear CTA (*Browse items* or *Post your first tool*).

## Navigation model & screen inventory (journey order)

- **Global 3-tab bottom bar:** `Explore` · `Activity` · `My Listings` (+ top-bar `Account` sheet trigger).
- **Screen order:**
  1. **Sign In / Sign Up & Reset** *(Supporting)* — Primary: *Sign in* / *Create account*. Priority: welcome line → email/password → CTA → Forgot password?.
  2. **Explore Catalog** *(Key)* — Primary: tap available listing. Priority: search & date/offer/category filters → available approved listing cards (photo, offer/₱ rate, availability).
  3. **Item Detail & Request** *(Key)* — Primary: *Send request*. Priority: photos & title → offer/₱ rate → inclusive date selector + ₱ total → description → CTA.
  4. **Activity Queue** *(Key)* — Primary: tap top *Needs Your Action* item. Priority: *Needs Your Action* (overdue pinned first) → *Waiting on Neighbor* → *History*, each with *Borrowing*/*Lending* tag.
  5. **Handover Pass** *(Key — HERO)* — Primary: single valid turn CTA (*Approve*, *Confirm deposit*, *Release item*, *Mark returned*, or *Refresh*). Priority: turn/overdue banner → item, role tag, dates & ₱ fee → 4-step handover checklist (in-person deposit note + locked Release) → primary CTA.
  6. **My Listings** *(Key)* — Primary: *Post equipment*. Priority: admin review callouts (Rejected reason / Pending / Approved) → owner listing cards.
  7. **Create / Edit Listing** *(Supporting)* — Primary: *Save listing*. Priority: name/category → offer/₱ rate → photos → description → save CTA.
  8. **Manage Blocked Dates** *(Supporting)* — Primary: *Add blocked dates*. Priority: active blocked ranges → add inclusive range.
  9. **Account / Profile Sheet** *(Supporting)* — Primary: *Sign out*. Priority: name & email → Active/Deactivated status → sign out.

## Hero screen to design first

**Handover Pass (Screen 5)** — design this first in Phase 3 (Rule of Three: 3 directions → pick 1 → 3 variations → lock design system). Once its turn banner, 4-step checklist, locked-step pattern, overdue badge, and single big resilient CTA are locked, apply the same tokens across Activity Queue, Explore, Item Detail, My Listings, and supporting screens.

## UX principles

1. **Always name whose turn it is** (*"Your turn"* vs. *"Waiting on neighbor"*).
2. **One primary action per screen**; visibly lock future steps (Release before deposit) with a one-line reason.
3. **Never rely on color alone** — pair every status with text + icon + high contrast.
4. **Resilient by default** — lock buttons in flight, preserve inputs on error, provide plain-English errors with **Retry**.

## Brand, tone & constraints

- **Personality:** Neighborly, trustworthy, calm, plain-spoken.
- **Must never feel:** Corporate, cluttered, intimidating, or ambiguous.
- **Copy & formatting:** Plain, friendly English; Philippine peso (`₱`) and `Asia/Manila` timestamps (e.g., *Due Sat, Nov 22 · 11:59 PM*).
- **References & competitors:** Approachable neighborhood utility—warmer and calmer than noisy marketplaces (Carousell) and far more structured/trustworthy than informal Facebook group posts.
- **Existing assets & constraints:** Existing Flutter app under `mobile/` with `resident_theme.dart` and `resident_ui.dart`; must stay 100% compatible with all 20 Supabase migrations/RPCs; **deadline: December 7, 2026**.

## Platform, breakpoints & accessibility

- **Target:** Android portrait smartphones (360dp–430dp typical mid-range Android width; zero horizontal scrolling).
- **Accessibility (non-negotiable):** Minimum 48dp tap targets, WCAG AA+ contrast for outdoor readability, text + icon status badges (never color-only), screen-reader semantics on icons and state changes.

## Must-haves vs. won't-haves

- **Must-haves:** 4-step Handover Pass with locked Release until in-person deposit confirmed; *Needs Your Action* / *Waiting on Neighbor* / *History* Activity Queue with *Borrowing*/*Lending* tags and pinned overdue alerts; friendly Day 1 empty states; duplicate-submit locks & retryable errors; accessible status badges across all core resident journeys.
- **Won't-haves (do not invent in UI):** In-app online payment gateways or deposit amount entry forms; push notifications; real-time chat; admin web dashboard screens; iOS-specific deliverables; breaking Supabase schema changes.
