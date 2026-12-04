# Phase 14 Notes — Drawing Studio Pro

Working notes for the CAD + DIALux-style rebuild (see
PHASE14_REPORT.md for the delivered summary). The binding build
spec used during implementation (plan JSON extensions, calculator
algorithms, DXF geometry, vectors BM–BZ, UI/3D contracts) is
summarized here; the spec file was folded into these notes.

## Decisions

- **E-LIGHT → E-LITE rename.** CAD-style layer naming per the
  brief; vector AW and three test files updated (36 entities,
  12 layers). Old DXF files with E-LIGHT still import (background
  segments are layer-agnostic; only A-WALL/A-DOOR/A-WINDOW/A-DIMS
  drive reconstruction).
- **Walls derived when absent.** Plans without explicit walls
  export/render room-edge walls at `wall_thickness_m` (default
  0.2 m) so every plan looks like a CAD drawing; `planWalls()`
  centralizes this in both engines. A-ROOM outline lines are kept
  alongside A-WALL faces so Phase 13 room detection round-trips.
- **Dimensions as geometry, not DIMENSION entities.** R12
  DIMENSION needs block definitions; extension/dimension/tick
  lines + value text on A-DIMS render identically in CAD and
  re-import by text↔line pairing (1.0 m / 0.05 m tolerances).
  Offset geometry: aligned uses the left normal (−dy,dx)/len;
  linear-x dims sit at y1+offset, linear-y at x1+offset.
- **Snap priority:** nearest candidate within tolerance; ties
  (Δ ≤ 1e-9) endpoint > midpoint > center, then generation order
  (rooms, walls, dimensions, devices, panels). Grid snap only
  when no object candidate is in tolerance; a no-op grid snap
  reports `snap_type: "none"`, `snapped: false`.
- **Wall closure:** node key rounding 3 dp; closed iff ≥3 walls,
  all degrees 2, single cycle. The editor's wall tool uses this
  to auto-create polygon rooms; partial chains stay as walls.
- **Opening edge convention (rect rooms):** south from (x,y)
  eastward, north from (x,y+W) eastward, west from (x,y)
  northward, east from (x+L,y) northward; offset from the edge
  start corner. Door leaf points into the room; swing rotates
  toward the closed position by `swing_deg` (sign from hinge side
  × edge orientation). Polygon-room openings: text tag only.
- **Row 61 phase reporting:** `verification.py` derives phase
  from the module map (Drawing Studio = Phase 9), matching how
  Phase-13 lighting rows report phase 3; row 61 therefore reports
  phase 9 in data while belonging to the Phase 14 delivery.
- **ENGINEERING_RULES renumbering:** CAD rules inserted as §13
  (after Drawing §12); AI→14, PM→15, Launch→16, Photometry→17.
  Historical PHASE11/12/13 notes still cite old numbers.
  TABLE_VERIFICATION: former §2.40 (gate-as-data) renumbered
  §2.41 so CAD is §2.40.
- **Clause links:** the seed dataset links no clauses to drawing
  calculators (drawing_export refs are empty); the six new
  calculators alias drawing_export so future seed links apply.
- **Dart CalcResult split:** numeric mirrors in `values`
  (booleans as 1/0), full payloads (snap_type, text, points,
  walls, object_ids, positions) in `details` — the UI adapter
  reads details; parity tests assert both.
- **Editor default tool = luminaire placement** (preserves the
  Phase 13 picker flow); select/move live in the Modify group.
  CadState re-derives from merged plan JSON on every mutation so
  the engine FloorPlan stays the persisted source of truth and
  the DXF background survives edits.
- **Realistic 3D ceiling is translucent (alpha 0.22):** the
  orbit camera sits above the room; an opaque ceiling would hide
  the interior. Shading normalization 0–1000 lx → 0.25–1.0 is
  shared by floor (grid mean) and walls (band means) so faces
  stay comparable. `Material(type: transparency)` wraps the 3D
  controls because material_ui hosts lack a Material ancestor
  for Slider/Switch.
- **Live LENI fallback:** window area = Σ opening width × 1.5 m
  through `calculateDaylight`; rooms without windows use F_D=1
  (documented in code) so the strip always shows a number; the
  daylight screen remains the detailed path.

## Vector index (BM–BZ, hand-computed)

BM snap endpoint (6,4) d=0.1118033989 · BN snap grid (2.25,1.75)
d=0.1697056275 · BO aligned dim 5.00 · BP linear-x dim 3.00 ·
BQ closed rectangle 24 m²/20 m · BR open chain · BS room walls
4/20 m · BT lighting layer 2 · BU power layer 2 · BV rotate 90°
(0,2) · BW mirror (−1,1) · BX array 6 → last (5,2.5) · BY CAD
export 36 entities · BZ CAD import 1/1/1/1/1. AW updated to
36 entities / 12 layers / 4 walls. BF updated to 61 rows /
53 open / 13.1148%.

## Backlog (post-Phase 14)

- Snap intersections/perpendicular/tangent modes; group-pivot
  rotate/mirror for multi-select; wall gap cutting at openings
  in DXF; DIMENSION entities with blocks for richer CAD handoff.
- Furniture/equipment symbols layer (desks, beds) for realistic
  3D context; per-luminaire aiming (tilt) in the editor.
- Print-frame PDF sheet sizes (A3/A2) with title-block fields
  (project, scale, date) editable in the editor.
- Claude review (Mohamed, after his 21:30 limit renewal) may add
  drawing-UI ideas — fold into a Phase 15 polish pass.
