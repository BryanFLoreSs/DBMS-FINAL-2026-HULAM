# HULAM Supabase Development

Supabase will provide managed PostgreSQL, Auth, and the Data API for the mobile app and admin dashboard.

After the group reviews the ERD, add reviewed migrations under `supabase/migrations/` and development test data as needed. Use the [existing PostgreSQL draft](../database/001_initial_schema.sql) as a design reference. Review its tables, permissions, and booking rules before applying migrations to a Supabase project.

Use a development project and sample accounts to verify row-level security and simultaneous booking approvals. The [Day 2 plan](../day-02/DBMS_Day02_Requirements_and_Planning.md#backup-and-restore-plan) covers SQL backups and restore testing. Keep project credentials and backup files outside Git.

## Set up the hosted development project

1. In the [Supabase Dashboard](https://supabase.com/dashboard), use the group’s existing development project if one exists. Otherwise, create a project named `hulam-dev` in the group’s organization with the agreed region and plan. Store the database password in the team’s password manager.
2. From the project’s **Connect** panel, get the HTTPS project URL and publishable key. Set those values in your local client configuration using `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY`. The Flutter integration in issue #29 will consume this configuration.
3. Under **Integrations → Data API**, verify the API is enabled. Leave automatic table exposure off. Add grants and row-level security policies with the reviewed migrations before exposing application tables.
4. After applying the resident sign-up migration, enable email sign-ups and keep email confirmation enabled. Use two test inboxes controlled by the group to create a listing owner and borrower through the app. Keep the administrator account separately provisioned through trusted administration.

| Test identity | Example placeholder email | Intended application access |
| --- | --- | --- |
| Equipment owner | `hulam-owner@example.invalid` | Resident who owns sample equipment. |
| Borrower or renter | `hulam-borrower@example.invalid` | Different resident who requests sample equipment. |
| Administrator | `hulam-admin@example.invalid` | Administrator for account, listing, and transaction checks. |

The email addresses above are placeholders. These identities only establish sign-in. The reviewed schema and authorization policies in issues #27 and #28 will assign application permissions. An app administrator is separate from a Supabase dashboard member.

## Hosted setup status

The HULAM development project is in Sydney (`ap-southeast-2`). The dashboard reports healthy PostgreSQL, the Data API is enabled, and three email Auth users are visible. Test each account's sign-in and confirm that a teammate can access the project using their own Supabase account. Application role assignment and permission tests follow the reviewed schema and policies.

## Verify the setup

- Ask a teammate to open the development project with their own Supabase account and confirm they can access the tools they need.
- Verify PostgreSQL responds by running `select current_database();` in the project SQL Editor.
- Verify the Data API is enabled and the three Auth identities appear in the development project. Test valid and invalid sign-in through a local Auth client using the publishable key. Report only pass or fail, without logging passwords or session tokens.
- Record the region, plan, and test results in the issue handoff. Keep credentials, connection strings, and tokens out of Git and issue comments.

[Supabase Flutter setup](https://supabase.com/docs/guides/getting-started/quickstarts/flutter) · [Supabase Auth users](https://supabase.com/docs/guides/auth/users)

## Verify the local migration candidate

Apply the files under `migrations/` in filename order to an empty, isolated
Supabase database. Run `tests/initial_schema.sql` and `tests/account_access.sql`
with `psql -v ON_ERROR_STOP=1` as the database owner. Both scripts roll back their
sample rows. The second migration keeps numeric application IDs, links accounts
to Auth user UUIDs, and exposes only the signed-in active profile to clients.
Provision the Auth link through trusted administration. The owner policy allows signed-in owners to read their own listings and
update the name and description. Catalog visibility, the remaining application
policies, and hosted migration history still require review.

## Classroom backup and restore drill

1. Assign a backup owner and record the chosen retention period. Before a
   shared migration or the demo, export dated schema and data from the hosted
   development project. Store the exports encrypted outside Git.
2. Export the matching equipment photo objects separately and record the bucket
   and object paths. Record Auth users and any custom roles or policies that
   require separate recovery steps.
3. Restore to an isolated project. Sign in as the sample owner, borrower, and
   administrator and test authorized and denied actions for each. Compare a
   booking with its owner, borrower, release and return state, and photo.
4. Record the backup date, restore date, operator, and pass or fail for Auth,
   role boundaries, booking data, and photo access. Keep credentials and backup
   contents out of the handoff.

The PostgreSQL migration smoke test is separate from this hosted drill.

### Local rehearsal for issue #35

On November 16, 2026, a disposable PostgreSQL 17 database at development
commit `2ce6a5d` was exported as a dated, encrypted archive containing
schema and synthetic data. The archive was decrypted directly into
`pg_restore` and restored in a separate, empty database on the same
PostgreSQL instance. Both databases, the archive, and its temporary key
were removed after verification.

| Check | Result |
| --- | --- |
| Auth data | Three sample confirmed identities survived the restore. This used a minimal Auth schema. Hosted sign-in was not tested. |
| Access | The sample borrower could read their booking and transaction. An unrelated resident could read neither. |
| Booking data | One approved booking, its calendar reservation, and its transaction deadline survived the restore. |
| Photos | Pending selection of a storage provider and a matching photo export. |

The restored database reused the source instance's database roles. In the
hosted drill, establish required roles and grants on the isolated destination
and verify the restored Auth identities by signing in with sample accounts.

The database CI job runs `bash supabase/tests/verify_postgres.sh` against
a fresh PostgreSQL 17 service, using the usual `PGHOST`, `PGPORT`, `PGUSER`,
`PGPASSWORD`, and `PGDATABASE` settings. It creates a minimal Auth schema,
applies the migrations, checks participant permissions, and races two
overlapping approvals. Use a disposable instance because the concurrency
test creates committed fixtures.
