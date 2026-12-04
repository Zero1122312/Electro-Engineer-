# Phase 3 notes for the build/CI agent

Phase 3 (Lighting depth) was built additively in parallel with the
Phase 1 build fixes. Nothing was pushed to GitHub. When you push,
include the Phase 3 files below (same tree). CI impact:

- Python job: `pytest tests -q` runs **186 Phase 1–3 tests** (was 136;
  final full-repo check showed 206 including panel tests from a
  concurrent workstream).
  Backend tests (`test_backend_api.py`, `test_lighting_api.py`) skip
  cleanly without FastAPI, but ideally CI installs
  `backend/requirements.txt` + `backend/requirements-dev.txt`
  (workflow edit is Mohamed's to paste, as before).
- Flutter job: `flutter analyze` = 0 errors (info-level deprecations
  only: `material.dart` deprecation notices from the new SDK — the
  whole codebase uses `package:flutter/material.dart` except a few
  files already migrated to `material_ui`; `value:` → `initialValue`
  notices on dropdowns, same as Phase 1 code). `flutter test` = 38
  passed (22 Phase 1+2 + 14 new lighting + 2 dataset-version updates).
  No new pubspec dependencies; no new assets (luminaire seed ships as
  generated Dart code, codes seed asset regenerated in place).
- Engine version bumped **1.0.0 → 1.1.0** (Python `ENGINE_VERSION`,
  Dart `engineVersion`, `reference_vectors.json` header, and the two
  test assertions that pin it). Codes dataset **phase2-seed-1 →
  phase3-seed-1** (assertions updated in `tests/test_backend_api.py`
  and `mobile/test/codes_test.dart`).

## Regeneration steps (after any seed/engine data change)

```
python -m knowledge_core.export_seed            # codes_seed.json asset
python -m knowledge_core.export_dart_links      # clause_links.dart
python -m calculation_engine.export_luminaires_dart  # luminaire_seed.dart
```

`tests/test_codes.py::test_seed_asset_parity_with_flutter` enforces
the first; the luminaire Dart seed is generated from
`calculation_engine/luminaires.py` + `lighting_design.SPACE_TYPES`.

## What Phase 3 changed in shared files (merge awareness)

- `calculation_engine/__init__.py`: +Phase 3 exports.
- `calculation_engine/result.py`: `ENGINE_VERSION` 1.0.0 → 1.1.0.
- `calculation_engine/reference_vectors.json`: +cases I/J/K, version bump.
- `knowledge_core/seed.json`: +EN 1838 standard, +4 clauses, new
  calculator links on 3 existing clauses, 2 summary rewordings
  (search-token hygiene), dataset version bump. Asset regenerated.
- `mobile/lib/core/calc/clause_links.dart`: regenerated (new calculator ids).
- `mobile/lib/core/calc/calc_result.dart`: +`details` field (additive,
  JSON round-trip), engineVersion bump, +11 warning texts.
- `mobile/lib/features/calculators/widgets/result_view.dart`: +21
  valueMeta entries (additive).
- `mobile/lib/features/dashboard/dashboard_screen.dart`: lighting card
  → `LightingHomeScreen`, Phase 3 badge for the lighting module.
- `mobile/lib/core/l10n/app_strings.dart`: appended Phase 3 keys
  (ar+en) at map ends; about_phase text updated.
- `tests/test_reference_vectors.py`: +3 calculators in the dispatch map.
- `tests/test_validation.py`, `tests/test_backend_api.py`,
  `mobile/test/codes_test.dart`: version-string assertions updated.
- Backend (shared): `store.py` +LuminaireStore, `schemas.py`
  +lighting schemas + wider calculator pattern, `main.py` +router +
  version 0.3.0, `routers/calculations.py` +3 calculators.

## New files

- Engine: `calculation_engine/luminaires.py`,
  `calculation_engine/lighting_design.py`,
  `calculation_engine/export_luminaires_dart.py`
- Tests: `tests/test_lighting_design.py` (31), `tests/test_lighting_api.py` (16),
  `mobile/test/lighting_design_test.dart` (14)
- Backend: `backend/app/routers/lighting.py`
- Mobile: `mobile/lib/core/lighting/` (models, generated seed,
  repository, design mirror), `mobile/lib/features/lighting/`
  (hub, point-grid, layout, emergency, picker, detail, form, PDF,
  heatmap/route-chart/room-fields widgets)
- Docs: `PHASE3_REPORT.md`, this file; ENGINEERING_RULES §6.7–6.11 +
  validation rows; TABLE_VERIFICATION §2.9–2.12 + checklist rows
  13–17; DEVELOPMENT_ROADMAP §10; README updates.

## Known build-relevant notes

- `CalcResult.details` carries JSON-safe grids; old saved results
  (pre-Phase 3 JSON without `details`) still parse (default `{}`).
- The lighting screens import `package:flutter/material.dart` like
  the rest of `features/`; if the build migrates imports to
  `material_ui`, migrate `features/lighting/` with the rest.
- Emergency max-spacing scan is O(296 route evaluations) — fine on
  device (<100 ms class), no isolate needed.
