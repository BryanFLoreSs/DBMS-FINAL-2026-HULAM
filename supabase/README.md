# HULAM Supabase Development

Supabase will provide managed PostgreSQL, Auth, and the Data API for the Android app and admin dashboard.

After the group reviews the ERD, add reviewed migrations under `supabase/migrations/` and development test data as needed. Use the [existing PostgreSQL draft](../database/001_initial_schema.sql) as a design reference. Review its tables, permissions, and booking rules before applying migrations to a Supabase project.

Use a development project and sample accounts to verify row-level security and simultaneous booking approvals. The [Day 2 plan](../day-02/DBMS_Day02_Requirements_and_Planning.md#backup-and-restore-plan) covers SQL backups and restore testing. Keep project credentials and backup files outside Git.

## Set up the hosted development project

1. In the [Supabase Dashboard](https://supabase.com/dashboard), use the group’s existing development project if one exists. Otherwise, create a project named `hulam-dev` in the group’s organization with the agreed region and plan. Store the database password in the team’s password manager.
2. From the project’s **Connect** panel, get the HTTPS project URL and publishable key. Set those values in your local client configuration using `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY`. The Flutter integration in issue #29 will consume this configuration.
3. Under **Integrations → Data API**, verify the API is enabled. Leave automatic table exposure off. Add grants and row-level security policies with the reviewed migrations before exposing application tables.
4. In **Authentication → Users**, use **Add user** to create three separate test identities. Use test inboxes controlled by the group and share access through the team’s password manager. For this invite-only development setup, disable public sign-ups and verify the invited users can sign in.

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
