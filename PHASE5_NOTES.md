# Phase 5 notes for the build/CI agent

Phase 5 (Power Distribution Depth) was built additively in parallel
with the Phase 3–4 push/CI work. **Nothing was pushed to GitHub.**
When you push, include the Phase 5 files below (same tree). CI's
Python job runs `pytest tests -q` — now **242 tests**, all passing
locally with FastAPI installed.

## Engine version bump (important)

`ENGINE_VERSION` 1.2.0 → **1.3.0** (new calculators). Updated in:
`calculation_engine/result.py`, `mobile/lib/core/calc/calc_result.dart`
(`engineVersion`), `calculation_engine/reference_vectors.json`, and
the tests that hard-coded "1.2.0" (`tests/test_validation.py`,
`tests/test_lighting_design.py`, `tests/test_backend_api.py`,
`tests/test_panels_api.py`). Keep all in sync in future bumps.
`mobile/lib/features/power/power_pdf.dart` carries an
`engineVersionNote` constant ("1.3.0") for the SLD sheet footer —
update it with the next bump.

## New files

- `calculation_engine/power.py` — `size_transformer`,
  `size_generator`, `size_ups`, `pf_correction`,
  `earthing_resistance`, `generate_sld`, `select_incoming_device`
  (exported from `calculation_engine/__init__.py`).
- `tests/test_power.py`, `tests/test_power_api.py`.
- `backend/app/routers/power.py` (`/power/transformer|generator|ups|
  pf-correction|earthing|sld|incoming-device`).
- `mobile/lib/core/calc/power_design.dart` — Dart mirror (incl. SLD
  layout + `selectIncomingDevice`).
- `mobile/lib/features/power/` — `power_home_screen.dart`,
  `power_screens.dart` (5 calculator screens), `sld_screen.dart`,
  `sld_painter.dart` (CustomPainter, no new deps), `power_pdf.dart`
  (A4 landscape SLD sheet).
- `mobile/test/power_design_test.dart` (10 tests, vectors S–X).
- `PHASE5_REPORT.md`, this file.

## Shared-file edits (merge awareness)

- `calculation_engine/panels.py`: incoming-device selection now uses
  `power.select_incoming_device` (MCCB/ACB frames > 630 A); result
  gains `incoming_device_type` / `incoming_icu_ka` /
  `incoming_icu_ok`; `incoming_ok` now also fails on Icu < Ik. Dart
  mirror updated identically (`incoming_icu_ka` value +
  `incoming_device_type` in details; warnings `warn_icu` /
  `warn_extended_frame`).
- `knowledge_core/seed.json`: dataset `phase5-seed-1`; +3 clauses
  (5-54:542, eg-code:earthing, eg-code:power-supply); Phase 5
  calculator_ids added to 7 existing clauses. Regenerated
  `mobile/assets/data/codes_seed.json` and
  `mobile/lib/core/calc/clause_links.dart` — re-run the export
  scripts after any future seed edit. `tests/test_backend_api.py`
  health assertion updated to the new dataset version.
- `calculation_engine/reference_vectors.json`: +6 cases (S–X),
  engine_version 1.3.0. `tests/test_reference_vectors.py`: +6
  calculator mappings.
- `backend/app/main.py`: power router registered, API version 0.5.0.
  `backend/app/schemas.py`: `PowerRequest`; `CalculationRequest`
  pattern extended. `backend/app/routers/calculations.py`: +6
  dispatch entries. `backend/README.md`: power endpoints documented.
- `mobile/lib/core/calc/calc_result.dart`: version bump + 18 Phase 5
  warning texts. `mobile/lib/core/l10n/app_strings.dart`: appended
  Phase 5 keys (ar+en) at both map ends.
  `mobile/lib/features/calculators/widgets/result_view.dart`: +39
  value-meta entries. `dashboard_screen.dart`: `mod_power` now opens
  `PowerHomeScreen` (load schedule moved inside the hub) + Phase 5
  badge.
- `docs/DEVELOPMENT_ROADMAP.md`: §11 Phase 5 status.
  `docs/TABLE_VERIFICATION.md`: §2.14–2.19 + sign-off rows 25–31.

## Verification (local)

- `pytest tests -q` — **242 passed**.
- `flutter test` — **57/57 passed** (47 previous + 10 Phase 5;
  Python↔Dart parity on vectors S–X).
- `flutter analyze --no-fatal-infos --no-fatal-warnings` — **0
  errors, 0 warnings** in Phase 5 code (info-level SDK deprecation
  notices only, same class as pre-existing). No `flutter build` was
  run (build agents own that).

## Known integration points for later phases

- `earthing_resistance` output (`r_rods_ohm`) is the value to feed
  into Phase 4 panels (`panel.earth_electrode_ohm`) instead of the
  20 Ω TT default.
- `generate_sld` accepts Phase 4 circuit result dicts directly
  (`values["circuits"]`); the app builds SLDs from saved panels via
  `SavedPanel.calculate()`.
- Phase 6 (Fire & ELV or Site & Testing) can reuse
  `size_ups`/`size_generator` for ELV/fire-alarm backup sizing and
  `earthing_resistance` + Phase 4 Zs limits for test records.
- The Dart `groupingFactor` divergence noted in PHASE4_NOTES is
  still untouched (parity vectors use grouped=1).
