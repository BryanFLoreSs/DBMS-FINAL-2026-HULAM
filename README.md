# HULAM

HULAM is a web and mobile tool and equipment rental and borrowing system for Barangay 10, Malaybalay City, Bukidnon. Residents use the Android app to list equipment, request available dates, and track returns. An authorized administrator uses the web dashboard to manage accounts, review listings, and monitor transactions.

## Objectives

- Store accounts, equipment listings, photos, rental rates, and availability.
- Let residents submit requests and owners approve or decline them.
- Prevent overlapping approvals and track equipment release, due dates, and returns.
- Provide an admin dashboard for account, listing, and transaction monitoring.

## Mobile app

The resident Android app will use Flutter and Dart.

## Database and tools

Supabase will provide HULAM’s managed backend and PostgreSQL database. The Flutter app and admin dashboard will call Supabase over HTTPS. Dashboard hosting and photo storage require group confirmation. pgAdmin and psql are the proposed management tools. dbdiagram.io is reserved for the later modeling phase.

## Local SQL draft

Run the [initial PostgreSQL schema](database/001_initial_schema.sql) from the
repository root against an empty local development database:

```sh
createdb hulam
psql -X -v ON_ERROR_STOP=1 -d hulam -f database/001_initial_schema.sql
```

Use a database account that can create the tables and enable `btree_gist`.
Requested dates and owner-blocked dates include both endpoints. Application code
should approve a request and create its equipment transaction in the same
database transaction.

## Development structure

| Folder | Purpose |
| --- | --- |
| [`mobile/`](mobile/README.md) | Flutter starter for the resident Android app. |
| [`admin-web/`](admin-web/README.md) | Admin dashboard scope and setup decisions. |
| [`supabase/`](supabase/README.md) | Supabase development plan and migration guidance. |

## Project status

| Work | Status | What we did | Contributors recorded in Git |
| --- | --- | --- | --- |
| [Day 1 project plan](day-01/DBMS_Day01_HULAM.md) | Complete | Defined the project scope, target users, and core workflows. Selected PostgreSQL. | Bryan Flores |
| [Day 2 requirements and database planning](day-02/DBMS_Day02_Requirements_and_Planning.md) | Ready for group review | Documented the requirements and the conceptual, logical, and physical database designs. Listed decisions the group still needs to confirm. | Bryan Flores, Greco Nonan |
| [Physical architecture diagram](day-02/architecture/database-architecture.png) | Proposed | Mapped how the Flutter app and web dashboard reach Supabase. Documented database backups and restore testing. | Bryan Flores |
| [Day 2 group progress report](day-02/DBMS_Day02_Requirements_and_Planning.md#part-6--group-progress-report) | Ready for group review | Recorded completed work, problems, solutions, contributions, and next steps. | Bryan Flores |
| [Initial PostgreSQL schema](database/001_initial_schema.sql) | Draft in repository | Added an initial SQL script for the core records and booking overlap checks. The final database design and testing are planned for a later phase. | Bryan Flores |

## Group members and contributions

| Member | Proposed role | Recorded contribution |
| --- | --- | --- |
| Bryan Flores | Project coordination and repository maintenance | Added the Day 1 plan, expanded the Day 2 requirements, and documented hosting, architecture, and group progress. Added the initial SQL draft. |
| Greco Nonan | Database planning and design | Added and revised the conceptual, logical, and physical database planning section. |
| Kurt Vhasti Rapsing | Requirements and documentation | Pending group confirmation. |
| Dave Karl Sioco | Application integration and testing | Pending group confirmation. |
