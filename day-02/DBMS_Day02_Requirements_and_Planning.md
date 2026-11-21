# HULAM — Day 2 Requirements Analysis and Database Planning.

**Database Management Systems · Group HULAM**

**Members** — Bryan Flores, Greco Nonan, Kurt Vhasti Rapsing, and Dave Karl Sioco

**Instructor** — EJ Loudale Cañete

HULAM is a web and mobile tool and equipment rental and borrowing system for Barangay 10, Malaybalay City, Bukidnon. This plan follows the [Day 1 project submission](../day-01/DBMS_Day01_HULAM.md).

## Part 1 — Requirements Analysis

### Functional requirements

| ID | Requirement | Day 1 basis |
| --- | --- | --- |
| FR-01 | Store resident and administrator accounts and give each user access appropriate to their role. | Tasks 3–5 |
| FR-02 | Allow owners to post and manage their own equipment listings, including item descriptions, photos, offer types, and rental rates where applicable. | Tasks 3–5 |
| FR-03 | Allow owners to mark dates when their equipment is unavailable. | Tasks 2–5 |
| FR-04 | Allow residents to search by item details and availability and submit borrowing or rental requests for selected dates. | Tasks 2–4 |
| FR-05 | Allow owners to approve or decline requests for their own listings and record the decision. Reject approvals that overlap an approved reservation or owner-blocked dates. | Tasks 2–5 |
| FR-06 | Allow owners to record release and return. Show the release, return due date, actual return, and status in the resident app and administrator dashboard according to each user's access. | Tasks 2–5 |
| FR-07 | Allow the administrator to manage account status, review listings, and monitor transaction records through the web dashboard. | Tasks 1 and 4 |
| FR-08 | Let residents sign up with an email address, confirm it, sign in, and request a password reset email. | Tasks 3–5 |
| FR-09 | Keep a new listing hidden from other residents until the administrator approves it. Require a written reason when the administrator rejects a listing. | Tasks 1 and 4 |
| FR-10 | Let residents filter the catalog by category, offer type (borrow or rent), and requested dates. | Tasks 2–4 |
| FR-11 | Prevent a resident from requesting their own listing. | Tasks 2–5 |
| FR-12 | Create the transaction record when an owner approves a request, and calculate the agreed rental fee from the daily rate and the number of booked days. | Tasks 2–5 |
| FR-13 | Require the owner to confirm that the deposit was received before recording the release. | Tasks 2–5 |
| FR-14 | Show residents their request history with the item name, requested dates, status, and an overdue notice when a released item passes its return due date. | Tasks 2–5 |
| FR-15 | Let the administrator deactivate and reactivate resident accounts. A deactivated resident cannot list, request, or manage equipment. | Tasks 1 and 4 |

