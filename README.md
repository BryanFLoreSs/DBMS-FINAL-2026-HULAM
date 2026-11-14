# HULAM

HULAM is a web and mobile tool and equipment rental and borrowing system for Barangay 10, Malaybalay City, Bukidnon. Residents use the Android app to list equipment, request available dates, and track returns. An authorized administrator uses the web dashboard to manage accounts, review listings, and monitor transactions.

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

If the device is missing, check that the emulator has finished starting or
unlock the phone and accept the USB debugging prompt. If Android licenses are
missing, run `flutter doctor --android-licenses`. If Flutter cannot find
`pubspec.yaml`, check that your terminal is in `mobile/`.

## Database and tools

Supabase will provide HULAM’s managed backend and PostgreSQL database. The Flutter app and admin dashboard will call Supabase over HTTPS. Dashboard hosting and photo storage require group confirmation. pgAdmin and psql are the proposed management tools. dbdiagram.io is reserved for the later modeling phase.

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
| [`mobile/`](mobile/README.md) | Flutter resident app and local preview. |
| [`admin-web/`](admin-web/README.md) | Admin dashboard scope and setup decisions. |
| [`supabase/`](supabase/README.md) | Supabase development plan and migration guidance. |

## Project status

| Work | Status | What we did | Contributors recorded in Git |
| --- | --- | --- | --- |
| [Day 1 project plan](day-01/DBMS_Day01_HULAM.md) | Complete | Defined the project scope, target users, and core workflows. Selected PostgreSQL. | Bryan Flores |
| [Day 2 requirements and database planning](day-02/DBMS_Day02_Requirements_and_Planning.md) | Ready for group review | Documented the requirements and the conceptual, logical, and physical database designs. Listed decisions the group still needs to confirm. | Bryan Flores, Greco Nonan |
| [Physical architecture diagram](day-02/architecture/database-architecture.png) | Proposed | Mapped how the Flutter app and web dashboard reach Supabase. Documented database backups and restore testing. | Bryan Flores |
| [Day 2 group progress report](day-02/DBMS_Day02_Requirements_and_Planning.md#part-6--group-progress-report) | Ready for group review | Recorded completed work, problems, solutions, contributions, and next steps. | Bryan Flores |
| [Initial PostgreSQL schema](database/001_initial_schema.sql) | Draft in repository | Added an initial SQL script for the core records and booking overlap checks. The final database design and testing are planned for a later phase. | Bryan Flores |

## Group members and contributions

| Member | Proposed role | Recorded contribution |
| --- | --- | --- |
| Bryan Flores | Project coordination and repository maintenance | Added the Day 1 plan, expanded the Day 2 requirements, and documented hosting, architecture, and group progress. Added the initial SQL draft. |
| Greco Nonan | Database planning and design | Added and revised the conceptual, logical, and physical database planning section. |
| Kurt Vhasti Rapsing | Requirements and documentation | Pending group confirmation. |
| Dave Karl Sioco | Application integration and testing | Pending group confirmation. |
