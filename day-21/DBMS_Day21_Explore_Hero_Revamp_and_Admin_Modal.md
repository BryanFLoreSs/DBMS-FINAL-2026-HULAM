# HULAM | Day 21 Progress Log

**Database Management Systems · Group HULAM** · Tuesday, December 1, 2026 (Asia/Manila)

**Members** — Bryan Flores, Greco Nonan, Kurt Vhasti Rapsing, and Dave Karl Sioco

**Instructor** — EJ Loudale Cañete

This log follows [Day 20](../day-20/DBMS_Day20_PR_Merges_and_Log_Sync.md). It was written on December 5 from the Git history and merged pull requests.

## Summary

Revamped the resident Explore experience with an atmospheric hero header and floating search bar, merged the final `admin-web` ID preview modal and listings CSV export PR, and made the Handover Pass 1.6x scale test use a relative future due date so tests never go stale.

## Work completed

| Area | What was done | Who |
| --- | --- | --- |
| Explore UI revamp | Rebuilt the Explore header with an atmospheric hero banner and floating search bar across `resident_borrowing.dart`, `resident_preview.dart`, `resident_theme.dart`, `resident_ui.dart`, and `docs/frontend-ux-ui.md` (`e98756f`). | Bryan Flores |
| Admin web | Merged PR #118 finalizing the inline Barangay ID preview modal, accessible confirm dialogs, and listings CSV export (`5778d71`). | Bryan Flores |
| Test stability | Updated `resident_handover_pass_test.dart` to compute a relative future due date instead of a hardcoded date (`a243af1`). | Bryan Flores |

## Pull requests merged

- [#118](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/118) Admin-web inline ID preview modal and listings CSV export

## Next

- Record confirmed Barangay 10 policies to close issues #41 and #46, harden the Resend OTP signup flow, and build the Profile tab and booking chat.
