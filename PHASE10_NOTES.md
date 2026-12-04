# Phase 10 Notes — AI Engineer (for the push/merge agent)

Delivered 2026-12-04. Engine 1.8.0 → **1.9.0** (sync points:
`calculation_engine/result.py`, `reference_vectors.json`,
`mobile/lib/core/calc/calc_result.dart`,
`mobile/lib/features/power/power_pdf.dart` `engineVersionNote`, and
version assertions across `tests/*.py` + `mobile/test/*.dart` —
all swept). API version 0.9.0 → 0.10.0. Codes dataset
`phase9-seed-1` → `phase10-seed-1` (seed + generated mobile assets
regenerated; version assertions swept). **Do not run flutter
build; do not push from this workstream** — merge additively.

## Files added
- `calculation_engine/ai_engineer.py` — brief parser, design
  pipeline orchestrator (R1–R13), Codes Q&A, project Q&A, number
  guard, chat routing.
- `mobile/lib/core/calc/ai_engineer.dart` — Dart mirror (structured
  payloads in `details`; CalcResult values stay numeric-only).
- `backend/app/routers/ai.py` — `/ai/parse-brief`, `/ai/design`,
  `/ai/codes-qa`, `/ai/project-qa`, `/ai/chat` (key-gated LLM via
  `ELECTRO_AI_API_KEY` / `ELECTRO_AI_BASE_URL` / `ELECTRO_AI_MODEL`,
  stdlib urllib, number-guard post-check, rule-based fallback).
- `tests/test_ai_engineer.py` (32), `tests/test_ai_api.py` (10),
  `mobile/test/ai_engineer_test.dart` (30),
  `mobile/test/ai_screen_test.dart` (3 widget tests).
- `PHASE10_REPORT.md`, `PHASE10_NOTES.md`.

## Files edited (additive)
- `calculation_engine/__init__.py` — AI exports.
- `reference_vectors.json` — vectors AX–BA appended (49 cases);
  `tests/test_reference_vectors.py` — 4 dispatch mappings.
- `knowledge_core/seed.json` — `ai_design_package` added to
  calculator_ids of 6 clauses; dataset_version → `phase10-seed-1`;
  regenerated `mobile/assets/data/codes_seed.json` and
  `mobile/lib/core/calc/clause_links.dart`.
- `backend/app/schemas.py` — `AiRequest` + calculator pattern
  additions; `backend/app/routers/calculations.py` — dispatch;
  `backend/app/main.py` — router + version 0.10.0.
- `mobile/lib/features/ai/ai_screen.dart` — full rewrite (chat,
  brief form, design-package view, save-to-project, open in
  Drawing Studio). Includes two fixes found by widget tests:
  bubble/form content wrapped in transparent Material (ListTile
  ink), form maxHeight capped at 42 % of screen height (overflow
  on short screens).
- `mobile/lib/core/l10n/app_strings.dart` — AI strings AR+EN
  (note: duplicate `val_*` keys vs Phase 8/9 were deduped; the
  pre-existing entries won).
- `mobile/lib/features/calculators/widgets/result_view.dart` —
  valueMeta entries for AI headline values (duplicates vs Phase 8/9
  deduped the same way).
- `mobile/lib/core/calc/calc_result.dart` — `warn_ai_*` warning
  texts + engine 1.9.0.
- `mobile/lib/features/dashboard/dashboard_screen.dart` — AI module
  active, Phase 10 badge, `ai_*` → "ai" illustration mapping.
- Docs: `docs/DEVELOPMENT_ROADMAP.md` §17,
  `docs/ENGINEERING_RULES.md` §13, `docs/TABLE_VERIFICATION.md`
  §2.34 + sign-off row 55, `backend/README.md` AI endpoints,
  root `README.md` Phase 10 line.

## Verification (all green, 2026-12-04)
- Python: **419 passed** (`.venv/bin/python -m pytest -q`).
- Dart: **169 passed** (`flutter test`), `flutter analyze`
  **0 errors** (115 pre-existing info lints).
- Parity: vectors AX–BA identical both engines; sample office
  package BOQ 48,680.89 EGP in Python, Dart unit tests, and the
  widget test.

## Merge guidance
- Everything is additive over Phases 1–9; no Phase 1–9 calculator
  behaviour changed (only clause-link metadata + version stamps).
- If the Phases 1–9 push lands first, merge Phase 10 on top; the
  only shared files are the version sync points, strings,
  result_view metadata, dashboard, and docs — conflicts resolve by
  keeping both sides (Phase 10 additions are append-only there).
- Env for the optional LLM layer (backend only, never the app):
  `ELECTRO_AI_API_KEY`, optional `ELECTRO_AI_BASE_URL`
  (default https://api.openai.com/v1), `ELECTRO_AI_MODEL`
  (default gpt-4o-mini).
- Pending Mohamed sign-offs after this phase: rows 53 (BOQ seed
  rates), 54 (Drawing guidance), 55 (AI pipeline defaults).
- Next: Phase 11 — Project Manager depth (see PHASE10_REPORT.md §6).
