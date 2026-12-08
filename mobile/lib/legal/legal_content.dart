/// Privacy Policy and Terms and Conditions for HULAM.
///
/// This file is the single source for the legal text. It is pure Dart (no
/// Flutter imports) so `dart run tool/generate_legal_pages.dart` can render
/// the same text to the public web pages in `landing/` and the review copies
/// in `docs/legal/`. After editing, bump [legalVersion] and rerun the
/// generator so every copy stays identical.
library;

/// Version residents agree to at sign-up. Change it whenever the meaning of
/// either document changes; the app records it with each new account.
const legalVersion = '2026-12-09';

/// Date shown as "Effective" on both documents.
const legalEffectiveDate = 'December 9, 2026';

/// Contact address for privacy requests and questions.
///
/// TODO(group): replace with the real HULAM / Barangay 10 contact email
/// before release. See docs/legal/README.md.
const legalContactEmail = '[HULAM contact email]';

/// Person accountable for data privacy (Data Protection Officer).
///
/// TODO(group): replace with the confirmed name or office.
const legalDataProtectionOfficer = '[Data Protection Officer name or office]';

/// One section of a legal document. Lines that start with `- ` are bullets;
/// every other line is a paragraph.
class LegalSection {
  const LegalSection(this.heading, this.lines);

  final String heading;
  final List<String> lines;
}

class LegalDocument {
  const LegalDocument({
    required this.slug,
    required this.title,
    required this.summary,
    required this.sections,
  });

  /// File name used for the web page and Markdown copy.
  final String slug;
  final String title;

  /// One-line description for menus and page metadata.
  final String summary;
  final List<LegalSection> sections;
}