FR-08 to FR-15 were added on November 21, 2026 to meet the 15 functional requirements in [issue #9](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/issues/9). Each describes behavior already built in the mobile app, admin dashboard, or database.

### Non-functional requirements

| Area | Requirement and planned check |
| --- | --- |
| Access control | Verify that owners can manage their own equipment, borrowers and renters can see their own records, and dashboard actions require administrator access. |
| Data integrity | Verify that related records remain linked and that two overlapping requests for the same item cannot both be approved. Include a test for simultaneous approval attempts. |
| Credential protection | Store password hashes as specified in Day 1. Keep credentials and connection secrets out of repository files. |
| Workflow testing | Test account access, listing search, request approval, and transaction tracking with selected residents and an administrator, as specified in Day 1. |
| Date and time consistency | Treat requested dates as inclusive and set the return deadline at 11:59 PM Asia/Manila on the last booked day, so the app, dashboard, and database agree on overdue status. |
| Backup and recovery | Keep an encrypted database backup and verify it by restoring it in an isolated environment before relying on it. |
| Usability and accessibility | Fit every resident screen on a phone without horizontal scrolling, label icons for screen readers, and show loading, empty, and error states with a retry option. |
| Maintainability | Apply database changes only through version-controlled migrations, and run the Flutter and database tests automatically on every pull request. |

The last four rows were added on November 21, 2026 to meet the 8 non-functional requirements in issue #9. The Credential protection row describes the original Day 1 plan; the implementation uses Supabase Auth, which stores and verifies password hashes.

### Target users

| User | Responsibilities |
| --- | --- |
| Equipment owner | A selected adult resident who posts equipment, updates availability, decides on requests, and records release and return for their own listings. |
| Borrower or renter | A selected adult resident who searches listings, requests dates, and views their own requests and transaction history. |
| Administrator | An authorized user who manages account status, reviews listings, and monitors transactions through the web dashboard. |

### Data requirements and operations

| Information | Create or record | Retrieve or update |
| --- | --- | --- |
| User accounts | Record the account information listed in Day 1. | The administrator reviews accounts and manages account status. |
| Listings and photos | An owner posts equipment details and photos. | Residents browse and search listings. Owners manage their own listings. |
| Owner-blocked dates | An owner records when an item is unavailable. | Availability checks use these periods. Owners update their own blocked dates. |
| Requests | A resident submits a borrowing or rental request for selected dates. | The requester views their own status. The listing owner records the decision. |
| Transactions | Record release, due date, actual return, status, and the agreed rental fee when applicable. | Owners record release and return. Participants and the administrator view records within their access. |
| Categories and listing reviews | Day 1 proposes category records and administrative review records. | Confirm category management and how reviews affect listing visibility. |

### Business rules

1. A resident can own equipment and borrow or rent using the same account.
2. Only the listing owner decides on a request for that listing.
3. Approval reserves the item. An owner cannot approve dates that overlap an approved reservation or an owner-blocked period.
4. Listings may offer borrowing, rental, or both. Rental details are stored where applicable.
5. Owners record release and return. Users arrange pickup, return, and payment directly.

## Part 2 — Three Database Planning Activities

### A. Conceptual Database Design

| Entity | Purpose and key information |
| --- | --- |
| User Account | Identifies a resident or administrator by name, email, role, account status, and registration date. Stores a password hash. |
| Equipment Listing | Identifies an owner's item and records its name, description, offer type, applicable rental rate and unit, listing status, and posting date. |
| Listing Photo | Associates an image location and display order with a listing. |
| Equipment Availability | Records the start and end dates of an owner-blocked period for a listing. |
| Equipment Request | Links a requester and a listing. Records request type, requested dates, submission date, status, and decision date. |
| Equipment Transaction | Links to an approved request and records release, return due date, actual return, status, and agreed rental fee when applicable. |
| Equipment Category | Groups listings for browsing. The name, description, and status are proposed in Day 1. |
| Listing Review | Records the administrator, listing, outcome, notes, and review date. A separate review record is proposed in Day 1. |

One resident can own several listings and submit several requests. A listing can have several photos, owner-blocked periods, and requests. A transaction belongs to one approved request. The proposed category can group several listings, and the proposed review record connects an administrator to a listing.

### B. Logical Database Design

These are working table and field names for the conceptual entities.

| Table | Proposed primary key | Foreign keys | Other planned attributes |
| --- | --- | --- | --- |
| `user_accounts` | `user_id` | — | `full_name`, `email`, `password_hash`, `account_role`, `account_status`, `registered_at` |
| `equipment_listings` | `listing_id` | `owner_id` → accounts, `category_id` → categories if adopted | `item_name`, `description`, `offer_type`, `rental_rate`, `rate_unit`, `listing_status`, `posted_at` |
| `listing_photos` | `photo_id` | `listing_id` → listings | `image_location`, `display_order` |
| `equipment_availability` | `availability_id` | `listing_id` → listings | `blocked_start_date`, `blocked_end_date` |
| `equipment_requests` | `request_id` | `listing_id` → listings, `requester_id` → accounts | `request_type`, `requested_start_date`, `requested_end_date`, `submitted_at`, `request_status`, `decided_at` |
| `equipment_transactions` | `transaction_id` | `request_id` → approved request | `released_at`, `return_due_at`, `returned_at`, `transaction_status`, `agreed_rental_fee` |
| `equipment_categories` (proposed) | `category_id` | — | `category_name`, `description`, `category_status` |
| `listing_reviews` (proposed) | `review_id` | `listing_id` → listings, `administrator_id` → accounts | `review_outcome`, `notes`, `reviewed_at` |

The logical model targets third normal form. Photos and blocked periods occupy separate rows, and requests reference accounts and listings by identifier. The listing rate represents the advertised price. The transaction fee preserves the agreed amount for that transaction.

### C. Physical Database Design

**Database platform** — PostgreSQL, the relational DBMS selected in Day 1. Supabase will host PostgreSQL for HULAM. Day 1 identifies pgAdmin and `psql` for management and dbdiagram.io for later modeling.

| Data or access pattern | Proposed PostgreSQL design |
| --- | --- |
| Identifiers and relationships | Use `BIGINT` identifiers and primary and foreign keys for the relationships in the logical model. |
| Names, descriptions, photo locations, and statuses | Use `TEXT`. Confirm required fields and allowed status values before defining constraints. |
| Rental rates and agreed fees | Use `NUMERIC` for exact amounts. Confirm precision and rental rate units before implementation. |
| Requested and blocked dates | Use `DATE` for the planned date fields. Confirm how date boundaries affect overlap checks. |
| Release, due, return, and decision records | Use `TIMESTAMPTZ` for event timestamps, with Philippine time for local display. |
| Approval integrity | Evaluate an approval transaction that locks the listing while checking existing reservations and owner-blocked periods. Confirm the approach during detailed design. |
| Listing, availability, and history lookups | Consider indexes on listing ownership, request listing and requester, and blocked periods by listing. Review the need for category and review indexes if those records are adopted. |
| Photo storage | Store the file reference in `listing_photos.image_location`. The storage provider and photo backup procedure require group confirmation. |

## Part 3 — Database Server and Hosting Planning

| Planning item | Proposed classroom setup |
| --- | --- |
| Backend and database | Supabase hosts PostgreSQL and provides Auth and the Data API. Confirm the project region, plan, and database version. |
| Client connectivity | The Flutter mobile app and admin dashboard call Supabase over HTTPS with a publishable key. The dashboard still needs web hosting. |
| Authorization | Use PostgreSQL row-level security and limited grants. Plan a database function that checks listing ownership and applies booking approval in a single transaction. Use Supabase Edge Functions if a workflow needs server-side secrets. |
| Traffic routing | Use Supabase’s managed endpoints for the classroom workload. The plan uses no separate load-balancing server. |
| Recovery | Export dated SQL backups and keep encrypted copies outside Git. Back up photo files separately once the storage provider is selected. |

### Backup and restore plan

1. Export the schema and data with the Supabase CLI before schema changes and before the classroom demo. Confirm the retention period and backup owner with the group. If the selected plan includes daily managed backups, record its retention and restore options.
2. Confirm how to recover Auth data and any custom roles or policies. Export photo files separately and keep them with the matching database backup date.
3. Restore into an isolated test environment. Verify sign-in, resident and administrator permissions, booking records, and access to the matching photos. Record the result before relying on the backup.

[Supabase backup and restore guide](https://supabase.com/docs/guides/platform/migrating-within-supabase/backup-restore)

## Part 4 — Physical Database Architecture Diagram

![HULAM clients connect to Supabase over HTTPS. SQL backups go to encrypted storage.](architecture/database-architecture.png)

[Editable Mermaid source](architecture/database-architecture.mmd)

Supabase provides the API, authentication, and PostgreSQL database. The Flutter mobile app and admin dashboard connect over HTTPS. The diagram shows the current Android build target. The team exports SQL backups to separate encrypted storage.

## Part 5 — GitHub Repository and Submission Evidence

The report and architecture diagram are in `day-02/`. The [Day 1 project plan](../day-01/DBMS_Day01_HULAM.md) remains in `day-01/`.

| Existing repository record | Evidence |
| --- | --- |
| Database planning | Commit `1e67791` added the three planning stages. |
| Hosting and architecture | Commit `c050c6d` added the architecture section and updated the backup plan. |
| Group progress | Commit `4e0afe5` added the group progress report. |

## Part 6 — Group Progress Report

### Completed activities

- Reviewed the Day 1 scope and documented the Day 2 requirements and database planning stages.
- Prepared the proposed hosting and backup plan and included the physical architecture diagram.

### Problems encountered

- The design needed to account for overlapping requests and dates blocked by equipment owners.
- Separate edits to the Day 2 report caused the local and remote branches to diverge.

### Solutions applied

- Documented the reservation rules and a proposed PostgreSQL transaction approach for later design and testing.
- Merged the divergent branches, then consolidated duplicate planning sections in the report.

### Individual contributions

| Member | Contribution recorded in repository history |
| --- | --- |
| Bryan Flores | Expanded the requirements analysis, documented the hosting plan, and added the architecture diagram. |
| Greco Nonan | Added and revised the database planning section. |
| Kurt Vhasti Rapsing | Completed contribution pending group confirmation. |
| Dave Karl Sioco | Completed contribution pending group confirmation. |

### Remaining tasks

- Confirm the open requirements and hosting decisions below.
- Review the report and diagram as a group before approving the submission.

### Next development activities

1. Resolve the open decisions and review the relationships and data rules with the group.
2. In the later database design phase, prepare the ERD and plan implementation and testing.
3. Prepare test scenarios for account access, listing search, overlapping requests, blocked dates, and release and return tracking.

## Information Requiring Group Confirmation

| Topic | Decision needed |
| --- | --- |
| Accounts and listings | Confirm how residents get accounts, what makes an account or listing eligible for use, and which listing and photo changes owners can make. |
| Categories and listing reviews | Confirm whether to adopt the proposed records, who manages categories, and whether an administrator must review a listing before it appears in search. |
| Requests and date boundaries | Confirm whether both boundary dates are occupied, whether same-day requests are allowed, whether owners may request their own items, and how changes to blocked dates affect existing reservations. |
| Transactions and rental terms | Confirm when the transaction record is created, the exact statuses and transitions, how return deadlines and overdue items are handled, and the allowed rental rate units. |
| Records and retention | Confirm when to archive or delete accounts, listings, photos, requests, transactions, and review records. |
| Hosting, backup, and testing | Confirm dashboard hosting, classroom internet access, the Supabase project region and plan, photo storage, backup ownership and retention, and a recovery test date. |
| Submission evidence | Confirm the instructor's exact Part 5 requirements, including whether GitHub screenshots are required. |
| Group contributions | Confirm Kurt Vhasti Rapsing's and Dave Karl Sioco's completed contributions before submission. |
