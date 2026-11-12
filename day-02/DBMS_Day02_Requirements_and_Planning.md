# HULAM — Day 2 Requirements Analysis and Database Planning

**Database Management Systems · Group HULAM**
**Members:** Bryan Flores, Greco Nonan, Kurt Vhasti Rapsing, and Dave Karl Sioco
**Instructor:** EJ Loudale Cañete

HULAM is a web and mobile tool and equipment rental and borrowing system for Barangay 10, Malaybalay City, Bukidnon. Residents use the Android app to list equipment, request dates, and track returns. An authorized administrator manages accounts, reviews listings, and monitors transactions through a web dashboard. Residents arrange pickup, returns, and payments directly.

**Basis:** [Day 1 project plan](../day-01/DBMS_Day01_HULAM.md) and [repository README](../README.md). Technical targets and choices identified as proposed are for group review.

## Part 1 — Requirements Analysis

### Functional requirements

| ID | The system must |
| --- | --- |
| FR-01 | Allow a resident to register with a name and a unique email address. |
| FR-02 | Allow active residents to sign in to the app and authorized administrators to sign in to the dashboard. |
| FR-03 | Allow an owner to create a listing with an item name, description, offer type, and rental rate and unit when applicable. |
| FR-04 | Allow an owner to add, reorder, or remove photos on their own listings. |
| FR-05 | Allow an owner to edit or deactivate their own listings. |
| FR-06 | Allow an owner to add, change, or remove unavailable date periods for their equipment, subject to existing reservations. |
| FR-07 | Allow residents to search active listings by item name and filter by availability for a requested date range. |
| FR-08 | Show the selected listing’s description, photos, offer type, and rental rate when applicable. |
| FR-09 | Allow a resident to submit a rental or borrowing request for an eligible listing and valid dates. |
| FR-10 | Allow an owner to view incoming requests for their own listings. |
| FR-11 | Allow an owner to approve or decline a pending request and record the decision time. |
| FR-12 | Reject approval when the item is inactive or the dates overlap an approved reservation or an owner-blocked period. |
| FR-13 | Allow an owner to record equipment release and view the return due date for an approved request. |
| FR-14 | Allow an owner to record actual return and mark the released item returned. |
| FR-15 | Allow owners and requesters to view the status and history of transactions they participate in. |
| FR-16 | Allow an administrator to view registered accounts and change account status. |
| FR-17 | Allow an administrator to review equipment listings through the web dashboard. |
| FR-18 | Allow an administrator to view recorded requests, releases, due dates, and returns. |

### Non-functional requirements

These are proposed design and acceptance targets for the prototype.

| ID | Requirement and how to check it |
| --- | --- |
| NFR-01 | **Authorization.** Test that a resident cannot edit another resident’s listing, read unrelated transaction details, or access administrator actions through the API. |
| NFR-02 | **Credential protection.** Store password hashes and check that credentials and hashes are absent from API responses, logs, and Git files. |
| NFR-03 | **Transport and network protection.** Verify HTTPS from test clients to the API and confirm PostgreSQL cannot be reached from a client device on the test LAN. |
| NFR-04 | **Data integrity.** Submit two concurrent approvals for overlapping dates on one item. At most one succeeds, and each successful approval has exactly one transaction record. |
| NFR-05 | **Performance.** Aim for listing searches and request-history API calls to finish within two seconds for at least 95% of calls on the test LAN using 500 listings and five concurrent test clients. Measure without photo downloads. |
| NFR-06 | **Recovery.** Aim for at most 24 hours of data loss and restoration within four hours. Verify with a restore drill using the latest database and photo backup. |
| NFR-07 | **Usability.** Ask selected test users to complete listing search, request submission, and status checking using visible labels and feedback. Record where they need help. |
| NFR-08 | **Compatibility.** Run the core workflows on the group’s designated Android test device and desktop browser. Record device, OS, and browser versions when confirmed. |
| NFR-09 | **Maintainability.** Track database migrations and setup instructions in Git. Verify that another member can recreate the schema in an empty development database without real user data. |

### Target users

