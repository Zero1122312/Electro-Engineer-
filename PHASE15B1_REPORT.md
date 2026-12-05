# Phase 15B1 Report — Parametric 3D Library (core + 5 models)

Date: 2026-12-05 · App **1.3.0+6** · Engine **1.14.0** · API **0.15.0**

Phase 15B1 delivers the first sub-phase of the parametric 3D library
(plan: `PHASE15B_3D_LIBRARY_PLAN.md` §8.1): a code-drawn model
engine whose 2D footprint and 3D mesh are generated from the same
metre parameters, five placeable models in the CAD Drawing Studio,
and realistic-3D rendering at true dimensions. Furniture is
visual-only in v1 and never changes a lux calculation.

## What was built

### Engine (Python + Dart mirror)

- `calculation_engine/models3d.py` (mirrored in
  `mobile/lib/core/calc/models3d.dart`): 12-colour palette,
  parameter schemas (float/int/enum with ranges, steps, AR/EN
  labels), `resolve_params` with field-named rejection
  (`params.width_m`, …), enum presets (panel ways 12/18/24/36 →
  W×H; AC hp 1.5/2.25/3 → width + load 1200/1800/2400 W),
  primitive builders (box/cylinder/prism; local origin at the
  footprint centre, front +y, z from the model base), mesh face
  generation, world geometry (footprint, bbox, shoelace area,
  Σ primitive volumes, z base/top, optional world mesh).
- Calculators `model3d_geometry` and `model3d_catalog`
  (registered in the backend dispatch + schemas; new endpoints
  `POST /drawing/models3d/geometry` and
  `POST /drawing/models3d/catalog`; API 0.15.0).
- Dart catalog seed generated from Python
  (`calculation_engine/export_models3d_dart.py` →
  `mobile/lib/core/drawing/model3d_seed.dart`), parity-gated by
  `test_dart_seed_parity`.

### Five models (editable defaults, metres)

| Model | Category | Default W×D×H | Notes |
|---|---|---|---|
| `desk` | furniture | 1.20×0.60×0.75 | drawers 0–3 (int param) |
| `office_chair` | furniture | 0.65×0.65×1.05 | octagon footprint, seat_h param |
| `bed_double` | furniture | 1.60×2.00×1.00 | bbox height = headboard |
| `panel_surface` | equipment | 0.60×0.20×1.00 | ways preset, mount 0.80 m, BOQ `ELEC-PANEL-SURF` |
| `ac_indoor` | equipment | 0.90×0.22×0.30 | hp preset + load_w, mount 2.40 m, BOQ `HVAC-AC-IN` |

### Plan schema (forward-compatible)

- `placed_objects` JSON on the plan; `schema_version: 2` written
  when objects exist (or the input was v2). Old plans without
  `placed_objects` load with `[]`.
- Params persist as overrides only (defaults are not baked in);
  rotation normalised to [0, 360); `points` (≥2) validated for
  future tray runs; `panel_id`/`circuit_id` links validated.
- Unknown models and non-parametric sources (`source: gltf`
  reserved) are preserved verbatim (`raw`), rendered as dashed
  bbox placeholders, and remain movable/rotatable/duplicable.
