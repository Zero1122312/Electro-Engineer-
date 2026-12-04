# Phase 9 Report — Drawing Studio

**Delivered:** 2026-12-04 · Engine 1.7.0 → **1.8.0** · API 0.8.0 → **0.9.0**
**Tests:** Python **373 passed** (351 + 11 drawing + 5 vectors + 6 API) ·
Dart **136 passed** (125 + 11 drawing) · `flutter analyze` **0 errors**
(113 pre-existing info-level deprecations, none in Phase 9 files).

Phase 9 delivers blueprint module 9 (Drawing Studio): a 2D floor-plan
model with an editor, auto-layout assist, Manhattan cable routing
feeding the Phase 8 BOQ, full plan validation reusing the Phase 3/4/6
engines, and SVG/DXF/PDF plan export.

## 1. Engine (`calculation_engine/drawing.py` + Dart mirror)

**Plan model** (JSON dict, identical both engines): rooms
(rectangle or polygon with shoelace area + ray-cast containment,
ceiling/workplane heights, use type → EN 12464-1 target lux/U0, wall
margin, door/window openings), panels (position, mounting height,
Ik, phases), circuits (panel, breaker In/curve, phases, pf, optional
cable/PE size), devices (luminaire, detector, sounder, socket,
switch, camera — position, room, circuit, optional load/height).

**`drawing_suggest_layout`** — luminaire grid from the Phase 3 layout
assistant (lux/U0-verified) + detector grid from the Phase 6 EN 54-14
bands, offset to plan coordinates and snapped to 0.25 m (round half
up). Vector AS: office 6×4 m → 8 panels (4×2), Eavg 663.07 lx,
U0 0.819, 2 smoke detectors.

**`drawing_route`** — Manhattan chain per circuit (devices ordered by
Manhattan distance from the panel, ties by id); horizontal legs at
the route height (default ceiling − 0.3 m) in trunking, per-device
drops + one panel riser in conduit; bends = two-axis legs + drops +
panel exit; junction boxes = bends. Emits Phase 8 takeoff items
(TRUNK-50, CONDUIT-20/25/32 by device-count class, JBOX, SKT-13A,
SW-1G, CAB items for sized circuits). Vector AT (hand-computed):
C1 6.9 m + C2 9.3 m = 16.2 m, 5 bends.

**`drawing_validate`** — containment + assignment; luminaire spacing
warning < 0.5 m; detector area/spacing/wall-distance vs Phase 6
bands + worst-point coverage on a 0.5 m grid (radius = spacing/√2);
circuit Ib vs In (error > In, warning > 80 % In; socket 200 W
default); full Phase 4 `design_panel` checks per panel with routed
lengths + panel Ik (default 6 kA); lux recomputation per room via
the Phase 3 point grid. Vector AU passes clean (28.35 m routed,
coverage worst point 2.121 m, Ib 1.396 A); vector AV fails with
detector_area + detector_coverage + circuit_overload +
panel_check_failed (Ib 15.46 A > 10 A).

**`drawing_export` / `plan_to_svg` / `plan_to_dxf`** — SVG (rooms,
symbols, circuit labels, legend, AR/EN title block) and minimal
ASCII DXF R12 subset (LINE/CIRCLE/TEXT, metres, layers A-ROOM,
E-LIGHT, E-FIRE, E-POWER, E-ELV, E-CIRCUIT, E-TEXT). Vector AW:
28 entities on 7 layers for the sample plan.

**Phase 8 integration:** new seed rates (CONDUIT-20/25/32, TRUNK-50,
JBOX, SKT-13A, SW-1G); `quantity_takeoff` consumes `drawing_route`
results — routed lengths replace panel length estimates for circuits
with matching names, accessories are taken off from the plan;
`cable_schedule` lists routed circuits with Manhattan lengths and a
route note. Verified by dedicated tests on both engines (99 m panel
estimate → 6.9 m routed for the matched circuit; unmatched circuit
keeps its panel length).

## 2. Flutter UI

- **Dashboard:** `mod_drawing` activated (Phase 9 badge), drawing
  calculator ids map to the drawing illustration.
- **Drawing home:** saved plans list, new-plan + sample-plan entry.
- **Editor:** pan/zoom canvas (`InteractiveViewer` + `CustomPainter`,
  0.5 m grid, room polygons, openings, panel squares, kind-coloured
  device glyphs with circuit labels); palette placement (tap),
  drag-to-move with 0.25 m snap and room re-assignment; add
  room/panel/circuit dialogs; circuit-assignment panel for the
  selected device; auto-layout dialog (room + luminaire + detector
  type); validation badges + issue list + full `ResultView`; routed
  segment overlay (Manhattan elbows per circuit); lux heatmap
  overlay (Phase 3 grid per room); save route + validation results
  into a project (feeds the BOQ); PDF (A4/A3) + DXF/SVG export.
- **Plan PDF:** landscape plan drawing composed from positioned
  widgets (Arabic-safe), legend, title block (plan/rooms/panels/
  circuits/devices/routed total/validation counts), optional heatmap
  and a validation-issues page.
- **Persistence:** `drawing_plans_v1` SharedPreferences repository +
  Riverpod notifier (Phase 7 pattern), with a sample office plan.
- AR/EN strings throughout (`drawing_*`, `val_*`, `warn_drawing_*`).

## 3. Backend

`/drawing/suggest-layout`, `/drawing/route`, `/drawing/validate`,
`/drawing/export`, `/drawing/export/svg`, `/drawing/export/dxf`
(file downloads), plus the four calculator ids on
`/calculations/run`. API version 0.9.0. 6 API tests.

## 4. Docs

`docs/ENGINEERING_RULES.md` §12, `docs/TABLE_VERIFICATION.md` §2.33
+ sign-off row 54, `docs/DEVELOPMENT_ROADMAP.md` §16, backend README
endpoint table, root README phase line. Reference vectors AS–AW
(45 cases total).

## 5. Limitations (documented in-app)

- Routing is a Manhattan estimate: no obstacle/door avoidance, no
  shared-trunking optimisation across circuits, chain order is a
  distance heuristic (not a Steiner/tree optimisation).
- Lux validation uses the majority luminaire type per room when
  types are mixed (warned); polygon rooms use their bounding box
  for the lux grid.
- DXF symbols are circle + text tags, not CAD blocks; the PDF plan
  draws polygon rooms by bounding box with vertex-accurate SVG/DXF.
- Guidance values (coverage radius derivation, 200 W socket load,
  route height, conduit classes, default Ik 6 kA) are pending
  Mohamed's sign-off (row 54). Plans are design-assist layouts, not
  issued-for-construction drawings (`warn_drawing_assist`).
- Runtime verification remains Mohamed's phone test (no emulator
  in this environment, as before).

## 6. Phase 10 proposal — AI Engineer

A natural-language design assistant over the existing engine + Codes
Library (blueprint module 7): the user describes a space or load in
Arabic/English ("مكتب 6×4 عايز إضاءة ولوحة"), the assistant proposes
a design by *calling the existing calculators* (lighting layout →
panel design → cable sizing → BOQ, and now a Drawing Studio plan),
every number traceable to an engine result and cited to library
clauses; guided Q&A over saved projects ("ليه الكابل ده 4 مم؟")
answered from stored steps/references; plan-aware suggestions
("زوّد كاشف في الركن ده") validated by `drawing_validate`. No
free-form engineering numbers outside the engine; all proposals
land as editable calculator inputs/results the user can inspect.
Backend: `/ai/*` orchestration endpoints reusing `/calculations/run`;
app: chat surface already stubbed on the dashboard (`mod_ai`).
