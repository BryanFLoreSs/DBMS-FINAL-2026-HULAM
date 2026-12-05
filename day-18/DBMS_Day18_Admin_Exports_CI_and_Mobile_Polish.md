# HULAM | Day 18 Progress Log

**Database Management Systems · Group HULAM** · Saturday, November 28, 2026 (Asia/Manila)

**Members** — Bryan Flores, Greco Nonan, Kurt Vhasti Rapsing, and Dave Karl Sioco

**Instructor** — EJ Loudale Cañete

This log follows [Day 17](../day-17/DBMS_Day17_Rest_and_Review.md). It was written on December 5 from the Git history and merged pull requests.

## Summary

Added Transactions CSV export and RBAC/filter unit tests to `admin-web`, set up a dedicated GitHub Actions CI workflow for the admin dashboard, unified the HULAM brand mark, and upgraded Mobile Admin and Explore with search, filters, photo toggles, and large-text layout fixes.

## Work completed

| Area | What was done | Who |
| --- | --- | --- |
| Mobile Admin | Polished UX labels, overdue badges, confirmation dialogs, search, filters, photo toggle, and added widget tests (`0875592`, `72f7f0b`). | Bryan Flores |
| Admin web & CI | Added Transactions CSV export and RBAC/filter unit tests (`f38efe2`), plus the GitHub Actions workflow (`admin-web.yml`) to run unit tests and Vite production builds automatically (`69e25e9`). | Bryan Flores |
| Mobile UX & branding | Unified the HULAM brand mark, capped portrait photo height/size, added resident flow tests (`f2a2566`), and improved Explore large-text layout, filter recovery, and Handover Pass payment states (`357cee0`). | Bryan Flores |

## Pull requests merged

- [#93](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/93) Polish Mobile Admin UX labels, filters, overdue badges, and confirmations

## Next

- Merge the open polish and testing PRs (#94–#109), add maintainer ledger KPIs and inline Barangay ID previews to `admin-web`, and update the workflow wireframes and completion checklist.
