# HULAM | Day 14 Progress Log

**Database Management Systems · Group HULAM** · Tuesday, November 24, 2026 (Asia/Manila)

**Members** — Bryan Flores, Greco Nonan, Kurt Vhasti Rapsing, and Dave Karl Sioco

**Instructor** — EJ Loudale Cañete

This log follows [Day 13](../day-13/DBMS_Day13_Marketplace_Design_Refresh.md). It was written on December 5 from the Git history and merged pull requests.

## Summary

Designed and implemented the Field Pass UX/UI redesign across the resident mobile app, adding a dedicated Handover Pass screen for active bookings, a segmented Activity Queue, and cohesive styling across Explore, Auth, and Owner Listings.

## Work completed

| Area | What was done | Who |
| --- | --- | --- |
| Handover Pass & Activity Queue | Added the Field Pass handover screen for booking lifecycle transitions and replaced the flat request list with a segmented Activity Queue (`26f61cd`). | Bryan Flores |
| Resident UI redesign | Applied the Field Pass UX/UI redesign across Explore, Auth, and Owner Listings (`1174183`). | Bryan Flores |
| UX/UI design docs (local) | Drafted local UX/UI specifications and design-system tokens (`requirements.md`, `ux-brief.md`, `design-brief.md`, `design-system.md`, `design-tokens.json`, `ui-progress.md`, and `designs/` mockups). | Bryan Flores |

## Pull requests merged

- [#82](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/82) Add Field Pass handover screen, segmented Activity Queue, and UX/UI redesign

## Next

- Fix layout overflows, connect live categories, real listing photos, owner inbox, Barangay ID verification, PayMongo GCash checkout, and admin RBAC.
