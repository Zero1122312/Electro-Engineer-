# Changelog — Electro Engineer

Three version lines move independently:

| Line | Where it lives | Shown in |
|---|---|---|
| **App** (Flutter) | `mobile/pubspec.yaml` `version:` | About screen, store listing |
| **Engine** (Python + Dart mirror) | `calculation_engine/` + Dart `engineVersion` | Every calculation result, PDF reports |
| **API** (FastAPI backend) | `backend/` | `GET /health`, OpenAPI docs |

## Current state (2026-12-05, Phase 16)

- App **1.5.0+8** · Engine **1.16.0** · API **0.17.0**
- Tests: 860 Python, 604 Dart — all passing;
  `flutter analyze` 0 errors / 0 warnings (144 info lints)
- Sign-off gate: 61 rows, 8 signed (Elsewedy 39–46), 10 release-blocking open;
  review-by targets set for all 27 blocking/high rows (2026-12-21 → 2027-01-25)

## App 1.5.0+8 · Engine 1.16.0 · API 0.17.0 — 2026-12-05 (Phase 16, Lighting Studio Pro)

Full report: `PHASE16_REPORT.md`. Mohamed's request: pick the
luminaire and the app studies the lighting and answers — fine,
add another luminaire, change the type, or another computed fix.

- **CAD room definition**: DXF import gains a file picker
  (DXF/DWG/IES/LDT, paste fallback kept); DWG files are detected
  by header/version and converted server-side via LibreDWG
  `dwg2dxf` when available (`POST /drawing/dwg/convert`), with a
  clear in-app message otherwise. A trace tool taps room corners
  (snapping to CAD background endpoints/intersections), computes
  area/perimeter/wall lengths/room index K, and assigns an
  EN 12464-1 space type (target lux, U0, UGR, Ra — kitchen,
  bathroom, living room, bedroom and clinic exam added). Two-point
  scale calibration on the imported drawing rescales the plan.
- **Philips (Signify) catalog**: 18 real models (downlights,
  panels, battens/trunking, high-bays, floodlights, street, spot,
  track) with published lumens/W/lm-per-W/CCT/CRI/beam/IP/
  dimensions and a Signify source URL per model
  (`docs/PHILIPS_SOURCES.md`). 15 carry the manufacturer IES file;
  3 carry an analytic distribution fitted to the published beam
  spread, flagged "import manufacturer IES for certified
  results". Brand filter (Philips / Generic / Imported), search,
  detail sheet with polar preview and "Use in design".
- **Automatic lighting advisor** (`lighting_advisor` +
  `room_geometry`, Python/Dart parity): lumen-method count with
  photometric UF, regular layout, point-by-point verification
  (Eavg/Emin/U0/UGR/LENI) and a verdict engine — PASS, NEED MORE,
  OVERLIT, UNIFORMITY FAIL, GLARE FAIL, RA FAIL, EFFICACY TIP —
  where every suggestion is computed by re-running the engine on
  the candidate layout/model and can be applied in one tap.
  Advisor panel in Drawing Studio plus a per-room lighting
  report PDF (inputs, datasheet values with source, layout, lux
  grid, EN 12464-1 pass/fail table, verdict, LENI), AR/EN.
- **IES scaling fix**: LM-63-2002 LED files storing absolute
  candela with a positive lumens field (Signify) are now detected
  (relative cd/klm data cannot integrate above 1000 lm/klm) in
  both parsers; synthetic relative files are unchanged.
- Reference vectors grow to 163 cases (P16 room/advisor series).

## App 1.4.0+7 · Engine 1.15.0 · API 0.16.0 — 2026-12-05 (Phase 15B2, 3D library completion)

Full report: `PHASE15B2_REPORT.md`. The parametric 3D library grows
from 5 to 25 models and gains placement intelligence; no engineering
calculation values change (Elsewedy default untouched, furniture
stays layout-only and never blocks light).

