# CSE3055 Term Project — Step #3 student package (Fall 2026)

Step #3 — Logical Design, Normalization & Physical Database Implementation. **Due 26.12.2026 Sat 23:59**,
submitted **together with Step #4** (same database; one joint demo). Graded out of 100.

| File / folder | Content |
|---|---|
| `cse3055-2026-2027-1-project-step-3-v08.pdf` | Step #3 requirements, report headings, submission structure, grading (read first) |
| `cse3055-2026-2027-1-project-v09.pdf` | Complete project document: general rules (submission, AI use declaration, demo) + all steps |
| `GrRepStudentNumber_PS3/` | Templates: `manifest_PS3.yaml`, `sql/00_run_all.sql … 10_tests.sql`, `sql/99_summary.sql`, `results/` |

How to use the templates:

1. Rename `GrRepStudentNumber_PS3/` to `<GrRepStudentNumber>_PS3/` (e.g. `150120123_PS3/`).
2. Fill `manifest_PS3.yaml` (group number, every object ID, work split, AI use declaration).
3. Write `sql/02 … 10`. `sql/00_run_all.sql` and `sql/99_summary.sql` are used **as given** — only the two
   `:setvar` lines (database name, folder) may change.
4. Run from inside `sql/`:
   `sqlcmd -S localhost -E -C -f 65001 -W -s "|" -i 00_run_all.sql -o ../results/run_all_output.txt`
   (macOS / Docker: `-U sa -P <password>` instead of `-E`). The log must contain no uncaught errors.
5. Add `PS3_report.pdf`, `PS3_eer_final.mmd`, `PS3_rdb.mmd`; zip the folder as `<GrRepStudentNumber>_PS3.zip`.
   Only the Group Representative uploads.
