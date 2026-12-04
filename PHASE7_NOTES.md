# Phase 7 — Working notes (merge / push guide)

## New files (Phase 7)

- `calculation_engine/site_testing.py` — 7 calculators + checklist banks
- `mobile/lib/core/calc/site_testing.dart` — Dart mirror + TestRecord/ChecklistItem models
- `mobile/lib/core/testing/test_records_repository.dart` — SharedPrefs repo (`test_records_v1`) + Riverpod notifier
- `mobile/lib/features/site/site_home_screen.dart`, `site_screens.dart`,
  `site_records_screen.dart` (recorder + checklist runner), `site_pdf.dart` (certificate)
- `backend/app/routers/testing.py` — `/testing/*` + `/calculations/run` ids
- `tests/test_site_testing.py` (14), `tests/test_site_testing_api.py` (7),
  `mobile/test/site_testing_test.dart` (19)
- `PHASE7_REPORT.md`, this file

## Shared files touched (additive only)

- `calculation_engine/__init__.py` — site_testing imports + `__all__` entries
- `calculation_engine/reference_vectors.json` — vectors AF–AL appended (34 total)
- `tests/test_reference_vectors.py` — 7 calculator mappings
  (session summary imported as `session_summary` alias: pytest would
  otherwise collect `test_session_summary` as a test function)
- `knowledge_core/seed.json` — +IEC 60364-6 standard, +8 clauses,
  dataset `phase7-seed-1`; regenerated `mobile/assets/data/codes_seed.json`
  and `mobile/lib/core/calc/clause_links.dart` (generated — regenerate,
  don't hand-merge)
- `backend/app/schemas.py` — `TestingRequest` + 7 ids in pattern;
  `backend/app/routers/calculations.py` — 7 dispatch entries;
  `backend/app/main.py` — router + API 0.7.0
- `mobile/lib/core/calc/calc_result.dart` — 17 warning texts;
  `mobile/lib/features/calculators/widgets/result_view.dart` — ~47 value labels;
  `mobile/lib/core/l10n/app_strings.dart` — Phase 7 keys in ar + en
- `mobile/lib/features/dashboard/dashboard_screen.dart` — mod_site active,
  SiteHomeScreen route, phase7 badge (nested ternary — mind paren count)
- Docs: `docs/ENGINEERING_RULES.md` §11, `docs/TABLE_VERIFICATION.md`
  §2.27–2.31 + rows 47–52, `docs/DEVELOPMENT_ROADMAP.md` §13,
  `backend/README.md` endpoint rows, root `README.md` phase line

## Version sync points

Phase 7 bumped engine 1.4.0 → 1.5.0; the concurrent Elsewedy
integration then bumped to **1.6.0** and swept the same sync points
(result.py, reference_vectors.json, calc_result.dart, power_pdf.dart,
test assertions). Final state: 1.6.0 everywhere, dataset
`phase7-seed-1`. No 1.5.0 references remain.

## Concurrent-work watch-outs

- Elsewedy agent owns `cables.py`, `elsewedy.py`, `elsewedy_data.dart`,
  §2.26 + rows 39–46 in TABLE_VERIFICATION (Phase 7 rows renumbered
  47–52 to avoid collision). Its test sweep updated my Python test
  files' version assertions to 1.6.0 — verified consistent.
- A visuals workstream was mid-edit in `mobile/lib/core/visuals/` at
  Phase 7 close (analyzer errors there, files changing by the
  minute). Phase 7 files analyze clean; do not merge/push until the
  visuals workstream settles or exclude it deliberately.
- Push agent: include all Phase 7 files above; regenerate
  `codes_seed.json` / `clause_links.dart` if seed.json changed since;
  expected test counts: Python 331+, Dart 92+ (counts grow with
  Elsewedy/visuals merges).

## Deliberate simplifications

- Dart `values` encode booleans as 1/0 and omit null optionals
  (Phase 6 contract); session record rows live in `details["records"]`.
- Checklist item texts are English-only in the engine (both
  languages share them); UI group labels localised. Arabic item
  translation is a follow-up, not a blocker.
- Certificate PDF uses the existing font/printing stack; records
  table caps readings display at 3 entries per record.
