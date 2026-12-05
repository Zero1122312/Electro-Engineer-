# Phase 15B2 Report — Parametric 3D Library Completion (25 models)

Date: 2026-12-05 · App **1.4.0+7** · Engine **1.15.0** · API **0.16.0**
Plan: `PHASE15B_3D_LIBRARY_PLAN.md` §8.2 + Mohamed's kitchen/bathroom
addition («ضيف مطبخ وحمام كمان»). Phase 15C (engineering reliability)
landed in parallel the same day (app 1.3.1+7, same engine/API bump);
this phase increments the app version from there. No engineering
calculation values changed: Elsewedy stays the default cable
reference and placed objects remain layout-only — they never change
lux, routing or protection results.

## What was built

### Catalog: 5 → 25 models

20 new parametric models, each with AR/EN parameter schemas
(float/int/enum with ranges/steps), primitive builders (≤24
primitives), 2D footprint + 3D mesh from the same metre parameters,
and Python↔Dart parity:

| Category | Models (key parameters) |
|---|---|
| Furniture (8) | desk, office chair, dining chair, cabinet (doors 2–4), single bed, double bed, sofa (seats 2–4, seat height), dining table |
| Equipment (6) | surface panel, recessed panel (ways presets, `ELEC-PANEL-REC`), AC indoor unit, generator (kVA bands ≤50/150/300/500 → 1.8×0.9×1.2 … 3.4×1.4×1.8 m, `GEN-<kVA>`), transformer (kVA bands ≤250/630/1250/2000, `TR-<kVA>`), cable tray run (width 100–600 mm, perforated/ladder, `TRAY-<mm>`) |
| Kitchen (5) | counter (sink inset + faucet, hob + 4 burners, door lines per 0.60 m module), wall cabinet (base z 1.50 m), fridge (`load_w` 100–250, default 150 W, `ELEC-APP-FRIDGE`), stove (4/5 burners), washing machine (`load_w` 400–700, default 500 W, `ELEC-APP-WASHER`) |
| Bathroom (6) | basin (vanity 0/1), WC (tank + tapered bowl + seat), bathtub (side 0/1), shower (glass 0/1), water heater (radius 0.18–0.28 m, `load_w` 1500/2000, base z 1.60 m, `ELEC-HEATER-<W>`), mirror cabinet (base z 1.20 m) |

Dynamic BOQ codes are resolved from parameters
(`resolved_boq_code` / `resolvedBoqCode`) and shown in geometry
results, the inspector, and PDF/SVG labels. Fixtures sit on the
furniture layer; fridge, washing machine and water heater on the
equipment layer.

### Cable-tray runs

Run models persist `points` instead of x/y. The engine buffers the
polyline (miter joins, square caps; buffered area = length × width
exactly on the L-run vector), builds per-segment boxes (ladder type
adds rails + rungs every 0.30 m), and validates runs (≥2 points, no
zero-length segments; non-run models reject points). In Drawing
Studio, trays place tap-tap with a live length chip, Finish/Cancel
overlay, and a footprint ghost; moving/mirroring/duplicating/
rotating a run transforms its points. Labels and selection handles
use the footprint centroid/bbox centre, not the plan origin.

### Placement UX (plan §5.3)

- **Wall snap**: wall models snap their back face to the nearest
  wall within 0.30 m and auto-rotate to face into the room
  (radius-aware for the water heater).
- **Flush snap**: a floor-model footprint edge parallel to a wall
  within 0.10 m slides flush against it (rotation unchanged).
- **Ghost tint**: the placement ghost is green when clean, amber
  on warnings, red on hard collisions, computed live from the
  collision engine.
- Catalog gains Kitchen / Bathroom / Electrical-points categories;
  the points entries place real luminaire/socket/switch devices
  (socket 0.30 m, switch 1.20 m mounting defaults).

### Collision checker (`model3d_collisions`)

Seven finding kinds, computed identically in Python and Dart and
exposed at `POST /drawing/models3d/collisions`: `overlap`
(clipped area > 0.01 m² + z-overlap, hard), `wall_clearance`
(0 < gap ≤ 0.05 m), `outside_room` (vertices + edge midpoints +
crossings; L-shaped rooms supported), `door_swing` (sector from
plan openings, gated by the 2.10 m door leaf), `wall_mount_off`
(back-face distance > 0.05 m), `ceiling_exceed` (hard),
`tray_wall_cross`. Findings merge into plan validation as
`model3d_<kind>` warnings — advisory only, never blocking save or
export. The editor shows a status chip (clean / warning / error
counts); the inspector lists findings for the selected object with
metrics, and tapping one selects the other object.

### Room templates and mounting presets

