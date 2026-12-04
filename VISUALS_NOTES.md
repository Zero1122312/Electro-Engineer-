# Visual Upgrade — Merge & Integration Notes

Written 2026-12-04 by the visual-upgrade workstream. Read this before merging or extending the visual layer. Full inventory: `VISUALS_REPORT.md`.

## Ground rules followed

- **Additive / merge-safe:** new code lives in new files; edits to shared files are small, localized insertions (one import + one widget) so concurrent Phase 7 / Elsewedy / BOQ / push work merges cleanly.
- **Nothing pushed to GitHub** by this workstream.
- **No new dependencies.** Everything is `CustomPainter` (app) and `pw.CustomPaint` (PDF) on existing packages (`pdf`, `material_ui`).
- Existing Phase 3/5/6 visuals were enriched in place, not duplicated (heatmap glyphs, SLD breaker detail, detector glyphs, route-chart markers).

## New files

| File | Contents |
| --- | --- |
| `mobile/lib/core/visuals/visual_style.dart` | `VisualPalette`, `phaseColor`, `VisualFrame`, `VisualTextPainter`, `BarDatum`/`HorizontalBarChart`, `LineSeries`/`EngineeringLineChart`, `VisualLoadBar` |
| `mobile/lib/core/visuals/device_illustrations.dart` | All device drawings (luminaires, polar chart, room plan, module illustrations, breaker glyph/curves, cable section, sources, capacitor bank, earthing, battery blocks, fire/ELV, test instruments) |
| `mobile/lib/core/visuals/result_visuals.dart` | `ResultVisuals` dispatcher keyed by `CalcResult.calculator` |
| `mobile/lib/features/panels/widgets/panel_front_layout.dart` | Pure panel-front slot model (`PanelFrontLayout.fromOutcome` / `.fromPanel`) |
| `mobile/lib/features/panels/widgets/panel_front.dart` | `PanelFront`, `PanelFrontThumbnail` |
| `mobile/lib/features/calculators/pdf_visuals.dart` | `pdfResultVisuals`, `pdfPanelFront`, `pdfRoomPlan` |
| `mobile/test/visuals_test.dart` | 25 tests (see report §5) |
| `VISUALS_REPORT.md`, this file | Docs |

## Shared files touched (what changed, keep on merge)

- `mobile/lib/core/l10n/app_strings.dart` — appended `vis_*` keys (46 keys × ar/en) after the Phase 7 warning keys in both maps. Pure append; if another workstream also appends keys, keep both blocks.
- `mobile/lib/features/calculators/widgets/result_view.dart` — import + `ResultVisuals(result: result, strings: s)` inserted after the status row, before the results heading. This single insertion gives diagrams to every calculator screen **and** saved/project results.
- `mobile/lib/features/calculators/pdf_export.dart` — import + `pdfResultVisuals(...)` after the results table.
- `mobile/lib/features/panels/panel_pdf.dart` — imports + `pdfPanelFront(PanelFrontLayout.fromOutcome(panel, outcome), ...)` before the schedule table.
- `mobile/lib/features/lighting/lighting_pdf.dart` — import + room-plan section before the heatmap table.
- `mobile/lib/features/fire/fire_pdf.dart` — detector markers in the existing plan painter redrawn as glyphs (ring/chamber/LED). No layout change.
- `mobile/lib/features/power/power_pdf.dart` — SLD `breaker()` gained terminal/toggle boxes. No layout change.
- `mobile/lib/features/dashboard/dashboard_screen.dart` — `_Module.icon` (IconData) replaced by `_Module.illustration` (kind string); grid/AI-card/recent-results use `ModuleIllustration`; `_illustrationForCalculator` maps calculator ids to kinds. **Merge watch:** if a new module/calculator is added elsewhere, add its kind here and in `ModuleIllustration` (unknown kinds fall back to a bolt glyph, so nothing breaks).
- Hubs (`lighting_home_screen`, `power_home_screen`, `fire_home_screen`, `site_home_screen`, `tools_screen`) — card leading `Icon`s replaced by `ModuleIllustration` kinds.
- Luminaire screens — picker leading visual, detail hero + polar chart, form live preview, `room_fields.dart` selected-luminaire drawing.
- `mobile/lib/features/lighting/widgets/heatmap.dart`, `route_chart.dart` — marker drawing enriched; data/geometry untouched.
- `mobile/lib/features/fire/widgets/detector_plan.dart` — marker drawing enriched; coverage geometry untouched.
- `mobile/lib/features/power/sld_painter.dart` — `_breaker` symbol enriched; SLD layout untouched.
- `mobile/lib/features/panels/panel_results_screen.dart` — panel front inserted above phase balance; phase balance `LinearProgressIndicator`s replaced by `HorizontalBarChart`; breaker tap opens circuit-detail bottom sheet (glyph, checks, cable section, B/C/D curve). Existing per-circuit cards unchanged.
- `mobile/lib/features/panels/panel_editor_screen.dart` — panel-front preview after the circuit list; tries `fromOutcome(_collect(), _collect().calculate())`, falls back to `fromPanel` on any exception; breaker tap calls the existing `_editCircuit(index)`. **Merge watch:** the preview calls `_collect()` during build — if the editor's collect logic changes, keep it side-effect-free or move the preview computation into state.
- `mobile/lib/features/panels/panels_home_screen.dart`, `mobile/lib/features/power/sld_screen.dart` — list leading icon replaced by `PanelFrontThumbnail`.
- `docs/DEVELOPMENT_ROADMAP.md` — visual-upgrade status note appended (no history rewritten).

