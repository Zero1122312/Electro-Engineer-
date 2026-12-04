# Phase 8 Notes — BOQ & Reports (for the push/merge agent)

Delivered 2026-12-04. Engine 1.6.0 → **1.7.0** (sync points:
`calculation_engine/result.py`, `reference_vectors.json`,
`mobile/lib/core/calc/calc_result.dart`,
`mobile/lib/features/power/power_pdf.dart` `engineVersionNote`, and
version assertions across `tests/*.py` + `mobile/test/*.dart` —
all swept). API version 0.7.0 → 0.8.0.

## Files added
- `calculation_engine/boq.py` — takeoff, pricing, cable schedule,
  report pack, CSV/XLSX/text exports, seed rates.
- `mobile/lib/core/calc/boq.dart` — Dart mirror (parity vectors
  AP/AQ/AR; money rounded 2 dp/line in both engines).
- `mobile/lib/features/boq/boq_home_screen.dart`,
  `boq_screens.dart` (BOQ editor, cable schedule, pack builder),
  `boq_pdf.dart` (BOQ PDF + combined report-pack PDF).
- `backend/app/routers/boq.py` (`/boq/*`, incl. XLSX download).
- `tests/test_boq.py`, `tests/test_boq_api.py`,
  `mobile/test/boq_test.dart`.

## Files edited (additive)
- `calculation_engine/__init__.py`, `reference_vectors.json`
  (AP/AQ/AR appended, 40 cases), `tests/test_reference_vectors.py`
  (3 dispatch mappings).
- `backend/app/schemas.py` (`BoqRequest`, calculator pattern),
  `backend/app/routers/calculations.py` (4 dispatch entries),
  `backend/app/main.py` (router + version).
- `mobile/lib/core/calc/panel_design.dart` — `CircuitOutcome`
  gained `lengthM` (default 0) + `length_m`/`pe_size_mm2` in JSON.
  **Merge note:** if the visuals workstream touched
  `panel_design.dart`, keep both; the BOQ takeoff depends on
  `length_m` being present in saved panel results.
- `mobile/lib/core/calc/calc_result.dart` — 4 BOQ warning texts.
- `mobile/lib/core/l10n/app_strings.dart` — `boq_*`, `phase8_badge`,
  `val_*` (BOQ) and 4 `warn_boq*`/`warn_rates_estimate` keys, AR+EN.
- `mobile/lib/features/dashboard/dashboard_screen.dart` — `mod_boq`
  active, `BoqHomeScreen` route, phase-8 badge branch (nested
  ternary gained one level — paren count adjusted), BOQ calculator
  ids → `"boq"` illustration kind.
- `mobile/lib/features/calculators/widgets/result_view.dart` — BOQ
  value labels.
- Docs: `docs/DEVELOPMENT_ROADMAP.md` §14,
  `docs/TABLE_VERIFICATION.md` §2.32 + sign-off row 53,
  `backend/README.md` BOQ endpoints, root `README.md` Phase 8 line.

## Key decisions
- Takeoff reads stored result dicts (`calculator` + `values` +
  `details`); Python and Dart map their own calculator ids to the
  same item codes. Cable cores: 3 single-phase, 5 three-phase.
- Seed rates: fixed equipment table + generated cable/breaker
  patterns; flagged as budget estimates everywhere (warning key,
  UI note, PDF footer). Missing rate → 0 EGP + warning.
- XLSX: stdlib zip writer in Python (no openpyxl dependency);
  Dart exports CSV (clipboard) + PDF. Backend serves both files.
- Report pack: engine returns a manifest (TOC + summary); the app
  renders the actual multi-section PDF reusing saved results.
- Old saved panel results (pre-Phase-8) have no `length_m` → cable
  qty 0 until the panel is re-run. Documented limitation.

## Tests at handoff
- Python `pytest tests/ -q`: **351 passed**.
- Dart `flutter test`: **125 passed**; `flutter analyze`: 0 errors
  (113 info-level deprecations, none in Phase 8 files).
- Not run: `flutter build` (per task), GitHub push (push agent).

## Phase 9 proposal
Drawing Studio — 2D floor-plan editor (lighting/detector/panel
placement) feeding Phase 8 takeoff with accessories and routed
cable lengths; plan PDF export. See `PHASE8_REPORT.md`.
