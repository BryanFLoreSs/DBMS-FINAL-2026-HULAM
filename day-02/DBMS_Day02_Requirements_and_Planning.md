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