## Integration points for future work

- **New calculator?** Add a case in `ResultVisuals._buildVisuals` (app) and `_PdfVisuals.build` (PDF). Without one, the fallback top-value bars render, so results are never diagram-free.
- **New luminaire type?** Add a branch in `_LuminairePainter` and a top-view glyph in `_RoomPlanPainter`/heatmap marker; unknown types draw the custom/default luminaire.
- **New module/hub card?** Add a `kind` branch in `_ModulePainter`; unknown kinds draw a bolt.
- **BOQ report pack (Phase 8):** currently tables/summaries only. To embed diagrams, call `pdfResultVisuals(result, s, font, fontBold, dir)` per calculation summary and `pdfPanelFront(...)` per panel schedule — both are self-contained `pw.Widget`s.
- **Drawing Studio (Phase 9 proposal):** `RoomPlan`, `LuminaireIllustration`, detector glyphs and `PanelFrontLayout` are reusable canvas pieces; the slot model is already UI-independent.

## Conventions to keep

- Diagrams render LTR (drawing convention) inside RTL UI; localized text stays in Flutter widgets/`pw.Text`, never shaped inside painters except short LTR symbols/numbers.
- Phase colors come only from `phaseColor(...)` / `VisualPalette.phase(...)` (app) and `_phasePdfColor` (PDF) — do not hard-code phase colors elsewhere.
- Every diagram goes in a `VisualFrame` with a localized title and semantics label; numbers stay in tables too.
- Painters must stay stateless and cheap: no per-frame allocations beyond path building; frames already wrap children in `RepaintBoundary`.
- Panel module widths: MCB 1P=1 / 3P=3, RCBO 2/4, MCCB=4, ACB=8 — keep in sync with the Phase 4 enclosure estimate in `panel_design.dart` if that ever changes.

## Verification state at handoff (2026-12-04)

- `flutter analyze`: 0 errors, 0 warnings (113 infos, pre-existing deprecations + style).
- `flutter test`: 125 passed, 0 failed (93 pre-existing + 25 visual + 7 BOQ).
- During this workstream the concurrent BOQ files briefly carried 16 analyzer errors (const map with double keys in `boq.dart`); the BOQ workstream fixed them itself — final tree is clean. No visual-workstream file was touched by that.
- Device runtime check remains Mohamed's phone (no emulator/KVM in this VM), per previous phases. If a screen crashes, a screenshot is enough to diagnose.

## Known limitations / follow-ups

- B/C/D curves, battery discharge and fault-decay curves are indicative illustrations from calculated endpoints, captioned as such — not manufacturer/measured data.
- PDF diagrams are simplified vs the app (label density limited by Arabic shaping in canvas text).
- Panel-front family inference: rating > 630 A → ACB, > 125 A → MCCB, RCD present → RCBO; separate RCD+MCB pairs draw as one RCBO-width way.
- `BreakerGlyph(width: double.infinity)` is used inside the panel front's finite `Positioned` slots — covered by widget tests at 200/360/720 px widths.
