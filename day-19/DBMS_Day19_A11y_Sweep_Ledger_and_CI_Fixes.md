# HULAM | Day 19 Progress Log

**Database Management Systems · Group HULAM** · Sunday, November 29, 2026 (Asia/Manila)

**Members** — Bryan Flores, Greco Nonan, Kurt Vhasti Rapsing, and Dave Karl Sioco

**Instructor** — EJ Loudale Cañete

This log follows [Day 18](../day-18/DBMS_Day18_Admin_Exports_CI_and_Mobile_Polish.md). It was written on December 5 from the Git history and merged pull requests.

## Summary

Completed a full accessibility (`1.6x` large-text) and UX polish sweep across every mobile screen and `admin-web`, added maintainer service-fee ledger KPIs, expanded CSV exports, inline Barangay ID previews, and Email OTP resend/change-email controls, fixed the mobile CI formatter command, and updated the workflow wireframes and completion checklist.

## Work completed

| Area | What was done | Who |
| --- | --- | --- |
| Mobile UX & a11y (`1.6x` scale) | Fixed large-text layouts, filter recovery, pull-to-refresh, and action feedback across Explore, Product Details, Create/Edit Listing, Activity Queue (search + PayMongo/overdue quick filters), Handover Pass, Auth (Email OTP resend & change-email), and Barangay ID upload/re-upload (`bd1af3d`, `4356e5c`, `459b7e5`, `a094b69`, `d307914`, `2abacf9`, `05a5fa7`). | Bryan Flores |
| Mobile Admin | Added Overdue/Unpaid filters, Verify ID confirmation, CSV ledger copy, inline Barangay ID preview, latest review ordering, and narrow-screen a11y fixes (`70399cc`, `590e350`). | Bryan Flores |
| Admin web | Added search, inline ID rejection, overdue/unpaid filters, maintainer service-fee ledger summary, accounts and listings CSV export, batch filtering, inline Barangay ID preview modal, and accessible confirm dialogs (`3a2f460`, `3d2c3f1`, `1eb007a`, `ad6e6e4`). | Bryan Flores |
| CI & documentation | Replaced `flutter format` with `dart format` and fixed YAML indentation in `.github/workflows/mobile.yml` (`410be83`, `af412ee`, `43e2567`). Updated `docs/workflow-wireframes.md` and `docs/project-completion-checklist.md` for the Nov 29 milestone (`1eef918`). | Bryan Flores |

## Pull requests merged

- [#94](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/94) Admin-web tests and CSV export
- [#95](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/95) Mobile brand polish and flow tests
- [#96](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/96) Admin-web GitHub Actions workflow
- [#97](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/97) Mobile Admin UX and tests
- [#98](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/98) Mobile Explore and Handover Pass UX/a11y
- [#99](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/99) Admin-web search, inline ID rejection, and a11y
- [#100](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/100) Mobile Activity Queue and listings UX/a11y
- [#101](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/101) Mobile Admin filters and a11y
- [#102](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/102) Unverified resident CTA and Handover Pass polish
- [#103](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/103) Barangay ID re-upload refresh and a11y
- [#104](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/104) Listing editor and Handover Pass large-text a11y
- [#105](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/105) Admin-web ledger KPIs, CSV exports, and a11y
- [#106](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/106) Mobile Auth and verification UX/a11y
- [#107](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/107) Mobile Activity Queue and dashboard UX/a11y
- [#108](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/108) Mobile Admin CSV ledger copy and inline ID preview
- [#109](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/109) Explore, product details, and CreateBorrowListing a11y

## Next

- Merge the remaining feature and documentation PRs (#110, #111, #113, #114) and sync daily logs onto `development`.
