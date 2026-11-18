# HULAM project completion checklist

Reviewed November 14, 2026 against GitHub `development` at `489cf82`, the local Flutter worktrees, the Day 1 and Day 2 plans, the ERD and SQL draft, the resident design export, and the live issue tracker. Check a work item when its stated result has been verified.

## What is in place

- [x] Day 1 scope, Day 2 planning, an architecture diagram, ERD with DBML, and a PostgreSQL draft. The draft includes calendar exclusion constraints for approved bookings and blocked dates.
- [x] Flutter resident preview for catalog search, offer/category/availability filters, listing edits, sample photos, blocked dates, booking requests, owner decisions, and release/return. [PR #55](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/55) and [PR #56](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/56) are merged. The preview uses in-memory sample data and lets one device simulate both sides of a booking.
- [x] Hosted development setup is documented for Sydney, with Data API and three sample Auth identities. [#26](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/issues/26) is closed. Hosted sign-in and application role assignments still need verification.
- [x] Six resident screen references are available in the local Stitch export. The Flutter [resident UI guide](frontend-ux-ui.md) describes the implemented demo.

## P0 · Resolve decisions and establish the shared backend

- [ ] Record group decisions from [Day 2](../day-02/DBMS_Day02_Requirements_and_Planning.md#information-requiring-group-confirmation). Cover account eligibility and onboarding, category ownership, listing visibility and review timing, same-day and inclusive date boundaries, self-requests, blocked-date changes around existing reservations, rate units, and record retention.
- [ ] Confirm transaction creation timing, due-date/timezone rules, overdue behavior, and which transitions owners can perform. Align [#33](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/issues/33) with [#43](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/issues/43), which calls for a deposit-confirmed gate before handover in the wireframes. Decide whether the gate applies to the implementation, who confirms it, its amount and method, and refund rules. The preview currently allows release directly after approval.
- [ ] Complete [#27](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/issues/27). The issue has reopened. GitHub `development` still contains only the [draft SQL](../database/001_initial_schema.sql) and ERD. Review the existing local migration candidate, locate any applied schema and migration history, then check in reviewed migrations and repeatable sample data. Verify a clean setup and plan an upgrade or baseline if the hosted environment already has tables or data.
- [ ] Link application accounts to Supabase Auth identities, replace the SQL draft's application-level `password_hash` design, and map the owner, borrower, and admin sample users. Verify all three can sign in and a teammate can access the hosted project with their own account. [Supabase setup notes](../supabase/README.md)
- [ ] Implement least-privilege grants, RLS, and storage policies. Test anonymous, inactive, unrelated resident, owner, borrower, and administrator access. Verify residents cannot promote themselves, read unrelated records, or write directly to booking/calendar records to bypass the workflow. [#28](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/issues/28)
- [ ] Implement Supabase sign-in and sign-out in Flutter, session restoration and expiry, and clear invalid-credential and network errors. Verify on Android with the publishable key. Add Internet permission to the main Android manifest for release builds. [#29](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/issues/29)

## P1 · Connect resident and administrator workflows

- [ ] Persist owner listings, rates, categories, listing status, and blocked dates. Select an image storage provider, implement device photo selection and authorized uploads, and test that another resident cannot change the listing or its photos. Verify saved data survives restart. [#30](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/issues/30)
- [ ] Query the shared catalog by item details and approved visibility and availability rules. Persist borrowing/rental requests with the selected offer and dates, handle duplicate submissions and stale availability, and show multiple requests and their history. The demo currently stores one borrower booking at a time. [#31](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/issues/31)
- [ ] Implement owner-only approval and decline in the database. Apply the agreed transaction creation rule atomically with approval, retain the overlap constraints, and prevent bypass via direct writes. Test concurrent approvals, a shared boundary day, owner blocks created concurrently, unrelated callers, and repeated actions. [#32](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/issues/32)
- [ ] Persist release, due, and return timestamps and the agreed rental terms. Enforce transitions using the signed-in owner and show records to authorized borrowers and administrators. Test invalid ordering, overdue items, repeat actions, and what happens to the next handover when equipment is still out. Resolve the preview/SQL difference for whether a returned booking still occupies its originally reserved days. [#33](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/issues/33)
- [ ] Confirm admin web framework and hosting. Build the dashboard for sign-in, account status, listing review, and transaction monitoring. The folder currently contains only setup notes. Verify resident denial at both the page and Supabase operation level. [#34](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/issues/34)
- [ ] Complete and link the borrower, owner, and admin navigation map and wireframes. Reuse the six existing resident designs and fill the missing sign-in, listing-management, admin, deposit, and failure states. Test empty search, invalid sign-in, unavailable dates, booking conflicts, and loading/retry states. Review at phone width with the group. [#41–#46](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/issues/41)

## P2 · Verify and prepare the handoff

- [ ] Align local `development` with the latest remote while preserving local work. Both inspected worktrees contain uncommitted iOS scaffolding and a generated counter test that references undefined `MyApp`. Review which changes belong in the project and remove or replace the stale test so whole-worktree checks can pass. Android is the documented delivery target.
- [ ] Add automated analysis and widget tests in CI. Cover availability filtering, blocked dates, declined requests, and the agreed handoff edge cases. Add database tests for permissions, concurrent approvals, and invalid transitions. The tracked widget suite currently has two tests.
- [ ] Run the integrated workflow on a phone or emulator with separate accounts. Owner creates a listing, borrower finds it and requests dates, owner approves and records release/return, borrower sees changes after restart, admin monitors the transaction, and an unauthorized resident is denied. Test an overlapping request and a network error during a write.
- [ ] Prepare the Android demo build, branding, app label, and setup instructions. Replace debug signing if distributing a release build. Verify the installed build connects to the intended environment and that the default GitHub branch or submission instructions point to the demo version.
- [ ] Assign backup ownership and retention. Export dated encrypted schema/data and a matching photo backup outside Git. Restore in isolation and record checks for Auth recovery, sign-in, roles, bookings, and matching images. [#35](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/issues/35)
- [ ] Confirm submission requirements and group contributions. Check the Day 2 [issue #9](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/issues/9) discrepancy with the instructor or team. The closed issue title specifies 15 functional and 8 non-functional requirements, while the current Day 2 Part 1 lists 7 and 4. Confirm whether Day 3, screenshots, and additional progress evidence are required. Their current repository folders contain placeholders.

## Verification

### Information Requiring Group Confirmation

The [Day 1 scope](../day-01/DBMS_Day01_HULAM.md) and [Day 2 plan](../day-02/DBMS_Day02_Requirements_and_Planning.md) establish that selected adults in Barangay 10 can borrow and list equipment under one account, owners decide requests for their own listings, and approval reserves the item. The P0 decisions item remains open pending confirmation of the following rules.

| Topic | Current project evidence | Decision to record |
| --- | --- | --- |
| Accounts | Selected adults are in scope. The hosted development setup is invite-only. | Who verifies residency and eligibility, and who issues or deactivates actual resident accounts? |
| Categories and listings | The SQL draft has categories, active listings, and review history. Search visibility has no review requirement in the draft. | Who manages categories? Must a listing or a material edit pass admin review before it appears in search? |
| Requests | The draft includes both date endpoints, allows one-day bookings, rejects self-requests, and rejects blocks that overlap approved reservations. | Adopt these rules or specify the exceptions, including what an owner can do when an existing reservation conflicts with a new block. |
| Rates and retention | The Flutter preview uses daily peso rates. The SQL draft permits any nonblank rate unit. The Day 2 plan leaves retention open. | Confirm allowed rate units and when accounts, listings, photos, requests, transactions, and reviews may be archived or deleted. |

The transaction and handover item also remains open. The [README](../README.md#local-sql-draft) proposes creating the transaction atomically with approval, and the [SQL draft](../database/001_initial_schema.sql) allows at most one transaction per approved request. The Flutter preview shows the last booked day as the return date and allows the owner to release immediately after approval. Neither the Day 2 plan nor the discussion on issues #33 and #43 records an approved production rule.

| Topic | Decision to record |
| --- | --- |
| Transaction creation | Confirm creation on approval or identify the event that creates the transaction. |
| Due date and overdue equipment | Set the deadline time and timezone. Decide when overdue status appears and what happens if the next pickup is due while the item is still out. |
| Handover and return | Confirm the owner actions and when an early return frees the reserved dates. |
| Deposit | Confirm whether the gate in #43 applies to the implemented workflow. If it does, specify eligible requests, amount, payment method, who confirms receipt, and how refunds are recorded. |

### Audit checks

- A clean clone of GitHub `development` at `489cf82` passed `flutter analyze --no-pub` and both tracked widget tests. `flutter build apk --debug --no-pub` produced a debug APK.
- One Android phone was visible to ADB. Installation and an on-device walkthrough remain pending.
- GitHub showed #26 and #27 closed, #28–#35 and #41–#46 open, and no open pull requests at review time. GitHub's default branch is `main`, which lacks the merged resident demo.
- The hosted database schema, live Auth, access policies, deployed dashboard, and restored data still need end-to-end verification.
- Issue #27 follow-up on November 14. Found the untracked candidate at `../HULAM-issue-27/supabase/migrations/20261113000000_initial_hulam_schema.sql` in the sibling worktree, alongside its ERD review notes. It enables RLS and revokes client grants, but retains the draft account model and assumes draft booking rules. The worktree changes are preserved. Review and test the candidate after confirming the schema rules and checking the hosted migration history.

### Direct implementation progress

- Local `development` was fast-forwarded to `489cf82`. The uncommitted iOS scaffolding was preserved. The generated counter test was replaced with a HULAM configuration regression test.
- Added versioned Supabase migration candidates for the initial schema, Auth UUID mapping, active-profile access, owner listing details, booking participant reads, and owner-only decline. Approval, release, return, and the remaining writes still require their authorized database operations. The migration candidates have not been applied to the hosted project.
- Added the Android Supabase sign-in and sign-out screen and Flutter CI configuration. A configured build reaches the Auth screen. With no configuration, the resident sample preview remains accessible. Live sign-in and sign-out require a hosted publishable configuration, a sample account, and an Android target.
- Added the [resident and admin wireframes](workflow-wireframes.md), including deposit states, and a [hosted backup and recovery runbook](../supabase/README.md#classroom-backup-and-restore-drill). Group review, hosted restore with Auth and photos, and dashboard implementation remain open.
- Verified Flutter analysis, three widget tests, and a debug APK on the local worktree. Verified the migration candidates and SQL assertions on two isolated PostgreSQL 17 databases and after a dump/restore. The local test uses a minimal Auth schema and simulated identity claims. Hosted Supabase, simultaneous approval, and physical-device flows still require verification. ADB showed no connected target during this implementation pass.
- Added a two-session approval regression check. The original calendar trigger could deadlock during competing inserts. A per-listing transaction lock now serializes calendar inserts before the exclusion check. Three clean PostgreSQL 17 runs passed the SQL suite and returned exactly one committed approval and one exclusion violation for overlapping bookings. This verifies the draft database constraint under concurrent writes. The owner-authorized approval operation and agreed transaction creation rule remain open.
- Added a GitHub Actions database job and a reusable PostgreSQL smoke-test command. Ran the same command locally against a fresh PostgreSQL 17 service with password authentication. Migration, permission, and two-session overlap checks passed. GitHub will run the job once the workflow is pushed.
- Added a Flutter availability regression test. Choosing the drill's blocked date removes it from Explore, leaves the grass cutter available, and clearing the filter restores the drill. Flutter analysis and all four widget tests passed.
- Added and verified read-only booking and transaction monitoring for active administrators. The PostgreSQL suite checks that active administrators can read records across accounts, inactive administrators are denied, and even active administrators cannot update transaction state directly. The administrator web interface is still pending.
- Extended administrator read access to equipment listings and listing review history. The full PostgreSQL CI command passed locally, including checks that residents cannot read review history and inactive administrators cannot inspect listings or reviews. Publication rules and review submission remain open.
- Added listing review submission under the signed-in active administrator's own identity. The isolated PostgreSQL suite passed administrator submission and resident denial. Submission records a review without changing publication status. The dashboard form and publication decision remain pending.
- Added administrator database access to resident account status and an RPC for activating or deactivating a resident. The isolated suite passed active administrator changes, resident denial, and protection against using administrator visibility to edit another owner's listing. The RPC does not change administrator membership or Auth identity links. Dashboard controls remain pending.
- Added owner-only read access to blocked dates. The full isolated PostgreSQL suite passed, including owner and requester access checks. The blocked-date write rules and shared catalog availability remain pending.
- Added owner-only removal of blocked dates. The PostgreSQL suite verified that removing an owner's block removes its calendar row and preserves another owner's block and calendar row. Creating or changing conflicting blocked dates remains subject to the group decision.
- Connected the configured Flutter app to Supabase for resident listing reads and edits to names and descriptions. The screen loads listings for the signed-in active resident and refreshes after a save. Creating listings, managing other fields, and verifying the flow against hosted Supabase on Android remain open.
- Added a Flutter decline regression test. It verifies that the borrower sees the owner's declined decision and that the timeline omits approval. Flutter analysis and all five widget tests passed.
- Connected the signed-in listing editor to the owner-only blocked-date read policy. It displays date ranges, an empty state, and a retry action. Flutter analysis and all five existing widget tests passed. Hosted Android verification remains pending.
- Connected blocked-date removal to the configured Flutter owner listing editor. It refreshes the selected listing's blocks after deletion and shows a retryable error on failure. Analysis and five widget tests passed. Hosted Android confirmation remains pending.
- Added a My requests screen to the signed-in Flutter app. It reads the active resident's latest 50 requests and displays their dates and decision or transaction state, with loading, empty, and retry states. Flutter analysis and five widget tests passed. The hosted API response and on-device flow still require verification.
- Booking history now shows stored due, release, and return timestamps using the device's date and time format. Flutter analysis and all five tests passed. The app still needs hosted verification and the group-approved rule for computing deadlines.
- Added older and newer navigation to borrower and incoming request history. Pages use the request ID as a cursor, so new requests do not shift the results while paging. Flutter analysis and all five widget tests passed. Pagination against hosted data remains unverified.

## November 18 implementation and verification

The approved booking, publication, rental, and hosting choices are recorded in [workflow wireframes](workflow-wireframes.md#confirmed-implementation-decisions--november-18-2026).

| Issues | Evidence and remaining acceptance |
| --- | --- |
| #27, #28 | PostgreSQL 17 clean setup and access checks passed. The hosted migration history matched the prior repository migrations. Apply the new migrations after review and backup. |
| #29 | Flutter sign-in regression tests and the Android debug build passed. Verify hosted sign-in and sign-out with a sample resident. |
| #30, #31 | Connected listing creation, rate editing, availability, photo management, and borrowing and rental requests are implemented. Verify them on Android against Supabase Storage and the hosted migrations. |
| #32, #33 | The database tests cover owner-only approval, blocked dates, overlapping bookings, daily fee calculation, deposit and pickup order, repeated calls, and freeing dates after a return. Walk through the Android flow with separate users against hosted Supabase. |
| #34 | The dashboard implements resident account status, listing reviews, and transaction monitoring. Deploy it to Vercel and verify an administrator and a resident against hosted Supabase. |
| #35 | A disposable PostgreSQL backup was restored and the booking and photo metadata tests passed on the restored database. The hosted exercise still requires encrypted schema and data backups, a matching Storage export, and an isolated Supabase restore that verifies Auth and actual file access. |
| #41, #46 | The wireframes and resident and administrator navigation maps are in the repository, with the approved decisions recorded. Group review remains the acceptance step. |
