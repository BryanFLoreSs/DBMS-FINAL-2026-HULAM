# HULAM | Day 9 Progress Log

**Database Management Systems · Group HULAM** · Wednesday, November 19, 2026 (Asia/Manila)

**Members** — Bryan Flores, Greco Nonan, Kurt Vhasti Rapsing, and Dave Karl Sioco

**Instructor** — EJ Loudale Cañete

This log follows [Day 8](../day-08/DBMS_Day08_Booking_and_Admin_Workflows.md). It was written on November 20 from the Git history, merged pull requests, closed issues, the [README status](../README.md), and the [completion checklist](../docs/project-completion-checklist.md#november-19-status).

## Summary

The Day 8 work was merged and the implementation issues were closed. The app was tested end to end on a real phone against the hosted database, and the progress and contribution charts were updated. 26 of 28 GitHub issues were closed by the end of the day.

## Work completed

| Area | What was done | Who |
| --- | --- | --- |
| Mobile app | Merged the listing review status and resident password recovery. | Bryan Flores |
| Device test | Tested the Android app on a Redmi Turbo 4 Pro against hosted Supabase: listing approval, request, deposit confirmation, pickup, return, and the booking still showing after an app restart. The administrator verified the completed transaction. | Bryan Flores |
| Deployment | The admin dashboard was deployed on Vercel. All 18 migrations were applied to the hosted project. | Bryan Flores |
| Backup | An encrypted backup was restored in an isolated environment. | Bryan Flores |
| Reporting | Updated the README progress and contribution charts. | Bryan Flores |

## Pull requests merged

- [#73](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/73) Show listing review status and add resident password recovery
- [#74](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/74) Update HULAM progress and contribution charts

## Issues closed

- [#27](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/issues/27) Create Supabase migrations from the reviewed ERD
- [#28](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/issues/28) Enforce resident and administrator access in Supabase
- [#29](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/issues/29) Connect Flutter sign-in to Supabase Auth
- [#30](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/issues/30) Build owner equipment listings and availability management
- [#31](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/issues/31) Build equipment search and borrowing or rental requests
- [#32](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/issues/32) Implement owner approval with database overlap protection
- [#33](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/issues/33) Build equipment release and return tracking
- [#34](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/issues/34) Build the administrator web dashboard
- [#35](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/issues/35) Run a Supabase backup and restore drill

## Still open at the end of the day

- Team review of [#41](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/issues/41) and [#46](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/issues/46).
- Check that a password reset email reaches a resident's inbox.
- Confirm the remaining group contributions and the submission requirements.
- Clean up the local checkout (iOS folder, nested repository copy, and temporary files).