Kitchen template (3.6×3.0 m, 300 lx) added; Bathroom corrected to
2.4×1.8 m at 200 lx (EN 12464-1 task values, matching the existing
template style: office 500, classroom 300, shop 300, corridor 100,
warehouse 200). Socket mounting-height presets (general 0.30 m,
kitchen 1.10 m, bathroom 1.20 m) with inspector chips; the height
feeds the 3D wall plates.

### 3D completion

Luminaires render ceiling bodies at true size (panel, downlight,
batten, high-bay, spot, bulkhead/emergency/flood/street) flush to
the ceiling in both modes; sockets/switches render 0.08 m wall
plates at their mounting height (snapped flush to the nearest
wall). False-colour mode shows placed objects and plates as neutral
grey silhouettes with a show/hide toggle (default ON). Realistic
mode keeps Lambert shading and the layout-only caveat.

### Exports

Plan PDF and SVG draw placed-object footprints (light fill,
outline, detail lines) with labels at the footprint centroid;
equipment labels carry the resolved BOQ code. PDF export asks
whether to include furniture (default ON) when objects exist.

### Loads (display only)

AC, fridge, washing machine and water heater expose `load_w` in
the inspector with a manual circuit link and a note that linking
is for future load-schedule work — no circuits are created or
changed automatically.

## Reference vectors CG–CT

Vectors grew 78 → 90 cases at engine 1.15.0: CG overlap 0.18 m²,
CH touching → 0 findings, CI clearance 0.03 m, CJ ceiling exceed
0.10 m, CK chair-under-desk 0.225 m², CL tray L-run (7.8 m,
2.34 m², corner correction exactly 0), CO fridge, CP WC,
CQ kitchen counter (210 faces), CR water heater, CS generator
400 kVA, CT recessed panel 36 ways. CM/CN stay reserved for 15B3.

## Tests

- Python: **793 passed** (566 at 15B1 → 793 with 15B2 + parallel
  15C; `test_models3d.py` alone carries 149 tests).
- Dart: **557 passed** (385 at 15B1; +23 placement tests in
  `phase15b2_placement_test.dart`, +29 template/3D tests, +4
  screenshot scenes, parity vectors now 102 core cases).
- `flutter analyze`: **0 errors, 0 warnings** (141 pre-existing
  info lints).
- Zoom regression suite green; the zoom transform contract
  (`cadScaleOf`, `Alignment.topLeft`, gesture state in State) was
  not touched.
- Screenshots: `your_files/desktop-preview-15b2/`
  (01 kitchen plan, 02 kitchen 3D, 03 bathroom 3D, 04 catalog) —
  widget-test renders at desktop size from
  `phase15b2_screenshots_test.dart` (`--dart-define=SHOT_DIR=…`),
  the same method as the 15B1 pack; a native Linux desktop run
  was not used for these captures.

## Deviations from the plan

- Collision severities follow the task text (`overlap` and
  `ceiling_exceed` are hard); plan §3.5's "high" bathroom
  door-swing severity and the fridge door-swing test were not
  implemented (not in the §5.4 kind list).
- Door-swing checks are gated by the 2.10 m door-leaf height, so
  wall cabinets above a door do not flag.
- Tray runs skip `outside_room` (a run may legitimately cross
  rooms); wall distances measure to the wall segment line.
- Sofa back and washing-machine door are boxes (the primitive set
  has no sloped/circular face primitive for them).
- Socket/switch 3D plates snap flush to the nearest room wall —
  a documented simplification until devices carry a wall id.
- Luminaire emitting undersides are backface-culled from the
  above-orbit camera; the section view drops bodies via the
  whole-face-above-1.2 m rule (partial clipping stays future work).
- The app build number stays +7 (1.3.1+7 → 1.4.0+7): the version
  name increments past the parallel 15C release.

## Known limits (15B3 work)

- No DXF BLOCK/INSERT export or BOQ takeoff counting yet
  (15B3, with sign-off row 62); BOQ codes are resolved and
  displayed but not yet counted into the BOQ.
- No per-pair collision ignore list yet (chair-under-desk flags
  as an advisory overlap).
- Catalog dimensions/bands are editable starting points pending
  Mohamed's approval (generator/transformer bands especially).
- 3D depth sorting remains per-face centroid (painter's
  algorithm); section cut drops whole faces above 1.2 m.
- The 3D view still requires luminaires in the room
  (pre-existing behaviour).

## Open questions for Mohamed

1. Generator/transformer kVA→dimension bands — confirm, or give
   manufacturer dimensions?
2. Chair-under-desk advisory overlap acceptable, or add a
   per-pair «تجاهل» ignore list in 15B3?
3. Furniture in client PDF defaults ON with a prompt — keep, or
   default OFF?
4. Fridge default load 150 W / washer 500 W — match the units
   you meet on site?

## Next: 15B3

DXF BLOCK/INSERT + BOQ takeoff links + sign-off row 62, after
Mohamed's phone test of the 25-model catalog, snap, tray runs and
collision warnings.
