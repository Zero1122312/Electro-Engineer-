# Phase 2 notes for the Phase 1 build-fix agent

Phase 2 (Knowledge Core) was built additively in parallel. Findings
from validating Phase 2 Dart in a scratch copy (Flutter 3.50.1) that
also affect the Phase 1 build — **these are yours to fix/push; Phase 2
did not touch them**:

1. **`intl` version conflict (likely CI root cause):** `pub get` fails
   with the current stable SDK — `flutter_localizations` requires
   `intl ^0.20.3`, pubspec pins `^0.19.0`. Fix: `intl: ^0.20.3`.
2. **`TextDirection` shadowing:** intl 0.20 exports its own
   `TextDirection`, breaking `TextDirection.ltr` in files importing
   intl. Phase 2 files already use
   `import "package:intl/intl.dart" hide TextDirection;`.
   **Still broken:** `lib/features/dashboard/dashboard_screen.dart`
   (line ~181, Phase 1 code) needs the same `hide TextDirection`.
3. **`constants.dart` const maps:** Dart 3.50 rejects `const` maps
   with `double` keys (`const_map_key_not_primitive_equality`, 84
   errors in `ampCuPvc` etc.). Fix: `const` → `final` on the four
   ampacity maps + `ufTables` (values unchanged; check for `const`
   usages downstream — `utilizationFactor` etc. read them at runtime,
   so `final` is safe).

With those three fixes applied in a scratch copy: `flutter analyze`
= 0 errors (34 info-level deprecations from the new SDK, incl.
`material.dart` deprecation notices), `flutter test` = 22/22 passed
(7 Phase 1 + 15 Phase 2).

## What Phase 2 changed in shared files (merge awareness)

- `mobile/pubspec.yaml`: +1 asset line (`assets/data/`) only.
- `mobile/lib/core/calc/calc_result.dart`: +`clauseRefs` field
  (default `const []`, JSON round-trip) — backward compatible.
- 4 calc files: +1 import, +1 `clauseRefs:` argument each.
- `result_view.dart`: +clause-chips section, +SaveToProjectButton.
- `dashboard_screen.dart`: codes/project modules activated + routes,
  phase-2 badge for those two cards.
- `app_strings.dart`: appended Phase 2 keys (ar+en) at map ends.
- `projects_screen.dart`: placeholder replaced (per Phase 2 scope).
- Python: `CalculationResult.clause_refs` field + one kwarg per
  calculator; `tests/test_validation.py` expected key set updated for
  the additive field.
- New: `knowledge_core/`, `backend/`, `mobile/lib/core/codes/`,
  `mobile/lib/core/projects/`, `mobile/lib/features/codes/`,
  `mobile/lib/features/projects/{project_detail_screen,save_to_project_button}.dart`,
  `mobile/assets/data/codes_seed.json` (generated — regenerate via
  `python -m knowledge_core.export_seed` +
  `python -m knowledge_core.export_dart_links` after seed edits),
  `docs/TABLE_VERIFICATION.md`, `PHASE2_REPORT.md`, new tests.

Nothing was pushed to GitHub by Phase 2. When you push build fixes,
include the Phase 2 files (they are part of the same tree) — CI's
Python job runs `pytest tests -q` (now 136 tests; backend tests skip
cleanly without FastAPI, but CI should ideally install
`backend/requirements*.txt` — workflow edit is Mohamed's to paste).
