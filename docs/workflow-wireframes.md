# HULAM workflow wireframes

## Resident navigation (live Supabase app)

```text
Auth (Password / Email OTP / Google / Facebook)
  └─ ResidentVerificationGate
       ├─ Active admin (administrator / web_admin) ──→ MobileAdminScreen
       └─ Active resident ──→ 4-tab Resident Home
            ├─ Explore ────────→ Equipment details ──→ Request dates ──→ Requests
            │    └─ Unverified banner ──→ BarangayIdUploadScreen
            ├─ Requests (Activity Queue + Dashboard) ──→ Handover Pass (PayMongo / Timeline / Cancel)
            ├─ Inbox (Unified Owner Activity Queue)  ──→ Handover Pass (Approve / Decline / Deposit / Release / Return)
            └─ My listings ────→ Add / Edit listing ──→ Photos / Block dates / Visibility / Listing requests
```

> [!NOTE]
> The offline **Resident preview** (`ResidentSignIn` → `ResidentPreview`) uses a 3-tab demo bar (`Explore | My requests | Owner`) with in-memory sample data so reviewers can test the cordless drill workflow without Supabase credentials.

| Screen | Wireframe blocks | Implemented states & gates |
| --- | --- | --- |
| Auth (`#29`, OTP & OAuth) | Brand mark, Email + Password sign-in/sign-up, **Email OTP** (send, resend, change email), Google/Facebook OAuth, **Forgot password?** | Submitting step progress, invalid credentials, unconfirmed email, OTP resend/cooldown errors, connection failure |
| Barangay ID verification | Status banner on Home/Dashboard (`Not verified` / `Rejected` with admin note), camera/gallery upload (`resident-ids`), retry & status refresh | Unverified residents can browse **Explore** read-only; creating listings or sending requests prompts/requires verified Barangay 10 residency |
| Explore & details (`#31`) | Search, `All` / `Borrow` / `Rent` chips, live `equipment_categories` dropdown, date-range availability filter, cover photo cards, listing details | Loading, empty/filtered recovery (`Reset filters`), unavailable dates greyed out, unverified browse-only prompt, retry |
| Request dates (`#31`) | Item summary, borrow or rent toggle, inclusive date picker, daily peso estimate, submit | Invalid date range, blocked/reserved overlap conflict, unverified resident denial (`42501`), duplicate prevention |
| Requests & Inbox (`#31`, `#33`) | `ResidentDashboardSummary` (Active, PayMongo due / rental volume, Overdue, Verification badge), search bar, `All` / `Your turn` / `Waiting` / `Overdue` / `Pay due` / `History` tabs, cursor pagination | Empty queue, pending (borrower **Cancel** / owner **Approve** & **Decline**), awaiting pickup, released, returned, overdue (past 11:59 PM Asia/Manila) |
| Handover Pass (`#33`, `#43`) | Field Pass header, 4-segment `HulamNotchMeter`, rental + 5% (min ₱10) maintainer fee breakdown, **Pay via GCash (PayMongo)** CTA, owner deposit/release/return actions, milestone timeline | Pending → Approved → Deposit pending (in-person confirm or PayMongo GCash checkout) → Ready for pickup → Released → Returned / Overdue / Declined / Cancelled |
| My listings (`#30`) | Add/Edit listing form, live categories, offer & daily rate, active/hidden visibility toggle, review badge (`Pending review`, `Approved`, `Rejected` + admin note), `ListingPhotos`, blocked dates | Saving feedback, missing fields, failed upload (<5 MB JPG/PNG/WebP), reservation conflict on block, hidden from Explore until admin-approved |

### Resident screen sketches · Issue #44

In this sample, Ana Reyes requests a cordless drill from Marco Santos for November 18–19. The same booking follows both residents through the flow.

