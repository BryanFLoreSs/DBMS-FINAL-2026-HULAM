# HULAM

HULAM is a web and mobile tool and equipment rental and borrowing system for Barangay 10, Malaybalay City, Bukidnon. Residents use the mobile app to list equipment, request available dates, and track returns. An authorized administrator uses the web dashboard to manage accounts, review listings, and monitor transactions.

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

The resident mobile app will use Flutter and Dart.

## Database and tools

Supabase provides HULAM’s managed backend, PostgreSQL 17 database, Auth (password, Email OTP via Resend, and Google/Facebook OAuth), private Storage buckets (`equipment-photos` and `resident-ids`), and Edge Functions (`send-otp-resend`, `create-paymongo-checkout`, and `paymongo-webhook`). Both the Flutter app (`mobile/`) and React + Vite admin dashboard (`admin-web/`, deployed on Vercel) call Supabase over HTTPS with least-privilege Row Level Security (RLS). pgAdmin and `psql` are used for database administration, and dbdiagram.io was used for ERD modeling.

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
| [`mobile/`](mobile/README.md) | Flutter starter for the resident mobile app. |
| [`admin-web/`](admin-web/README.md) | Admin dashboard scope and setup decisions. |
| [`supabase/`](supabase/README.md) | Supabase development plan and migration guidance. |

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

## Project status

As of December 3, 2026 (`development`), **28 of 28 GitHub issues are closed (100%)**. See the full [project completion checklist](docs/project-completion-checklist.md) for detailed verification notes.

```mermaid
pie showData
    title GitHub issue progress
    "Closed" : 28
    "Open" : 0
```

| Work | Status |
| --- | --- |
| Android app (`mobile/`) | 4-tab Field Pass UI (`Explore`, `Requests`, `Inbox`, `My listings`), Barangay ID verification gate (read-only Explore for unverified residents), Handover Pass with PayMongo GCash checkout & 5% (min ₱10) service fee display, Resend Email OTP & Google/Facebook OAuth, and in-app Mobile Admin mode. `flutter analyze` passes (0 issues) and **66/66** Flutter tests pass. |
| Admin dashboard (`admin-web/`) | React + Vite PWA deployed on Vercel with System Admin (`administrator`) vs Web Admin (`web_admin`) RBAC, Barangay ID preview & verification, listing photo review, search/filters, maintainer service fee ledger KPIs, and formula-safe CSV export. **18/18** unit tests and `npm run build` pass. |
| Supabase (`supabase/`) | **30** versioned SQL migrations, 3 Edge Functions (`send-otp-resend`, `create-paymongo-checkout`, `paymongo-webhook`), RLS & private Storage policies, and PostgreSQL 17 CI (`verify_postgres.sh` with 11 SQL suites + concurrency test). Encrypted backup restore drill passed in an isolated environment. |
| Wireframes & policy sign-off | Completed in [workflow-wireframes.md](docs/workflow-wireframes.md) with finalized Barangay 10 policies. [#41](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/issues/41) and [#46](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/issues/46) are closed. |

Remaining live pre-demo checks: confirm live Resend Email OTP / password-reset inbox delivery, run a hosted Android PayMongo sandbox checkout + webhook round-trip, and smoke-test `administrator` vs `web_admin` on the latest Vercel deployment.

## Group members and contributions

This chart counts the 133 non-merge commits in `development` at commit `a243af1`. Work completed outside Git is recorded separately when confirmed.

```mermaid
pie showData
    title Recorded non-merge commits
    "Bryan Flores" : 119
    "Greco Nonan" : 13
    "Dave Karl Sioco" : 1
```

| Member | Recorded contribution |
| --- | --- |
| Bryan Flores | Wrote the initial project plan and expanded the requirements. Built and tested the Flutter app, booking workflows, and admin dashboard. Documented deployment and database recovery. |
| Greco Nonan | Wrote and revised the database planning and ERD documentation. Contributed Supabase Auth mapping and resident access policies. |
| Kurt Vhasti Rapsing | Drew the [HULAM system flowchart](docs/system-flowchart.md) in diagrams.net. Additional work is pending group confirmation. |
| Dave Karl Sioco | Corrected title punctuation in the requirements document. Additional work is pending group confirmation. |
