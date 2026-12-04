# Phase 13 Notes — merge guide for the push/APK workstream

Phase 13 (3D & Photometry) is additive over Phase 12. No
`flutter build` run, nothing pushed. Fold into the next
push/APK after Phase 12.

## Version bumps (already applied everywhere)

- Engine **1.12.0** (`calculation_engine/result.py`,
  `reference_vectors.json`, `mobile/lib/core/calc/calc_result.dart`,
  `mobile/lib/features/power/power_pdf.dart`)
- API **0.13.0** (`backend/app/main.py`)
- Codes dataset **phase13-seed-1** (`knowledge_core/seed.json`;
  regenerated `mobile/assets/data/codes_seed.json` +
  `mobile/lib/core/calc/clause_links.dart`)
- Verification gate: rows **57–60** added
  (`calculation_engine/verification.py`; regenerated
  `verification_data.dart` + `docs/SIGNOFF_DASHBOARD.md`).
  Totals: 60 rows / 8 signed / 52 open / 10 blocking / 17 high.
- Reference vectors **BH–BL** added (photometry import, UGR,
  daylight, DXF import, isolux); BF counts updated.

## New files

- `calculation_engine/photometry.py`,
  `calculation_engine/samples/synthetic_panel.ies`,
  `calculation_engine/samples/synthetic_downlight.ldt`
- `backend/app/routers/photometry.py`
- `tests/test_photometry.py`, `tests/test_photometry_api.py`
- `mobile/lib/core/calc/photometry.dart`
- `mobile/lib/features/lighting/photometry_import_screen.dart`,
  `daylight_screen.dart`, `widgets/room3d_view.dart`,
  `widgets/ugr_card.dart`, `widgets/polar_chart.dart`
- `mobile/test/photometry_test.dart`,
  `mobile/test/phase13_ui_test.dart`
- `PHASE13_REPORT.md`, this file

## Modified (additive)

- Engine: `luminaires.py` (photometry schema/helpers,
  `Luminaire.photometry`, `intensity_cd_phi`,
  `luminous_area_m2`), `lighting_design.py` (φ-aware point
  engine, `SPACE_TYPES.ugr_limit`, manufacturer-file warning),
  `drawing.py` (DXF import, plan `background`, inline
  `luminaire` on devices), `__init__.py` exports,
  `export_luminaires_dart.py` (emits `ugrLimit`; seed
  regenerated).
- Backend: `routers/lighting.py` (+ugr/daylight/isolux),
  `routers/drawing.py` (+import-dxf), `routers/calculations.py`
  + `schemas.py` (dispatch + pattern + `ugr_limit` +
  photometry fields), `main.py` (router + 0.13.0).
- Dart: `luminaire_models.dart`, `lighting_design.dart`,
  `drawing.dart`, `calc_result.dart` (warning texts),
  `luminaire_repository.dart` (keeps `manufacturer_file`
  status on add), `luminaire_seed.dart` (regenerated).
- UI: lighting screens (point-grid/layout 3D+isolux toggle,
  UGR card), `heatmap.dart`, `lighting_pdf.dart` (3D + isolux
  pages, `lightingPdfBytes()`), `drawing_editor_screen.dart`
  (DXF import, background rendering, repository luminaire
  picker with inline-JSON embedding), `drawing_pdf.dart`,
  `result_visuals.dart`, `result_view.dart` (Phase 13
  `valueMeta`), `app_strings.dart` (~135 new keys AR/EN).
- Docs: `docs/TABLE_VERIFICATION.md` §2.36–2.39 + rows 57–60,
  `docs/ENGINEERING_RULES.md` §16, `docs/DEVELOPMENT_ROADMAP.md`
  §20, `README.md`, `backend/README.md`.

## Watch-outs when merging

- `mobile/lib/core/lighting/luminaire_seed.dart` is generated
  by `calculation_engine/export_luminaires_dart.py` — if you
  regenerate, keep the `ugrLimit` emission (already in the
  exporter). `SpaceType.ugrLimit` also has a map fallback, so
  either way works.
- Plan JSON now may carry `background` and device-level
  `luminaire` — older saved plans load unchanged (both
  optional).
- No new pub dependencies; import UI is paste-text based.
- Tests at handoff: Python **485 passed**, Dart **241
  passed**, `flutter analyze` 0 errors / 0 warnings.
- Runtime verification still rests on Mohamed's phone test
  (no emulator in VM) — the 3D view and import flow are the
  screens to eyeball first; ask for crash screenshots.
- Sign-off rows 57–60 are Mohamed's (UGR method/limits is
  high priority). Until rows 1–10 sign, releases stay
  preliminary/educational per the gate.
