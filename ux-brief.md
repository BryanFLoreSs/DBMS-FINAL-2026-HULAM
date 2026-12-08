# HULAM Resident App (Flutter) — UX Brief

*Phase 2 output derived from [requirements.md](requirements.md). Delivery deadline: **December 7, 2026**.*

## Problem & user recap

- **Problem statement:** An everyday Barangay 10 adult resident using HULAM on Android needs a clear, step-by-step way to track and complete equipment handovers (approval → in-person deposit confirmation → pickup/release → return/overdue) across the resident app, because booking statuses and next actions currently feel cluttered or ambiguous.
- **Primary user:** Everyday Barangay 10 adults on mid-range Android phones (mixed tech comfort, single account for both owning and borrowing/renting, quick check-ins outdoors or on spotty Wi-Fi).

---

## Explored solution concepts (Develop)

### Concept A · Turn-Based Handover Pass *(Guided Checklist Model)*
- **Idea:** Every booking is a shared 4-step checklist (*Approved → Deposit Confirmed → Released → Returned*) where only the current actor's single next step is active.
- **Strengths:** Zero ambiguity outdoors; teaches the full lifecycle on Day 1; naturally locks **Release item** until in-person deposit is confirmed.
- **Sacrifices:** Slower for power owners juggling multiple bookings at once if the list doesn't summarize whose turn it is.

### Concept B · Action Inbox *(Prioritized "My Turn" Queue Model)*
- **Idea:** Unified feed split into *Needs Your Action* and *Waiting on Neighbor*, pulling approvals, deposit confirmations, pickups, returns, and overdue alerts to the top.
- **Strengths:** Fast Day-100 check-ins for dual-role residents; urgent/overdue items never get buried.
- **Sacrifices:** Hides the full end-to-end 4-step journey for first-time residents; mixed borrowing/lending cards can confuse beginners without explicit role tags.

### Concept C · Barangay Schedule *(Calendar-First Timeline Model — Rejected)*
- **Idea:** Day-by-day schedule organizing pickups, active loans, 11:59 PM deadlines, overdue alerts, and owner-blocked dates on one timeline.
- **Why it lost:** Higher cognitive load on Day 1 (forcing date selection before casual browsing), cramped on narrow mid-range Android screens outdoors, and higher Flutter build complexity ahead of the December 7 deadline.

### Chosen concept · **Hybrid (A + B): Turn-Based Handover Pass + "Needs Your Action" Queue**
- **Mental model:** Open **Activity** to immediately see what needs your tap (*Needs Your Action* with overdue pinned first, followed by *Waiting on Neighbor* and *History*, each clearly tagged *Borrowing* or *Lending*). Tap any booking to open its **Handover Pass**—a calm, 4-step turn-based checklist showing whose turn it is, the in-person deposit reminder, the locked Release gate, and one clear primary action.
- **Why it won:** Combines Concept A's Day-1 clarity and outdoor handover reliability with Concept B's Day-100 speed, while requiring **zero Supabase schema/RPC changes** and fitting comfortably inside the December 7, 2026 deadline.

---

## User journey map

| Stage | User goal | Actions | Thoughts & feelings | Pain points | Opportunities |
|---|---|---|---|---|---|
| **1. First sign-in (Day 1)** | Get into HULAM and understand what to do first | Sign up / sign in (or reset password); land in app | "Is this safe and simple? Where do I start?" | Blank screens with no guidance | Friendly Day 1 empty states with one clear CTA (browse or post) |
| **2. Browse & request** | Find an available tool for chosen dates and request it | Search, filter by category/offer/dates; open item; pick dates; submit | "Is it really free on Saturday? Did my request go through?" | Stale availability; double-taps on slow data; self-request confusion | Date-filtered approved listings; duplicate-submit lock; plain conflict messages + retry |
| **3. Approval & in-person deposit** | Agree on booking and settle deposit face-to-face | Owner opens *Needs Your Action* → Handover Pass → approves → meets borrower → confirms deposit | "What's the total fee? Can I hand over the tool yet?" | Unclear turn ownership; skipping deposit before release | Turn-based Handover Pass shows *"Your turn"* / *"Waiting on neighbor"*, daily ₱ fee, and visibly locks **Release item** until deposit is confirmed |
| **4. Pickup, active loan & return** | Hand over tool safely and track 11:59 PM return deadline | Owner taps **Release item**; both track due date; owner taps **Mark returned** | "When is it due? Is it overdue? Are my dates free again?" | Missed deadlines; outdoor glare; uncertainty on early return | High-contrast text+icon overdue banner; return action confirms remaining dates are freed |
| **5. Habitual dual-role use (Day 100)** | Manage own listings + multiple bookings quickly | Scan *Needs Your Action* queue; manage listings/rates/blocks; view history | "Just show me what needs my tap right now." | Switching back and forth between borrowing and lending | Unified Activity queue pins urgent/overdue turns to the top with *Borrowing* / *Lending* tags |

