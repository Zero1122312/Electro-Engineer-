# Phase 11 Notes — Project Manager Depth (for the push/merge agent)

Delivered 2026-12-04. Engine 1.9.0 → **1.10.0** (sync points:
`calculation_engine/result.py`, `reference_vectors.json`,
`mobile/lib/core/calc/calc_result.dart`,
`mobile/lib/features/power/power_pdf.dart` `engineVersionNote`,
version assertions across `tests/*.py` + `mobile/test/*.dart` —
all swept). API version 0.10.0 → 0.11.0. **Do not run flutter
build; do not push from this workstream** — merge additively.
The Phases 1–10 push/APK build was running concurrently from a
snapshot (`ee-snap10`); Phase 11 files are additive over it.

## Files added
- `calculation_engine/project_manager.py` — status/register/
  dashboard/progress-report calculators + public validators.
- `mobile/lib/core/calc/project_manager.dart` — Dart mirror
  (JSON-shaped inputs; numeric values + structured details).
- `mobile/lib/features/projects/pm_helpers.dart` (Project →
  engine JSON, status/register/dashboard/report runners,
  suggested sign-offs), `pm_sections.dart` (detail UI),
  `pm_pdf.dart` (progress-report PDF).
- `tests/test_project_manager.py` (8), `tests/test_project_manager_api.py` (3),
  `mobile/test/project_manager_test.dart` (11).
- `PHASE11_REPORT.md`, `PHASE11_NOTES.md`.

## Files edited (additive)
- `calculation_engine/__init__.py` — PM exports.
- `reference_vectors.json` — vectors BB–BE appended (53 cases);
  `tests/test_reference_vectors.py` — 4 dispatch mappings.
- `backend/app/store.py` — `ProjectManagerStore`
  (`project_pm_items`, `project_pm_meta` tables; cascade on
  project delete; attached as `store.pm`).
- `backend/app/routers/projects.py` — PM endpoints appended
  (dashboard summary route is two-segment, no clash with
  `/{project_id}`); `backend/app/schemas.py` — `Pm*In` schemas +
  calculator pattern; `backend/app/routers/calculations.py` —
  dispatch; `backend/app/main.py` — version 0.11.0 + description.
- `mobile/lib/core/projects/project_models.dart` — `PmTask`,
  `PmMilestone`, `PmSiteProgress`; `Project` gains
  tasks/milestones/siteProgress/pendingSignoffs (JSON keys
  `tasks`, `milestones`, `siteProgress`, `pendingSignoffs`;
  legacy JSON without them loads empty).
- `mobile/lib/core/projects/projects_provider.dart` — PM
  mutations (save/delete task/milestone/site entry, sign-offs).
- `mobile/lib/features/projects/projects_screen.dart` —
  dashboard rewrite (portfolio card + progress-ring cards);
  `showProjectForm` unchanged. `project_detail_screen.dart` —
  `PmSections` inserted above the calculations list.
- `mobile/lib/core/l10n/app_strings.dart` — `pm_*`/`val_*`/
  `warn_pm_*` strings AR+EN (note: pre-existing Phase 7 key
  `val_failed_records` reused; duplicates deduped).
- `mobile/lib/core/calc/calc_result.dart` — `warn_pm_*` texts +
  engine 1.10.0. `result_view.dart` — PM valueMeta entries.
- `mobile/lib/features/dashboard/dashboard_screen.dart` —
  `mod_project` badge → phase11, `pm_*` → "project" illustration.
- Docs: roadmap §18, ENGINEERING_RULES §14, TABLE_VERIFICATION
  §2.35 + row 56, backend/root READMEs.

## Verification (all green, 2026-12-04)
- Python: **434 passed**. Dart: **180 passed**, analyze **0
  errors/warnings** (115 pre-existing info lints).
- Parity: vectors BB–BE identical both engines (overall 45 %,
  open issues 6, dashboard 150,000 EGP / 72.5 %).
- Note: one flutter test run stalled ~10 min on the frontend
  server while the concurrent snapshot APK build held the SDK
  cache; killing and re-running passed immediately. Not a code
  issue.

## Merge guidance
- Everything is additive over Phases 1–10; no existing
  calculator behaviour changed. Shared files are the version
  sync points, strings, result_view metadata, dashboard, project
  models/provider/screens, backend store/routers/schemas, docs —
  conflicts resolve by keeping both sides (Phase 11 additions
  are append-only there, except `projects_screen.dart` whose
  list body was replaced by the dashboard while
  `showProjectForm` is byte-identical).
- Stored-project JSON stays backward compatible both ways for
  Phases 1–10 fields; PM keys are ignored by older builds.
- Pending Mohamed sign-offs after this phase: rows 47–56
  (Elsewedy 39–46 signed 2026-12-04).
- Next: Phase 12 — Launch (see PHASE11_REPORT.md §6).
