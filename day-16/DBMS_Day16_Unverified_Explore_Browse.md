# HULAM | Day 16 Progress Log

**Database Management Systems · Group HULAM** · Thursday, November 26, 2026 (Asia/Manila)

**Members** — Bryan Flores, Greco Nonan, Kurt Vhasti Rapsing, and Dave Karl Sioco

**Instructor** — EJ Loudale Cañete

This log follows [Day 15](../day-15/DBMS_Day15_Core_Features_RBAC_and_PayMongo.md). It was written on December 5 from the Git history.

## Summary

Updated onboarding and catalog permissions so newly registered residents can sign in without uploading a Barangay ID upfront, see a clear **Not verified** status on their dashboard, and browse Explore read-only until verified.

## Work completed

| Area | What was done | Who |
| --- | --- | --- |
| Supabase migration | Added `20261126000000_allow_unverified_explore_browse.sql` so signed-in residents with `pending` verification can read approved listings in Explore while booking and listing creation remain gated behind Barangay ID verification. | Bryan Flores |
| Mobile onboarding | Updated resident sign-in and dashboard (`aac4bd2`) so residents can enter the app without an upfront ID photo and see a **Not verified** indicator guiding them to upload their Barangay ID. | Bryan Flores |

## Next

- Polish Mobile Admin UX, add `admin-web` CSV export and unit tests, and set up automated CI for `admin-web`.
