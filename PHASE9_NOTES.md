# Phase 9 Notes — Drawing Studio (for the push/merge agent)

Delivered 2026-12-04. Engine 1.7.0 → **1.8.0** (sync points:
`calculation_engine/result.py`, `reference_vectors.json`,
`mobile/lib/core/calc/calc_result.dart`,
`mobile/lib/features/power/power_pdf.dart` `engineVersionNote`, and
version assertions across `tests/*.py` + `mobile/test/*.dart` —
all swept). API version 0.8.0 → 0.9.0.

## Files added
- `calculation_engine/drawing.py` — plan model, suggest/route/
  validate/export calculators, SVG + DXF writers.
- `mobile/lib/core/calc/drawing.dart` — Dart mirror (plan models,
  parity vectors AS–AW; structured payloads in `details`).
- `mobile/lib/core/drawing/plan_repository.dart` — SharedPrefs
  repository (`drawing_plans_v1`) + Riverpod notifier + sample plan.
- `mobile/lib/features/drawing/drawing_home_screen.dart`,
  `drawing_editor_screen.dart` (canvas editor + painter),
  `drawing_pdf.dart` (A4/A3 plan PDF).
- `backend/app/routers/drawing.py` (`/drawing/*`, incl. SVG/DXF
  file downloads).
- `tests/test_drawing.py`, `tests/test_drawing_api.py`,
  `mobile/test/drawing_test.dart`.

## Files edited (additive)
- `calculation_engine/__init__.py`, `reference_vectors.json`
  (AS–AW appended, 45 cases), `tests/test_reference_vectors.py`
  (4 dispatch mappings).
- `calculation_engine/boq.py` — 7 accessory seed rates
  (CONDUIT-20/25/32, TRUNK-50, JBOX, SKT-13A, SW-1G);
  `quantity_takeoff` handles `drawing_route` (routed lengths
  replace panel estimates for matching circuit names via
  `_takeoff_panel(..., routed_circuit_names)`);
  `cable_schedule` lists routed circuits.
- `mobile/lib/core/calc/boq.dart` — same rates + takeoff/schedule
  drawing handling (mirror of the Python changes).
- `backend/app/schemas.py` (`DrawingRequest`, 4 ids in the
  calculator pattern), `backend/app/routers/calculations.py`
  (4 dispatch entries), `backend/app/main.py` (router + 0.9.0).
- `mobile/lib/core/calc/calc_result.dart` — 4 `warn_drawing_*`
  texts. `mobile/lib/core/l10n/app_strings.dart` — `drawing_*`,
  `phase9_badge`, `val_*` (drawing) and 4 warn keys, AR+EN.
  (One collision avoided: Phase 6 already owns `val_coverage_ok`;
  the drawing key is `val_coverage_rooms_ok`.)
- `mobile/lib/features/dashboard/dashboard_screen.dart` —
  `mod_drawing` active, `DrawingHomeScreen` route, phase-9 badge
  branch (nested ternary gained one level — paren count adjusted),
  drawing calculator ids → `"drawing"` illustration kind.
- `mobile/lib/features/calculators/widgets/result_view.dart` —
  drawing value labels.
- Docs: `docs/ENGINEERING_RULES.md` §12,
  `docs/TABLE_VERIFICATION.md` §2.33 + sign-off row 54,
  `docs/DEVELOPMENT_ROADMAP.md` §16, `backend/README.md` drawing
  endpoints, root `README.md` Phase 9 line.

## Key decisions
- Plan JSON is the single model on both engines; the Dart editor
  and the API exchange it verbatim (`FloorPlan.toJson/fromJson`).
- Routing chain order = Manhattan distance from panel, ties by
  device id (deterministic, hand-verifiable). Route height default
  = highest ceiling − 0.3 m; trunking = horizontal runs, conduit =
  drops + risers, junction boxes = bends.
- Validation reuses Phase 3 (`lighting_point_grid` /
  `calculatePointGrid`), Phase 4 (`design_panel` / `designPanel`
  with routed lengths + per-panel Ik, default 6 kA) and Phase 6
  detector bands (`_detector_band` imported in Python; band logic
  mirrored in Dart). Coverage radius = spacing/√2 on a 0.5 m grid.
- Circuit-name matching (trim + lowercase) is the join key between
  plan circuits and panel-design circuits for length replacement.
- DXF is a hand-written R12 subset (no dependency); SVG is a
  string template. Byte-level SVG/DXF parity is not required —
  vectors check counts/structure; both engines produce the same
  entity counts.
- Plans persist standalone (`drawing_plans_v1`); "Save to project"
  stores the route + validation CalcResults via the Phase 2 flow,
  which is how the BOQ consumes them.

## Tests at handoff
- Python `pytest tests/ -q`: **373 passed**.
- Dart `flutter test`: **136 passed**; `flutter analyze`: 0 errors
  (113 info-level deprecations, none in Phase 9 files).
- Not run: `flutter build` (per task), GitHub push (push agent).

## Phase 10 proposal
AI Engineer — natural-language design assistant over the engine +
Codes Library (proposals built only from calculator calls, cited
to clauses; plan-aware suggestions validated by
`drawing_validate`). See `PHASE9_REPORT.md` §6.
