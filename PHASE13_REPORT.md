# Phase 13 Report — 3D & Photometry (DIALux-class lighting depth)

**Status:** delivered 2026-12-04. Engine 1.11.0 → **1.12.0**, API
0.12.0 → **0.13.0**, codes dataset → **phase13-seed-1**. Nothing
pushed to GitHub, no APK built (Mohamed's «APK last» instruction;
the concurrent push/APK workstream folds this in later).
Implemented from published standards/formats only (EN 12464-1,
CIE 117, IES LM-63, EULUMDAT, EN 15193, EN 17037, BRE split-flux)
— no DIALux code, assets, or UI copied.

Mohamed's ask: «الرسومات 3D زي dialux evo» + «اعمل الاتنين اللي
اقترحتهم» (3D/photometry phase + IES/LDT import).

## 1. Photometric file import (IES LM-63 + EULUMDAT)

- Parsers (`calculation_engine/photometry.py`, Dart mirror
  `mobile/lib/core/calc/photometry.dart`): LM-63 header keywords,
  TILT=NONE and TILT=INCLUDE (factor applied at 0° tilt),
  candela multiplier × ballast factor, relative photometry
  (× lamp lumens/1000) and absolute photometry (lumens = −1),
  feet→m conversion; EULUMDAT symmetry indicators (0 full,
  1 axial, 2 C0–C180, 3 C90–C270, 4 quadrant), cd/klm ×
  conversion factor × lamp flux/1000.
- Imported luminaires join the library flagged
  `manufacturer_file` (file source kept); the point-by-point
  engine evaluates bilinear I(θ, φ) from the file grid with
  symmetry mirroring (φ = atan2(dy, dx), φ=0 = plan +x), and the
  split-flux UF uses the file's zonal down/up split (flux =
  trapezoidal 2π·Iavg(γ)·sin γ). Rotationally averaged cd/klm
  table derived for table-based paths.
- Synthetic sample files in-repo
  (`calculation_engine/samples/synthetic_panel.ies`,
  `synthetic_downlight.ldt`, clearly labelled synthetic) +
  parser/interpolation hand vectors (vector BH).
- App flow: paste-text import screen with sample buttons, parse
  preview (flux split, I(0), efficacy, polar chart), watts
  override, save to the luminaire library; picker/detail show a
  Manufacturer-file section. No new pub dependencies (no
  file_picker in the project — paste + samples; the backend
  endpoint accepts text for API clients).

## 2. UGR glare rating (CIE 117)

`lighting_ugr`: UGR = 8·log10((0.25/Lb)·Σ L²ω/p²) with the
CIE 117 Guth position-index formula p(σ, τ), L = I(γ, φ)·MF /
(A·cos γ), ω = A·cos γ/d², luminaires behind the observer
excluded (forward > 0.05 m). Lb = ρ_avg·Eavg/π (flux balance,
Eavg from photometric-UF lumen method). Default observers:
room centre looking 0° and 90° at 1.2 m. Per-task limits from
EN 12464-1 guidance (office/classroom 19, retail/workshop 22,
circulation/warehouse 25) — `SPACE_TYPES.ugr_limit`; result
fails (`ok=false`) and warns when exceeded. Hand-verified
(vector BI: UGR 8.251, Lb 3.143). Office smoke test: 12.82 < 19.
UI: UGR card on point-grid + layout results with per-observer
breakdown; UGR summary table in the lighting PDF.

## 3. 3D false-colour view + isolux

- Isometric 3D room view (CustomPainter): floor lux
  false-colour cells (grid capped 40×40, blue→red scale with
  legend), wall vertical-illuminance bands from
  `wall_illuminance_direct` (E_v = Σ I(γ,φ)·cos(incidence)/d²,
  ≤12×6 per wall), ceiling luminaire markers, drag-rotate
  (elevation 15–75°) + pinch zoom. Heatmap | Isolux | 3D toggle
  on point-grid and layout results; lighting PDF gains a 3D
  page + isolux page (same geometry code as the screen painter).
- Isolux contours: marching squares on the lux grid (linear
  edge interpolation, centre-average saddle decider) — engine
  `lighting_isolux` (vector BL), overlay with level labels on
  heatmaps and in the Drawing Studio room view.

## 4. DXF import (Drawing Studio)

