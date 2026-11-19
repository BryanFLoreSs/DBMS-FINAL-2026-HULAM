# HULAM | Day 4 Progress Log

**Database Management Systems · Group HULAM** · Friday, November 14, 2026 (Asia/Manila)

**Members** — Bryan Flores, Greco Nonan, Kurt Vhasti Rapsing, and Dave Karl Sioco

**Instructor** — EJ Loudale Cañete

This log follows [Day 3](../day-03/DBMS_Day03_ERD_and_Resident_Preview.md). It was written on November 20 from the Git history, merged pull requests, and closed issues.

## Summary

The resident preview became a complete borrower and owner demo, including the booking conflict rules from Day 2. Greco started the Supabase Auth mapping and the row-level security (RLS) rules that the hosted database would need.

## Work completed

| Area | What was done | Who |
| --- | --- | --- |
| Resident demo | Added the entry screen, real equipment photos, the owner listing editor, availability controls, and listings in Explore. | Bryan Flores |
| Booking rules | Showed owner booking conflicts and blocked approvals that overlap an existing reservation. This is FR-05 from Day 2. | Bryan Flores |
| Search | Filtered the catalog by category and by available dates. | Bryan Flores |
| Design | Revamped the resident app design and improved contrast and equipment cards. | Bryan Flores |
| Setup docs | Documented the Flutter setup, Android commands, running on a phone over USB, and the full resident demo workflow. | Bryan Flores |
| Database security | Work in progress: Supabase Auth user mapping, the resident registration trigger, RLS policies, and restricted database permissions. | Greco Nonan |

## Pull requests merged

- [#48](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/48) Add resident preview entry screen
- [#49](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/49) Resident listing editor
- [#50](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/50) Owner booking conflicts
- [#51](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/51) Block overlapping owner request approvals
- [#52](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/52) Refresh owner workspace after listing edits
- [#53](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/53) Filter resident equipment catalog by category
- [#54](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/54) Add sample photos to resident listings
- [#55](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/55) Filter Explore by equipment availability dates
- [#56](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/56) Resident demo handoff

## Issues closed

None. The wireframe issues (#42 and #45) were closed after midnight, so they are recorded in Day 5.

## Next

- Turn the in-memory demo into real Supabase tables, migrations, and tests.
- Draw the workflow wireframes and record the open decisions for the group.
