# Electro Engineer — Visual Upgrade Report

**Trigger:** Mohamed's feedback (2026-12-04): «مش عاجبني انه يبقا عباره عن نص فقط انا عايز اضيف رسومات للوحات والكشافات والدنيا دي كلها» — the app must not be text-only; panels, luminaires and everything else need drawings.

**Outcome:** a coherent vector visual language across the Flutter app. Every calculator result now shows at least one relevant diagram or chart, luminaires and panels are drawn graphically, module cards carry illustrations instead of plain icons, and the Arabic PDFs embed the key diagrams. All drawing is `CustomPainter`/vector based — no raster assets, no new dependencies.

## 1. Architecture

| File | Role |
| --- | --- |
| `mobile/lib/core/visuals/visual_style.dart` | Shared style system: `VisualPalette` (derived from the Material 3 `ColorScheme`, light/dark), phase colors, `VisualFrame` (titled diagram card with caption, legend, semantics, `RepaintBoundary`), `VisualTextPainter`, `HorizontalBarChart`, `EngineeringLineChart`, `VisualLoadBar` |
| `mobile/lib/core/visuals/device_illustrations.dart` | Device drawings: `LuminaireIllustration` (per type), `LuminairePolarChart`, `RoomPlan`, `ModuleIllustration`, `BreakerGlyph`, `BreakerCurveChart`, `CableCrossSection`, `SourceLoadDiagram`, `CapacitorBankVisual`, `EarthingDiagram`, `BatteryBlocksVisual`, `FireLoopVisual`, `SounderCoverageVisual`, `CctvVisual`, `AccessControlVisual`, `StructuredCablingVisual`, `TestInstrumentVisual` |
| `mobile/lib/core/visuals/result_visuals.dart` | `ResultVisuals` dispatcher: maps `CalcResult.calculator` (+ values/inputs/details) to diagram frames, so **every** result screen — including saved/project results rendered through `ResultView` — shows diagrams automatically |
| `mobile/lib/features/panels/widgets/panel_front_layout.dart` | Pure slot model for the panel front elevation (DIN modules, families, spare ways, row wrapping), shared by the Flutter view and the PDF elevation so screen and print match |
| `mobile/lib/features/panels/widgets/panel_front.dart` | `PanelFront` elevation widget + `PanelFrontThumbnail` for lists; breaker taps report the circuit index |
| `mobile/lib/features/calculators/pdf_visuals.dart` | PDF counterparts built on `pw.CustomPaint` + positioned text: result diagrams, `pdfPanelFront`, `pdfRoomPlan` |

Engineering diagrams are drawn in LTR physical orientation (standard drawing convention) even inside the Arabic RTL UI; titles, captions and legends are localized Flutter text outside the painters. Painters are stateless and allocation-light (shared `Paint`/`TextPainter` instances per painter, `RepaintBoundary` around frames).

## 2. Style guide

### Palette

- Base colors come from the app theme seed (deep teal `0xFF00695C`, Material 3) via `VisualPalette.of(context)`: primary, secondary, tertiary, surface, surface-muted, outline, text, muted text, error.
- Semantic accents: success green (`#2E7D32` light / `#66BB6A` dark), warning amber (`#F9A825` / `#FFCA28`).
- Material colors: copper `#B87333` (`#FFB74D` dark), aluminium `#78909C` (`#B0BEC5` dark), insulation `#455A64` (`#37474F` dark); luminaire glow follows CCT (warm → cool).

### Phase colors (fixed across app and PDFs)

| Conductor | Light | Dark |
| --- | --- | --- |
| L1 | `#D32F2F` red | `#EF5350` |
| L2 | `#F9A825` amber/yellow | `#FFCA28` |
| L3 | `#1565C0` blue | `#42A5F5` |
| N | blue-grey | blue-grey (lighter) |
| PE | `#2E7D32` green | `#66BB6A` |

### Drawing conventions

- Line weights: 1.2–1.6 px outlines, 2–2.4 px emphasized curves, dashed red threshold/limit lines, light gridlines.
- Every diagram sits in a `VisualFrame`: accent bar + localized title, optional caption and color legend, container semantics label for screen readers.
- Values on diagrams are always also present in the result table (diagrams never replace numbers).
- Charts use data coordinates with axis labels, gridlines, threshold markers and value labels; bar charts support an average/limit marker line.

## 3. Drawings by screen

### Dashboard & hubs

