# HULAM Repository Instructions

These rules apply across the Flutter app, admin dashboard, Supabase backend, and project documentation.

## Troubleshoot before editing

1. Inspect the current branch, working tree, relevant code, and project documentation. Identify the expected behavior and the entry point where the problem occurs.
2. Reproduce the issue when possible. Capture the exact error and inspect the relevant logs, configuration, dependencies, and environment. Redact sensitive values before sharing output.
3. Test the most likely causes with focused, read-only checks first. Check for device, network, credential, toolchain, and external service problems before treating a failure as a code defect.
4. Fix the smallest supported cause and rerun the original reproduction. If reproduction is unavailable, record what the evidence supports, the assumption behind the change, and what still needs verification.

## Programming and verification

1. Follow existing project conventions. Prefer clear names, small focused functions, and simple designs. Reuse established code when it fits. Add abstractions when they reduce real duplication or clarify responsibilities.
2. Preserve existing behavior and compatibility unless the task changes them. Handle invalid input, errors, retries, and concurrent actions where they affect correctness.
3. Validate input at the appropriate boundary. Enforce shared business rules in the backend or database. Use transactions and database constraints for operations such as concurrent booking approvals.
4. Run the relevant formatter, static analysis, tests, or build checks. Exercise the affected workflow with sample data when possible. Add a focused regression test when existing checks would miss the issue. Report what passed and what could not be verified.

## Git workflow

1. Check branch, status, and diff before editing. Preserve collaborators’ changes and keep work scoped to the intended branch.
2. Stage only the intended files. Review the staged diff for unrelated edits, generated files, and secrets. Use clear commit messages that describe the change.
3. Commit or push after the group’s review and approval. Verify the remote and target branch before pushing. Get explicit approval for destructive operations such as force-pushing or rewriting shared history.

## Security and data handling

1. Keep passwords, tokens, privileged keys, connection strings, and database backups out of source files, Markdown, logs, and Git. Use placeholders in examples and the appropriate secret store for real values. If a secret is exposed, revoke or rotate it and report the exposure without repeating the value.
2. Apply least privilege. For Supabase, use a publishable key in clients, enable row-level security on API-exposed tables, and grant only the permissions each role needs. Keep privileged credentials in trusted server-side functions or tools.
3. Check authorization on every sensitive operation using the signed-in identity. Use parameterized queries, validate uploads, and test both allowed and denied access for residents and administrators.
4. Use sample data for development and recovery tests. Review database migrations for data loss and test them in an isolated environment before applying them to a shared database. Keep backups encrypted and verify recovery with a test restore.

## Development scope and work tracking

- Start from the [Day 1 scope](day-01/DBMS_Day01_HULAM.md), [Day 2 design](day-02/DBMS_Day02_Requirements_and_Planning.md), and the assigned GitHub issue. Check the issue’s completion criteria and dependencies before editing. Record verification and remaining blockers in the handoff.
- Use the Day 2 **Information Requiring Group Confirmation** section for unresolved business or architecture decisions. Verify the approved rules before implementing booking date boundaries, listing visibility, transaction creation, due dates, or overdue handling. Continue with work that does not depend on those decisions.
- Use the `development` branch as the base for implementation work. Keep each change focused on its issue and link the issue in the pull request when one is requested.

## Flutter app and admin dashboard

- Use the [resident UI design guide](docs/frontend-ux-ui.md) and shared Flutter theme when adding or revising resident screens.

- Develop the Flutter and Dart Android app under `mobile/`. Run formatting and `flutter analyze` after Dart changes. For changes to sign-in or user workflows, run the app on an Android phone or emulator and exercise the changed flow.
- Develop the admin dashboard under `admin-web/` once the group confirms its framework and host. Treat UI role checks as navigation controls. Enforce permissions through Supabase policies and backend operations.
- Use Supabase Auth and the Data API over HTTPS for both clients. Handle loading, empty, and error states in user-facing workflows. Keep duplicate submissions from creating duplicate records.

## Supabase schema and booking workflows

- Add reviewed database changes as versioned migrations in `supabase/migrations/` after the ERD review. Use the existing SQL draft as a reference. Add a follow-up migration for changes to a migration already applied to a shared environment.
- Verify migrations in an isolated development database with sample users. Test both a clean setup and the upgrade path when existing data is affected. Check exposed tables, function execution grants, and row-level security together.
- Approve bookings through a database operation that verifies the listing owner and checks blocked dates and existing reservations in one transaction. Add database constraints or locking to protect against concurrent approvals, and prevent direct writes from bypassing that operation. Test overlapping requests and unauthorized attempts.
- Use Supabase’s managed API endpoints for the classroom setup. Add an Edge Function when an approved workflow needs privileged credentials or server-side integration.

## Backup and recovery

- Export dated schema and data backups before shared schema changes and before the classroom demo. Keep encrypted copies outside Git. Keep the photo backup separate and associate it with the matching database backup.
- Restore to an isolated environment and check sign-in, permissions, booking records, and matching photo access. Record the result and any recovery steps for Auth data or custom roles.

## Day 2 Database Planning

1. Inspect the existing repository before making changes.
2. Read the Day 1 documentation and use its actual project details.
3. Do not invent project requirements, users, business rules, or system features.
4. If important information is missing, create a clearly labeled section called "Information Requiring Group Confirmation." Do not silently assume missing details.
5. Keep the proposed database consistent across conceptual, logical, and physical planning.
6. Do not force MySQL or PostgreSQL if the group selected another suitable database.
7. For NoSQL databases, explain the document or data model, relationships or references, validation, and indexing strategy as appropriate.
8. Do not create the final ERD or database implementation during Day 2.
9. Do not expose real passwords, API keys, database URLs, or other secrets in Markdown files or commits.
10. Use professional Markdown formatting, tables, and readable diagrams.
11. Do not modify or delete the Day 1 submission.
12. Do not commit or push changes without the group's review and approval.