- **20 new parametric models**: dining chair, cabinet (2–4 doors),
  single bed, sofa (2–4 seats), dining table, recessed panel,
  generator and transformer (kVA size bands), cable tray (tap-tap
  run placement), kitchen counter (sink + hob), wall cabinet,
  fridge, stove, washing machine, basin, WC, bathtub, shower,
  water heater and mirror cabinet — each with AR/EN parameter
  schemas, 2D footprint + 3D mesh from the same metre parameters,
  and dynamic BOQ codes (`GEN-<kVA>`, `TR-<kVA>`, `TRAY-<mm>`,
  `ELEC-HEATER-<W>`, …).
- **Placement UX**: wall models snap their back face to a nearby
  wall and auto-rotate into the room; floor models flush-snap a
  parallel edge; the placement ghost tints green/amber/red from
  live collision severity; cable trays place as tap-tap runs with
  a live length readout.
- **Collision checker** (`model3d_collisions`): overlap,
  wall clearance, outside-room, door-swing, wall-mount-off,
  ceiling-exceed and tray-wall-cross findings — advisory warnings
  in validation, the editor status chip and the inspector (tap a
  finding to select the other object); they never block saving.
- **Kitchen/Bathroom room templates** (300 lx / 200 lx, EN 12464)
  plus socket mounting-height presets (0.30 / 1.10 / 1.20 m).
- **3D completion**: luminaire ceiling bodies, socket/switch wall
  plates at mounting height, and furniture silhouettes in
  false-colour mode with a show/hide toggle.
- **Exports**: placed-object footprints with labels and BOQ codes
  in the plan PDF (with a furniture on/off prompt) and SVG.
- Appliance `load_w` is displayed and manually linkable to a
  circuit for future load-schedule work — display only, no
  automatic circuit changes.
- Reference vectors CG–CT (90 cases) lock Python↔Dart parity for
  the new geometry and collision numbers.

## App 1.3.1+7 · Engine 1.15.0 · API 0.16.0 — 2026-12-05 (Phase 15C, engineering reliability)

Full report: `PHASE15C_REPORT.md`. Five reliability workstreams;
no sign-off status changes, no formula changes except the new Zs
calculations and the documented parity-divergence fixes.

- **Python↔Dart parity hardening.** The shared reference-vector
  system now asserts identical results AND identical warning/error
  codes on both sides (155 vector cases; `docs/PARITY.md`,
  `docs/PARITY_SUMMARY.md`). `CalculationResult` gained
  `warning_codes`; validation errors carry stable codes end to end
  (engine → API 422 `code` field → Dart `CalcValidationException`).
  Ten real divergences found and fixed (cable Ib>630 A behaviour,
  SC-upsize warning, VD-limit cap, load low-pf scope, load/lumen
  `ok` gating, IT disconnection code, panel Zs supply-PE term,
  validation fields/codes, guidance warnings).
- **Photometry independent reference validation**
  (`tests/test_photometry_reference.py`): analytic point
  illuminance (inverse-square/cosine³), isotropic flux 4πI,
  cosine-source flux πI0, lumen-method hand case, CIE 117 UGR
  hand computation + structural invariants. No DIALux comparison
  is claimed (no licence/output available) — stated plainly.
- **Release gate.** `release_gate()` in
  `calculation_engine/verification.py` (Dart mirror) drives
  issuance state from the sign-off rows: while blocking rows 1–10
  are open, report packs, BOQ CSV/XLSX/text and every PDF carry
  «نسخة تجريبية — بنود اعتماد مانعة مفتوحة» / "Preliminary —
  blocking verification items open" and no approved state; the
  gate opens automatically when blocking rows close. Surfaced in
  the Verification screen; tests prove closed now and open with a
  test-only fixture.
- **Save/reopen round-trip.** End-to-end persistence tests
  (Python plan JSON + backend store; Dart FloorPlan + SharedPrefs
  repositories) over a project with loads, circuits, panels,
  luminaires, placed 3D objects (edited dimensions, rotation,
  links, cable-tray run) and BOQ links. One data-mutation bug
  found and fixed: an explicit null room `target_lux` was
  silently replaced by the space-type default on reopen.
