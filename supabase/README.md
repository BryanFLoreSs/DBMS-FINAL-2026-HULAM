# HULAM Supabase Development

Supabase will provide managed PostgreSQL, Auth, and the Data API for the Android app and admin dashboard.

After the group reviews the ERD, add reviewed migrations under `supabase/migrations/` and development test data as needed. Use the [existing PostgreSQL draft](../database/001_initial_schema.sql) as a design reference. Review its tables, permissions, and booking rules before applying migrations to a Supabase project.

Use a development project and sample accounts to verify row-level security and simultaneous booking approvals. The [Day 2 plan](../day-02/DBMS_Day02_Requirements_and_Planning.md#backup-and-restore-plan) covers SQL backups and restore testing. Keep project credentials and backup files outside Git.
