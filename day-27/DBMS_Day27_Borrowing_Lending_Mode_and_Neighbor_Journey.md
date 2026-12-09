# HULAM | Day 27 Progress Log

**Database Management Systems · Group HULAM** · Monday, December 7, 2026 (Asia/Manila)

**Members** — Bryan Flores, Greco Nonan, Kurt Vhasti Rapsing, and Dave Karl Sioco

**Instructor** — EJ Loudale Cañete

This log follows [Day 26](../day-26/DBMS_Day26_Photo_Upload_Pickup_Map_and_Locking.md). It was written on December 9 from the Git history.

## Summary

Split the resident app into Borrowing and Lending modes, added a first-in, first-out (FIFO) request queue, automatic deposit handling, and the Neighbor Journey achievements, and merged PR #124 into `development`.

## Work completed

| Area | What was done | Who |
| --- | --- | --- |
| Borrowing/Lending mode | Added a role switch so residents move between borrowing and lending views, with a new floating navigation bar (`hulam_floating_nav_bar.dart`), splash and theme-reveal animations, and an updated resident dashboard (`155dec8`). | Bryan Flores |
| Queue & deposits | Added FIFO ordering for competing requests and automatic deposit handling in the borrowing and handover flows (`155dec8`). | Bryan Flores |
| Neighbor Journey | Added resident achievements and borrower indicators (`resident_achievements.dart`, `resident_borrower_indicators.dart`) (`155dec8`). | Bryan Flores |

## Next

- Separate the Admin and Moderator portals and add Trust Points, On-App Balance, and early returns.