`drawing_dxf_import`: LINE/LWPOLYLINE/POLYLINE+VERTEX/CIRCLE/
TEXT subset, $INSUNITS scaling with explicit scale-factor or
two-point calibration override (points in raw file units).
Rooms detected from closed polylines and A-ROOM axis-aligned
rectangles (horizontal-pair + vertical-coverage rule — adjacent
rooms sharing a wall resolve individually). All linework lands
as a plan `background` tracing layer preserved through
validation, SVG, PDF and the editor; "Add detected rooms"
appends them to the plan. Round-trips with our own DXF export
(verified: 2-room plan → DXF → 2 rooms, correct dimensions).
Plan luminaire devices can embed an inline `luminaire` JSON so
imported manufacturer photometry drives editor lux validation.

## 5. Daylight + LENI

`lighting_daylight`: BRE/Lynes DF = T·Aw·θ·M/(A_total·(1−ρ²))
[%] with sky / externally-reflected / internally-reflected
split by documented flux fractions scaled to the BRE total;
DFmin guidance from depth/window-height ratio (0.4 ≤ 2.5,
else 0.2); simplified EN 15193 LENI = P·t·F_D·F_O/(1000·A)
with DF-binned F_D. Hand-verified (vector BJ: DF 2.211 %,
LENI 16.2 kWh/m²/yr). Dedicated daylight screen with
component bars; all outputs flagged as estimates.

## 6. Backend

`POST /photometry/import` (parse + validate; `save: true`
persists to the luminaire store), `POST /lighting/ugr`,
`/lighting/daylight`, `/lighting/isolux`, `POST
/drawing/import-dxf`; `/calculations/run` dispatches the five
new calculators; `SpaceTypeOut.ugr_limit`; luminaire schemas
carry the optional photometry dict.

## 7. Codes Library + verification gate

Dataset `phase13-seed-1`: standards CIE 117, EN 15193-1,
EN 17037 + clauses `cie117:ugr`, `en15193:leni`,
`en17037:daylight` (metadata + original summaries, all
`needs_licensed_verification`); calculator↔clause links for
the new calculators. Sign-off rows **57–60** added
(TABLE_VERIFICATION §2.36–2.39): UGR method/limits (high),
BRE DF fractions, LENI factors, IES/LDT+DXF conventions.
Gate now: 60 rows, 8 signed, 52 open, 10 blocking, 17 high.

## 8. Tests

- Python: **485 passed** (21 new in `tests/test_photometry.py`
  incl. hand-computed interpolation/flux/UGR/DF/isolux/wall
  cases, DXF mm + calibration + round-trip, inline-luminaire
  plan validation; 8 new API tests). Vectors BH–BL added.
- Dart: **241 passed** (26 engine parity tests in
  `photometry_test.dart` reproducing BH–BL at 1e-6, 15 widget
  tests in `phase13_ui_test.dart`: 3D painter at 4 azimuths,
  isolux overlay, import→save persistence, daylight DF, UGR
  card, PDF bytes, DXF end-to-end, imported-luminaire
  placement). `flutter analyze`: 0 errors, 0 warnings.

## 9. Limitations (carry into professional use)

- IES TILT=INCLUDE applied at 0° tilt only; Type B photometry
  treated as Type C grids; LDT direct-ratio table parsed past,
  unused. Flux integration is trapezoidal on stored γ nodes —
  coarse manufacturer grids underestimate slightly.
- UGR: Lb is a flux-balance estimate (not full radiosity);
  MF applied to luminance (documented, row 57); luminous area
  falls back to overall aperture when the file lacks luminous
  dimensions; observers default to room centre.
- Daylight: uniform-sky BRE estimate; component split is
  documented fractions scaled to the DF total; DFmin from
  depth-ratio guidance only; LENI excludes parasitic energy;
  F_D bins simplified (rows 58–59).
- 3D view is isometric false-colour of the point-by-point
  numbers — deliberately not ray-traced rendering (mobile
  budget); wall bands use the direct component only.
- DXF: LINE/LWPOLYLINE/POLYLINE/CIRCLE/TEXT only — blocks,
  splines, hatches must be exploded in CAD first; room
  detection covers closed polylines + axis-aligned A-ROOM
  rectangles.
- Import UI is paste-text + bundled samples (no file_picker
  dependency); runtime verification remains Mohamed's phone
  test (no emulator in the VM).
