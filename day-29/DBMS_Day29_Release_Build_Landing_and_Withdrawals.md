# HULAM | Day 29 Progress Log

**Database Management Systems · Group HULAM** · Wednesday, December 9, 2026 (Asia/Manila)

**Members** — Bryan Flores, Greco Nonan, Kurt Vhasti Rapsing, and Dave Karl Sioco

**Instructor** — EJ Loudale Cañete

This log follows [Day 28](../day-28/DBMS_Day28_Portals_Wallet_Expiry_Offers_and_Push.md). It was written on the same day from the Git history and local working tree.

## Summary

Bumped the mobile app to version 1.0.0+3, added a Vercel configuration for the landing site, added On-App Balance withdrawals to GCash or Maya (`f7a40e3`), and caught up the progress logs from Day 26 to Day 29.

## Work completed

| Area | What was done | Who |
| --- | --- | --- |
| Release build | Bumped the mobile app version to `1.0.0+3` (`f5cc630`). | Bryan Flores |
| Landing deployment | Added a Vercel configuration for `landing/` with security headers and asset caching (`df28a5e`). | Bryan Flores |
| Wallet withdrawals | Residents request a withdrawal of at least ₱100 from their On-App Balance to GCash or Maya. The amount is held until a System Administrator records the payout reference or rejects the request; the resident can cancel while it is pending. Work covers migration `20261212000000_wallet_withdrawals.sql`, `supabase/tests/wallet_withdrawals.sql`, `mobile/lib/wallet_withdrawal.dart` with tests, and `WithdrawalRequestsPanel.jsx` in the admin portal (`f7a40e3`). | Bryan Flores |
| Verification | Re-ran all suites locally: Flutter 150/150, admin-web 23/23 plus build, and 56 migrations with 21 SQL suites plus the concurrency test on PostgreSQL 17. | Bryan Flores |
| Documentation catch-up | Wrote the Day 26 to Day 29 progress logs updated the `README.md` status, tools, and contribution counts, and refreshed `docs/project-completion-checklist.md`. | Bryan Flores |

## Open at the end of the day

- Apply the withdrawal migration to the hosted project after review and test a real GCash or Maya payout.
- Verify live Resend inbox delivery, a hosted Android PayMongo GCash checkout and webhook round-trip, and `administrator` vs `web_admin` access on the latest Vercel deployment.