| User | Responsibilities and access |
| --- | --- |
| Equipment owner | Manages own listings, photos, and blocked dates. Decides on incoming requests and records releases and returns for own items. |
| Borrower or renter | Searches equipment, submits requests, and views own request status and transaction history. |
| Administrator | Manages registered accounts, reviews listings, and monitors transaction records from the dashboard. |

A resident can act as both an owner and a borrower or renter using one account.

### Data requirements and operations

| Information | Store | Retrieve | Update | Delete or retain |
| --- | --- | --- | --- | --- |
| User accounts | Identity, email, password hash, role, status, registration time | Own account details and authorized admin account list | Account status by admin | Deactivate accounts and retain references to history |
| Categories | Proposed category name, description, and status | Category names for listings | Maintain names or status after authority is confirmed | Retire categories that are referenced |
| Equipment listings | Owner, category if used, item details, offer type, price, status | Active listings, owner inventory, admin listing views | Owner edits or deactivates own listing | Retain listings linked to request history |
| Photos | Listing ID, file location, display order | Photos for the selected listing | Owner changes order | Owner removes photo reference. Clean up unreferenced files after the database update succeeds |
| Blocked periods | Listing ID and unavailable dates | Availability checks and owner calendar | Owner adjusts eligible periods | Owner removes a block if the item becomes available |
| Requests | Listing, requester, requested dates, type, status, decision time | Requester’s requests, owner’s inbox, admin monitoring | Owner approves or declines a pending request | Retain decision history |
| Transactions | Approved request, due date, release and return times, status, applicable fee | Participant history and admin monitoring | Owner records release and return | Retain transaction history |
| Listing reviews | Proposed admin ID, listing, outcome, notes, and review time | Authorized admin review history | Record subsequent reviews as new entries | Retain review history pending retention policy |

### Business rules

1. One listing represents one reservable item and belongs to one owner. A requester cannot submit a request for their own listing.
2. A request must match the listing’s offer type. Borrowing is free. A rental uses the applicable agreed fee, with payment arranged directly by the users.
3. The requested end date must be on or after the start date. The proposed rule treats both dates as occupied, including a one-day booking. A date shared by two bookings counts as an overlap.
4. Only the listing owner can decide a pending request. Approval reserves the dates and creates one transaction. Declining a request releases no inventory because pending requests do not reserve dates.
5. Reject new owner blocks that overlap approved reservations. Use the same listing-level concurrency control for approvals and block changes.
6. A transaction progresses from awaiting release to released to returned. An actual return cannot precede release. Late returns retain the original due date.
7. Deactivated accounts cannot sign in, and inactive listings cannot accept new requests or approvals. Historical records remain available to authorized users.
8. Administrators can monitor transactions and review listings. The owners and requesters handle equipment handovers and payment.

## Part 2 – Three Database Planning Activities

## A. Conceptual Database Design

### 1. Major Entities and Important Attributes

| Entity                     | Description                                                                                                                 | Important attributes                                                                                                            |
| -------------------------- | --------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------- |
| **User Account**           | Represents a resident or authorized administrator. A resident may own equipment and request equipment from other residents. | User ID, full name, email, password hash, account role, account status, registration date                                       |
| **Equipment Category**     | Groups similar tools and equipment.                                                                                         | Category ID, category name, description, category status                                                                        |
| **Equipment Listing**      | Represents an individual tool or equipment item offered for borrowing, rental, or both.                                     | Listing ID, owner, category, item name, description, offer type, rental rate, rate unit, listing status, posting date           |
| **Listing Photo**          | Stores references to photos associated with equipment listings.                                                             | Photo ID, listing, image location, display order                                                                                |
| **Equipment Availability** | Records periods when an owner makes equipment unavailable.                                                                  | Availability ID, listing, blocked start date, blocked end date                                                                  |
| **Equipment Request**      | Records a resident’s request and the owner’s approval or rejection.                                                         | Request ID, listing, requester, request type, requested dates, submission date, request status, decision date                   |
| **Equipment Transaction**  | Records an approved booking and tracks its release, due date, return, and agreed rental fee.                                | Transaction ID, request, request type, release time, return deadline, actual return time, transaction status, agreed rental fee |
| **Listing Review**         | Records an administrator’s review of an equipment listing.                                                                  | Review ID, listing, administrator, review outcome, notes, review date                                                           |