```text
AUTH (#29)                                 EXPLORE (#31)
HULAM · Barangay 10                        [!] Not verified · [ Verify ID ]
[ Email ] [ Password ]  [ Sign in ]        [ Search: cordless drill ]
[ Sign in with Email OTP ]                 [ All ] [ Borrow ] [ Rent ] [ Category ] [ Dates ]
[ Continue with Google / Facebook ]        1 listing · Cordless drill · Marco Santos
On OTP → Enter 6-digit code / Resend       [ View listing ]
On success → Explore                       Explore | Requests | Inbox | My listings

LISTING DETAILS (#31)                      REQUEST DATES (#31)
Cordless drill · Marco Santos              Cordless drill
Available · ₱150/day · Category: Power     [ Nov 18 ] → [ Nov 19 ] (2 days · ₱300)
[ Request dates ]                          [ Submit request ]
                                           On success → Requests

REQUESTS / INBOX (#31, #33)                HANDOVER PASS (#33, #43)
Summary: 1 Active · 1 PayMongo due         Cordless drill · Marco Santos → Ana Reyes
[ Search ] [ All | Your turn | Pay due ]   [■■□□] Step 2 of 4 · Settle deposit / PayMongo
Cordless drill · Nov 18–19 · Awaiting      Rent ₱300 + Maintainer fee ₱15 = ₱315
[ Open Handover Pass ]                     Borrower: [ Pay ₱315 via GCash (PayMongo) ]
                                           Owner:    [ Confirm deposit ] → [ Release ] → [ Return ]
```

```text
MY LISTINGS (#30)                          ADD / EDIT LISTING (#30)
Cordless drill · Approved · Active         [ Name: Cordless drill ] [ Category ]
[ Add listing ] [ Edit ] [ Hide ]          [ Description ] [ Offer ] [ Rate ]
[ Listing photos ] [ Block dates ]         [ Save ] [ Manage photos ] [ Block dates ]

INCOMING INBOX (#32)                       HANDOVER PASS (OWNER) (#32, #33)
Ana Reyes · Cordless drill                 Ana Reyes · Cordless drill · Nov 18–19
Nov 18–19 · Pending                        Pending:   [ Decline ] [ Approve ]
[ Open Handover Pass ]                     Awaiting:  [ Confirm deposit received ] → [ Release item now ]
                                           Released:  [ Mark item returned ]
                                           Conflict → Dates already reserved.
```

### Owner handover & PayMongo gate · Issue #43

From **Requests** or **Inbox**, opening an approved booking opens `ResidentHandoverPassScreen`. For rentals, approval computes the agreed rental fee (`daily_rate * inclusive_days`) and a 5% (minimum ₱10.00) maintainer service fee via `compute_hulam_service_fee`. Residents can settle rentals online via **Pay via GCash (PayMongo)** (`create-paymongo-checkout` + `paymongo-webhook`) or the owner can confirm receipt in person (`confirm_deposit`) before pickup:

```text
┌───────────────────────────────────┐   ┌───────────────────────────────────┐
│ Handover Pass · Step 2 of 4       │   │ Handover Pass · Step 3 of 4       │
│ Cordless drill                    │   │ Cordless drill                    │
│ Borrower: Ana Reyes               │   │ Borrower: Ana Reyes               │
│ Booking: Nov 18–19                │   │ Booking: Nov 18–19                │
│ Rent ₱300 + Fee ₱15 = ₱315        │   │ Payment: Paid (PayMongo)          │
│                                   │   │                                   │
│ Deposit / Payment pending         │   │ Deposit confirmed · Ready         │
│ Borrower: [ Pay via GCash ]       │   │ Owner: [ Release item now ]       │
│ Owner:    [ Confirm deposit ]     │   │                                   │
└───────────────────────────────────┘   └───────────────────────────────────┘
```

## Administrator navigation (`admin-web` & `MobileAdminScreen`)

HULAM separates **System Admin** (`administrator`) and **Web Admin** (`web_admin`) permissions in the database (`20261125000400_admin_rbac_web_admin.sql`):