const privacyPolicy = LegalDocument(
  slug: 'privacy',
  title: 'Privacy Policy',
  summary: 'What HULAM collects, why, who sees it, and your rights.',
  sections: [
    LegalSection('About this policy', [
      'HULAM is a tool and equipment lending app for residents of Barangay 10, '
          'Malaybalay City, Bukidnon. It is built and maintained by Group HULAM '
          'of the School of Information Technology, San Isidro College of '
          'Malaybalay Bukidnon, Inc., for use by Barangay 10.',
      'This policy explains what personal information HULAM collects, why we '
          'need it, who can see it, and how you can control it. It follows the '
          'Data Privacy Act of 2012 (Republic Act No. 10173) and the rules of '
          'the National Privacy Commission (NPC).',
      'By creating an account you confirm that you have read this policy.',
    ]),
    LegalSection('Information you give us', [
      '- Account details: your full name, display name, email address, and '
          'password. Your password is handled by our sign-in provider and is '
          'never visible to anyone, including administrators.',
      '- Valid ID photo: a photo of a valid ID you upload so moderators can '
          'confirm you are a Barangay 10 resident.',
      '- Profile photo, if you choose to add one.',
      '- Listings: item names, descriptions, photos, rental rates, deposit '
          'amounts, blocked dates, and the pickup place you enter or pin on '
          'the map.',
      '- Bookings: the items and dates you request, approve, decline, or '
          'cancel, and handover, return, and early-return records.',
      '- Messages you send in booking chat.',
      '- Optional return proof photos.',
      '- Ratings you give borrowers.',
    ]),
    LegalSection('Information collected when you use HULAM', [
      '- Payment records: deposit and fee amounts, payment status, and '
          'reference numbers from PayMongo. HULAM never sees or stores your '
          'GCash PIN, one-time codes, or card numbers.',
      '- On-app balance, EXP, levels, and Trust Points, and the history of '
          'how they changed.',
      '- Your phone\'s location, only when you tap the button to use your '
          'current location on the pickup map. HULAM does not track your '
          'location in the background.',
      '- Notifications sent to you, your device push notification token (when '
          'you allow system notifications), and whether the matching emails '
          'were delivered.',
      '- App diagnostics: error messages, screen load times, and request '
          'times, linked to your account so we can fix problems you run into.',
      '- Settings saved on your phone, such as light or dark mode and '
          'whether you finished the app guide.',
    ]),
    LegalSection('Why we use your information', [
      '- To create your account, let you sign in, and keep it secure.',
      '- To confirm you are a Barangay 10 resident before you can request or '
          'list equipment.',
      '- To show listings, prevent double bookings, and run the request, '
          'deposit, pickup, and return steps.',
      '- To collect deposits and fees through PayMongo and return refundable '
          'deposits to your on-app balance.',
      '- To send notifications and emails about your bookings, your account, '
          'and barangay announcements.',
      '- To build trust in the community through ratings, EXP, and Trust '
          'Points.',
      '- To let moderators handle reports, disputes, and rule violations.',
      '- To find and fix bugs and keep the app fast.',
      'We rely on your consent, on what is needed to provide the service you '
          'asked for, and on the barangay\'s legitimate interest in keeping '
          'lending safe. We do not sell your information or use it for '
          'advertising.',
    ]),
    LegalSection('Who can see your information', [
      '- Other residents can see your display name, profile photo, your '
          'active listings and their photos, and the pickup place on your '
          'listings.',
      '- The other person in a booking can also see your name, your chat '
          'messages, the pickup location, return proof photos, and the '
          'booking and payment status.',
      '- Moderators can see your account details, your ID photo, and your '
          'verification status so they can review accounts and resolve '
          'disputes.',
      '- System administrators can see account records and fee totals to '
          'run the service.',
      'Every access rule is enforced by the database, not only by the app.',
    ]),
    LegalSection('Service providers we use', [
      'These companies process data for HULAM only to provide their service:',
      '- Supabase: hosts the database, file storage, and sign-in.',
      '- PayMongo: processes GCash deposits and payments.',
      '- Resend: sends sign-in codes and notification emails.',
      '- Firebase Cloud Messaging (Google): delivers system push notifications '
          'to your phone when you allow notifications.',
      '- OpenFreeMap: provides map images. Your phone requests map tiles '
          'directly, which shares your IP address with them.',
      '- Vercel: hosts the moderator and administrator website.',
      'Some of these providers store data outside the Philippines. We only '
          'share what each one needs.',
      'We may also disclose information when required by law, a court '
          'order, or a lawful request from government authorities.',
    ]),
    LegalSection('How long we keep it', [
      '- Your account and profile: while your account is active. If you '
          'ask us to delete your account and you have no listings or '
          'bookings, we delete it and your sign-in. If '
          'you do, we close the account so you can no longer sign in.',
      '- Your ID photo: while your account is active. You can replace it at '
          'any time.',
      '- Booking, payment, and wallet records: kept after your account is '
          'closed for as long as needed to settle disputes and meet '
          'record-keeping duties, then deleted or anonymized.',
      '- App diagnostics: kept only as long as they help fix problems.',
      'When your account is deleted, records that other residents depend on, '
          'such as a past booking, may keep the booking itself but no longer '
          'link to you.',
    ]),
    LegalSection('How we protect it', [
      '- Data is sent over encrypted connections (HTTPS).',
      '- ID photos and return proof photos are stored in private storage '
          'that only you and authorized people can open.',
      '- The database enforces row-level security, so each person can reach '
          'only the records their role allows.',
      'No system is perfectly secure. If a breach affects your personal '
          'information, we will notify you and the National Privacy '
          'Commission as the law requires.',
    ]),
    LegalSection('Your rights', [
      'Under the Data Privacy Act you have the right to:',
      '- Be informed about how your data is used.',
      '- Access the personal information we hold about you.',
      '- Correct information that is wrong or out of date.',
      '- Object to processing, or withdraw your consent.',
      '- Ask us to delete or block your data.',
      '- Get a copy of your data in a usable format.',
      '- Be compensated for damages caused by misuse of your data.',
      '- File a complaint with the National Privacy Commission '
          '(privacy.gov.ph).',
      'You can edit your display name and profile photo in the app. To '
          'delete your account, go to Profile and tap Delete my account. For '
          'any other request, contact us using the details below. We may ask '
          'you to confirm your identity first.',
    ]),
    LegalSection('Age requirement', [
      'HULAM is for residents 18 years old and above. We do not knowingly '
          'collect information from minors. If you believe a minor has an '
          'account, contact us and we will remove it.',
    ]),
    LegalSection('Changes to this policy', [
      'If we change this policy, we will update the effective date and let '
          'you know in the app. If a change affects how your information is '
          'used, we will ask you to agree again.',
    ]),
    LegalSection('Contact us', [
      'Email: $legalContactEmail',
      'Data Protection Officer: $legalDataProtectionOfficer',
      'In person: Barangay 10 Hall, Malaybalay City, Bukidnon.',
    ]),
  ],
);

