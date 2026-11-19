# HULAM | Day 8 Progress Log

**Database Management Systems · Group HULAM** · Tuesday, November 18, 2026 (Asia/Manila)

**Members** — Bryan Flores, Greco Nonan, Kurt Vhasti Rapsing, and Dave Karl Sioco

**Instructor** — EJ Loudale Cañete

This log follows [Day 7](../day-07/DBMS_Day07_Sign_In_Tests.md). It was written on November 20 from the Git history, merged pull requests, and the [completion checklist](../docs/project-completion-checklist.md#november-18-implementation-and-verification).

## Summary

The whole booking workflow and the administrator dashboard were implemented on the real database. The booking, publication, rental, and hosting decisions were approved and recorded in the [workflow wireframes](../docs/workflow-wireframes.md#confirmed-implementation-decisions--november-18-2026).

## Work completed

| Area | What was done | Who |
| --- | --- | --- |
| Booking workflow | Implemented owner approval, deposit confirmation, release, and return, with daily rental fees and freeing dates after an early return. | Bryan Flores |
| Admin dashboard | Built the web dashboard for resident account status, listing reviews, and transaction monitoring, then added password recovery. | Bryan Flores |
| Security | Limited the resident account columns the app reads to the ones it is allowed to read. | Bryan Flores |
| Mobile app | Fixed request history for embedded transactions. Showed listing review status and added resident password recovery (**Forgot password?**). | Bryan Flores |

## Testing (from the completion checklist)

- A clean PostgreSQL 17 setup and the access checks passed. The hosted migration history matched the repository.
- The database tests cover owner-only approval, blocked dates, overlapping bookings, daily fee calculation, deposit-before-pickup order, repeated calls, and freeing dates after a return.
- The Flutter sign-in regression tests and the Android debug build passed.
- A disposable PostgreSQL backup was restored, and the booking and photo tests passed on the restored database.

## Pull requests merged

- [#71](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/71) Implement HULAM booking and administration workflows
- [#72](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/72) Fix resident request history for embedded transactions

## Issues closed

None on this calendar day. The implementation issues were closed just after midnight and are recorded in Day 9.

## Next

- Test the full flow on a real Android phone against hosted Supabase.
- Deploy the dashboard and update the progress and contribution charts.