```text
Admin sign in (Web dashboard or Mobile app)
  ├─ System Admin (administrator)
  │    ├─ Accounts ─────→ Filter / Search → View Barangay ID → Verify / Reject ID / Activate / Web Admin role / Export CSV
  │    ├─ Listings ─────→ Needs review / All → Inspect photos & notes → Approve / Inline Reject
  │    └─ Transactions ─→ Maintainer fee ledger KPIs → Filter / Search → View PayMongo & milestones → Export CSV
  └─ Web Admin (web_admin)
       ├─ Listings ─────→ Needs review / All → Inspect photos & notes → Approve / Inline Reject
       └─ Transactions ─→ Maintainer fee ledger KPIs → Filter / Search → View PayMongo & milestones → Export CSV
```

| Screen | Wireframe blocks | States to review |
| --- | --- | --- |
| Admin entry (`#34`) | Email, password, step progress indicator, forgot/update password (web), sign out | Invalid credentials, non-admin access denied, session expired |
| Accounts (`#34`, System Admin only) | Filter chips (`All`, `ID Pending`, `Web Admins`, `Active`, `Inactive`), search (`name`, `#ID`, `role`, `ID status`), Barangay ID badge + signed `View ID` (inline preview on mobile), Verify/Reject ID with required notes, Activate/Deactivate, Promote/Revoke Web Admin, Export CSV (web) | Loading skeleton, empty/filtered recovery, inline note validation, confirmation prompt, save failure |
| Listing reviews (`#34`) | `Needs review` / `All listings` filter, search (`equipment`, `owner`, `category`, `#ID`), signed photo thumbnails with retry, category & owner visibility, 1-click **Approve** and inline **Reject** (required note), **Change** review | Empty queue, photo unavailable fallback, review saved, save failure |
| Transactions & Ledger (`#34`) | Maintainer ledger KPI strip (`Maintainer fees collected`, `Pending service fees`, `Paid rental volume`, `Paid via PayMongo`), filtered ledger summary, filter chips (`All`, `Needs attention`, `Overdue`, `Unpaid`, `Completed`), search, PayMongo status & timeline milestones, Asia/Manila due timestamps, Export CSV (web download / mobile clipboard copy) | Empty/filtered results, awaiting pickup (including expired pickup window), released, overdue, returned |

### Administrator screen sketches · Issue #44

```text
ADMIN SIGN IN (#34)                  DASHBOARD HEADER (#34)
[ Email                   ]          HULAM Admin · Signed in as <Name> · System Admin / Web Admin
[ Password                ]          [ Accounts (System Admin) ] [ Listings ] [ Transactions ] [ Refresh ]
[ Sign in ]                          [ Search input ] [ Clear ]

ACCOUNTS (#34 · System Admin)        LISTING REVIEWS (#34)
[ All | ID Pending | Web Admins ]    [ Needs review (N) | All listings ]
[ Export CSV ]                       Cordless drill · Marco Santos · Power tools
Ana Reyes · ID Pending · [ View ID ] [ Photo thumbs ] [ Review badge / notes ]
[ Verify ID ] [ Reject ID ]          [ Approve ] [ Reject ] / [ Change ]
[ Deactivate ] [ Make Web Admin ]

TRANSACTION MONITORING & LEDGER (#34)
┌──────────────────┬──────────────────┬──────────────────┬──────────────────┐
│ Fees collected   │ Pending fees     │ Paid volume      │ Paid via PayMongo│
└──────────────────┴──────────────────┴──────────────────┴──────────────────┘
[ All | Needs attention | Overdue | Unpaid | Completed ]  [ Export CSV ]
#42 · Cordless drill · Marco Santos → Ana Reyes · Rent ₱300 · Fee ₱15 · Paid (PayMongo)
Nov 18–19 · Due Nov 19, 11:59 PM Asia/Manila · Released / Overdue / Returned
```

## Decisions for team review · Issue #46 (Confirmed Dec 3, 2026)

