# HULAM legal documents

HULAM's Privacy Policy and Terms and Conditions come from one source file:
[`mobile/lib/legal/legal_content.dart`](../../mobile/lib/legal/legal_content.dart).

| Copy | Where | How it is made |
| --- | --- | --- |
| In-app | Profile → Privacy Policy / Terms and Conditions, and links on the sign-up screen | Read directly from the source file (works offline) |
| Public web pages | [`landing/privacy.html`](../../landing/privacy.html), [`landing/terms.html`](../../landing/terms.html), [`landing/delete-account.html`](../../landing/delete-account.html) | Generated |
| Review copies | [`privacy.md`](privacy.md), [`terms.md`](terms.md) | Generated |

## Editing

1. Edit `mobile/lib/legal/legal_content.dart`.
2. If the meaning changes, update `legalVersion` and `legalEffectiveDate`.
3. From `mobile/`, run:

   ```bash
   dart run tool/generate_legal_pages.dart
   ```

4. Commit the source file and the regenerated pages together.

## Agreement record

Sign-up cannot continue until the resident ticks "I agree". The app saves
`legal_version` and `legal_accepted_at` in the Supabase Auth user metadata
(`auth.users.raw_user_meta_data`). No database migration was needed. Residents
can edit their own metadata through the Auth API, so this is a convenience
record, not tamper-proof evidence. If the group needs a stronger record, add a
migration for an append-only acceptance table written by a database function.

## Information Requiring Group Confirmation

These drafts are not legal advice. Have the barangay or a qualified adviser
review them before real residents use HULAM.

- [ ] **Contact email.** Replace `legalContactEmail` (now a placeholder).
- [ ] **Data Protection Officer.** Replace `legalDataProtectionOfficer` with
      the confirmed person or office.
- [ ] **In-person contact.** Confirm "Barangay 10 Hall" is the right place for
      requests and mediation.
- [ ] **Who operates HULAM.** The draft names Group HULAM as builder and
      maintainer "for use by Barangay 10". Confirm who is the personal
      information controller after the class project ends.
- [ ] **Retention periods.** The draft keeps booking, payment, and wallet
      records "as long as needed". Decide concrete periods, for example
      5 years for payment records.
- [x] **Self-service account deletion.** Residents request it from
      Profile → Delete my account; administrators approve or decline it under
      Accounts & Team. The public steps are in
      [`landing/delete-account.html`](../../landing/delete-account.html); use
      its hosted URL for the Google Play "Delete account URL" field. Apply
      migration `20261209000000_account_deletion_requests.sql` first.
- [ ] **Photo files after deletion.** Deleting an account removes its
      database rows and sign-in, but the ID photo and profile photo files stay
      in Supabase Storage. The Privacy Policy says ID photos are kept "while
      your account is active", so add cleanup (for example an Edge Function
      that deletes `resident-ids/<auth id>/` and the avatar on approval)
      before release.
- [ ] **On-app balance cash-out.** The app credits refunds and earnings to the
      on-app balance but has no withdrawal flow. Decide how residents get that
      money out and add it to the Terms.
- [ ] **Prohibited items list.** Confirm with the barangay.
- [ ] **Account restrictions for late returns.** The Terms say late returns
      "may lead to restrictions". Confirm what the barangay will actually do.
