# HULAM | Day 5 Progress Log

**Database Management Systems · Group HULAM** · Saturday, November 15, 2026 (Asia/Manila)

**Members** — Bryan Flores, Greco Nonan, Kurt Vhasti Rapsing, and Dave Karl Sioco

**Instructor** — EJ Loudale Cañete

This log follows [Day 4](../day-04/DBMS_Day04_Resident_Demo_and_Access_Rules.md). It was written on November 20 from the Git history, merged pull requests, and closed issues.

## Summary

This was the biggest database day. The ERD became Supabase migrations with automated database checks, Greco's RLS work was merged, and the Android app was connected to Supabase for sign-up, listing creation, and borrowing requests. The workflow wireframes and the open decisions were also written down for team review.

## Work completed

| Area | What was done | Who |
| --- | --- | --- |
| Database | Added the HULAM Supabase migrations and database checks that run in CI. Fixed the PostgreSQL port lookup in the database CI job. | Bryan Flores |
| Database security | Merged the Supabase RLS security work (Auth mapping and resident access policies). Removed a conflicting, unapplied resident security migration. | Greco Nonan (RLS), Bryan Flores (merge and cleanup) |
| Mobile app | Connected the Android resident workflows to Supabase. Enabled resident sign-up, listing creation, and borrowing requests. Clarified the sign-up confirmation for existing accounts. | Bryan Flores |
| Testing | Fixed retrying a failed request-history load. Added tests for invalid sign-in credentials and retry. | Bryan Flores |
| Design | Added the completion checklist and the workflow wireframes. Sketched the resident and administrator workflows and the pending and confirmed deposit handover states. Marked the open decisions for team review. | Bryan Flores |

## Pull requests merged

- [#57](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/57) Document HULAM completion checklist and workflow wireframes
- [#58](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/58) Connect Android resident workflows to Supabase
- [#59](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/59) Add HULAM Supabase migrations and database checks
- [#60](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/60) Describe HULAM as a mobile app across project docs
- [#61](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/61) Fix retrying a failed resident request history load
- [#62](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/62) Workflow screen sketches
- [#63](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/63) Supabase RLS security
- [#64](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/64) Document open workflow decisions for team review
- [#65](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/65) Fix PostgreSQL port lookup in database CI
- [#66](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/66) Enable resident signup, listing creation, and borrowing requests
- [#67](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/67) Clarify signup confirmation for existing accounts
- [#68](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/68) Remove conflicting unapplied resident security migration

## Issues closed

- [#42](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/issues/42) Mobile and admin dashboard navigation
- [#43](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/issues/43) Deposit requirement before handover
- [#44](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/issues/44) Low-fidelity wireframes
- [#45](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/issues/45) Loading, empty, and error states

## Next

- Show listing details before a resident requests equipment.
- Build owner approval, release, return, and the administrator dashboard on the real database.
