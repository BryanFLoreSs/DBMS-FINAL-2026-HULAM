# HULAM | Day 10 Progress Log

**Database Management Systems · Group HULAM** · Thursday, November 20, 2026 (Asia/Manila)

**Members** — Bryan Flores, Greco Nonan, Kurt Vhasti Rapsing, and Dave Karl Sioco

**Instructor** — EJ Loudale Cañete

This log follows [Day 9](../day-09/DBMS_Day09_Device_Testing_and_Progress.md). It was written on the same day from the work done and the results checked.

## Summary

The day focused on getting HULAM ready for the demo. The local checkout was cleaned up, more database tests were added, a signed Android demo build was made and installed, both the mobile app and the admin dashboard got a UX/UI pass, and the junk test listings were hidden from the hosted catalog.

## Work completed

| Area | What was done | Who |
| --- | --- | --- |
| Cleanup | Removed an old nested copy of the repository, kept the iOS folder for simulator testing, and ignored the Supabase CLI cache. | Bryan Flores |
| Database tests | Added tests for actions that must be rejected: approving a declined request, declining an approved one, non-owners releasing or returning, rewriting a deposit after pickup, and changing listing columns that should be locked. | Bryan Flores |
| Demo build | Named the app HULAM, added a new app icon, and set up release signing with an upload key. Built a signed APK that connects to hosted Supabase and installed it on the Redmi Turbo 4 Pro. | Bryan Flores |
| Mobile UX | Made Explore fit several listings on a phone, greyed out unavailable days in the date picker, added the deposit step to the preview, and fixed wording. | Bryan Flores |
| Admin UX | Added a review queue for pending listings, a confirmation before activating or deactivating accounts, readable status badges, and transactions with item, borrower, and owner names. | Bryan Flores |
| Database health | Ran the Supabase advisors. All 18 migrations matched the repository. Wrote a migration to pin a trigger function's search path and a policy so borrowers can see the names of items they requested. | Bryan Flores |
| Demo data | Hid five test listings (set to inactive, not deleted) so the catalog looks clean for the demo. | Bryan Flores |

## Testing

- The database suite passed on a fresh PostgreSQL 17 container. Each new test also failed when its protection was removed on purpose, which shows the tests actually check something.
- `flutter analyze` found no issues and all 10 Flutter tests passed.
- The signed APK was installed on the Redmi and opened on the HULAM sign-in screen connected to hosted Supabase. Signing in with this build was not tested yet.
- The admin dashboard was checked against the hosted project while signed in as an administrator, without changing any data.

## Pull requests merged

- [#75](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/75) Prepare Android demo build and test rejected owner transitions
- [#76](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/76) Polish resident mobile UX
- [#77](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/77) Make the admin dashboard safer and easier to read

## Open at the end of the day

- [#78](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/78) Show item names in request history and pin a trigger search path. The two migrations are not applied to the hosted project yet.
- Add two or three real listings for the demo, rebuild the APK, and sign in once on the phone.
- Device tests: an unauthorized resident being denied, an overlapping request, and a network error during a write.
- Team review of #41 and #46, the password reset email check, the issue #9 requirements count, and the remaining group contributions.
