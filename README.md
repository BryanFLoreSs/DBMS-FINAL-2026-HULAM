# HULAM

HULAM is a web and mobile tool and equipment rental and borrowing system for Barangay 10, Malaybalay City, Bukidnon. Residents use the Android app to list equipment, request available dates, and track returns. An authorized administrator uses the web dashboard to manage accounts, review listings, and monitor transactions.

## Objectives

- Store accounts, equipment listings, photos, rental rates, and availability.
- Let residents submit requests and owners approve or decline them.
- Prevent overlapping approvals and track equipment release, due dates, and returns.
- Provide an admin dashboard for account, listing, and transaction monitoring.

## Database and tools

PostgreSQL is the relational database. pgAdmin and psql are the proposed management tools. dbdiagram.io is reserved for the later modeling phase.

## Database setup

Run the [initial PostgreSQL schema](database/001_initial_schema.sql) from the
repository root against an empty development database:

```sh
createdb hulam
psql -X -v ON_ERROR_STOP=1 -d hulam -f database/001_initial_schema.sql
```

Use a database account that can create the tables and enable `btree_gist`.
Requested dates and owner-blocked dates include both endpoints. Application code
should approve a request and create its equipment transaction in the same
database transaction.

## Group members

| Member | Proposed role for group confirmation |
|---|---|
| Bryan Flores | Project coordination and repository maintenance |
| Kurt Vhasti Rapsing | Requirements and documentation |
| Greco Nonan| Database planning and design |
| Dave Karl Sioco | Application integration and testing |

## Project status

Day 1 project planning is complete.

- [Day 1 planning report](day-01/DBMS_Day01_HULAM.md)
- `day-02/` and `day-03/` hold later activity reports.
- `database-design/` and `database/` hold database models and implementation.
- `screenshots/` holds GitHub evidence.
- `progress-reports/` holds progress reports.