---

## User flows (by core job)

### Job 1 · Track & complete an active handover
```mermaid
flowchart TD
    A["Open Activity tab"] --> B{"Items in Needs Your Action?"}
    B -- "Yes (overdue pinned first)" --> C["Tap booking → Open Handover Pass"]
    B -- "No" --> D["Check Waiting on Neighbor or History"]
    C --> E{"Current stage & role"}
    E -- "Pending (Owner)" --> F["Approve or Decline"]
    F -- "Approve" --> G["Transaction created + ₱ fee shown"]
    F -- "Decline" --> H["Moves to History (Declined)"]
    G --> I["Step 2: In-person deposit (Release locked)"]
    I -- "Owner confirms deposit" --> J["Step 3: Release item unlocked"]
    J -- "Owner taps Release item" --> K["Active loan (Due 11:59 PM Asia/Manila)"]
    K -- "Past deadline" --> L["Overdue banner shown to both sides"]
    K -- "Owner taps Mark returned" --> M["Completed (remaining dates freed)"]
    L -- "Owner taps Mark returned" --> M
```
- **Alternative:** Borrower views the same 4-step pass read-only with *"Waiting on owner"* and an in-person deposit reminder. Early return frees dates after the return day.
- **Failure & recovery:** Buttons lock while in flight; network/conflict errors keep the current step intact, explain why in plain English, and offer **Retry** / **Refresh**.

### Job 2 · Browse catalog & submit a request
- **Happy path:** Explore → search/filter (category, Borrow/Rent, dates) → tap admin-approved listing → pick inclusive start/end dates → review ₱ fee preview → **Send request** → Handover Pass opens at Step 1 (*Waiting for owner approval*).
- **Alternative:** Clear filters on no-match; own listings display read-only with no-self-request note.
- **Failure & recovery:** Duplicate-submit lock; stale/conflicting dates show *"This item is unavailable on those dates"* while keeping the date picker open; network errors show *"Could not send the request. Try again."* + **Retry**.

### Job 3 · Post & manage own listings, rates, photos & blocked dates
- **Happy path:** My Listings → **Post equipment** → details, category, offer type, daily ₱ rate, photos → submit → shows *Pending admin review*. Owner can edit details/rate, update photos, or manage blocked dates.
- **Alternative:** Rejected listings display the administrator's written reason.
- **Failure & recovery:** Preserve form state on error + **Retry**; reject blocked dates that overlap an approved booking with a plain explanation; deactivated accounts display a clear disabled notice.

### Job 4 · Sign in, recover access & Day 1 start
- **Happy path:** Existing session restores into the app; new/signed-out residents sign up or sign in with email and see friendly Day 1 empty states.
- **Alternative:** **Forgot password?** requests a reset email; local unconfigured preview remains accessible when needed.
- **Failure & recovery:** Clear invalid-credential or unconfirmed-email copy; network error offers **Retry** without clearing the email field.

---

## Information architecture & navigation

- **Global bottom navigation (3 tabs):**
  1. **Explore** — browse/filter approved barangay listings.
  2. **Activity** — unified *Needs Your Action* / *Waiting on Neighbor* / *History* queue.
  3. **My Listings** — owner's listings, review statuses, rates, photos, and blocked dates.
- **Global top-bar account trigger:** Opens **Account / Profile Sheet** (identity, Active/Deactivated status, Sign out).
- **Contextual push routes:**
  - Explore → **Item Detail & Request** → **Handover Pass**
  - Activity → **Handover Pass** *(Hero)*
  - My Listings → **Create / Edit Listing** → **Manage Blocked Dates**
- **Unauthenticated flow:** **Sign In / Sign Up & Reset**

---

## Screen inventory