### 2. Relationships Between Entities

- One user account may own several equipment listings.
- One equipment category may classify several listings. A listing may have no assigned category.
- One equipment listing may have several photos, owner-blocked periods, requests, and administrator reviews.
- One resident may submit several equipment requests.
- Each equipment request belongs to one listing and one requester.
- One approved request may have one equipment transaction.
- One administrator may review several equipment listings.
- Each approved request creates one reservation entry in the equipment calendar.
- Each owner-blocked period creates one blocked entry in the equipment calendar.

### 3. Business Rules Affecting the Data

1. User accounts are classified as either `resident` or `administrator`.
2. A resident may act as both an equipment owner and a borrower or renter using the same account.
3. Email addresses must be unique regardless of letter case.
4. Equipment may be offered for borrowing, rental, or both.
5. Borrowing-only listings have no rental rate or rate unit. Listings offering rental require a positive rental rate and a rate unit.
6. A resident cannot submit a pending or approved request for their own equipment.
7. Pending and approved requests must match the listing’s offer type and reference an active listing.
8. Requested and blocked periods use whole calendar dates. The start date may equal the end date for a one-day period.
9. Both the start and end dates count as occupied. Two reservations sharing a date therefore overlap.
10. Multiple pending requests may overlap, but approved requests for the same item cannot overlap.
11. Approved reservations cannot overlap owner-blocked periods.
12. Only approved requests may have equipment transactions, with at most one transaction per request.
13. Borrowing transactions have no agreed rental fee. Rental transactions require a positive agreed rental fee.
14. Transactions move through `awaiting_release`, `released`, and `returned`.
15. A recorded return cannot occur before the recorded release.
16. Listing reviews must reference an administrator account.
17. Accounts and listings with historical transactions should be made inactive rather than deleted.

The following application rules must also be enforced through backend authorization or additional database logic:

- Only active residents may list equipment or submit requests.
- Only the equipment owner may approve or decline a request.
- Equipment still outside and not yet returned cannot be released to another resident.
- The return deadline must be later than the release time.

### 4. Description of the Conceptual Database Model

HULAM’s conceptual model connects user accounts with equipment listings, requests, and transactions. Owners publish individual equipment items with photos, rental information, and blocked dates. Other residents request borrowing or rental dates, and owners approve or decline those requests. Approved requests reserve the equipment, while transactions track its release and return. Administrators review listings and monitor accounts and transactions. A supporting equipment calendar prevents approved bookings from conflicting with other reservations or owner-blocked dates.

## B. Logical Database Design

### 1. Proposed Entities, Attributes, and Keys

| Table                      | Attributes                                                                                                                               | Proposed primary key                          | Foreign keys                                                                                               |
| -------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------- | ---------------------------------------------------------------------------------------------------------- |
| **user_accounts**          | user_id, full_name, email, password_hash, account_role, account_status, registered_at                                                    | user_id                                       | None                                                                                                       |
| **equipment_categories**   | category_id, category_name, description, category_status                                                                                 | category_id                                   | None                                                                                                       |
| **equipment_listings**     | listing_id, owner_id, category_id, item_name, description, offer_type, rental_rate, rate_unit, listing_status, posted_at                 | listing_id                                    | owner_id → user_accounts; category_id → equipment_categories                                               |
| **listing_photos**         | photo_id, listing_id, image_location, display_order                                                                                      | photo_id                                      | listing_id → equipment_listings                                                                            |
| **equipment_availability** | availability_id, listing_id, blocked_start_date, blocked_end_date                                                                        | availability_id                               | listing_id → equipment_listings                                                                            |
| **equipment_requests**     | request_id, listing_id, requester_id, request_type, requested_start_date, requested_end_date, submitted_at, request_status, decided_at   | request_id                                    | listing_id → equipment_listings; requester_id → user_accounts                                              |
| **equipment_transactions** | transaction_id, request_id, request_status, request_type, released_at, return_due_at, returned_at, transaction_status, agreed_rental_fee | transaction_id                                | Composite FK: request_id, request_status, request_type → equipment_requests                                |
| **listing_reviews**        | review_id, listing_id, administrator_id, review_outcome, notes, reviewed_at                                                              | review_id                                     | listing_id → equipment_listings; administrator_id → user_accounts                                          |
| **equipment_calendar**     | listing_id, occupied_dates, request_id, availability_id, is_reservation                                                                  | No primary key declared in the current schema | listing_id → equipment_listings; request_id → equipment_requests; availability_id → equipment_availability |