- **Earth-fault loop completion.** `earth_fault_loop()` (Python +
  Dart + `POST /panels/earth-fault-loop`): Zs from source +
  supply + circuit phase/PE impedances, Zs×Ia ≤ 0.95·U0 per
  IEC 60364-4-41, TN/TT/IT coverage, TT Ra×IΔn ≤ 50 V unified,
  RCD rescue, exact max-length solution, PE adiabatic check,
  steps/references/warnings in CalcResult style; new in-app
  calculator screen. Results remain indicative pending
  licensed-code sign-off (rows stay open). The panel-design loop
  impedance now counts the supply PE conductor (see report).
- **API 0.16.0** (minor bump justified by the new
  `/panels/earth-fault-loop` endpoint; 422 bodies gained the
  stable `code` field).

## App 1.3.0+6 · Engine 1.14.0 · API 0.15.0 — 2026-12-05 (Phase 15B1, parametric 3D library core)

First sub-phase of the parametric 3D library (full report:
`PHASE15B1_REPORT.md`):

- Parametric model engine (`calculation_engine/models3d.py` +
  Dart mirror + generated seed): boxes/cylinders/prisms built
  from metre parameters; 2D footprint and 3D mesh from the same
  parameters; calculators `model3d_geometry` and
  `model3d_catalog` (+ `/drawing/models3d/*` API endpoints).
- Five models with editable defaults: desk, office chair,
  double bed, surface electrical panel (ways presets, BOQ
  `ELEC-PANEL-SURF`), AC indoor unit (hp presets + load, BOQ
  `HVAC-AC-IN`).
- Plan schema: `placed_objects` + `schema_version: 2`
  (backward-compatible; unknown/`gltf` objects preserved
  verbatim); new `furniture`/`equipment` layers with counts.
- Drawing Studio: «مكتبة 3D» catalog sheet (search, category
  chips, footprint previews), placement tool with snapped ghost
  and R-key 90° rotation, footprint painting with CAD detail
  lines, inspector dimension/material/link editing with range
  validation, object-tree tiles, undo/redo.
- Realistic 3D renders placed meshes at true dimensions
  (backface-culled, Lambert-style shading, section cut above
  1.2 m); false-colour unchanged.
- Photometrics caveat in the live strip, 3D footer, plan PDF,
  validation issues and calculator assumptions: furniture is
  layout-only and never changes lux calculations. No formula
  or sign-off status changed.
- Reference vectors CA–CF (CA–CD in `reference_vectors.json`,
  78 cases; CE/CF in unit tests).
- Python tests 527 → 566; Dart tests 349 → 385.

## App 1.2.1+5 · Engine 1.13.1 · API 0.14.1 — 2026-12-05 (Phase 15A, build hardening)

Response to Claude's external review of the Phase 14 package
(point-by-point verdicts in `CLAUDE_REVIEW_RESPONSE.md`):

- Fonts vendored: Noto Sans Arabic TTFs + `OFL-NotoSansArabic.txt`
  now live in `mobile/assets/fonts/` with recorded SHA-256 hashes;
  CI no longer downloads fonts from an unpinned upstream branch.
- Seed automation: `tools/check_seed_parity.py` verifies
  `mobile/assets/data/codes_seed.json` is byte-identical to
  `knowledge_core/seed.json` (regeneration command documented in
  README; CI gate in the v2 workflow).
- Sign-off burn-down dates: `review_by` targets for rows 1–10 and
  all high rows in `calculation_engine/verification.py`;
  `docs/SIGNOFF_DASHBOARD.md` is now generated by
  `tools/generate_signoff_dashboard.py`; the in-app Verification
  screen shows the dates.
- Per-result verification badges on cable-sizing and lighting
  result headers (approved / partial / pending, AR/EN, tap opens
  the Verification screen).
- AI Engineer rule-based subtitle confirmed on the AI screen
  header and locked by a widget test.