The [Day 2 plan](../day-02/DBMS_Day02_Requirements_and_Planning.md#information-requiring-group-confirmation) introduced the open product rules below. All workflow and policy decisions are now confirmed and recorded alongside the implemented behavior in the [completion checklist](project-completion-checklist.md#confirmed-barangay-10-policies).

| Topic | Screens affected | Confirmed rule & implementation |
| --- | --- | --- |
| Account onboarding & residency | Auth, Home banner, Accounts | Residents sign up/sign in via password, Email OTP, or Google/Facebook OAuth, browse Explore read-only, and upload a Barangay 10 ID (`resident-ids`) before creating listings or requesting items. System Admins verify or reject IDs and manage `web_admin` access. Rejected ID uploads are purged after 30 days; verified IDs are retained while the account remains active and deleted on account removal. |
| Listing visibility & categories | Explore, My listings, Listing reviews | New listings remain hidden from Explore until an admin records an `approved` review in `listing_reviews`; owners can also hide/show active listings (`listing_status`). Categories come from `equipment_categories`, maintained exclusively by System Admins (`administrator`). |
| Booking dates & cancellations | Listing details, Request dates, Block dates, Handover Pass | Both start and end dates are inclusive; same-day requests and self-request blocks are enforced; borrowers can cancel `pending` requests (`cancel_equipment_request`); owner blocks cannot overlap approved/released reservations—any emergency override requires coordinating with the borrower first so existing reservations are never silently broken. |
| Overdue returns, deposits & retention | Requests, Inbox, Handover Pass, Transactions | Return deadline is 11:59 PM `Asia/Manila` on the final booked day; released items past that timestamp show as `Overdue`; early returns shrink `equipment_calendar.occupied_dates` to free remaining days; rentals calculate `5%` maintainer service fee (min ₱10) and support PayMongo GCash or in-person deposit confirmation. Any separate security deposit, cancellation refund, or late/damage dispute is settled in person with Barangay 10 mediation. Listings, requests, transactions, reviews, and `payment_events` are retained for at least 1 year (or the active audit/academic cycle). |

## Confirmed implementation decisions (Nov 18–Dec 3, 2026)

- **Listing visibility & booking rules (Nov 18):** Admin review before publication, inclusive booking dates, same-day requests, prevention of self-bookings, transaction creation on approval, owner deposit confirmation before pickup, 11:59 PM `Asia/Manila` return deadline, overdue detection after deadline, and early return freeing remaining calendar dates.
- **Pricing & maintainer service fee (Nov 18 & Nov 25):** Rental pricing is `daily_rate * inclusive_days`, stored on approval as `agreed_rental_fee`. Paid rentals add a platform maintainer service fee of `5%` (minimum `₱10.00`) computed by `compute_hulam_service_fee`, settled via PayMongo GCash checkout (`create-paymongo-checkout` / `paymongo-webhook`) or marked paid when the owner confirms receipt in person.
- **Residency & RBAC (Nov 25–26):** New accounts start with `verification_status = 'pending'` and can sign in and browse Explore read-only (`signed_in_active_resident_id`), while borrowing, listing creation, and booking transitions require a verified Barangay 10 ID (`active_resident_id`). `web_admin` accounts can review listings and monitor transactions, while only System Admins (`administrator`) can verify IDs, activate/deactivate residents, or assign `web_admin`.
- **Policy sign-off (Dec 3):** Rejected Barangay IDs purged after 30 days (verified IDs kept while active); System Admins own `equipment_categories` updates; no silent owner block overrides over approved reservations; transaction/review/payment audit logs retained for 1 year; refunds and late/damage disputes handled in person via Barangay 10 mediation.
- **Architecture & storage:** Admin web dashboard uses React + Vite (`admin-web/`) deployed on Vercel. Equipment photos (`equipment-photos`) and resident Barangay IDs (`resident-ids`) use private Supabase Storage buckets with RLS and signed URLs. Email OTP delivery uses the `send-otp-resend` Edge Function with Resend.
