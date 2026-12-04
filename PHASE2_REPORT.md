# Electro Engineer — Phase 2 Report (Knowledge Core)

**Date:** 2026-12-04 · **Status:** Implemented (built in parallel with
Phase 1 build stabilisation, per Mohamed's direction)
**Companion docs:** `docs/DEVELOPMENT_ROADMAP.md` §9,
`docs/TABLE_VERIFICATION.md`, `backend/README.md`, `PHASE2_NOTES.md`

## 1. What was built

### 1.1 Codes Library foundation
- **Data model** (`knowledge_core/models.py`, Dart mirror
  `mobile/lib/core/codes/standard_models.dart`): `Standard` (id, AR/EN
  names, country, publisher, edition, status, topic tags) and `Clause`
  (standard ref, clause ref, topic, applicability, AR/EN title +
  originally-written summary, requirement kind, calculator links,
  verification status). Every entry carries an explicit verification
  state; clause detail defaults to `needs_licensed_verification`.
- **Seed dataset** (`knowledge_core/seed.json`, dataset version
  `phase2-seed-1`): **9 standards, 19 clauses** — IEC 60364-1/-4-41/
  -4-43/-5-52/-5-53/-5-54, EN 12464-1, Egyptian Code and SBC 401 at
  topic level. Metadata + original summaries only; **no reproduced
  code text or tables** (licensing rule). A test enforces that every
  clause-level entry stays flagged until licensed verification.
- **Search** (Python `knowledge_core/search.py`, exact Dart mirror
  `codes_search.dart`): Arabic-aware normalization (diacritic/tatweel
  stripping, ة/ه, ي/ى, أ/إ/آ folding), phrase + token scoring,
  filters by country/topic/status/verification/standard/calculator,
  deterministic ordering. One shared dataset: the Flutter app bundles
  a generated copy (`assets/data/codes_seed.json`); a test enforces
  byte-parity between the two.
- **Calculator ↔ clause linking:** every calculator result now
  carries `clause_refs` (cable → 523/433/434 topics; voltage drop →
  525; load schedule → 311/525; lighting → EN 12464-1 illuminance).
  Links are generated from the dataset on both sides
  (`calculation_engine/clause_links.py`,
  generated `mobile/lib/core/calc/clause_links.dart`) so Python and
  Dart cannot drift. The app shows clause chips under each result;
  tapping opens the clause detail.
- **App UI:** Codes Library screen (search + country/topic filters +
  standards list), clause detail, standard detail — AR RTL / EN LTR,
  dark/light, offline.

### 1.2 Local saved-projects model
- **Entity:** Project (name, client/site, jurisdiction, pinned
  standard edition, notes) with `SavedCalculation` entries (title,
  calculator id, full `CalcResult` JSON, timestamps).
- **Persistence:** repository interface + SharedPreferences-JSON
  implementation (no new dependencies while the build is being
  stabilised). Documented migration path: drift/SQLite behind the
  same interface, then backend sync. A load/create race found by
  tests was fixed (ready-future + merge-safe load).
- **UI:** Projects list (create/edit/delete), project detail
  (metadata, calculation list, open result, delete), and a
  "Save to project" button on every calculator result.

### 1.3 Backend skeleton
- FastAPI app (`backend/app/`): `/health` (engine + dataset
  versions), standards list/search/clause endpoints, projects CRUD
  (stdlib SQLite store), `/calculations/run` reusing the Python
  engine (single formula source), OpenAPI at `/docs`, 422 mapping for
  engine validation errors. Run instructions in `backend/README.md`.
  Smoke-tested live with uvicorn; 8 API tests.

### 1.4 Licensed-table verification pack
- `docs/TABLE_VERIFICATION.md` enumerates all Phase 1 tables and
  guidance values (Iz0 ×4, kg, kt, k factors, conductor constants, UF,
  size series, guidance defaults) with verification targets
  (IEC 60364-5-52/-4-43, Egyptian Code, SBC 401) and a sign-off
  checklist for Mohamed. It flags one real inconsistency to resolve
  during verification: `ENGINEERING_RULES.md` §3.4's printed ampacity
  column differs from the implemented engine data (e.g. Cu/XLPE
  120 mm²: doc 269 A vs engine 259 A) — engine values are the locked
  ones until licensed review decides.

## 2. Test results

| Suite | Result |
|---|---|
| Python (`pytest tests -q`) | **136 passed** (114 Phase 1 + 22 Phase 2: codes/search/linking/parity + API) |
| Dart (`flutter test`, Flutter 3.50.1) | **22 passed** (7 Phase 1 + 15 Phase 2: codes search AR/EN, clause refs + JSON round-trip, projects repository/notifier) |
| `flutter analyze` | 0 errors in Phase 2 code; Phase 1 findings handed to build agent (below) |
| Backend live smoke | uvicorn: `/health` + search verified |

Dart was validated in a scratch copy because the real tree's build is
owned by the build-fix agents; the three pre-existing Phase 1 issues
found during validation (`intl ^0.20.3` bump, `hide TextDirection` in
dashboard, `const`→`final` double-keyed maps in `constants.dart`) are
documented in `PHASE2_NOTES.md` — the first is the likely root cause
of the failed CI run.

## 3. Conflicts avoided (parallel-work discipline)

- Additive changes only: new modules/folders; Phase 1 calculator
  screens untouched; engine modules gained one field + one kwarg per
  calculator; shared files edited minimally (pubspec +1 asset line;
  result view +2 sections; dashboard routing for the two activated
  modules; l10n keys appended).
- No GitHub push, no `flutter build` — build agents own delivery.
- `FIX_NOTES.md` did not exist during this work; merge notes are in
  `PHASE2_NOTES.md` for the build agent.

## 4. Limitations (honest list)

- Codes seed is metadata/topic-level: no clause numbers or pages are
  claimed for Egyptian Code/SBC 401 until licensed review; IEC clause
  refs are structural topics, all flagged.
- Projects persistence is SharedPreferences JSON (fine for hundreds of
  projects; drift/SQLite + sync are the documented next steps).
- Backend has no auth yet and uses SQLite — both gated behind the
  roadmap §4.2 hosting/privacy decisions.
- Search is substring/token based (no stemming/fuzzy); Arabic folding
  covers the common orthographic variants.
- Ampacity/UF tables remain typical values pending
  `TABLE_VERIFICATION.md` sign-off; disclaimers unchanged.

## 5. Phase 3 proposal (Mohamed to choose)

**Option A — Lighting module depth (recommended first):**
point-by-point illuminance, luminaire database with manufacturer UF/
SHR data (fixes the §2.6 UF-table verification gap at its root),
uniformity (Uo) checks, emergency-lighting basics. Builds directly on
the Phase 1 lumen method + EN 12464-1 linking already in place.

**Option B — Panel design:**
panel schedules with breaker selection per circuit, phase balancing
across the panel, selectivity/breaking-capacity checks (needs the
fault-level module), panel BOQ. Larger scope; depends on protection
data that licensed verification (§2.4–2.5) should precede.

**Recommendation:** A first (smaller, completes a module end-to-end,
and its luminaire database strengthens the verification story), then B.
Either way, the table-verification sign-off (`TABLE_VERIFICATION.md`)
is the gate for any professional release.
