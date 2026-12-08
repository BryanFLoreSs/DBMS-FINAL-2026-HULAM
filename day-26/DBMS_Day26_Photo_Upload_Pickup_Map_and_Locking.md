# HULAM | Day 26 Progress Log

**Database Management Systems · Group HULAM** · Sunday, December 6, 2026 (Asia/Manila)

**Members** — Bryan Flores, Greco Nonan, Kurt Vhasti Rapsing, and Dave Karl Sioco

**Instructor** — EJ Loudale Cañete

This log follows [Day 25](../day-25/DBMS_Day25_Security_Hardening_Admin_Reset_and_Maestro.md). It was written on December 9 from the Git history.

## Summary

Committed the Day 24–25 working-tree changes, added compressed multi-photo listing uploads and a MapLibre pickup pin with live GPS directions, hardened booking, admin, and PayMongo flows with pessimistic row locking, and fixed the accessibility and reliability findings from the Maestro E2E audit. Merged PR #123 into `development`.

## Work completed

| Area | What was done | Who |
| --- | --- | --- |
| Listing photos & pickup map | Added compressed WebP multi-photo upload (`listing_photos.dart`), a MapLibre center-pin pickup location with geocoding and live turn-by-turn directions (`pickup_map.dart`), and migration `20261205000000_pickup_coordinates.sql`, plus the `listing-photo-and-map-pin.yaml` Maestro flow (`c95dd26`, `4f97c2c`). | Bryan Flores |
| Pessimistic locking | Added `SELECT … FOR UPDATE` row locking in migration `20261206000000_pessimistic_locking_hardening.sql` and updated `create-paymongo-checkout` and `paymongo-webhook` so concurrent approvals and payments cannot double-book or double-settle (`c8461ae`). | Bryan Flores |
| Day 24–25 changes committed | Committed the admin-web OTP reset flow, Edge Function hardening, mobile UX/a11y fixes, and a `.gitignore` cleanup (`96f62d3`), and the applied `borrower_ratings` migration so the repository matches the remote database (`491fa4f`). | Bryan Flores |
| Tests | Updated SQL workflow tests for PayMongo deposit settlement (`1429fdf`) and the `owner-listings.yaml` Maestro flow (`704c338`). | Bryan Flores |
| Mobile audit fixes | Resolved Maestro UX, WCAG 2.2 accessibility, map geography, and reliability findings across 11 resident screens (`244ca6a`), kept the Explore availability banner a constant height (`4f42ca4`), and improved text positioning and overflow handling (`ad461f7`). | Bryan Flores |

## Next

- Add a Borrowing/Lending mode switch and continue the mobile UX pass.
