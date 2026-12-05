# Phase 16 — Lighting Studio Pro (CAD rooms + Philips catalog + auto lighting advisor)

**Date:** 2026-12-05 · **App:** 1.5.0+8 · **Engine:** 1.16.0 · **API:** 0.17.0
**Tests:** 860 Python passed (2 skipped) · 604 Dart passed ·
`flutter analyze` 0 errors / 0 warnings (144 info lints)
**Commit:** 4e201649eab89dddf78cd37c7e39f2fd939c12c4

Mohamed's request (2026-12-05): «احنا نختار الكشاف وهو يدرس الإضاءة
ويقولنا تمام ولا لسه محتاج تضيف كشاف كمان أو نغير نوع الكشاف أو أي
حل» — choose the luminaire, and the app studies the lighting and
answers: fine, add another luminaire, change the type, or another
computed fix. Phase 16 builds that workflow end to end: import a CAD
drawing, trace the rooms, pick a real Philips luminaire, and let the
advisor verify the design and propose engine-checked fixes.

## A. CAD room definition (Drawing Studio)

- **File import.** The DXF import dialog gains a real file picker
  (`file_picker` ^13.4.1, the phase's one new dependency) for
  DXF/DWG; the photometry import screen picks IES/LDT files the
  same way, closing the old paste-text limitation. Paste fallback
  is kept everywhere.
- **DWG.** DWG is a proprietary binary format, so conversion uses
  the free LibreDWG `dwg2dxf` converter server-side:
  `POST /drawing/dwg/convert` (`calculation_engine/dwg.py`)
  validates the header (AC1002–AC1032 → R2.6–R2018), caps input
  at 50 MiB, converts with a 60 s timeout, and returns DXF text
  or a stable error code (`dwg_invalid`, `dwg_too_large`,
  `dwg_converter_unavailable`, `dwg_conversion_failed`). The app
  detects the DWG version on device and explains the routes
  (backend conversion where LibreDWG is installed, or export DXF
  from CAD). **Honest limitation:** LibreDWG is not installed in
  this build environment and could not be installed here
  (package lists unavailable; `apt-get update` failed), so the
  converter-dependent tests skip (2 skipped) and on-device DWG
  shows the version + guidance message. DXF import is native and
  unaffected.
- **Room tracing.** A trace tool taps room corners on the canvas,
  snapping to imported CAD background endpoints/intersections
  when a background is loaded and to free/grid points otherwise.
  Finish validates the polygon through the new `room_geometry`
  calculator (self-intersections and zero-length walls are
  rejected with field-level errors) and computes area, perimeter,
  every wall length, and the room index K = A / (hm·(L+W)).
  The creation dialog assigns an EN 12464-1 space type (target
  Ēm, U0 minimum, UGR limit, Ra minimum), ceiling height
  (default 3.0 m) and working plane (0.75 m). Multiple rooms per
  plan; the rooms list shows area/K/target and a live advisor
  status chip per room; the inspector shows area, perimeter, K
  and per-wall lengths.
- **Scale calibration.** Two-point calibration: tap two points on
  the imported drawing (snapping to background endpoints), enter
  the real distance, and the whole plan rescales (background,
  rooms, devices, panels, placed objects). The numeric DXF
  calibration modes remain.
- **Space types.** `ra_min` was added to all existing types and
  five were added: kitchen (300 lx, U0 0.6, UGR 22, Ra 80),
  bathroom (200/0.6/22/80), living room (100/0.6/22/80),
  bedroom (100/0.6/22/80), clinic exam (500/0.6/19/90). These
  remain EN 12464-1 metadata-level guidance under the existing
  standards disclaimer.

## B. Philips (Signify) luminaire catalog

- **18 real models**, every value traced to a retrieved Signify
  datasheet or product page (accessed 2026-12-05; per-model
  source URL in the seed data and `docs/PHILIPS_SOURCES.md`):
  downlights 3 (CoreLine DN142B UGR19, DN140B IP54, LuxSpace
  DN572B), panels 3 (CoreLine Panel RC132V G6 60×60 OC,
  30×120 OC, 60×60 NOC IP65), battens/trunking 4 (BN126C ×2,
  LL241X, LL243X), high-bays 3 (BY121P G6 NB, BY121X G6 WB,
  BY120P G5 WB), floodlights 2 (BVP103 All-in, BVP130),
  street 1 (Luma BGP704 gen2), spot 1 (GreenSpace RS350B,
  CRI >90), track 1 (ST321T projector). Models whose specs
  could not be verified were dropped (listed with reasons in
  the sources doc).
- **Photometry: 15 manufacturer IES files vs 3 analytic.** The
  15 IES files come from Signify's public photometric API and
  are header-verified (12NC / luminaire name) with integrated
  flux matching rated lumens within 3%. Three models (DN140B,
  DN572B, ST321T) have no published photometric file; they use
  an analytic cosine-power distribution fitted to the
  published beam spread and are flagged "analytic from
  published specs — import manufacturer IES for certified
  results" (`warn_photometry_published_specs`).
- SHRmax is not published by Signify for these models; category
  guidance defaults are used (downlight/panel/batten/street
  1.5, high-bay/floodlight 1.2, spot/track 1.0) and noted in
  every entry. Asymmetric spreads (e.g. BVP103 30°×80°) are
  recorded as published.
- **Catalog UX.** Brand filter (Philips / Generic seed /
  Imported), text search, and a detail sheet per model:
  lumens, W, lm/W, CCT + options, CRI, beam, IP, dimensions,
  mounting, SHRmax, UGR rating, photometry status, source URL,
  polar-curve preview, and "Use in design".

## C. Automatic lighting advisor

- **Engine.** `lighting_advisor` + `room_geometry` calculators
  (Python + Dart mirror, parity vectors P16). Room from polygon
  (layout and grid filtered by point-in-polygon; polygon area
  for flux averages) or length×width. Count from the lumen
  method with photometric UF (room index + reflectances,
  editable, default 0.7/0.5/0.2; MF default 0.8), regular
  rows×cols layout, then point-by-point verification:
  Eavg, Emin, U0, UGR, LENI.
- **Verdicts** (precedence need_more > uniformity > glare > Ra >
  overlit > pass; efficacy tip may accompany a pass):
  - **PASS (تمام)** — margins shown.
  - **NEED MORE** — "add N luminaires (layout R×C)".
  - **OVERLIT** — Eavg > target×1.3 → fewer units, W saved.
  - **UNIFORMITY FAIL** — closer layout or wider-beam swap.
  - **GLARE FAIL** — names a concrete alternative model whose
    layout passes, swap + relayout.
  - **RA FAIL** — alternative meeting the Ra minimum.
  - **EFFICACY TIP** — ≥15% lm/W alternative with lower power.
  Every suggestion is computed by re-running the engine on the
  candidate layout/model and shows its resulting Eavg/U0/UGR/
  power/LENI before applying — nothing is guessed. Hand-verified
  anchors are locked in `tests/test_lighting_advisor.py`
  (office 6×4 panel 2×3 PASS Eavg 508.86 lx, U0 0.827,
  UGR 12.77; 1×1 NEED MORE → 2×3; overlit 2×4 → 2×3 saving
  72 W; glare, uniformity, Ra, efficacy and L-polygon cases).
- **UI.** Advisor panel in Drawing Studio (debounced live
  updates; MF and reflectance controls; one-tap Apply replaces
  the room's luminaires with the suggested layout), rooms-list
  status chips, and a per-room **lighting report PDF**: inputs,
  chosen luminaire with datasheet values + source, layout
  drawing, lux grid, Eavg/U0/UGR/Ra vs EN 12464-1 pass/fail
  table, advisor verdict and suggestions, LENI/LPD — AR/EN.

## D. IES parser scaling fix (correctness)

Real Signify IES files store absolute candela with a positive
lumens-per-lamp field. The Phase 13 parser treated them as
relative cd/klm and inflated flux (panel: 12,967 lm integrated,
LORL 359%). Both parsers (Python + Dart) now detect this:
relative cd/klm data cannot integrate above 1000 lm per 1000
lamp lumens, so a higher unscaled integral means absolute
candela (`ies_scaling = "absolute_detected"`). All 15 Signify
files now integrate within 3% of rated lumens; synthetic
relative files and all prior vectors are unchanged. Documented
limitation: a nonstandard absolute file ≤1000 lm with a
positive lumens field would still read as relative (LM-63-2002
absolute photometry uses −1, which is handled).

## E. Tests, versions, screenshots

- Python: **860 passed, 2 skipped** (converter-dependent DWG
  cases). New: `test_lighting_advisor.py` (22),
  `test_philips_catalog.py` (8), `test_dwg.py`; reference
  vectors 155 → 163 cases (P16 series), parity summary
  regenerated.
- Dart: COUNT_DART passed (new `lighting_advisor_test.dart`,
  `phase16_ui_test.dart`, `phase16_screenshots_test.dart`);
  `flutter analyze` 0 errors / 0 warnings.
- Versions: app 1.5.0+8, engine 1.16.0, API 0.17.0.
- Screenshots: `~/workspace/your_files/desktop-preview-16/`
  (CAD background with traced rooms, Philips catalog, advisor
  NEED MORE → Apply → PASS, lighting report first page).
  Method: widget-test renders at desktop size with the real
  editor (widget-test renders at 1440×900 desktop size with the real editor and real fonts, plus the generated report PDF rendered to PNG), the same method as 15B1/15B2.
- Push: commit 4e201649eab89dddf78cd37c7e39f2fd939c12c4 on `main` (snapshot route;
  `.github/workflows/*` untouched). CI (flutter / python /
  windows-build) follows; Mohamed checks Actions.

## F. Limitations and open questions

- DWG conversion needs LibreDWG `dwg2dxf` on the backend host;
  without it the app detects and explains. A future phase could
  bundle an on-device converter or a hosted conversion endpoint.
- 3 Philips models use analytic distributions until Signify
  publishes their files; import the manufacturer IES for
  certified results.
- Advisor layouts are regular grids; free-form placement
  verification exists (rows/cols are derived from placed
  devices), but the advisor proposes grids, not free positions.
- UGR uses the existing tabular method; LENI is the simplified
  power×hours×Fo×Fd form (no daylight/occupancy profiling).
- UF for polygon rooms uses the bounding-box room index
  (documented approximation); flux averages use true area.

## G. Mohamed's phone-test checklist

1. Download the new APK from the CI run for this commit; check
   Actions is green (flutter / python / windows-build).
2. Import a real DXF from the file picker; trace two rooms,
   check area/perimeter/K and the space-type targets.
3. Calibrate scale with two taps + real distance; confirm room
   dimensions change correctly.
4. Open the catalog, filter Philips, open a detail sheet
   (check source link, polar curve), Use in design.
5. In the advisor panel: start with 1 panel (NEED MORE), tap
   Apply, confirm the layout becomes 2×3 and the verdict PASS.
6. Export the lighting report PDF for a room; check the
   pass/fail table and LENI.
7. Try importing a .dwg file — expect the version detection +
   guidance message (conversion needs the backend converter).
8. Import a manufacturer IES file from the picker and confirm
   the luminaire appears under Imported.
