# HULAM | Day 23 Progress Log

**Database Management Systems · Group HULAM** · Thursday, December 3, 2026 (Asia/Manila)

**Members** — Bryan Flores, Greco Nonan, Kurt Vhasti Rapsing, and Dave Karl Sioco

**Instructor** — EJ Loudale Cañete

This log follows [Day 22](../day-22/DBMS_Day22_Codebase_Graph_Analysis.md). It was written on December 5 from the Git history.

## Summary

Closed the final two GitHub issues (#41 and #46, bringing the tracker to 28/28 closed) by recording confirmed Barangay 10 policies, and shipped 17 commits adding the 3-step Create Account wizard with live email availability and 1-minute OTP cooldown, P2P resident Profile tab, item pickup locations, participant-only booking chat with a `+` item switcher and rich photo/status cards, choreographed HULAM splash animation, safe System Admin account deletion, and refactored Mobile Admin account and transaction cards.

## Work completed

| Area | What was done | Who |
| --- | --- | --- |
| Policy sign-off & docs | Updated `README.md`, `docs/project-completion-checklist.md`, and `docs/workflow-wireframes.md` with confirmed Barangay 10 policies and closed issues #41 and #46 (`1ed67ca`, `39dc3ab`). | Bryan Flores |
| Auth & Resend OTP | Fixed `send-otp-resend` Auth Hook to return `{}` (`940ae63`), added a 1-minute OTP resend countdown and rate limit (`2fdd78f`), detailed auth error messages/codes (`ae33e32`), 3-step Create Account wizard with confirm password, OTP, and low-MB camera ID upload (`d54d113`), duplicate-email detection before the OTP step (`b99a77a`), and live signup email availability check via migration `20261203000000_signup_email_availability.sql` (`c8e73ad`). | Bryan Flores |
| Admin account & Mobile Admin | Added resident email, activity counts, and safe System Admin account deletion via migration `20261203000100_admin_account_details_and_delete.sql` (`a64cdd3`). Refactored Mobile Admin account cards (avatars, compact triage, actions bottom sheet, `cd3097f`) and transaction cards (3-zone layout, timeline bottom sheet, `ccea89b`). | Bryan Flores |
| Resident Profile & UX | Fixed Explore hero/banner/category label wrapping without ellipsis (`789dc4e`), floated the "Not verified" banner as an overlay above the navigation bar (`71fddd6`), added the P2P trust-centric Profile tab (`resident_profile.dart`, `7011eeb`), and added the choreographed HULAM opening animation (`hulam_splash.dart`) plus sign-out confirmation dialog (`ef2469d`). | Bryan Flores |
| Pickup location & Booking Chat | Added item pickup locations and participant-only booking chat (`resident_booking_chat.dart`, migration `20261203000200_pickup_location_and_booking_chat.sql`, `4ede57a`), then added a `+` item switcher and rich photo/status item cards inside chat (`d55bffb`). | Bryan Flores |

## Issues closed

- [#41](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/issues/41) / [#46](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/issues/46) Workflow wireframes and Barangay 10 policy sign-off (28/28 issues closed)

## Next

- Restrict the booking chat `+` item switcher to direct borrower–owner transactions and require PayMongo GCash refundable deposits for all bookings.
