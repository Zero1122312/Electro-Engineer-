# Phase 4 notes for the build/CI agent

Phase 4 (Panel Design) was built additively in parallel with the
Phase 1 build fixes and Phase 3. **Nothing was pushed to GitHub.**
When you push, include the Phase 4 files below (same tree). CI's
Python job runs `pytest tests -q` — now **211 tests**, all passing
locally with FastAPI installed (backend tests skip cleanly without
it, but CI should install `backend/requirements*.txt`).

## Engine version bump (important)

`ENGINE_VERSION` 1.1.0 → **1.2.0** (new calculators). Updated in:
`calculation_engine/result.py`, `mobile/lib/core/calc/calc_result.dart`
(`engineVersion`), `calculation_engine/reference_vectors.json`, and
the three tests that hard-coded "1.1.0"
(`tests/test_validation.py`, `tests/test_lighting_design.py`,
`tests/test_backend_api.py`). Keep all five in sync in future bumps.

## New files

- `calculation_engine/panels.py` — `fault_level`, `design_panel`,
  `required_disconnection_time_s` (exported from
  `calculation_engine/__init__.py`).
- `tests/test_panels.py`, `tests/test_panels_api.py`.
- `backend/app/routers/panels.py` (`/panels/fault-level`,
  `/panels/calculate`).
- `mobile/lib/core/calc/panel_design.dart` — Dart mirror.
- `mobile/lib/core/panels/panel_models.dart`,
  `panel_repository.dart` (SharedPrefs JSON, key `panels_v1`).
- `mobile/lib/features/panels/` — `panels_home_screen.dart`,
  `panel_editor_screen.dart`, `panel_results_screen.dart`,
  `panel_pdf.dart`.
- `mobile/test/panel_design_test.dart` (9 tests, vectors P/Q/R).
- `PHASE4_REPORT.md`, this file.

## Shared-file edits (merge awareness)

- `knowledge_core/seed.json`: added `panel_design`/`fault_level` to
  `calculator_ids` of clauses 4-41:411, 4-41:415, 4-43:433, 4-43:434,
  5-53:533, eg-code:protection, sbc401:protection. Regenerated
  `mobile/assets/data/codes_seed.json` and
  `mobile/lib/core/calc/clause_links.dart` via the export scripts —
  re-run them after any future seed edit.
- `calculation_engine/reference_vectors.json`: +3 cases (P/Q/R),
  engine_version 1.2.0. `tests/test_reference_vectors.py`: +2
  calculator mappings.
- `backend/app/main.py`: panels router registered, API version 0.4.0.
  `backend/app/schemas.py`: `PanelRequest`; `CalculationRequest`
  pattern extended. `backend/app/routers/calculations.py`: +2
  dispatch entries. `backend/README.md`: panel endpoints documented.
- `mobile/lib/core/calc/calc_result.dart`: version bump + 8 Phase 4
  warning texts. `mobile/lib/core/l10n/app_strings.dart`: appended
  Phase 4 keys (ar+en) at both map ends.
  `mobile/lib/features/calculators/widgets/result_view.dart`: +17
  value-meta entries. `dashboard_screen.dart`: panel module
  activated + route + Phase 4 badge.
- `docs/DEVELOPMENT_ROADMAP.md`: §10 Phase 3+4 status.
  `docs/TABLE_VERIFICATION.md`: §2.13 panel values + sign-off rows
  18–24.

## Verification (local, Flutter 3.50.1 / Dart 3.14.0)

- `pytest tests -q` — **211 passed**.
- `flutter test test/panel_design_test.dart` — **9/9 passed**
  (Python↔Dart parity on vectors P/Q/R).
- `flutter analyze` on Phase 4 files — 0 errors (info-level
  deprecations only, same class as the existing SDK notices).
- Full `flutter test` — **47/47 passed** (Phase 1 + 2 + 3 + 4).
- Full `flutter analyze --no-fatal-infos --no-fatal-warnings` —
  **0 errors, 0 warnings** (23 info-level SDK deprecation notices).

## Known integration points for later phases

- Panel results save into Phase 2 projects via SaveToProjectButton
  (result `details` carries the circuit schedule JSON).
- Phase 5 (power depth) should extend `panels.py` device data above
  630 A (MCCB/ACB) and add SLD generation from `values["circuits"]`.
- The Dart `groupingFactor` helper (constants.dart) uses the
  next-lower tabulated count between keys while Python uses the
  next-higher (more conservative); pre-existing Phase 1 divergence,
  untouched by Phase 4 — parity vectors use grouped=1. Align in a
  dedicated fix if desired.
