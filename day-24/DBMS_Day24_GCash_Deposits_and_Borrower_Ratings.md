# HULAM | Day 24 Progress Log

**Database Management Systems · Group HULAM** · Friday, December 4, 2026 (Asia/Manila)

**Members** — Bryan Flores, Greco Nonan, Kurt Vhasti Rapsing, and Dave Karl Sioco

**Instructor** — EJ Loudale Cañete

This log follows [Day 23](../day-23/DBMS_Day23_Auth_Wizard_Profile_and_Booking_Chat.md). It was written on December 5 from the Git history and local working tree.

## Summary

Restricted the booking chat item switcher to direct borrower–owner transactions and updated both backend and mobile booking flows to require PayMongo GCash refundable deposits for all bookings. Also built owner-to-borrower ratings, a live signup password strength indicator, shared formatters, and a visual/typography polish pass across `mobile/` and `admin-web/` (currently in the local working tree awaiting commit).

## Work completed

| Area | What was done | Who |
| --- | --- | --- |
| Booking chat scoping | Restricted the `+` item switcher in `resident_booking_chat.dart` to direct transactions between the active borrower and owner via migration `20261204000000_booking_chat_direct_items.sql` (`8011e90`). | Bryan Flores |
| Mandatory GCash refundable deposits | Required PayMongo GCash refundable deposits across all bookings via migration `20261204000100_paymongo_gcash_deposits_for_all_bookings.sql`, updated `create-paymongo-checkout`, `resident_borrowing.dart`, `resident_handover_pass.dart`, `resident_owner_listings.dart`, `resident_request_history.dart`, and 4 Flutter test suites (`151e621`). | Bryan Flores |
| Borrower ratings *(uncommitted)* | Added `supabase/migrations/20261204000200_borrower_ratings.sql` (`borrower_ratings` table, RLS, and `submit_borrower_rating` RPC for post-return 1–5 star reviews) and integrated `resident_borrower_rating_card.dart` into `ResidentHandoverPassScreen`. | Bryan Flores |
| Mobile polish & auth strength *(uncommitted)* | Added `hulam_formatters.dart`, live password strength evaluation (`_PasswordEvaluation`, `_PasswordStrengthCard`) in `resident_auth.dart`, and refined radii/visual tokens across resident and mobile admin screens plus `design-system/hulam/`. | Bryan Flores |
| Admin web typography & reset helper *(uncommitted)* | Added Plus Jakarta Sans and Inter fonts (`admin-web/index.html`), refreshed `admin-web/src/style.css`, and added `validateResetCode` with unit tests in `admin_helpers.js` and `admin_helpers.test.mjs`. | Bryan Flores |

## Next

- Complete the `admin-web` OTP password-reset flow, harden Supabase Edge Function error handling and HTML escaping, add Maestro E2E mobile test flows, and update project documentation.
