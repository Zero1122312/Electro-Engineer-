# Phase 11 Report — Project Manager Depth

**Delivered:** 2026-12-04 · Engine 1.9.0 → **1.10.0** · API 0.10.0 → **0.11.0**
**Tests:** Python **434 passed** (419 + 8 PM engine + 3 PM API +
4 vectors BB–BE) · Dart **180 passed** (169 + 11 PM: 4 vector
parity, behaviour, model/provider, 2 widget) · `flutter analyze`
**0 errors, 0 warnings** (115 pre-existing info lints).

Phase 11 delivers blueprint module 12 depth (Project Manager):
tasks, milestones and site-progress tracking per project,
deterministic progress/health/open-issues rollups over the stored
calculation results, an auto-collected versioned document
register, a multi-project dashboard, and an Arabic/English
progress-report PDF. PM numbers are arithmetic over user-entered
PM data plus values copied from stored results (BOQ total,
demand, failed-check counts) — nothing is recomputed or invented.

## 1. Engine (`calculation_engine/project_manager.py` + Dart mirror)

**Progress (`pm_project_status`)** — task % is the weighted mean
of status completion (done 100, in-progress 50, todo/blocked 0;
per-task weights); site % averages the latest dated entry per
system (lighting, power, fire, earthing); overall % is the mean
of the available components (0 + `warn_pm_no_progress` when
neither exists). Absent BOQ/demand report as -1 sentinels.

**Schedule health** — milestone status: complete (≥100 %),
overdue (past date, <100 %), at-risk (≤14 days, <80 %), on-track.
Project health: overdue > at-risk (at-risk milestone, overdue or
blocked task) > on-track; no-schedule with no tasks/milestones.
**Open issues** = failed calculations + overdue tasks + blocked
tasks + pending sign-off rows; failed circuits (panel
`circuits_failed`) and failed test records (session
`failed_records`) are detail counts. `today` is an explicit input
for reproducibility. Hand-verified sample (vector BB): task 40 %
((100·1+50·2)/5), site 50 %, overall 45 %, health overdue,
open issues 6, BOQ 100,000 EGP, demand 12.5 kW, next milestone
in 10 days.

**Document register (`pm_document_register`)** — stored results
auto-collect into report_pack / boq / plan (drawing_*) /
certificate (site-testing) / design_package / calculation, plus
caller-supplied documents; repeated (kind, title) pairs version
chronologically with the newest flagged current (vector BC:
6 documents, BOQ v2 current).

**Dashboard (`pm_dashboard`)** — per-project summaries (progress,
health, BOQ, demand, open issues, next milestone) + portfolio
totals (vector BD: 150,000 EGP, 17.5 kW, avg 72.5 %).

**Progress report (`pm_progress_report`)** — manifest with cover
data, bilingual summary lines, milestone timeline, task table +
status counts, site-progress series + per-system bars data,
document register and open issues; plain-text rendering for the
API (vector BE).

## 2. Backend (`/projects/*` PM extensions, API 0.11.0)

Tasks/milestones/site-progress CRUD, sign-off rows, status,
register, progress report (JSON or text) and
`/projects/dashboard/summary`. Items are validated by the engine
validators and stored as engine-shaped JSON (`project_pm_items`,
`project_pm_meta`); project deletion cascades PM data. The four
`pm_*` calculators also run via `/calculations/run`.

## 3. Flutter UI (Project Manager module)

The Projects tab is now the PM dashboard: portfolio card (average
progress, total BOQ, total demand, open issues) and project
cards with progress rings, health chips, BOQ/demand, next
milestone and issue badges. Project detail gains PM sections:
progress overview with per-system bars, open-issues list, task
checklist (tap to cycle status, add/edit/delete dialogs with
date picker + weight), milestone timeline, site-progress logger
(per-system % + notes), document register with versions,
pending sign-off chips (rows 53–56, with a suggest-from-results
action), and a progress-report PDF export (summary, bars,
milestone/task tables, site series, register, issues; AR RTL /
EN LTR). PM data persists in the existing project store
(backward-compatible JSON; legacy projects load with empty PM
data). Dashboard module card badge updated to Phase 11.

## 4. Docs

`docs/ENGINEERING_RULES.md` §14, `docs/TABLE_VERIFICATION.md`
§2.35 + sign-off row 56, roadmap §18, backend README PM
endpoints, root README Phase 11 line.

## 5. Limitations (documented in-app)

- PM guidance defaults (50 % in-progress, 14-day at-risk window,
  80 % milestone threshold, equal task/site weighting,
  open-issues composition) pending Mohamed's sign-off (row 56);
  rows 53–55 remain open from Phases 8–10.
- Site percentages are self-reported entries — verify on site
  before external reporting.
- Task↔result links are recorded but do not auto-complete tasks;
  no assignees, comments, notifications or Gantt view yet.
- The register versions by (kind, title); renaming a saved
  calculation starts a new version chain.
- Device runtime verification remains Mohamed's phone test.

## 6. Phase 12 proposal — Launch

Release signing and store readiness: Play listing assets AR/EN
(descriptions, screenshots from the visuals library, feature
graphic), privacy/data-safety declarations, onboarding (first-run
tour + sample project), the licensed-table verification gate
(TABLE_VERIFICATION rows 1–56 burn-down with Mohamed as
reviewer; Elsewedy rows 39–46 already signed), crash-reporting
hooks, and the PostgreSQL (backend) / drift-SQLite (app)
persistence migration path. This closes the blueprint's 12
modules with a shippable release process.
