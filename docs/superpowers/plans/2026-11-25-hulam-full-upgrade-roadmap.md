# HULAM Full Upgrade Roadmap (4 Phases)

> **For agentic workers:** Execute one phase at a time; verify migrations, builds, and tests after each phase before starting the next.

**Goal:** Deliver PayMongo payments with an admin maintainer service fee, a Resident Dashboard, phone-accessible secure admin moderation, Google/Facebook OAuth + Resend Email OTP, Barangay Resident ID verification, and consistent app logo branding + optimization.

**Agreed Sensible Defaults:**
- **PayMongo & Service Fee:** Server-side PayMongo Checkout + Webhook via Supabase Edge Functions (`PAYMONGO_SECRET_KEY`, `PAYMONGO_WEBHOOK_SECRET` in Supabase secrets — never in client apps). Platform service fee = **5% of agreed rental fee (minimum ₱10) on paid rentals, ₱0 on free borrows**, recorded on `equipment_transactions` for the admin maintainer.
- **Phone-Accessible Admin:** Mobile-first responsive `admin-web` PWA (works securely on any phone browser with RBAC) + in-app secure Admin Mode shortcut when an `administrator` or `web_admin` signs into the Flutter app.
- **Auth & OTP:** Supabase native Google & Facebook OAuth (`io.supabase.hulam://login-callback/`) + 6-digit Email OTP (`signInWithOtp`/`verifyOTP`) backed by Resend (`send-otp-resend` Edge Function / Custom SMTP).
- **Barangay Residency Proof:** Private `resident-ids` Supabase Storage bucket + `verification_status` (`pending` / `verified` / `rejected`) on `user_accounts`. Existing active residents remain `'verified'`; new accounts must upload a Barangay ID for System Admin approval before borrowing or listing.
- **Logo & Optimization:** Consistent `ResidentBrandMark` logo across app bar, auth, verification, and PWA icons; query/rebuild optimizations across mobile and web.

---

## Phase 1: Auth (Google/Facebook OAuth + Resend OTP), Barangay ID Verification & Mobile-First Admin Web
- **Database:** `supabase/migrations/20261125000500_resident_id_verification.sql` (`verification_status`, `id_document_path`, `resident-ids` private bucket, `submit_resident_id_document`, `review_resident_verification`, `active_resident_id` requires `'verified'`).
- **Edge Function:** `supabase/functions/send-otp-resend/index.ts` (Resend Email OTP / Supabase Auth Hook).
- **Admin Web:** Barangay ID preview (signed URL) + Verify/Reject actions in **Accounts**, plus phone-responsive table cards & PWA manifest (`admin-web/public/manifest.webmanifest`).
- **Flutter Mobile:** Android OAuth deep link (`AndroidManifest.xml`), Google & Facebook OAuth + Email OTP login in `resident_auth.dart`, and `ResidentVerificationGate` in `resident_verification.dart`.

## Phase 2: PayMongo Payments & Admin Maintainer Service Fee
- **Database:** `supabase/migrations/20261125000600_paymongo_payments_and_service_fee.sql` (`service_fee`, `total_payable`, `payment_status`, `paymongo_checkout_id`, `paid_at`, `payment_events` audit table, and fee computation trigger/RPC).
- **Edge Functions:**
  - `supabase/functions/create-paymongo-checkout/index.ts` (verifies borrower JWT, computes rental fee + 5% / min ₱10 service fee server-side, creates PayMongo Checkout Session).
  - `supabase/functions/paymongo-webhook/index.ts` (verifies `Paymongo-Signature` HMAC, marks transaction deposit/payment confirmed idempotently).
- **Flutter Mobile & Admin Web:** "Pay via PayMongo" button on awaiting-payment rentals (opens secure Checkout URL in external browser/in-app tab), plus service-fee breakdown & revenue summary in `admin-web` Transactions.

## Phase 3: Resident Dashboard & In-App Mobile Admin Mode
- **Flutter Mobile:**
  - `ResidentDashboardCard` / overview tab showing active borrows, active rentals, upcoming due dates, pending PayMongo payments, and owner earnings.
  - Secure in-app **Admin Mode** screen when an `administrator` or `web_admin` signs into the Flutter app (listing review + Barangay ID verification + transaction status right on phone, enforced by the same Supabase RBAC).

## Phase 4: Logo Polish, Performance Optimization & Final Verification
- Prominent HULAM logo header/splash alignment across Flutter and `admin-web` PWA icons.
- Image compression on uploads (`imageQuality`, `maxWidth`), `const` widget / memoization optimizations, full `flutter analyze`, `flutter test`, `npm run build`, and Android release APK build.