const termsAndConditions = LegalDocument(
  slug: 'terms',
  title: 'Terms and Conditions',
  summary: 'The rules for lending, borrowing, renting, and deposits.',
  sections: [
    LegalSection('Agreement', [
      'These Terms and Conditions are an agreement between you and HULAM, '
          'the Barangay 10 tool and equipment lending app. By creating an '
          'account or using HULAM, you agree to these terms and to the '
          'Privacy Policy. If you do not agree, do not use the app.',
    ]),
    LegalSection('Who can use HULAM', [
      '- You must be at least 18 years old and a resident of Barangay 10, '
          'Malaybalay City, Bukidnon.',
      '- You must upload a valid ID and be verified by a moderator before '
          'you can request or list equipment. Unverified accounts can browse '
          'only.',
      '- You may have only one account. The information you give must be '
          'true and your own.',
      '- You are responsible for keeping your password and sign-in codes '
          'private and for everything done through your account.',
    ]),
    LegalSection('What HULAM does', [
      'HULAM helps neighbors find, request, and track the lending and rental '
          'of each other\'s tools and equipment. HULAM does not own, inspect, '
          'or insure the items listed. Each booking is an agreement between '
          'the owner and the borrower. HULAM and Barangay 10 provide the app '
          'and help mediate disputes, but are not a party to that agreement.',
    ]),
    LegalSection('Listing your equipment', [
      '- Only list items you own or are allowed to lend.',
      '- Describe each item honestly, including its condition and any '
          'defects, and use real photos.',
      '- Make sure the item is safe to use and in working order when you '
          'hand it over.',
      '- Keep your available dates, rates, and pickup place up to date.',
      '- New listings may be reviewed by a moderator before residents can '
          'see them. Moderators can hide listings that break these terms.',
      '- Paid rental listings are available once your account reaches the '
          'level shown in the app.',
    ]),
    LegalSection('Items you cannot list', [
      '- Weapons, firearms, ammunition, or explosives.',
      '- Illegal, stolen, or counterfeit items.',
      '- Hazardous chemicals, fuel, or flammable materials.',
      '- Living animals.',
      '- Anything that is unsafe to use or that the law does not allow to be '
          'lent or rented.',
    ]),
    LegalSection('Requesting and borrowing', [
      '- A request is not a booking until the owner approves it.',
      '- Use the item only for its normal purpose and with reasonable care.',
      '- Do not lend, rent, or give the item to anyone else.',
      '- Return the item clean, complete, and in the same condition you '
          'received it, apart from normal wear.',
      '- The return deadline is 11:59 PM (Asia/Manila time) on the last '
          'booked day. You can ask to return early; the owner confirms it.',
      '- Overdue items are shown to the owner and to moderators. Late '
          'returns can lower your rating and standing and may lead to '
          'restrictions on your account.',
    ]),
    LegalSection('Deposits, fees, and payments', [
      '- Every approved booking needs a deposit of at least ₱100, paid '
          'through PayMongo (GCash). The owner sets the amount.',
      '- Release of the item unlocks only after the deposit is confirmed.',
      '- A refundable deposit is credited back to your on-app balance when '
          'the owner records the return.',
      '- If you pay a deposit using Trust Points, that deposit is '
          'non-refundable.',
      '- Paid rentals include the owner\'s rental fee plus a HULAM service '
          'fee of 5% of the rental fee (at least ₱10). The service fee helps '
          'maintain the app.',
      '- Level discounts on deposits and rental fees are applied '
          'automatically as shown in the app.',
      '- Payments are processed by PayMongo and are also subject to their '
          'terms. Refunds outside the app, if any, follow the result of '
          'barangay mediation.',
    ]),
    LegalSection('On-app balance, EXP, and Trust Points', [
      '- Your on-app balance shows deposit refunds and rental earnings in '
          'pesos.',
      '- EXP, levels, and Trust Points reward reliable lending and on-time '
          'returns. They have no cash value, cannot be sold or transferred, '
          'and may be adjusted to fix errors or abuse.',
    ]),
    LegalSection('Damage, loss, and disputes', [
      '- The borrower is responsible for the item from release until the '
          'owner records its return.',
      '- If an item is damaged, lost, or returned late, the owner and '
          'borrower should first try to settle it between themselves.',
      '- If they cannot agree, the matter goes to Barangay 10 mediation, '
          'which may decide how the deposit is handled and whether the '
          'borrower should pay for repair or replacement.',
      '- Return proof photos and booking chat can be used as records during '
          'mediation.',
      'This does not replace the Katarungang Pambarangay process or your '
          'other rights under Philippine law.',
    ]),
    LegalSection('Community conduct', [
      'You agree not to:',
      '- Harass, threaten, scam, or discriminate against other residents.',
      '- Post false, offensive, or misleading content in listings, chat, or '
          'ratings.',
      '- Arrange payments outside HULAM to avoid deposits or fees.',
      '- Use someone else\'s account or ID, or create fake accounts.',
      '- Try to break, overload, or get around the app\'s security.',
    ]),
    LegalSection('Moderation and account action', [
      'Moderators and administrators may warn you, hide your listings, '
          'reject your ID, or suspend or close your account if you break '
          'these terms, if your information cannot be verified, or to protect '
          'other residents. You can ask the barangay to review a decision. '
          'You can ask us to delete your account at any time from Profile → '
          'Delete my account.',
    ]),
    LegalSection('Limits of responsibility', [
      '- HULAM is provided "as is". It may sometimes be unavailable, slow, '
          'or have errors.',
      '- Group HULAM and Barangay 10 are not responsible for the condition, '
          'safety, or legality of listed items, or for injury, damage, or '
          'loss caused by using them.',
      '- To the extent the law allows, we are not liable for indirect '
          'losses from using the app. Nothing in these terms limits rights '
          'you have under Philippine law that cannot be waived.',
    ]),
    LegalSection('Changes to these terms', [
      'We may update these terms. We will change the effective date and tell '
          'you in the app. If you keep using HULAM after a change, you accept '
          'the new terms. Important changes will ask you to agree again.',
    ]),
    LegalSection('Governing law', [
      'These terms are governed by the laws of the Republic of the '
          'Philippines.',
    ]),
    LegalSection('Contact us', [
      'Email: $legalContactEmail',
      'In person: Barangay 10 Hall, Malaybalay City, Bukidnon.',
    ]),
  ],
);