- Dashboard module grid, AI card and recent-results list: `ModuleIllustration` per module/calculator (codes book, luminaire, transformer, cable, panel, tools, AI, BOQ, drawing, fire, site test, project…) replacing plain icons.
- Lighting hub: point-grid, layout, emergency, database and lumen illustrations.
- Power hub: load, transformer, generator, UPS, PF, earthing, SLD illustrations.
- Fire hub: detector, loop, battery, sounder, CCTV, access, cabling illustrations.
- Site hub: insulation, loop test, RCD, earth test, continuity, records, checklist illustrations.
- Tools hub: cable, voltage-drop, load, lighting illustrations.
- BOQ home (Phase 8) already adopted `ModuleIllustration` for its cards.

### Luminaires (الكشافات)

- Distinct vector drawing per type — LED panel, downlight, batten, highbay, street light, floodlight, bulkhead, emergency light, spotlight, custom — varying with mounting, distribution and CCT glow.
- Shown on: luminaire picker rows, luminaire detail hero, luminaire form live preview (updates as type/mounting/distribution/CCT change), and the selected-luminaire field in room forms.
- Detail screen adds a **polar I(θ) chart** next to the existing Cartesian intensity chart.
- Point-grid/layout heatmaps now mark luminaire positions with type-specific top-view glyphs instead of plain dots; emergency route chart markers are emergency-luminaire glyphs.

### Panels (اللوحات)

- **Panel front elevation**: enclosure with panel name + Ik/busbar summary, centered incomer, L1/L2/L3/N/PE busbar bars, DIN rows with rails, breaker glyphs per circuit (MCB/RCD/RCBO/MCCB/ACB shapes with phase stripes, terminals, toggle, test button), failed circuits outlined in red, spare ways as blank modules, phase legend. Wide panels scroll horizontally at a minimum module width.
- Slot model follows the Phase 4 enclosure estimate: 1P MCB = 1 module, 3P MCB = 3, RCBO/RCD way = 2 (1P) / 4 (3P), MCCB = 4, ACB = 8; spare ways from `modules_with_spare − modules_used`.
- Panel results screen: elevation above the phase-balance bars (now a proper bar chart with average marker); **tapping a breaker opens its circuit detail** (breaker glyph, protection checks, cable cross-section, B/C/D curve chart with operating point).
- Panel editor: live elevation preview under the circuit list; tapping a breaker opens that circuit's editor. Before calculation, breaker ratings are estimated from load current (standard series) and flagged as estimated.
- Saved-panels list and SLD panel picker: panel-front thumbnails instead of generic icons.

### Calculator results (every result gets a diagram)

| Calculator | Diagrams |
| --- | --- |
| Cable sizing | Cable cross-section (cores, insulation, sizes), Ib/In/Iz coordination bars, breaker glyph, voltage-drop profile |
| Voltage drop | Voltage profile along the run with limit line, cable cross-section |
| Load schedule | L1/L2/L3 phase-balance bars with average marker, connected/demand/transformer bars |
| Lighting (lumen) | Room plan (top view) with luminaire positions, target vs achieved lux bars |
| Point grid / layout | Room plan with actual positions and type glyphs, Emin/Eavg/Emax bars (heatmap remains on the dedicated screens) |
| Emergency lighting | Emergency luminaire glyph, Emin/Emax bars, battery discharge curve (route profile chart remains) |
| Fault level | Fault-current decay/asymmetry curve (Ik/ip/κ), Ik/ip/source bars |
| Panel design | Phase-balance bars, fault decay curve, passed/failed circuit bars (+ full elevation on the panel screen) |
| Transformer | Transformer glyph with load bar, demand/selected/efficiency bars |
| Generator | Generator glyph, running/starting/peak/selected bars |
| UPS | UPS glyph + load bar, battery discharge curve, 12 V block/string diagram |
| PF correction | Power triangle before/after (P, Q1→Q2, S, φ), capacitor step blocks, current before/after bars |
| Earthing | Soil layers + rods + resistance rings diagram, actual vs target/max-Ra bars |
| SLD generation | Feeder pass/fail summary bars (the SLD drawing itself remains primary) |
| Detector layout | Detector glyph + area/spacing coverage bars (coverage plan remains primary, markers enriched) |
| Fire loop | Loop ring with panel/devices/isolators, end-voltage bars |
| Fire battery | Discharge curve (standby then alarm segment), battery blocks, Ah bars |
| Sounder coverage | Sounder horns with sound waves + coverage circles, required vs min SPL bars |
| CCTV | Camera glyphs with FOV cones, PoE/storage bars |
| Access control | Door/reader/lock/controller diagram, current bars |
| Structured cabling | PSE → channel → PD diagram, channel/power bars |
| Site tests (insulation, loop, RCD, earth, continuity) | Test-instrument drawing + measured-vs-limit bars; loop test adds the breaker curve with operating multiple; continuity adds the cable section |
| Test session / checklist | Pass/fail/total bars (+ checklist glyph) |
| Unknown/future calculators | Fallback top-value bars |

