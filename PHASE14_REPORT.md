# Phase 14 Report — Drawing Studio Pro (CAD + DIALux-style interface)

**Status:** delivered 2026-12-04. Engine 1.12.0 → **1.13.0**, API
0.13.0 → **0.14.0**, app 1.0.0+1 → **1.1.0+2**. Nothing pushed to
GitHub, no APK built — the final push/APK workstream folds this in
(**the final APK must wait for Phase 14 and include it**, per
Mohamed's instruction). Implemented from published conventions only
(DXF R12 ASCII subset, EN 12464-1, CIE 117, EN 15193) — no
DIALux/AutoCAD assets, code, or UI copied.

Mohamed's ask: «طور الرسم خلي الواجهة زي واجهة الكاد وdialux evo»
— he was dissatisfied with the Phase 9 drawing experience.

## 1. Engine: CAD plan model + six calculators

Plan JSON extended (backward compatible; old plans load unchanged,
defaults injected): `layers` (10 defaults: walls, openings,
lighting, fire, power, elv, dimensions, labels, circuits,
background — color/visibility/lock), `walls` (segment + thickness +
height + layer + optional room), `dimensions` (aligned/linear-x/
linear-y + offset), `labels` (text + rotation); devices/panels gain
`rotation_deg`/`scale`; rooms gain `wall_thickness_m`; openings
gain `hinge`/`swing_deg`.

New calculators (Python + exact Dart mirror, vectors BM–BZ):

- `drawing_snap_point` — object snap (endpoints > midpoints >
  centers, nearest within tolerance, 1e-9 tie-breaks) over grid
  snap; returns snapped point + snap type + target.
- `drawing_dimension_value` — aligned (Euclidean) / linear (|dx|,
  |dy|) values with 2-decimal text.
- `drawing_close_walls` — degree-2 single-cycle wall-loop closure →
  ordered polygon + shoelace area (drives the wall tool's
  auto-room).
- `drawing_room_walls` — wall segments from a room polygon.
- `drawing_layer_objects` — effective-layer object counting
  (layer filtering basis for UI + tests).
- `drawing_transform` — rotate / mirror / array placement math.

## 2. DXF upgrade (12-layer CAD map)

Layers: A-WALL, A-DOOR, A-WINDOW, A-ROOM, A-DIMS, A-LABEL, **E-LITE**
(renamed from E-LIGHT), E-FIRE, E-POWER, E-ELV, E-CIRCUIT, E-TEXT.
Export: walls as double face lines (explicit or room-derived),
door leaf + swing ARC (hinge/swing aware), window triple lines,
dimension extension/dimension/tick/value geometry, rotated labels,
rotated/scaled panels and devices. Parser gains ARC (8-segment
approximation) + TEXT rotation. Import reconstructs walls
(parallel-line pairing), door/window openings (nearest-edge attach
≤ 1.0 m), and dimensions (A-DIMS text↔line pairing) — round-trip
verified: the BY plan exports 36 entities and re-imports 4 closed
walls, one 6.00 m dimension, door south@1.0/0.9, window
north@2.0/1.2. SVG gains the same CAD geometry. The plan PDF now
draws walls/openings/dimensions/labels plus north arrow and scale
bar.

## 3. CAD workspace UI (Drawing Studio rebuilt)

- **Ribbon** (File/Draw/Place/Modify/View): undo/redo/export;
  wall, room, door, window, dimension, label; luminaire, detector,
  sounder, socket, switch, camera, panel, array; select, move,
  copy, rotate, mirror, delete; 3D, heatmap, isolux, grid step
  (0.1/0.25/0.5/1 m), snap toggle, print frame, zoom fit.
- **Left panel:** layers (color chip, visibility eye, lock, object
  count, active-layer tap) + object tree (rooms → devices, panels,
  walls, dimensions, labels).
- **Right panel:** properties inspector with live editing (device
  X/Y/rotation/scale/circuit/height/load; luminaire model + flux;
  detector type; panel name/Ik/phases; room name/use-type template/
  target lux/ceiling/wall thickness; wall thickness/height;
  dimension kind/value/offset; label text) + multi-select bulk ops.
- **Canvas:** transform-synced rulers (metre ticks), configurable
  grid + 1 m majors, engine snap with CAD markers (square endpoint,
  triangle midpoint, circle center, cross grid), selection handles
  (move/rotate/scale), drag-box multi-select, wall tap-tap with
  closed-loop → polygon room, room drag-rectangle, door/window
  tap-on-edge placement, dimension tap-tap with live value,
  undo/redo (50-step JSON stack), north arrow, scale bar, A4
  print-frame preview. Locked layers are non-interactive; hidden
  layers are not drawn.
- **DIALux-style lighting workflow:** room templates (Office 6×4,
  Classroom 8×6, Shop 10×6, Corridor 10×2, Warehouse 12×8,
  Bathroom 3×2) with EN 12464 targets; luminaire catalog sheet
  (13 seed + imported IES/LDT, illustration, lm/W, distribution,
  polar mini-preview); array placement with room-auto spacing;
  **live calculation strip** — Eavg/Emin/U0 (point grid), UGR
  (CIE 117, majority type), LENI (EN 15193 simplified; window area
  Σwidth×1.5, documented F_D=1 fallback) with pass/fail badges,
  300 ms debounced.
- **Status bar:** cursor coordinates (m), snap state + grid step,
  zoom %, active layer, object count, contextual command hints
  (AR/EN). Responsive: three-column ≥900 dp, overlays 600–900,
  bottom sheets <600. RTL/LTR, dark/light throughout (~140 new
  `cad_*` strings AR+EN).

## 4. 3D realistic mode

Room3DView gains a mode toggle: false-colour (Phase 13, unchanged)
| **realistic** — Lambert-style shaded floor/walls (brightness ∝
face-mean illuminance, 0–1000 lx → 0.25–1.0), luminaire glow
sprites (radius ∝ lumens, CCT tint), translucent ceiling (camera
orbits above the room), workplane grid. Orbit: drag azimuth/
elevation (5–85°), pinch zoom, two-finger pan; viewpoint buttons
Top/Front/Corner; wall-height slider (0.4–ceiling, both modes);
section toggle clipping walls at 1.2 m with a section edge line.
Constructor stays backward compatible (optional `initialMode`,
`showControls`); the editor's 3D button opens it for the active
room.

## 5. Backend + verification gate

API 0.14.0: six calculators on `/calculations/run` + routes
POST `/drawing/snap|dimension|close-walls|room-walls|
layer-objects|transform`. Sign-off **row 61** added
(TABLE_VERIFICATION §2.40): CAD/DIALux-style UI conventions +
realistic-mode shading approximations. Gate now: **61 rows,
8 signed, 53 open, 10 blocking, 17 high** (row 61 normal
priority; reported under the Drawing Studio module).

## 6. Tests

- Python: **526 passed** (485 + 14 vectors BM–BZ + 23 CAD unit
  tests + 4 API tests). All hand-computed vector numbers
  reproduced (snap distances 0.1118033989/0.1697056275, AW/BY 36
  entities on 12 layers, BZ 1/1/1/1/1).
- Dart: **303 passed** (241 + drawing CAD parity 33-suite growth +
  14 UI widget tests + 25 3D tests + PDF CAD test + expectation
  updates). `flutter analyze`: **0 errors, 0 warnings** (132
  pre-existing info-level notices).
- UI tests cover: ribbon groups, layer-eye → painter input,
  inspector edit + undo/redo, wall two-taps+finish, dimension
  value, status-bar snapped coords, catalog ≥13 luminaires, live
  Eavg after placement, 3 sizes × dark × RTL renders, painter
  states, plan PDF bytes with CAD geometry.
- 3D tests cover: realistic painter at Top/Front/Corner, mode
  toggle, wall-height/section reaching the painter, pan offset,
  false-colour regression (Phase 13 suite green).

## 7. Limitations (carry into professional use)

- Realistic 3D is Lambert shading from the point-by-point numbers
  (face-mean illuminance), not ray-traced rendering; ceiling is
  translucent by design so the interior stays visible (row 61).
- DXF remains an R12 subset: dimensions export as line/text
  geometry (not DIMENSION entities with blocks), walls do not cut
  gaps at openings (door/window symbols overlay the wall faces),
  arcs approximate to 8 segments on import; dimension re-import
  pairs text↔line within 1.0 m / 0.05 m tolerances.
- Door swing direction follows the hinge + swing-angle convention
  of §2.40; polygon-room openings export as text tags only.
- Live LENI in the editor is the simplified EN 15193 estimate
  (window height assumed 1.5 m; F_D=1 when no windows) — the
  dedicated daylight screen remains the detailed path.
- Snap candidates cover endpoints/midpoints/centers (no
  intersections/perpendiculars yet); multi-select rotate/mirror
  act per object around its own center (no group pivot).
- Runtime verification remains Mohamed's phone test (no emulator
  in this VM) — the CAD canvas gestures, rulers, and 3D orbit are
  the screens to eyeball first.

## 8. Handoff to final delivery

**The final GitHub push + APK must include Phase 14** (engine
1.13.0, app 1.1.0+2). After delivery: Mohamed phone-tests the CAD
workspace + 3D realistic mode; sign-off rows 1–10 still gate
professional release, row 61 joins the burn-down; store
screenshots should capture the new CAD workspace (shot 5 updated
in STORE_LISTING).