In `equipment_transactions`, `request_status` is generated with the fixed value `approved`. The composite foreign key ensures that the transaction references an approved request with the same request type.

In `equipment_calendar`, exactly one source identifier must be present: either `request_id` or `availability_id`. The `is_reservation` field is generated from whether `request_id` is present.

### 2. Candidate Keys and Unique Attributes

| Table                    | Candidate keys or uniqueness rules                                                                                                |
| ------------------------ | --------------------------------------------------------------------------------------------------------------------------------- |
| `user_accounts`          | `user_id`; case-insensitive uniqueness of email                                                                                   |
| `equipment_categories`   | `category_id`; case-insensitive uniqueness of trimmed category name                                                               |
| `equipment_listings`     | `listing_id`                                                                                                                      |
| `listing_photos`         | `photo_id`; unique combination of listing_id and display_order                                                                    |
| `equipment_availability` | `availability_id`                                                                                                                 |
| `equipment_requests`     | `request_id`                                                                                                                      |
| `equipment_transactions` | `transaction_id`; unique request_id                                                                                               |
| `listing_reviews`        | `review_id`                                                                                                                       |
| `equipment_calendar`     | Unique request_id when present; unique availability_id when present. Neither alone identifies every row because each is nullable. |

The current calendar table has no declared primary key. Adding a `calendar_id` may be considered during design review.

### 3. Relationships and Cardinalities

| Relationship                                | Cardinality and meaning                                                                                 |
| ------------------------------------------- | ------------------------------------------------------------------------------------------------------- |
| User Account → Equipment Listing            | One user may own zero or many listings; each listing has exactly one owner.                             |
| Equipment Category → Equipment Listing      | One category may classify zero or many listings; each listing has zero or one category.                 |
| Equipment Listing → Listing Photo           | One listing may have zero or many photos; each photo belongs to exactly one listing.                    |
| Equipment Listing → Equipment Availability  | One listing may have zero or many blocked periods; each blocked period belongs to one listing.          |
| User Account → Equipment Request            | One user may submit zero or many requests; each request has one requester.                              |
| Equipment Listing → Equipment Request       | One listing may receive zero or many requests; each request concerns one listing.                       |
| Equipment Request → Equipment Transaction   | One request may have zero or one transaction; each transaction references one approved request.         |
| Equipment Listing → Listing Review          | One listing may have zero or many reviews; each review concerns one listing.                            |
| Administrator → Listing Review              | One administrator may conduct zero or many reviews; each review has one administrator.                  |
| Equipment Listing → Equipment Calendar      | One listing may have zero or many calendar entries; each entry belongs to one listing.                  |
| Equipment Request → Equipment Calendar      | An approved request has one trigger-maintained calendar entry; pending and declined requests have none. |
| Equipment Availability → Equipment Calendar | Each blocked period has one trigger-maintained calendar entry.                                          |

### 4. Normalization Considerations

The main business tables are organized toward **Third Normal Form (3NF)**:

- **First Normal Form:** Attributes store individual values. Multiple equipment photos are stored as separate rows.
- **Second Normal Form:** Descriptive attributes belong to the record identified by each table’s primary key.
- **Third Normal Form:** User information, category information, listings, requests, and reviews are separated to reduce unnecessary duplication.

Two deliberate implementation choices require explanation:

- `equipment_transactions` repeats the request type and includes a generated approval status to enforce the composite foreign key.
- `equipment_calendar` repeats scheduling information from requests and availability records so a shared set of exclusion constraints can prevent conflicts.

These supporting structures require controlled writes and synchronization rather than independent manual updates.

### 5. Data Redundancy Concerns