| # | Screen | Key / Supporting | Purpose & job | Primary action (1) | Secondary actions | Content priority (top → bottom) | States | Obvious at a glance |
|---|---|---|---|---|---|---|---|---|
| 1 | **Handover Pass** | **Key (Hero)** | Step-by-step handover from approval to return (Job 1) | Current turn's single CTA (*Approve*, *Confirm deposit*, *Release item*, *Mark returned*) or *Refresh* | Decline (pending owner), view item summary | 1. Turn/overdue banner 2. Item + role tag + dates & ₱ fee 3. 4-step checklist (in-person deposit note + locked Release) 4. Primary CTA | Loading, error+retry, in-flight lock, Pending, Awaiting Deposit, Ready to Release, Released, Overdue, Returned, Declined | Whose turn it is, current step, why Release is locked |
| 2 | **Activity Queue** | **Key** | Prioritize bookings needing attention across both roles (Job 1) | Tap top *Needs Your Action* booking | Switch to *History*, paginate older/newer, refresh | 1. *Needs Your Action* (overdue pinned first) 2. *Waiting on Neighbor* 3. *History* | Day 1 empty (browse/post CTA), loading, error+retry, populated | Count of needed actions and Borrowing vs. Lending role |
| 3 | **Explore Catalog** | **Key** | Find available admin-approved equipment (Job 2) | Tap an available listing | Search, category, Borrow/Rent, date-range filter, clear filters | 1. Search + quick filter bar 2. Available approved listing cards | Day 1 empty, no-match empty, loading, error+retry | True availability for chosen dates and Borrow vs. ₱/day Rent |
| 4 | **Item Detail & Request** | **Key** | Inspect item and submit date-checked request (Job 2) | **Send request** | Pick inclusive dates, choose borrow/rent if both offered | 1. Photos & title 2. Offer & daily ₱ rate 3. Date selector + ₱ total preview 4. Description & owner label 5. CTA | Loading, conflict error, network error+retry, own-listing guard, in-flight lock | Selected dates, total ₱ fee, and validity before submit |
| 5 | **My Listings** | **Key** | Track own equipment and admin review status (Job 3) | **Post equipment** | Edit listing, manage blocked dates, refresh | 1. Review-status callouts (Rejected reason / Pending / Approved) 2. Owner listing cards | Day 1 empty, deactivated notice, loading, error+retry | Live vs. Pending review vs. Rejected (with reason) |
| 6 | **Create / Edit Listing** | Supporting | Create or update item details, ₱ rate, and photos (Job 3) | **Save listing** | Add/remove photos, open Manage Blocked Dates, cancel | 1. Name & category 2. Offer & daily ₱ rate 3. Photos 4. Description 5. Save CTA | Loading, validation error, upload/save error+retry, success | Required fields & admin-review publication rule |
| 7 | **Manage Blocked Dates** | Supporting | Add or remove owner-blocked date ranges (Job 3) | **Add blocked dates** | Remove existing block | 1. Active blocked ranges 2. Add inclusive range | Empty, overlap conflict error, loading, error+retry | Active blocks & why approved bookings can't be blocked over |
| 8 | **Sign In / Sign Up & Reset** | Supporting | Authenticate or recover password (Job 4) | **Sign in** / **Create account** / **Send reset email** | Toggle mode, Forgot password?, preview mode | 1. Welcome + 1-line explanation 2. Email & password 3. Primary CTA 4. Secondary links | Loading, invalid credentials, reset/confirmation sent, error+retry | Fast path to sign in, register, or reset password |
| 9 | **Account / Profile Sheet** | Supporting | Show identity, status, and sign out (Job 4) | **Sign out** | Close sheet | 1. Name & email 2. Active/Deactivated status 3. Sign out | Deactivated warning | Signed-in user and account eligibility |

---

## Hero screen

**Handover Pass (Screen 1)** — carries HULAM's #1 job, is used outdoors by both owners and borrowers, and establishes the design language for turn indicators, status badges, locked-step explanations, overdue banners, and resilient single-button actions across the rest of the app.

---

## UX principles & voice

1. **Always name whose turn it is.** State *"Your turn"* or *"Waiting on neighbor"* explicitly.
2. **One primary action per screen.** Expose only the single valid next step; lock future steps (Release before deposit) with a one-line explanation.
3. **Never rely on color alone.** Pair every status with a clear label, icon, and high contrast.
4. **Resilient by default.** Lock buttons during submission, keep inputs intact on failure, and pair every error with plain-English recovery + **Retry**.
5. **Voice & tone:** Neighborly, calm, plain-spoken English with `₱` currency and `Asia/Manila` timestamps (e.g., *"Due Sat, Nov 22 · 11:59 PM"*). Zero database/technical jargon.