const accountDeletion = LegalDocument(
  slug: 'delete-account',
  title: 'Delete your HULAM account',
  summary: 'How to ask for your HULAM account and data to be deleted.',
  sections: [
    LegalSection('In the app', [
      '- Open HULAM and sign in.',
      '- Go to Profile and tap Delete my account.',
      '- Add a reason if you like, then tap Request deletion.',
      'An administrator reviews each request. You can cancel it from the same '
          'place until they act on it.',
    ]),
    LegalSection('Without the app', [
      'If you can no longer sign in, email $legalContactEmail from the email '
          'address on your account, or visit the Barangay 10 Hall. Tell us '
          'your full name and that you want your HULAM account deleted.',
    ]),
    LegalSection('What is deleted', [
      '- If you have no listings or bookings: your account and sign-in are '
          'deleted.',
      '- If you have listings or bookings: your account is closed and you can '
          'no longer sign in. Booking, payment, and wallet records are kept as '
          'long as needed to settle disputes and meet record-keeping duties, '
          'as described in the Privacy Policy.',
      'Finish open bookings and return borrowed items before you ask.',
    ]),
  ],
);

/// Documents shown in the app and published by tool/generate_legal_pages.dart.
const legalDocuments = [privacyPolicy, termsAndConditions, accountDeletion];