### Enriched existing visuals (not duplicated)

- Phase 3 lux heatmap: type-specific luminaire glyphs.
- Emergency route chart: emergency-luminaire glyph markers.
- Phase 5 SLD painter: breaker symbol gained DIN terminals, toggle and contact detail (layout logic unchanged).
- Phase 6 detector plan: markers are detector glyphs (housing ring, sensing chamber, status LED) with index labels.
- Luminaire detail: polar I(θ) chart added beside the existing Cartesian chart.

## 4. PDF exports

- Generic result PDF (`pdf_export.dart`): diagram section after the results table — cable section, Ib/In/Iz bars, voltage profile, phase balance, power triangle, source/load bars, earthing diagram, battery curve, room plan, fire/ELV and site-test diagrams per calculator.
- Panel schedule PDF: panel front elevation (same slot model as the app) before the schedule table.
- Lighting PDF: room plan with luminaire markers, wall-margin inset and dimensions before the lux heatmap table.
- Detector plan PDF: markers enriched to detector glyphs matching the app.
- SLD PDF: breaker symbol enriched with terminals/toggle matching the app.
- PDF drawings are vector (`pw.CustomPaint` + positioned text); Arabic headings/captions use the bundled Noto Sans Arabic fonts, symbols/numbers inside drawings stay LTR.

## 5. Tests & verification

New `mobile/test/visuals_test.dart` (25 tests):

- Palette: phase colors distinct in light/dark.
- Widget smoke tests: every luminaire type and every seed luminaire, polar chart, room plan (incl. corridor/empty/invalid), all module kinds (active/inactive), breaker glyphs (families/phases/states/tiny widths), B/C/D curves, cable sections, source/capacitor/earthing/battery/fire/ELV/test-instrument visuals, bar/line charts (incl. empty data), `VisualFrame` — at small/medium/large widths in light/dark and RTL/LTR, asserting no render exceptions.
- Panel slot model unit tests: family/module widths (MCB 1, RCBO 2/4, 3P 3, MCCB 4, ACB 8), editor rating estimation, spare-way computation, row wrapping and slot ordering, `fromOutcome` parity with the Phase 4 DB-1 vector (13 modules used, 16 with spare, B16 RCBO lighting circuit).
- Panel front widget tests: renders, breaker tap reports the right circuit index, narrow-width scrolling, thumbnail.
- Dispatcher tests: results from the **real calculators** for all 29 calculator ids render at least one `VisualFrame`; representative results re-checked in dark theme/English; fallback and failed-result cases covered.
- PDF test: builds a document with result visuals (cable, PF, earthing, lighting), panel front and room plan; asserts a valid `%PDF` payload.

Results on 2026-12-04 (Flutter 3.50.1):

- `flutter analyze`: **0 errors, 0 warnings** (113 pre-existing/style infos, mostly deprecations and `prefer_const`).
- `flutter test`: **125 tests passed** (93 pre-existing + 25 visual + 7 BOQ), 0 failures.

Runtime verification on a device still rests with Mohamed's phone (no emulator in this VM), as with previous phases.

## 6. Limitations

- Breaker B/C/D curves are indicative standard bands, not manufacturer curves — the caption says to verify against manufacturer data for final coordination (consistent with the app's typical-data policy).
- Battery discharge and fault-decay curves are normalized engineering illustrations derived from the calculated endpoints (Ik/ip/κ, autonomy), not measured waveforms.
- Panel-front device families are inferred from rating/RCD/device-type; exotic devices (e.g. separate RCD + MCB pairs) are drawn as one RCBO-width way.
- PDF diagrams are simplified counterparts of the app drawings (fewer labels inside the canvas for reliable Arabic shaping); all numbers remain in the PDF tables.
- The Phase 8 BOQ report pack still renders summaries/tables only; it can adopt `pdfResultVisuals`/`pdfPanelFront` in a follow-up.
- Drawings do not change any calculation; engineering-data verification remains gated on Mohamed's sign-off in `docs/TABLE_VERIFICATION.md`.
