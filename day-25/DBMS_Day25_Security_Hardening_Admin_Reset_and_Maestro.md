# HULAM | Day 25 Progress Log

**Database Management Systems · Group HULAM** · Saturday, December 5, 2026 (Asia/Manila)

**Members** — Bryan Flores, Greco Nonan, Kurt Vhasti Rapsing, and Dave Karl Sioco

**Instructor** — EJ Loudale Cañete

This log follows [Day 24](../day-24/DBMS_Day24_GCash_Deposits_and_Borrower_Ratings.md). It was written on the same day from the local working tree and Git history.

## Summary

Hardened all three Supabase Edge Functions for safer HTML escaping and database error handling, updated `admin-web` with an email OTP password-reset flow and anchored popovers, added Maestro E2E test flows for mobile onboarding and login, and caught up the repository documentation from Day 12 through Day 25.

## Work completed

| Area | What was done | Who |
| --- | --- | --- |
| Edge Function hardening *(uncommitted)* | Added `escapeHtml` for resident names and OTP tokens in `send-otp-resend/index.ts`; added safe JSON body parsing (`400` on malformed JSON) and explicit error checks for event inserts, transaction reads, and status updates in `paymongo-webhook/index.ts`; checked checkout-reference update errors in `create-paymongo-checkout/index.ts`. | Bryan Flores |
| Admin web reset & UI *(uncommitted)* | Updated `admin-web/src/main.jsx` with the 2-step email OTP password reset flow (`ResetRequestForm` with `onSendCode` and `onVerifyCode`), `AnchoredPopover`, dismissible `StatusAlert`, and streamlined sign-in UX. | Bryan Flores |
| Mobile E2E flows *(uncommitted)* | Added Maestro UI automation flows in `.maestro/onboarding.yaml` and `.maestro/login.yaml`. | Bryan Flores |
| Documentation catch-up | Created Day 12 through Day 25 progress logs (`day-12/` to `day-25/`) and updated `README.md` and `docs/project-completion-checklist.md` to reflect all work through December 5, 2026. | Bryan Flores |

## Open at the end of the day

- Run `flutter analyze`, `flutter test`, `admin-web` `npm test` / `npm run build`, and review the uncommitted Day 24–25 changes before committing and pushing to `development`.
- Verify live Resend inbox delivery, a hosted Android PayMongo GCash checkout + webhook round-trip, and `administrator` vs `web_admin` RBAC on the latest Vercel deployment.
- Take a fresh pre-demo encrypted database backup and confirm any remaining non-Git group contributions.
