# Phase 6 Notes — Fire & ELV (for the build/merge agent)

Phase 6 was built additively while Phases 3–5 were being pushed and
the APK rebuilt. No `flutter build` was run and nothing was pushed
to GitHub from this task.

## New files

- `calculation_engine/fire_elv.py` — 7 calculators (detector layout,
  loop, battery, sounder, CCTV, access control, cabling)
- `backend/app/routers/fire.py`, `backend/app/routers/elv.py`
- `tests/test_fire_elv.py`, `tests/test_fire_elv_api.py`
- `mobile/lib/core/calc/fire_elv.dart` — Dart mirror +
  `DetectorLayoutOutcome`
- `mobile/lib/features/fire/fire_home_screen.dart`
- `mobile/lib/features/fire/fire_screens.dart` (6 form screens)
- `mobile/lib/features/fire/detector_layout_screen.dart`
- `mobile/lib/features/fire/fire_pdf.dart` (detector plan PDF)
- `mobile/lib/features/fire/widgets/detector_plan.dart`
- `mobile/test/fire_elv_test.dart`
- `PHASE6_REPORT.md`, `PHASE6_NOTES.md`

## Shared-file edits (all additive)

- `calculation_engine/result.py` — `ENGINE_VERSION` 1.3.0 → **1.4.0**
- `calculation_engine/__init__.py` — export 7 new calculators
- `calculation_engine/reference_vectors.json` — version 1.4.0,
  vectors **Y–AE** appended (27 cases total)
- `calculation_engine/clause_links.py` — regenerated from seed
  (do not hand-edit; run `knowledge_core/export_dart_links.py`)
- `knowledge_core/seed.json` — dataset `phase6-seed-1`, +9 standards
  (en-54-14, en-54-4, en-54-3, en-54-23, eg-fire-code, tia-568,
  ieee-802-3, en-60839-11, en-62676), +11 clauses
- `mobile/assets/data/codes_seed.json` — re-exported
  (`knowledge_core/export_seed.py`)
- `mobile/lib/core/calc/clause_links.dart` — regenerated
- `mobile/lib/core/calc/calc_result.dart` — `engineVersion` 1.4.0,
  +33 Phase 6 warning texts
- `mobile/lib/core/l10n/app_strings.dart` — Phase 6 keys appended
  to both ar/en maps (`phase6_badge`, `fire_*`, `fe_*`, `val_*`,
  `warn_*`, `err_choice`, `fe_storage_overhead`)
- `mobile/lib/features/calculators/widgets/result_view.dart` —
  +71 Phase 6 `valueMeta` entries
- `mobile/lib/features/dashboard/dashboard_screen.dart` — `mod_fire`
  activated, routed to `FireHomeScreen`, badge `phase6_badge`
- `mobile/lib/features/power/power_pdf.dart` — `engineVersionNote`
  1.4.0
- `backend/app/schemas.py` — `FireRequest`/`ElvRequest`,
  `CalculationRequest` pattern +7 ids
- `backend/app/routers/calculations.py` — +7 dispatch entries
- `backend/app/main.py` — routers registered, API 0.6.0
- `backend/README.md` — endpoint rows + test command
- Docs: `docs/DEVELOPMENT_ROADMAP.md` §12, `docs/TABLE_VERIFICATION.md`
  §2.20–2.25 + checklist rows 32–38, `docs/ENGINEERING_RULES.md` §10,
  README phase scope

## Test-assertion updates (version/dataset sync points)

- Python: engine 1.4.0 in `tests/test_validation.py`,
  `test_lighting_design.py`, `test_panels_api.py`, `test_power.py`,
  `test_power_api.py`, `test_backend_api.py`; dataset
  `phase6-seed-1` in `test_power_api.py`/`test_backend_api.py`;
  EG standards filter now `["eg-code", "eg-fire-code"]` in
  `test_backend_api.py`; vector mappings Y–AE in
  `tests/test_reference_vectors.py`
- Dart: `mobile/test/power_design_test.dart` version 1.4.0;
  `mobile/test/codes_test.dart` dataset `phase6-seed-1`

## Verification state

- `pytest tests -q` → **277 passed**
- `flutter test` → **73 passed**
- `flutter analyze --no-fatal-infos --no-fatal-warnings` → 0 errors,
  0 warnings (44 info lints, pre-existing style)
- `flutter build` NOT run (per task); APK rebuild is the build
  agent's step — the new `features/fire/` code compiles under
  `flutter test`/`analyze`, so the build should only need the
  usual CI path.

## Integration points / watch-outs

- **Merge surface:** if the push agent's Phase 3–5 upload touched
  `app_strings.dart`, `result_view.dart`, `dashboard_screen.dart`,
  `seed.json` or `reference_vectors.json`, expect conflicts only at
  the append points listed above; Phase 6 additions are
  self-contained blocks marked `// Phase 6` / `# Phase 6` or
  appended at map/list ends.
- **Generated files:** `clause_links.py`, `clause_links.dart` and
  `codes_seed.json` are generated from `seed.json` — regenerate
  rather than merge by hand if they conflict.
- **Engine contract:** new calculators follow the Phase 1 result
  contract; Dart `values` encode booleans as 1/0 and omit null
  optionals (Python keeps `None`) — parity vectors assert only
  present keys.
- **Licensed-table gate unchanged:** Phase 6 typical values are
  flagged in TABLE_VERIFICATION §2.20–2.25 (rows 32–38); release
  stays preliminary until Mohamed's sign-off.
- **Phase 7 proposal:** Site & Testing (see PHASE6_REPORT.md).
