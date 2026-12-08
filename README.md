# HULAM

HULAM is a web and mobile tool and equipment rental and borrowing system for Barangay 10, Malaybalay City, Bukidnon. Residents use the mobile app to list equipment, request available dates, and track returns. An authorized administrator uses the web dashboard to manage accounts, review listings, and monitor transactions.

## Course

HULAM is a San Isidro College final project for three subjects:

| Subject | Instructor |
| --- | --- |
| Database Management Systems (DBMS) | EJ Loudale Cañete |
| System Integration | EJ Loudale Cañete |
| App Development | James Paul Pandan |

## Getting started

- [Run HULAM on your Android phone or emulator](#run-the-android-app).
- For backend work, see the [Supabase development notes](supabase/README.md). For dashboard work, see the [admin dashboard notes](admin-web/README.md).
- Before making changes, check the [development issues](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/issues) and the [repository instructions](AGENTS.md).

## Objectives

- Store accounts, equipment listings, photos, rental rates, and availability.
- Let residents submit requests and owners approve or decline them.
- Prevent overlapping approvals and track equipment release, due dates, and returns.
- Provide an admin dashboard for account, listing, and transaction monitoring.

## Run the Android app

Install the Flutter SDK and add its `bin` folder to your PATH. Flutter includes
Dart, and this project requires Dart 3.13.5 or newer within the 3.x series.
Install Android Studio with the Android SDK and Platform Tools, then follow the
[Flutter Android setup guide](https://docs.flutter.dev/platform-integration/android/setup)
if `flutter doctor` reports a missing tool or license.

Clone the development branch:

```sh
git clone --branch development https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM.git
cd DBMS-FINAL-2026-HULAM/mobile
```

If you already have the repository, use the `development` branch and run
the following commands from `mobile/`.

### Run on an Android phone over USB

1. On your phone, open **Settings → About phone** and tap **Build number**
   seven times to enable Developer options. Menu names can vary by phone.
2. Open **Developer options** and turn on **USB debugging**.
3. Connect the phone with a USB data cable. Unlock it and tap **Allow** when
   it asks to allow USB debugging from your computer.
4. In your terminal, get the dependencies and find the phone's device ID.

   ```sh
   flutter pub get
   flutter devices
   ```

5. Copy the Android device ID shown by Flutter and replace `YOUR_DEVICE_ID`
   in this command.

   ```sh
   flutter run -d YOUR_DEVICE_ID lib/main.dart
   ```

If the phone does not appear, reconnect it with a data-capable cable and run
`adb devices`. If it shows `unauthorized`, unlock the phone and accept
the USB debugging prompt, then run `flutter devices` again.

### Run on an Android emulator

Start an emulator in Android Studio's **Device Manager**. Run `flutter pub get`
and `flutter devices`, then use the same `flutter run -d` command with the
emulator's device ID.

Tap **Enter resident preview** on the sign-in screen to try the sample catalog
and listing editor. The preview uses local sample data and runs without
Supabase credentials.

### Development commands

Run these from `mobile/`.

| Command | What it does |
| --- | --- |
| `dart format lib test` | Formats the app and test Dart files. |
| `flutter analyze` | Checks the Flutter project for code issues. |
| `flutter test` | Runs the Flutter tests. |
| `flutter build apk --debug` | Builds a test APK at `build/app/outputs/flutter-apk/app-debug.apk`. |

While `flutter run` is open, press `r` for hot reload, `R` for hot restart,
or `q` to quit. See the [Flutter command reference](https://docs.flutter.dev/reference/flutter-cli)
for more commands.

## Database and tools

Supabase provides HULAM’s managed backend, PostgreSQL 17 database, Auth (password, Email OTP via Resend, and Google/Facebook OAuth), private Storage buckets (`equipment-photos` and `resident-ids`), and Edge Functions (`send-otp-resend`, `create-paymongo-checkout`, `paymongo-webhook`, `send-notification-email`, `deliver-queued-emails`, and `send-push`). Both the Flutter app (`mobile/`) and React + Vite admin dashboard (`admin-web/`, deployed on Vercel) call Supabase over HTTPS with least-privilege Row Level Security (RLS). pgAdmin and `psql` are used for database administration, and dbdiagram.io was used for ERD modeling.

## Local SQL draft

Run the [initial PostgreSQL schema](database/001_initial_schema.sql) from the
repository root against an empty local development database:

```sh
createdb hulam
psql -X -v ON_ERROR_STOP=1 -d hulam -f database/001_initial_schema.sql
```

Use a database account that can create the tables and enable `btree_gist`.
Requested dates and owner-blocked dates include both endpoints. Application code
should approve a request and create its equipment transaction in the same
database transaction.

## Development structure

| Folder | Purpose |
| --- | --- |
| [`mobile/`](mobile/README.md) | Flutter resident mobile app and its tests. |
| [`admin-web/`](admin-web/README.md) | React + Vite Admin and Moderator dashboard. |
| [`supabase/`](supabase/README.md) | SQL migrations, Edge Functions, and PostgreSQL tests. |
| [`landing/`](landing/index.html) | Public landing site with Terms, Privacy, and Delete Account pages, deployed on Vercel. |
| [`docs/`](docs/) | Design, flowchart, wireframe, legal, and completion-checklist documents. |
| [`.maestro/`](.maestro/) | Maestro end-to-end flows for the mobile app. |

## Daily logs

| Day | Date | Focus |
| --- | --- | --- |
| [Day 1](day-01/DBMS_Day01_HULAM.md) | Nov 11 | Project plan, problems, objectives, and initial database planning |
| [Day 2](day-02/DBMS_Day02_Requirements_and_Planning.md) | Nov 12 | Requirements analysis and database planning |
| [Day 3](day-03/DBMS_Day03_ERD_and_Resident_Preview.md) | Nov 13 | ERD, system flowchart, Supabase project, first resident preview |
| [Day 4](day-04/DBMS_Day04_Resident_Demo_and_Access_Rules.md) | Nov 14 | Full resident demo with booking conflicts, and RLS groundwork |
| [Day 5](day-05/DBMS_Day05_Supabase_Migrations_and_Wireframes.md) | Nov 15 | Supabase migrations and checks, Android connected, wireframes |
| [Day 6](day-06/DBMS_Day06_Listing_Details.md) | Nov 16 | Listing details before requesting |
| [Day 7](day-07/DBMS_Day07_Sign_In_Tests.md) | Nov 17 | Sign-in regression tests merged |
| [Day 8](day-08/DBMS_Day08_Booking_and_Admin_Workflows.md) | Nov 18 | Booking workflow and administrator dashboard |
| [Day 9](day-09/DBMS_Day09_Device_Testing_and_Progress.md) | Nov 19 | Phone test end to end, issues closed, progress charts |
| [Day 10](day-10/DBMS_Day10_Demo_Build_UX_and_Hardening.md) | Nov 20 | Demo build, UX pass, more database tests, demo data cleanup |
| [Day 11](day-11/DBMS_Day11_Device_Tests_and_Requirements.md) | Nov 21 | Device tests passed, demo listings, 15/8 requirements, flowchart link |
| [Day 12](day-12/DBMS_Day12_Rest_and_Review.md) | Nov 22 | Rest and review day before design-system merge |
| [Day 13](day-13/DBMS_Day13_Marketplace_Design_Refresh.md) | Nov 23 | Marketplace design-system refresh and animated sign-in feedback (PR #81) |
| [Day 14](day-14/DBMS_Day14_Field_Pass_UI_Redesign.md) | Nov 24 | Field Pass handover screen, segmented Activity Queue, UX/UI redesign (PR #82) |
| [Day 15](day-15/DBMS_Day15_Core_Features_RBAC_and_PayMongo.md) | Nov 25 | 9 migrations, 3 Edge Functions, 4-tab UI, Barangay ID, PayMongo GCash, RBAC |
| [Day 16](day-16/DBMS_Day16_Unverified_Explore_Browse.md) | Nov 26 | Read-only Explore browse for unverified residents and Not verified status |
| [Day 17](day-17/DBMS_Day17_Rest_and_Review.md) | Nov 27 | Rest and review day |
| [Day 18](day-18/DBMS_Day18_Admin_Exports_CI_and_Mobile_Polish.md) | Nov 28 | Admin CSV export, unit tests, admin-web CI, Mobile Admin & Explore polish |
| [Day 19](day-19/DBMS_Day19_A11y_Sweep_Ledger_and_CI_Fixes.md) | Nov 29 | 1.6x a11y sweep (PRs #94–#109), ledger KPIs, inline ID preview, CI fix |
| [Day 20](day-20/DBMS_Day20_PR_Merges_and_Log_Sync.md) | Nov 30 | Merged PRs #110, #111, #113, #114 and synced Day 3–11 logs |
| [Day 21](day-21/DBMS_Day21_Explore_Hero_Revamp_and_Admin_Modal.md) | Dec 1 | Explore atmospheric hero & floating search, PR #118, relative-date test fix |
| [Day 22](day-22/DBMS_Day22_Codebase_Graph_Analysis.md) | Dec 2 | Local codebase knowledge graph analysis (`graphify-out/`) |
| [Day 23](day-23/DBMS_Day23_Auth_Wizard_Profile_and_Booking_Chat.md) | Dec 3 | Closed #41 & #46 (28/28), 3-step auth wizard, Profile tab, pickup & booking chat |
| [Day 24](day-24/DBMS_Day24_GCash_Deposits_and_Borrower_Ratings.md) | Dec 4 | Direct-transaction chat switcher, mandatory GCash deposits, local borrower ratings |
| [Day 25](day-25/DBMS_Day25_Security_Hardening_Admin_Reset_and_Maestro.md) | Dec 5 | Edge Function hardening, admin-web OTP reset, Maestro E2E flows, Day 12–25 logs |
| [Day 26](day-26/DBMS_Day26_Photo_Upload_Pickup_Map_and_Locking.md) | Dec 6 | WebP photo upload, MapLibre pickup pin and GPS directions, pessimistic locking (PR #123) |
| [Day 27](day-27/DBMS_Day27_Borrowing_Lending_Mode_and_Neighbor_Journey.md) | Dec 7 | Borrowing/Lending mode, FIFO queue, auto-deposit, Neighbor Journey (PR #124) |
| [Day 28](day-28/DBMS_Day28_Portals_Wallet_Expiry_Offers_and_Push.md) | Dec 8 | Admin/Moderator portals, Trust Points wallet, request expiry and offers, push, account deletion (PR #125) |
| [Day 29](day-29/DBMS_Day29_Release_Build_Landing_and_Withdrawals.md) | Dec 9 | Release 1.0.0+3, landing Vercel config, wallet withdrawals in progress, Day 26–29 logs |

## Project status

As of December 9, 2026 (`development` at `df28a5e`), **28 of 28 GitHub issues are closed (100%)**. The last full local verification ran on December 8 at `51c8cf0`: Flutter (129 tests), admin web (23 tests + build), and PostgreSQL (45 migrations, 15 SQL suites + concurrency test). The 10 migrations and 2 Edge Functions added after that run have not been re-verified together yet. See the full [project completion checklist](docs/project-completion-checklist.md) for detailed verification notes.

```mermaid
pie showData
    title GitHub issue progress
    "Closed" : 28
    "Open" : 0
```

| Work | Status |
| --- | --- |
| Android app (`mobile/`) | Field Pass UI (`Explore`, `Requests`, `Inbox`, `My listings`, `Profile`), choreographed opening animation, 3-step Create Account wizard (live email availability, 1-minute OTP cooldown, low-MB camera ID upload), Barangay ID verification gate, pickup location & participant-only booking chat with direct `+` item switcher, Handover Pass with mandatory PayMongo GCash refundable deposits & 5% (min ₱10) service fee display, and refactored Mobile Admin mode. Also includes post-return borrower ratings, Borrowing/Lending mode, Trust Points / EXP wallet with a Level 2 gate for paid rentals, early returns, notifications, an onboarding tour, and Maestro E2E flows. |
| Admin dashboard (`admin-web/`) | React + Vite PWA deployed on Vercel with System Admin (`administrator`) vs Web Admin (`web_admin`) RBAC, Barangay ID preview & verification, resident email/activity counts & safe System Admin account delete, listing photo review, search/filters, maintainer service fee ledger KPIs, and formula-safe CSV export. Also includes separate Admin and Moderator portals with business analytics and telemetry, and a 2-step email OTP password reset. |
| Supabase (`supabase/`) | **55** versioned SQL migrations, 6 Edge Functions (`send-otp-resend`, `create-paymongo-checkout`, `paymongo-webhook`, `send-notification-email`, `deliver-queued-emails`, `send-push`), request expiry and freed-date offers, push device tokens, account deletion requests, RLS & private Storage policies, and PostgreSQL 17 CI (`verify_postgres.sh` with 15 SQL suites + concurrency test). Encrypted backup restore drill passed in an isolated environment. |
| Wireframes & policy sign-off | Completed in [workflow-wireframes.md](docs/workflow-wireframes.md) with finalized Barangay 10 policies. [#41](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/issues/41) and [#46](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/issues/46) are closed. |

Remaining live pre-demo checks: re-run Flutter, admin-web, and database verification on `df28a5e` and on the uncommitted wallet withdrawal work before committing it, confirm live Resend Email OTP / password-reset inbox delivery, run a hosted Android PayMongo sandbox checkout + webhook round-trip, and smoke-test `administrator` vs `web_admin` on the latest Vercel deployment.

## Group members and contributions

This chart counts the 196 non-merge commits in `development` at commit `df28a5e`. Work completed outside Git is recorded separately when confirmed.

```mermaid
pie showData
    title Recorded non-merge commits
    "Bryan Flores" : 182
    "Greco Nonan" : 13
    "Dave Karl Sioco" : 1
```

| Member | Recorded contribution |
| --- | --- |
| Bryan Flores | Wrote the initial project plan and expanded the requirements. Built and tested the Flutter app, booking workflows, and admin dashboard. Documented deployment and database recovery. |
| Greco Nonan | Wrote and revised the database planning and ERD documentation. Contributed Supabase Auth mapping and resident access policies. |
| Kurt Vhasti Rapsing | Drew the [HULAM system flowchart](docs/system-flowchart.md) in diagrams.net. Additional work is pending group confirmation. |
| Dave Karl Sioco | Corrected title punctuation in the requirements document. Additional work is pending group confirmation. |
