# HULAM | Day 1 Project Plan

Database Management Systems Final Project
San Isidro College of Malaybalay Bukidnon, Inc. | School of Information Technology

**Group HULAM** · Bryan Flores, Greco Nonan, Kurt Vhasti Rapsing, and Dave Karl Sioco

**Instructor** · EJ Loudale Cañete

## Task 1 - System Identification

**Proposed system title** — Development of HULAM: A Web and Mobile-Based Tool and Equipment Rental and Borrowing Management System for Barangay 10, Malaybalay City, Bukidnon

**Intended environment** — Selected adult residents of Barangay 10 and an authorized administrator.

**System description** — Residents use an Android app to list equipment, check availability, request dates, and track releases and returns. Owners approve or decline requests. An administrator uses a web dashboard to manage accounts, review listings, and monitor records. Users arrange pickup, returns, and payment directly.

**Existing process** — The proposal describes residents asking neighbors and other contacts whether an item is available, how much it costs, and when it must be returned. Agreements are handled directly between residents.

**Problems encountered** — Residents may have trouble finding available equipment, confirming dates, and keeping track of agreements and returns.

**Why the system is necessary** — HULAM gives users a shared place to check item details and track the status of each request from submission to return.

## Task 2 - Problem Identification

| Current problem | Who is affected and what happens | How HULAM addresses it |
| --- | --- | --- |
| Finding an available item takes time. | Borrowers and renters may have to ask several people about equipment, price, and availability. | Store searchable listings with photos, rental rates, and available dates. |
| Separate agreements can overlap. | Owners may agree to lend the same item to two people for overlapping dates, leaving one person without it. | Check approved reservations and owner-blocked dates before approving a request. |
| Release and return details can be hard to track. | Owners and borrowers may forget the due date or be unsure whether an item was returned. | Record release time, return due date, actual return time, and transaction status. |

## Task 3 - Project Objectives

**General objective** — Develop a shared database for the HULAM mobile app and web dashboard to manage equipment listings, requests, availability, and transaction records in Barangay 10.

1. Store resident accounts and equipment listings with item descriptions, photos, offer types, and rental rates when applicable.
2. Let residents search listings by item details and availability, then submit a borrowing or rental request for selected dates.
3. Let owners approve or decline requests and verify that approval is blocked when the requested dates overlap an approved reservation or owner-blocked period.
4. Record item release, return due date, and actual return, and display these records in the resident app and admin dashboard.
5. Test account access, listing search, request approval, and transaction tracking with selected residents and an administrator.

## Task 4 - Target Users

| User Type | Primary Responsibilities | Access Level / Permissions |
| --- | --- | --- |
| Equipment Owner | Posts equipment, updates availability, decides on requests, and records release and return. | Manage own listings and blocked dates. View and act on requests and transactions for own equipment. |
| Borrower or Renter | Finds equipment, requests dates, and checks pickup and return status. | Browse listings, submit requests, and view own requests and transaction history. |
| Administrator | Manages registered accounts, reviews listings, and monitors transactions. | Use the web dashboard to manage account status, review listings, and view recorded transactions. |

A resident can act as both an equipment owner and a borrower or renter using one account. Owners decide on requests for their own listings.

## Task 5 - Initial Database Planning

| Entity Name | Business Purpose | Information to be Stored (Key Attributes) |
| --- | --- | --- |
| User Account | Stores resident and administrator accounts. | User ID, full name, email address, password hash, account role, account status, registration date |
| Equipment Category | Groups similar tools and equipment for browsing. | Category ID, category name, description, category status |
| Equipment Listing | Displays an item offered for borrowing, rental, or both. | Listing ID, owner ID, category ID, item name, description, offer type, rental rate and rate unit if applicable, listing status, date posted |
| Listing Photo | Stores images that help residents identify the item. | Photo ID, listing ID, image file location, display order |
| Equipment Availability | Records periods when the owner marks an item unavailable. | Availability record ID, listing ID, blocked start date, blocked end date |
| Rental or Borrowing Request | Records the requested dates and the owner’s decision. Approval reserves the item. | Request ID, listing ID, requester ID, request type, requested start date, requested end date, submission date, request status, decision date |
| Equipment Transaction | Tracks the release, due date, and return of an item after approval. | Transaction ID, approved request ID, release date and time, return due date and time, actual return date and time, status, agreed rental fee if applicable |
| Listing Review | Records an administrator’s review of a listing. | Review ID, listing ID, administrator ID, review outcome, notes, review date |

Equipment Category and Listing Review are proposed additions for browsing and administrative recordkeeping.

## Task 6 - DBMS Selection

**Database name and classification** — PostgreSQL, a relational SQL database management system.

**Justification** — Accounts, listings, requests, and transactions are related records. PostgreSQL supports keys and constraints to keep those records consistent, plus transactions to handle approval and reservation updates together.

**Advantages** — Foreign keys protect references between records. SQL joins support transaction history and admin monitoring. Transactions allow related updates to succeed or roll back together.

**Limitations** — PostgreSQL requires a running server, backups, and access management. Concurrent approvals need a database constraint or a transaction that locks the relevant listing while checking dates.

**Management and modeling tools** — pgAdmin and psql for managing PostgreSQL. dbdiagram.io for modeling in a later phase.

## References

HULAM, revised Chapter I, “The Problem and Its Setting,” November 2026.
Database Management Systems, “DBMS Final Project - Day 1” activity handout.