| Concern                                                    | Proposed handling                                                                           |
| ---------------------------------------------------------- | ------------------------------------------------------------------------------------------- |
| Repeating owner details in every listing                   | Reference `user_accounts` through `owner_id`.                                               |
| Repeating category names across listings                   | Reference `equipment_categories` through `category_id`.                                     |
| Repeating equipment descriptions in requests               | Reference the listing through `listing_id`.                                                 |
| Separate owner and borrower accounts for the same resident | Use one resident account for both activities.                                               |
| Calendar dates duplicating request and blocked dates       | Maintain calendar records through database triggers and restrict direct application writes. |
| Rental fees changing when the listing rate changes         | Preserve `agreed_rental_fee` in the transaction as the agreed total fee.                    |
| Stored overdue indicators becoming outdated                | Calculate overdue status from `return_due_at` and `returned_at`.                            |

The listing’s `rental_rate` represents its advertised rate per unit, while `agreed_rental_fee` represents the transaction’s agreed total fee. They serve different purposes.

## C. Physical Database Design

### 1. Selected DBMS and Database Name

| Item                          | Selection        |
| ----------------------------- | ---------------- |
| **DBMS**                      | PostgreSQL       |
| **Proposed database name**    | `hulam_db`       |
| **Database management tools** | pgAdmin and psql |
| **Later modeling tool**       | dbdiagram.io     |
| **Required extension**        | `btree_gist`     |

The database name is proposed separately because the current schema script creates tables within an existing database.

### 2. Proposed Data Types

| Data                                     | PostgreSQL data type                  | Examples                                 |
| ---------------------------------------- | ------------------------------------- | ---------------------------------------- |
| Primary identifiers                      | `BIGINT GENERATED ALWAYS AS IDENTITY` | user_id, listing_id, request_id          |
| Foreign key identifiers                  | `BIGINT`                              | owner_id, requester_id, administrator_id |
| Names, descriptions, email, and statuses | `TEXT`                                | full_name, item_name, account_status     |
| Password hashes                          | `TEXT`                                | password_hash                            |
| Rental rates and fees                    | `NUMERIC(12,2)`                       | rental_rate, agreed_rental_fee           |
| Requested and blocked dates              | `DATE`                                | requested_start_date, blocked_end_date   |
| Event timestamps                         | `TIMESTAMPTZ`                         | submitted_at, released_at, returned_at   |
| Calendar occupancy                       | `DATERANGE`                           | occupied_dates                           |
| Photo sequence                           | `INTEGER`                             | display_order                            |
| Reservation indicator                    | Generated `BOOLEAN`                   | is_reservation                           |

Requested and blocked dates represent whole days. Event timestamps should be displayed in Philippine time using `Asia/Manila`.

### 3. Constraints and Database Logic

| Constraint or mechanism                | Purpose                                                                                                |
| -------------------------------------- | ------------------------------------------------------------------------------------------------------ |
| **Primary keys**                       | Uniquely identify records in the eight main tables.                                                    |
| **Foreign keys**                       | Maintain valid references between related records.                                                     |
| **NOT NULL**                           | Require essential information.                                                                         |
| **Unique indexes**                     | Prevent duplicate email addresses and category names regardless of letter case.                        |
| **Unique listing/photo order**         | Prevent two photos from occupying the same display position within a listing.                          |
| **Unique transaction request**         | Allow at most one transaction per request.                                                             |
| **CHECK constraints**                  | Validate allowed statuses, required text, rental terms, date order, and transaction state.             |
| **Composite foreign key**              | Allow transactions only for approved requests with matching request types.                             |
| **GiST exclusion constraints**         | Prevent overlapping approved reservations and conflicts between reservations and owner blocks.         |
| **Calendar synchronization triggers**  | Maintain calendar entries when requests or blocked periods change.                                     |
| **Administrator validation trigger**   | Check that a listing reviewer has the administrator role when the reviewer is assigned.                |
| **Deletion restrictions and cascades** | Protect referenced business records while removing dependent photos and calendar data where specified. |

Overlapping owner blocks are allowed by the current calendar constraints. Approved reservations cannot overlap each other or any owner block.

Additional backend or database logic remains necessary for owner-only decisions, active-account checks, valid release deadlines, and preventing release of equipment that has not yet been returned.

### 4. Indexing Considerations

The current schema includes indexes for:

| Index target                                       | Purpose                                               |
| -------------------------------------------------- | ----------------------------------------------------- |
| `lower(user_accounts.email)`                       | Unique email registration and case-insensitive lookup |
| `lower(btrim(equipment_categories.category_name))` | Unique category names                                 |
| `equipment_listings.owner_id`                      | Retrieve an owner’s listings                          |
| `equipment_listings.category_id`                   | Retrieve listings by category                         |
| `equipment_availability.listing_id`                | Retrieve blocked periods for an item                  |
| `equipment_requests.listing_id`                    | Retrieve requests for an item                         |
| `equipment_requests.requester_id`                  | Retrieve a resident’s requests                        |
| `listing_reviews.listing_id`                       | Retrieve a listing’s review history                   |
| `listing_reviews.administrator_id`                 | Retrieve reviews performed by an administrator        |

Primary keys, unique constraints, and exclusion constraints also create supporting indexes.

Future indexing may include a partial index on `return_due_at` for released transactions that have not been returned, depending on monitoring needs and query performance.

### 5. Storage Considerations

- Store accounts, listings, categories, requests, reviews, and transactions in PostgreSQL.
- Store equipment photos in file or object storage. Keep their references in `listing_photos.image_location`.
- Limit photo sizes and compress uploads to control storage use.
- Store password hashes rather than plain-text passwords.
- Back up the database and photo storage.
- Preserve historical records by making accounts and listings inactive where appropriate.
- Restrict direct writes to `equipment_calendar` so calendar entries remain consistent with their source records.
- Estimate capacity based on expected residents, listings, photos, requests, and transaction history.

### 6. Database Hosting Environment

| Stage                             | Proposed environment                                                                        |
| --------------------------------- | ------------------------------------------------------------------------------------------- |
| **Development**                   | PostgreSQL installed on a development computer and managed through pgAdmin or psql          |
| **Shared testing and deployment** | A centrally hosted PostgreSQL database; the hosting provider remains to be selected         |
| **Application connection**        | Both the Android application and administrator web dashboard communicate with a backend API |
| **Database access**               | The backend holds database credentials and performs authorized database operations          |



## Part 3 — Database Server and Hosting Planning

| # | Planning item | Proposed setup |
| --- | --- | --- |
| 1 | Hosting type | Local, for development and the class demonstration. |
| 2 | Database platform | Self-managed PostgreSQL. Use pgAdmin or `psql` for authorized maintenance. |
| 3 | Operating system or environment | Existing macOS development computer on a private test LAN. The group will confirm the actual host and OS. |
| 4 | Software and version | PostgreSQL 17 is the planned major version. Record the exact installed version during setup. |
| 5 | Server resources | Plan for an existing host with at least 4 logical CPU cores, 8 GB RAM, and 20 GB free disk for the API, database, photo storage, and backup staging. Verify capacity before installation. |
| 6 | Connectivity | Android and browser clients use HTTPS over the LAN to the API and dashboard. The API connects to PostgreSQL on the same host over loopback. |
| 7 | Authentication and access control | Use application roles for residents and administrators. Give the API a restricted database login. Use a separate maintenance login for migrations and backups. Keep credentials outside Git. |
| 8 | Network security | Restrict HTTPS access to the test LAN, bind PostgreSQL to loopback, and prevent inbound LAN access to its database port. Use a trusted test certificate on participating clients. |
| 9 | Backup and recovery | Run a daily custom-format `pg_dump` plus a matching photo backup while writes are paused. Copy both to existing encrypted storage separate from the server, keep up to seven daily sets as space allows, and test `pg_restore` and photo recovery on a clean instance. Maintain role provisioning separately. |
| 10 | Selection reason | An existing host is enough for class testing. A local setup allows the team to test LAN access and recovery without a subscription or new hardware. |

## Part 4 — Physical Database Architecture Diagram

![HULAM local database architecture](architecture/database-architecture.png)

[Editable Mermaid source](architecture/database-architecture.mmd)

The resident’s Android phone and the administrator’s browser connect to the application server over HTTPS on the private test LAN. The application server and PostgreSQL 17 run on the same local computer. The API reaches PostgreSQL through loopback, and the database and photos use local storage on the host. A scheduled backup job saves the database dump and its matching photo copy to a separate encrypted backup drive.
