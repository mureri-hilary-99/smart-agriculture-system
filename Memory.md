> **WORKING REPOSITORY (use henceforth):** `C:\Users\DAVID\Documents\Github\smart-agriculture-system`
> **Branch:** `Ernest` (tracking `origin/Ernest`) — the user normally commits manually. On 2026-12-03 the user explicitly authorized one assistant commit and push of the existing SQL changes.

# Memory — Change Log (Canary)

**Purpose:** This file records every change made by the assistant in this repository. It acts as a canary: if entries stop appearing, become vague, or contradict the actual files, treat it as a sign that context length has degraded quality — re-read this file and re-verify before continuing.

## Rules

- The assistant does **not commit or push unless the user explicitly authorizes it**; the default is that the user commits manually.
- Append one row to the change log after **every** file creation, edit, deletion, or move.
- Record only what actually happened; verify against the filesystem when in doubt.

## How to use as a canary

1. At the start of a task, read this file first.
2. After each change, append a log entry immediately.
3. If the log and the filesystem disagree, stop and reconcile before making further changes.

---

## Change log

| # | Date | Change | Files affected | Notes |
| --- | --- | --- | --- | --- |
| 1 | 2026-11-20 | Created this canary log | `Memory.md` | Setup only. No source files changed. No commit made. |
| 2 | 2026-11-20 | Moved the working repository path and branch notice to the very top of the file | `Memory.md` | User requested the new path be prominent at the top. No source files changed. No commit made. |
| 3 | 2026-11-22 | Created the one-time security + normalization upgrade migration (4 phases; lookup tables, audit/security fields, typed settings, normalized alternatives/flags/requirements, renamed columns, dropped legacy columns/tables). Base `schema.sql` left untouched. | `migrations/002_security_normalization.sql` | No commit made. |
| 4 | 2026-11-23 | Updated the query-reference header to state it targets the upgraded schema and cites migration 002 | `queries.sql` | Late-logged: this edit was made immediately before an interrupted tool call; verified present on resume. No commit made. |
| 5 | 2026-11-23 | Corrected migration 002 before wider use: added the missing recommendation FK columns, replaced the new raw-ingestion ENUM with an `ingestion_statuses` lookup + FK, seeded known audit entity types, fixed qualified `ON DUPLICATE KEY UPDATE` assignments, corrected raw payload `received_at` to server receipt time, and clarified MySQL 8.0.16+ / global sql_mode requirement | `migrations/002_security_normalization.sql` | Static review only; no live MySQL available. No commit made. |
| 6 | 2026-11-23 | Realigned the full query reference to migration 002: county/role/type/status lookups, renamed reading columns, typed app_settings, login lockout + attempt logging, locked token rotation, raw payload capture, normalized alternatives/flags, audit actor snapshots, and seed examples for counties, model versions and crop requirements | `queries.sql` | Replaced the whole file after the earlier header-only edit. Static review only; no live MySQL. No commit made. |
| 7 | 2026-11-23 | Final migration tidy-up: made the first county harvest tolerate an existing seeded county and removed a redundant duplicate `status_code` copy | `migrations/002_security_normalization.sql` | Static review only; no live MySQL. No commit made. |
| 8 | 2026-12-03 | Recorded explicit user authorization for the assistant to commit and push the existing SQL changes; no live XAMPP dump was included | `Memory.md` | User chose "SQL files only" and asked for the push to `origin/Ernest`. |

---

## Prior context (carried over from the old workspace)

Work was originally done in `C:\Users\DAVID\Desktop\smart-agriculture-system`, then the working path was changed to the repository above. The old-path work is **not** automatically present here — verify before assuming it exists.

- Read and distilled two Word documents (proposal + concept paper) into `PROJECT_REQUIREMENTS.md` (requirements, architecture, model design, testing, budget, gap analysis).
- Imported `docs/API_DOCUMENTATION.md` from `origin/Jason` (API contract: 36 endpoints, first 18 scoped for the database).
- Created MySQL files for API endpoints 1–18: `database/schema.sql` (10 tables) and `database/queries.sql` (endpoint-by-endpoint queries).
- Those old-path changes were committed locally on branch `Ernest` but **could not be pushed** — no GitHub credentials in that environment.
- User instruction: from now on use the new path above, and **do not commit anything**.
  - Superseded on 2026-12-03 by explicit authorization to commit and push the existing SQL changes only.

## Baseline observed at creation (read-only check)

- Branch: `Ernest...origin/Ernest`
- Root entries: `.gitignore`, `README.md`, `schema.sql`, `queries.sql`, `Memory.md`, `backend/`, `frontend/`, `database/`
- Note: both root-level `schema.sql`/`queries.sql` and a `database/` folder exist here. Left untouched pending user direction.
