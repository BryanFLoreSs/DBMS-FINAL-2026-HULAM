# HULAM | Day 15 Progress Log

**Database Management Systems · Group HULAM** · Wednesday, November 25, 2026 (Asia/Manila)

**Members** — Bryan Flores, Greco Nonan, Kurt Vhasti Rapsing, and Dave Karl Sioco

**Instructor** — EJ Loudale Cañete

This log follows [Day 14](../day-14/DBMS_Day14_Field_Pass_UI_Redesign.md). It was written on December 5 from the Git history and merged pull requests.

## Summary

A major feature and backend milestone day. Shipped 9 new database migrations (`20261125000000` through `20261125000800`), 3 Supabase Edge Functions (`send-otp-resend`, `create-paymongo-checkout`, `paymongo-webhook`), the 4-tab Explore-first resident navigation, unified Owner Inbox, live equipment categories and real photos, Barangay ID verification, PayMongo GCash checkout with the 5% (min ₱10) maintainer service fee, Mobile Admin mode, and `administrator` vs `web_admin` RBAC across the redesigned `admin-web` table dashboard.

## Work completed

| Area | What was done | Who |
| --- | --- | --- |
| Resident UX & navigation | Fixed layout overflows, refined mobile typography and behavioral UX copy, moved Home to an Explore-first 4-tab layout (`Explore`, `Requests`, `Inbox`, `My listings`), and applied accessibility and motion tokens (`c263f6f`, `604815c`, `194f857`, `ee1c8a5`, `517a777`). | Bryan Flores |
| Listings, categories & photos | Added owner listing review status and admin rejection notes for FR-09 (`2ee768d`), live `equipment_categories` in Explore and Add/Edit Listing for FR-10 with authenticated RLS fix (`e211be4`, `3d5ca9a`), and real listing cover photos in Explore cards and Admin Review (`8d173ec`). | Bryan Flores |
| Bookings & owner inbox | Surfaced neighbor names and agreed fees on bookings and captured full name on signup (`938ef83`). Added the unified Owner Inbox, listing active/hidden visibility toggle, and pending request cancellation (`4cda4a6`). | Bryan Flores |
| Admin web & RBAC | Redesigned `admin-web` from card grids to practical tables with 1-click Approve and inline Reject (`f0b8bad`, `300b337`, `05fcb28`). Added `administrator` (System Admin) vs `web_admin` (Web-only Admin) RBAC (`13f7b8c`). | Bryan Flores |
| Verification, Auth & Payments | Added Barangay ID verification (`resident-ids`), Resend Email OTP Auth Hook (`send-otp-resend`), Google/Facebook OAuth, mobile-first admin PWA, PayMongo GCash checkout (`create-paymongo-checkout`, `paymongo-webhook`), 5% (min ₱10) maintainer service fee ledger, resident dashboard, and in-app Mobile Admin mode (`d4a9946`, `88e7ec7`). | Bryan Flores |
| Database CI & guards | Fixed `activate_confirmed_resident` CI compatibility, added RBAC/verification/service-fee SQL test coverage, and restored the cancelled-request guard in `advance_equipment_request` (`fbd6f26`, `c272aa9`, `49a9939`). | Bryan Flores |

## Pull requests merged

- [#83](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/83) Fix layout overflows and refine Field Pass UX/UI polish
- [#85](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/85) Show neighbor names and agreed fee on bookings and capture full name on signup
- [#86](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/86) / [#91](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/91) Add live equipment categories and fix RLS policy
- [#87](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/87) / [#88](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/88) / [#90](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/90) Show real listing photos in Explore cards and Admin Review
- [#89](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/89) Add unified owner inbox, listing visibility toggle, and cancel pending request
- [#92](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/92) 4-tab Explore-first mobile navigation, accessibility, and motion tokens

## Next

- Allow unverified residents to sign in and browse Explore read-only while prompting them to upload their Barangay ID.
