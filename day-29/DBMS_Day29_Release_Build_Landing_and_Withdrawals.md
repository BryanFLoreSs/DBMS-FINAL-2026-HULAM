# HULAM | Day 29 Progress Log

**Database Management Systems · Group HULAM** · Wednesday, December 9, 2026 (Asia/Manila)

**Members** — Bryan Flores, Greco Nonan, Kurt Vhasti Rapsing, and Dave Karl Sioco

**Instructor** — EJ Loudale Cañete

This log follows [Day 28](../day-28/DBMS_Day28_Portals_Wallet_Expiry_Offers_and_Push.md). It was written on the same day from the Git history and local working tree.

## Summary

Bumped the mobile app to version 1.0.0+3, added a Vercel configuration for the landing site, started On-App Balance withdrawals to GCash or Maya (in the local working tree, not yet committed), and caught up the progress logs from Day 26 to Day 29.

## Work completed

| Area | What was done | Who |
| --- | --- | --- |
| Release build | Bumped the mobile app version to `1.0.0+3` (`f5cc630`). | Bryan Flores |
| Landing deployment | Added a Vercel configuration for `landing/` with security headers and asset caching (`df28a5e`). | Bryan Flores |
| Wallet withdrawals *(uncommitted)* | Residents request a withdrawal of at least ₱100 from their On-App Balance to GCash or Maya. The amount is held until a System Administrator records the payout reference or rejects the request; the resident can cancel while it is pending. Work covers migration `20261212000000_wallet_withdrawals.sql`, `supabase/tests/wallet_withdrawals.sql`, `mobile/lib/wallet_withdrawal.dart` with tests, and `WithdrawalRequestsPanel.jsx` in the admin portal. | Bryan Flores |
| Documentation catch-up | Wrote the Day 26 to Day 29 progress logs and updated the `README.md` status, tools, and contribution counts. | Bryan Flores |

## Open at the end of the day

- Run `flutter analyze`, `flutter test`, admin-web `npm test` and `npm run build`, and `supabase/tests/verify_postgres.sh` on the withdrawal changes, then commit them to `development`.
- Apply the withdrawal migration to the hosted project only after review.
- Verify live Resend inbox delivery, a hosted Android PayMongo GCash checkout and webhook round-trip, and `administrator` vs `web_admin` access on the latest Vercel deployment.