- New default layers `furniture` (#8D6E63) and `equipment`
  (#455A64) with layer-object counts; custom layer lists gain
  them once, appended.
- `drawing_export` reports `placed_object_count`,
  `furniture_count`, `equipment_count`.

### Drawing Studio

- «مكتبة 3D» ribbon button opens the model catalog sheet
  (category chips أثاث/معدات, search, footprint previews at true
  aspect, default dimensions, BOQ badges).
- `placeModel` tool: snapped ghost preview, tap to place,
  **R** rotates the ghost 0/90/180/270; wall models mount at
  their default height (wall snap arrives in 15B2).
- Footprints painted with material fill, layer-colour outline,
  CAD detail lines and localized labels; hit-testing, selection
  handles, move/rotate/scale (edits real W/D/H overrides,
  clamped)/mirror/duplicate/delete, object-tree tiles, undo/redo.
- Inspector: label, X/Y, rotation (+ 0/90/180/270 chips), mount
  height for wall models, ranged W/D/H + model params (invalid
  input shows the allowed range and does not commit), enum
  dropdowns that clear preset dimension overrides, material
  palette dropdowns, panel/circuit link dropdowns, read-only
  footprint area + bbox, and the layout-only caveat.

### Realistic 3D

- Placed models render as depth-sorted mesh quads merged with
  the room faces: backface-culled against the orbit view
  direction, Lambert-style shading (face lux = floor-grid mean ×
  factor; 1.0 for top faces, else max(0.25, n·L) toward the
  ceiling centre), section cut drops faces entirely above
  1.2 m. False-colour mode is unchanged in 15B1.
- Mesh cache (cap 64) keyed by model + resolved params.

### Photometrics caveat (all placements)

«الأثاث والمعدات للعرض والتخطيط فقط — لا تحجب الضوء في الحساب» /
"Furniture and equipment are for layout only — they do not
obstruct light in the calculation" appears in: the live
lighting strip (when the active room contains placed objects),
the 3D view footer, the plan PDF footnote, the
`drawing_validate_plan` warning issue `model3d_layout_only`,
and both model calculators' assumptions. No calculation formula
or sign-off status changed.

## Reference vectors CA–CF

CA–CD are JSON vectors in `reference_vectors.json` (78 cases,
engine 1.14.0), run by `test_reference_vectors.py` and mirrored
in Dart:

| Vector | Case | Expected |
|---|---|---|
| CA | desk defaults | area 0.72 m², bbox 1.20×0.60×0.75, volume 0.0612 m³, 18 faces, 3 primitives |
| CB | desk rot 90° at (2,2) | bbox 0.60×1.20, corners (1.7,1.4)–(2.3,2.6) |
| CC | desk rot 45° | bbox 1.2727922061357855 m both axes |
| CD | desk W 1.60 + drawers 2 | area 0.96 m², volume 0.138 m³, 24 faces (+6 vs CA) |
| CE | width 3.00 | ValidationError naming `params.width_m` |
| CF | schema round-trip | old plan → `[]`; new plan byte-stable; unknown model preserved |

CE and CF are asserted in `tests/test_models3d.py` and
`mobile/test/models3d_test.dart` rather than as JSON vectors,
because the vector harness only compares successful numeric
results.

## Tests

- Python: **566 passed** (527 → 566; +39: 34 in
  `test_models3d.py`, 4 vectors CA–CD, 1 API test); engine +
  knowledge-core line coverage **89%**.
- Dart: **385 passed** (349 → 385; +36: 23 in
  `models3d_test.dart`, 10 in `model_catalog_widget_test.dart`,
  3 screenshot scenes in `phase15b1_screenshots_test.dart`);
  line coverage **65.8%**.
- `flutter analyze`: **0 errors, 0 warnings** (134 pre-existing
  info-level lints).
- Zoom regression suite green with placed objects present
  (transform math untouched).
- Screenshots: `your_files/3d-library-15b1-preview/`
  (01 Drawing Studio with placed models + inspector, 02 catalog
  sheet, 03 realistic 3D) — widget-test renders from
  `phase15b1_screenshots_test.dart` (`--dart-define=SHOT_DIR=…`).

## Deviations from the plan

- CA desk volume: side panels are modelled at height
  H − top thickness (0.70 m → 0.0126 m³ each), so CA volume is
  0.0612 m³; the plan's rough "2×0.0216" figure was superseded
  by the built geometry and locked in the vector.
- CE/CF live in unit tests, not JSON vectors (harness limit,
  above).
- Pulled forward from 15B2 where the 15B1 plumbing made them
  nearly free: catalog search + category chips, copy/mirror/
  duplicate/scale on placed objects, and section clipping of
  object faces above 1.2 m (whole-face drop; partial clipping
  stays 15B2).
- Canvas text now specifies Roboto with NotoSansArabic fallback
  so Arabic model labels render in the CAD canvas and 3D view
  on every platform.

## Known limits (15B2/15B3 work)

- No collision detection, wall/flush snap, or outside-room
  warnings yet — objects place at the snapped tap anywhere.
- No false-colour silhouettes, PDF/SVG footprints, or DXF
  BLOCK/INSERT yet (PDF carries only the caveat footnote;
  export counts the objects).
- No BOQ takeoff links yet (panel/AC links are stored and
  validated; counting lands in 15B3 with sign-off row 62).
- 3D depth sorting is per-face centroid (painter's algorithm);
  at rare orbit angles a large wall quad can paint over an
  object face. Section cut drops whole faces above 1.2 m
  instead of clipping them geometrically.
- The 3D view still requires luminaires in the room
  (pre-existing behaviour).
- Catalog dimensions/presets are editable starting points
  pending Mohamed's approval (sign-off row 62 in 15B3).

## Open questions for Mohamed (plan §9, defaults chosen)

2. Panel ways presets 12/18/24/36 W×H table — match site
   panels, or adjust?
3. AC 1.5/2.25/3 HP loads 1200/1800/2400 W — confirm?
4. Generator/transformer kVA→dimension bands (15B2) — confirm
   or give manufacturer dims.
5. L-shaped sofa `corner` param in 15B2? Default: straight only.
6. Furniture in client PDF default ON with toggle, or OFF?
7. Chair-under-desk `overlap` advisory acceptable, or per-pair
   «تجاهل» ignore list in 15B2?
8. Extra models (bookshelf, meeting table, prayer mat,
   partition 1.2 m) — include `partition` in 15B2?

## Next: 15B2

Full catalog incl. kitchen/bathroom + cable-tray runs,
collisions (vectors CG–CK) with ghost tint/inspector warnings,
wall snap, false-colour silhouettes, PDF/SVG footprints with
export toggle, luminaire/socket 3D bodies.