- README test counts/version references truth-passed from fresh
  runs; this changelog is the single version ledger.
- CI v2 workflow prepared for Mohamed to paste
  (`docs/CI_WORKFLOW_V2.md`): pub cache, Python coverage summary,
  Flutter coverage artifacts, secrets-gated signing skeleton.
- Engine 1.13.1 / API 0.14.1: version bump for the verification
  metadata change (`review_by` in gate output); no calculation
  formula or sign-off status changed.
- Python tests 526 → 527; Dart tests 339 → 349.

## App 1.2.0+4 — 2026-12-04 (desktop)

- Windows + Linux desktop builds from the same codebase; window title
  "Electro Engineer", default 1440×900.
- Responsive layout: NavigationRail on wide screens; Drawing Studio
  becomes three panes (layers / canvas / inspector) at ≥1024 px.
- Mouse wheel + Ctrl+wheel zoom around the pointer, right/middle-drag
  pan, hover tooltips, keyboard shortcuts (Ctrl+Z/Y/S/D, Delete,
  arrows nudge, Esc, +/−, F fit) with an AR/EN shortcuts dialog.
- CI: windows-build job added; run #23 green after committing the
  missing `app_icon.ico` (RC2135 fix).
- Dart tests 321 → 339.

## App 1.1.1+3 — 2026-12-04 (zoom bugfix)

- Fixed Drawing Studio workspace disappearing on pinch zoom-out:
  true 2D scale (`cadScaleOf`), focal-anchored zoom, scale clamped
  fit-minimum…8×, viewport-overlap clamp after every zoom/pan/fit.
- Confirmed fixed on Mohamed's phone. See `BUGFIX_ZOOM_NOTES.md`.

## App 1.1.0+2 · Engine 1.13.0 · API 0.14.0 — 2026-12-04 (Phase 14)

- Drawing Studio Pro: CAD ribbon, layers panel, properties inspector,
  wall/door/window tools, dimensions, snap, rulers, undo/redo.
- DIALux-style luminaire catalog with live Eavg/UGR/LENI strip.
- 3D realistic mode (Lambert shading, CCT tint, viewpoints).
- 12-layer CAD DXF export/import round-trip.
- CI run #15 green; APK v1.1.0 delivered (70.5 MiB, debug-signed).
- Sign-off row 61 added (CAD UI conventions).

## Phases 1–13 — 2026-12-04

- Phase 1: foundation + cable sizing, voltage drop, load schedule,
  lighting lumen method (engine 1.0.0).
- Phase 2: Codes Library + search, saved projects, FastAPI backend.
- Phase 3: point-by-point lighting, emergency checks (EN 1838).
- Phase 4: panels, fault level, per-circuit protection checks.
- Phase 5: transformer/generator/UPS, PF correction, earthing, SLD.
- Phase 6: fire & ELV (EN 54-14 detectors, CCTV, structured cabling).
- Elsewedy integration: Egyptian cable catalogue as approved default
  reference (Mohamed, 2026-12-04); sign-off rows 39–46.
- Phase 7: site testing & certificates (IEC 60364-6).
- Phase 8: BOQ & reports in EGP, cable schedule, PDF/Excel export.
- Visuals: drawn panel fronts, luminaire illustrations, result diagrams.
- Phase 9: Drawing Studio (plans, routing, SVG/DXF export).
- Phase 10: AI Engineer (rule-based design pipeline, number guard).
- Phase 11: Project Manager (tasks, milestones, progress PDFs).
- Phase 12: launch prep (onboarding, store listing, release checklist).
- Phase 13: 3D false-colour view, IES/LDT photometry import, UGR,
  daylight/LENI (engine 1.12.0, API 0.13.0).

## Known open items

- Licensed-table sign-off rows 1–10 block a professional release;
  see `docs/SIGNOFF_DASHBOARD.md`.
- BOQ seed prices are editable estimates (row 53).
- Release signing keystore + Play Console steps: `RELEASE_CHECKLIST.md`.
