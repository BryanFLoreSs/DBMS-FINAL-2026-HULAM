# HULAM | Day 28 Progress Log

**Database Management Systems · Group HULAM** · Tuesday, December 8, 2026 (Asia/Manila)

**Members** — Bryan Flores, Greco Nonan, Kurt Vhasti Rapsing, and Dave Karl Sioco

**Instructor** — EJ Loudale Cañete

This log follows [Day 27](../day-27/DBMS_Day27_Borrowing_Lending_Mode_and_Neighbor_Journey.md). It was written on December 9 from the Git history.

## Summary

The largest day of the project so far. Split the admin dashboard into separate Admin and Moderator portals, added Trust Points, an On-App Balance, early returns, and a Level 2 gate for paid rentals, built request expiry and freed-date offers with queued emails, added push notifications and account deletion requests, fixed the failing SQL test fixtures, and resolved the Supabase security advisor warnings. Merged PR #125 into `development`.

## Work completed

| Area | What was done | Who |
| --- | --- | --- |
| Admin & Moderator portals | Separated the Admin and Moderator portals in `admin-web` with business analytics charts and APM telemetry (`admin-web/src/lib/telemetry.js`, `mobile/lib/app_telemetry.dart`) (`ba3f4cf`). | Bryan Flores |
| Trust Points & wallet | Added early return requests, optional return proof photos, Trust Points, an On-App Balance, and a Level 2 gate for paid rentals in migration `20261208020000_early_return_trust_points_and_wallet.sql` (`bfd78e5`), then lowered Trust Points earnings while keeping EXP tiers unchanged (`9186c9e`). | Bryan Flores |
| Request expiry & freed-date offers | Designed and built expiry of stale pending requests, holding early-freed dates for the next borrower, accept/decline offers, and queued notification emails with a scheduled delivery job (`03c03f2` to `0101403`), including deploy notes in `supabase/README.md` (`e77d79a`). | Bryan Flores |
| Push notifications | Added device tokens (migration `20261210000000_push_device_tokens.sql`), the `send-push` Edge Function, and `hulam_push.dart` (`62dad25`). | Bryan Flores |
| Account deletion & legal pages | Residents can request and cancel account deletion; admins review requests and deactivate accounts with borrowing history. Added in-app Terms, Privacy, and Delete Account pages (migration `20261209000000_account_deletion_requests.sql`) (`6a071f1`). | Bryan Flores |
| Onboarding & mobile polish | Added an onboarding tour, moderator updates, notifications, and profile editing (`51c8cf0`), a single-row `HulamSegmentedNav` (`4d04c1c`), unified wrapping filter bars (`ec52785`), a shared hero top bar for both modes (`3d9a11b`), and shimmer skeletons in place of loading spinners (`57bf18c`). | Bryan Flores |
| Tests & CI | Fixed the SQL fixtures that had been failing since `bfd78e5` and recorded a green run: Flutter 129/129, admin-web 23/23 plus build, and 45 migrations with 15 SQL suites plus the concurrency test on PostgreSQL 17 (`cc6fd1f`, `6b72997`). Updated the Maestro flows for Borrowing/Lending mode and added `wallet-and-rewards.yaml` (`9820497`, `2cb6879`). | Bryan Flores |
| Security & production hardening | Revoked RPC access to `notify_on_*` trigger functions, pinned the `search_path` of `compute_hulam_service_fee`, and moved `pg_net` out of `public` (`6c22c25`). Made the PayMongo webhook check that the checkout ID matches and that the paid amount covers the deposit, rental, and service fee before settling, blocked approval of account deletion while the resident has a released, unreturned booking (migration `20261211010000_production_webhook_and_deletion_hardening.sql`), and added security headers and iOS deep links (`8e65195`). | Bryan Flores |
| Design & landing docs | Added the landing site, design explorations, design tokens, and briefs (`803708c`), agent skills and planning docs (`53a1378`), and Dave Karl Sioco's headshot on the landing team section (`9fa7980`). | Bryan Flores |

## Next

- Prepare the mobile release build and deploy the landing site.
