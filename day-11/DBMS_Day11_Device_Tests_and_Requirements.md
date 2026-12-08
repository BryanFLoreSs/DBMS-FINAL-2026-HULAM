# HULAM | Day 11 Progress Log

**Database Management Systems · Group HULAM** · Saturday, November 21, 2026 (Asia/Manila)

**Members** — Bryan Flores, Greco Nonan, Kurt Vhasti Rapsing, and Dave Karl Sioco

**Instructor** — EJ Loudale Cañete

This log follows [Day 10](../day-10/DBMS_Day10_Demo_Build_UX_and_Hardening.md). It was written on the same day from the work done and the results checked.

## Summary

The day closed the remaining device tests and documentation gaps. PR #78's migrations were confirmed on the hosted project, a failed deployment check was cleared, the release APK was rebuilt and installed, three demo listings were added, and the last three device tests passed. Day 2 now meets the requirement count in issue #9, and Kurt's system flowchart is linked in the repository.

## Work completed

| Area | What was done | Who |
| --- | --- | --- |
| Deployment check | The Supabase Preview check had failed on `development` because a manual migration push overlapped with the Supabase GitHub integration's automatic deploy. The hosted database was correct (20 migrations). Merging the README update reran the check, and it passed. | Bryan Flores |
| README | Updated the project status: 20 migrations applied, 26 of 28 issues closed. Credited Kurt's flowchart. | Bryan Flores |
| Demo build | Rebuilt the signed release APK from `development` and installed it on the Redmi Turbo 4 Pro. | Bryan Flores |
| Demo listings | Added an aluminum extension ladder (rent, ₱150/day), a gas brush cutter (rent, ₱300/day), and a set of four folding tables (borrow). The administrator approved all three, and they appear in Explore. | Bryan Flores |
| Requirements | Expanded Day 2 Part 1 from 7 to 15 functional requirements and from 4 to 8 non-functional requirements. Each new item describes behavior that is already built and was checked against the code. | Bryan Flores |
| System flowchart | Added `docs/system-flowchart.md` with a working link to the diagrams.net flowchart Kurt drew on November 13. His branch had a broken link and accidentally committed OneDrive folders, so the link was re-added cleanly with Kurt as co-author. | Kurt Vhasti Rapsing, Bryan Flores |

## Device tests

All three ran on the Redmi with the release APK against the hosted project.

| Test | Result |
| --- | --- |
| Network error during a write | With airplane mode on, sending a request showed "Could not send the request. Try again." The database had no new or partial request. |
| Overlapping request | After the owner approved a Nov 21 folding-table booking, Explore hid the tables on Nov 21 but showed them on Nov 22. A second Nov 21 request was refused with "This item is unavailable on those dates." |
| Unauthorized resident | A different resident was refused when confirming the deposit, releasing, or declining that booking, and could not read it. These attempts ran in a rolled-back transaction, so no data changed. |

## Pull requests

- [#79](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/79) Update README project status (merged)
- [#80](https://github.com/BryanFLoreSs/DBMS-FINAL-2026-HULAM/pull/80) Expand Day 2 requirements, link Kurt's flowchart, record device tests

## Open at the end of the day

- Team review of the wireframes in #41 and #46.
- Confirm Dave's and Kurt's other work outside Git, and whether the instructor needs Day 3 screenshots or more evidence.
- Check that the password reset email arrives in a resident inbox.
- Turn on leaked-password protection in Supabase Auth and back up the release keystore outside this computer.
