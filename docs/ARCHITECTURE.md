# Electro Engineer — System Architecture

**Document version:** 1.0 — Phase 1  
**Status:** Implementation baseline  
**Source:** Electro Engineer Project Blueprint v1.0, §6–§8  
**Last updated:** 2026-12-04

---

## 1. Architecture Goals

1. **Correctness first:** engineering calculations live in a UI-independent engine with reference tests; the UI never computes engineering values ad hoc.
2. **Offline-first:** Phase 1 works fully offline; the future backend adds sync and collaboration without breaking offline use.
3. **Bilingual by construction:** Arabic RTL / English LTR and Dark/Light themes are shell concerns, not per-screen patches.
4. **Module-ready:** the 12-module product (PRD §4) maps to feature folders and engine packages from day one, so later phases add modules without restructuring.
5. **Traceability:** every result carries inputs, steps, assumptions, warnings, references, and engine version — in memory, in SQLite, in PDF, and (later) in PostgreSQL.
6. **AI isolation:** critical calculations never depend on a language model (Blueprint §7). The future AI Engineer reads engine results and licensed sources; it does not compute safety-critical values.

---

## 2. System Overview

Phase 1 ships two artifacts: the **Flutter mobile app** (with a Dart mirror of the calculation engine for offline use) and the **Python calculation engine** (reference implementation + test oracle). The FastAPI/PostgreSQL backend is designed now (DATABASE_SCHEMA.md) and built in later phases; Phase 1 code must not assume its presence.

```mermaid
flowchart TB
    subgraph Mobile["Mobile App — Flutter + Riverpod (Phase 1)"]
        UI["Presentation<br/>Screens, widgets, themes, l10n"]
        STATE["Application State<br/>Riverpod providers"]
        DOMAIN["Domain Layer<br/>Use cases, result models"]
        DARTENG["Dart Calculation Engine<br/>(mirror, offline)"]
        LOCALDB[("SQLite<br/>saved calcs, settings")]
        PDF["PDF Export<br/>(on-device)"]
    end
    subgraph Ref["Reference Implementation"]
        PYENG["Python Calculation Engine<br/>(source of truth for formulas)"]
        VECTORS["Shared Reference<br/>Test Vectors (JSON)"]
    end
    subgraph Future["Future Backend (Phase 2+ build)"]
        API["FastAPI API<br/>auth, projects, standards"]
        PG[("PostgreSQL<br/>+ pgvector")]
        FILES["S3-compatible<br/>file storage"]
        AI["AI / RAG Service<br/>(grounded, cited)"]
        PUSH["FCM Notifications"]
    end
    UI --> STATE --> DOMAIN --> DARTENG
    DOMAIN --> LOCALDB
    DOMAIN --> PDF
    VECTORS -. "must pass identically" .-> DARTENG
    VECTORS -. "must pass identically" .-> PYENG
    DOMAIN -. "future sync (REST/JSON)" .-> API
    API --> PG
    API --> FILES
    API --> AI
    API --> PUSH
    API --> PYENG
```

**Phase 1 reality:** only the Mobile + Reference boxes exist. The dashed sync edge is a designed seam: local result objects use the same JSON shape the future API will accept (DATABASE_SCHEMA.md §6), so sync is additive.

---

## 3. Technology Choices and Rationale

| Layer | Choice | Rationale | Alternatives considered |
|---|---|---|---|
| Mobile UI | **Flutter / Dart** | Single codebase for Android+iOS; strong RTL support; Blueprint §17 decision. | Native ×2 (cost), React Native (weaker RTL/PDF story) |
| State management | **Riverpod** | Compile-safe providers, testable without widgets, clean async/state separation. | Bloc (more boilerplate), Provider (less type safety) |
| Local storage | **SQLite** via `drift` (typed, migrations) or `sqflite` | Relational fit for saved calculations; WAL durability; offline standard. | Hive/Isar (less query/migration rigor) |
| Calculation engine (reference) | **Python 3.12**, stdlib-only core | Readable formulas, fast test iteration, reusable by future FastAPI backend; Blueprint §7. | TypeScript engine (splits backend language) |
| Calculation engine (on-device) | **Dart mirror**, pure functions | Offline + <100 ms latency; no platform channels; identical vectors enforce parity. | Calling Python on-device (fragile, heavy) |
| Backend API (future) | **FastAPI (Python)** | Same language as engine → engine imported directly, no re-implementation; OpenAPI for free. | Node/Nest (second engine port), Django (heavier) |
| Backend DB (future) | **PostgreSQL** + `pgvector` | Relational integrity for projects/standards; vector search for future RAG in same DB. | MySQL (weaker JSON/vector), Mongo (weaker integrity) |
| File storage (future) | S3-compatible object storage | Drawings/PDFs/datasheets at scale; signed URLs. | DB blobs (cost/perf), local FS (no scale) |
| Notifications (future) | Firebase Cloud Messaging | Cross-platform push for sync/edition notices. | APNs/FCM raw (more ops) |
| PDF (Phase 1) | Dart PDF library with Arabic font embedding (evaluate `pdf` + `printing`) | On-device, offline; must shape Arabic correctly — validated by spike in Week 1. | Server-side PDF (breaks offline) |
| CI | GitHub Actions | Runs pytest + flutter test + vector parity on every PR. | Local-only testing (parity drift risk) |

Validate choices with the Phase 1 prototype: performance on a mid-range Android device, Arabic PDF shaping, and SQLite migration test are Week-1 spikes (Roadmap §3).

---

## 4. Repository Structure

Monorepo `electro-engineer/` (this workspace: `~/workspace/electro-engineer/`). Docs, engine, mobile, and CI live together so a formula change and its UI/vector updates land in one PR.

```text
electro-engineer/
├── docs/                        # Five core documents (this folder)
│   ├── PRD.md
│   ├── ARCHITECTURE.md
│   ├── DATABASE_SCHEMA.md
│   ├── ENGINEERING_RULES.md
│   └── DEVELOPMENT_ROADMAP.md
├── calculation_engine/          # Python reference engine (UI-independent)
│   ├── pyproject.toml
│   ├── src/electro_engine/
│   │   ├── __init__.py          # ENGINE_VERSION constant
│   │   ├── models.py            # Input/result dataclasses, Step, Warning
│   │   ├── validation.py        # Range checks, field-level errors
│   │   ├── units.py             # SI helpers, conversions
│   │   ├── cables.py            # Cable sizing (ENGINEERING_RULES §3)
│   │   ├── voltage_drop.py      # Voltage drop (§4)
│   │   ├── load_schedule.py     # Load schedule (§5)
│   │   ├── lighting.py          # Lumen method (§6)
│   │   └── data/                # Standard sizes, typical tables (flagged)
│   ├── tests/
│   │   ├── test_cables.py
│   │   ├── test_voltage_drop.py
│   │   ├── test_load_schedule.py
│   │   ├── test_lighting.py
│   │   └── vectors/             # Shared JSON vectors (source copy)
│   │       ├── cable_sizing.json
│   │       ├── voltage_drop.json
│   │       ├── load_schedule.json
│   │       └── lighting.json
│   └── README.md
├── mobile/                      # Flutter app
│   ├── pubspec.yaml
│   ├── lib/
│   │   ├── main.dart
│   │   ├── app.dart             # MaterialApp, theme, locale wiring
│   │   ├── core/
│   │   │   ├── theme/           # Light/Dark themes, tokens
│   │   │   ├── routing/         # go_router routes (PRD FR-NAV-01)
│   │   │   ├── l10n/            # AR/EN strings (ARB), formatters
│   │   │   ├── widgets/         # Shared form/result components
│   │   │   └── utils/           # Number formatting, validators (UI)
│   │   ├── engine/              # Dart mirror (pure Dart, no Flutter imports)
│   │   │   ├── engine_version.dart
│   │   │   ├── models.dart
│   │   │   ├── validation.dart
│   │   │   ├── cables.dart
│   │   │   ├── voltage_drop.dart
│   │   │   ├── load_schedule.dart
│   │   │   ├── lighting.dart
│   │   │   └── data.dart        # Mirrored standard tables
│   │   ├── data/
│   │   │   ├── local/           # SQLite (drift) schema, DAOs
│   │   │   └── repositories/    # SavedCalcRepository, SettingsRepository
│   │   └── features/
│   │       ├── shell/           # Bottom nav (Home/Projects/Tools/AI/Profile)
│   │       ├── dashboard/       # Home: search, quick calcs, recents, modules
│   │       ├── tools/           # Calculator catalog
│   │       ├── cable_sizing/    # Form + result screens, providers
│   │       ├── voltage_drop/
│   │       ├── load_schedule/
│   │       ├── lighting/
│   │       ├── saved/           # Saved list, detail, duplicate-&-edit
│   │       ├── projects/        # Phase 1 placeholder
│   │       ├── ai/              # Phase 1 placeholder
│   │       └── profile/         # Settings (language/theme/role/defaults)
│   ├── assets/
│   │   ├── fonts/               # Arabic-capable font (UI + PDF)
│   │   └── vectors/             # Synced copy of shared vectors (CI-checked)
│   └── test/
│       ├── engine/              # Dart vector parity tests
│       ├── widget/              # Form/result widget tests
│       └── integration/         # Save→restart→reopen flow
├── backend/                     # Future (Phase 2+): FastAPI app — not in Phase 1
│   └── README.md                # Pointer to DATABASE_SCHEMA.md
└── .github/
    └── workflows/
        ├── engine-ci.yml        # pytest + vector validation
        └── mobile-ci.yml        # flutter analyze/test + parity check
```

**Rules:** `mobile/lib/engine/` must not import Flutter. `calculation_engine/` must not import UI/backend frameworks. Feature folders never import each other directly; shared code goes to `core/` or `data/`.

---

## 5. Calculation Data Flow

Every calculation follows the same pipeline (Blueprint §6). The result object is the single source of truth for UI, storage, and PDF.

```mermaid
sequenceDiagram
    actor User
    participant Form as Calculator Form (UI)
    participant Val as Validation (engine)
    participant Eng as Engine (Dart mirror)
    participant Res as Result Object
    participant DB as SQLite
    participant PDF as PDF Generator
    User->>Form: Enter inputs (SI units shown)
    Form->>Val: validate(inputs)
    alt invalid
        Val-->>Form: Field errors (localized keys + ranges)
        Form-->>User: Inline messages, Calculate blocked
    else valid
        Val-->>Eng: Validated inputs
        Eng->>Eng: Compute + engineering checks
        Eng->>Res: Build result {inputs, steps, assumptions,<br/>warnings, references, engineVersion, outputs}
        Res-->>Form: Navigate to Result screen
        User->>DB: Save (optional)
        User->>PDF: Export (optional, renders from Res only)
    end
```

### 5.1 Result object contract

```jsonc
{
  "id": "uuid",
  "calculatorType": "cable_sizing | voltage_drop | load_schedule | lighting",
  "engineVersion": "1.0.0",
  "createdAt": "2026-12-04T10:00:00Z",
  "title": "Cable Sizing — 2026-12-04 10:00",
  "inputs": { /* exact validated inputs, SI units, incl. defaults applied */ },
  "outputs": { /* headline values, e.g. selectedSizeMm2, voltageDropPercent */ },
  "steps": [
    { "key": "design_current", "titleKey": "step.designCurrent",
      "equation": "Ib = P / (√3 · V · pf)",
      "substitution": "Ib = 15000 / (1.732 × 400 × 0.85)",
      "value": 25.47, "unit": "A" }
  ],
  "assumptions": [ { "key": "reference_method_c", "textKey": "assume.refMethodC" } ],
  "warnings": [ { "code": "VD_EXCEEDS_LIMIT", "severity": "warning",
                  "messageKey": "warn.vdExceeds", "params": {"limit": 5.0} } ],
  "references": [ { "method": "IEC 60364-5-52 method",
                    "verification": "typical_values_verify_licensed_edition" } ]
}
```

- Steps store equation + substitution as language-neutral strings plus `titleKey`/`messageKey` for localization; numbers stay numeric until rendering.
- Warnings carry stable `code`s (tests assert codes, not translated text).
- `engineVersion` is stamped from a single constant per engine; Python and Dart constants must match (CI check).
- The same JSON is stored in SQLite (`result_json`), rendered to PDF, and (future) posted to the API. No parallel result formats.

### 5.2 Validation split

- **UI validation** (instant feedback): required, numeric parse, basic range hint.
- **Engine validation** (authoritative): full ENGINEERING_RULES.md §7 ranges; returns structured field errors. The engine re-validates even if the UI passed — tests call the engine directly.
- Engineering checks (Ib ≤ In ≤ Iz, voltage-drop limit, imbalance, spacing) produce **warnings/verdicts**, not validation errors, unless the condition makes a result impossible.

---

## 6. Python ↔ Dart Mirror Synchronization

The Python engine is the **formula source of truth**; the Dart engine is a line-for-line functional mirror. Parity is enforced mechanically, never by eyeballing.

1. **Single spec:** ENGINEERING_RULES.md defines every formula, constant, table, and rounding rule. Both engines implement the spec, not each other.
2. **Shared vectors:** `calculation_engine/tests/vectors/*.json` holds cases `{name, calculator, inputs, expectedOutputs, expectedWarningCodes, tolerance}`. CI copies/hashes this folder into `mobile/assets/vectors/` and fails if copies diverge.
3. **Dual test runs:** `pytest` (Python) and `flutter test` (Dart) execute the *same* vector files. Tolerances: currents/voltages ±0.01, percentages ±0.01 pp, sizes/counts exact, warning codes exact set.
4. **Version lockstep:** `ENGINE_VERSION` in Python `__init__.py` and Dart `engine_version.dart` must be equal; CI greps both. Any formula/table change bumps the version in both + adds/updates vectors in the same PR.
5. **Table mirroring:** standard breaker/transformer sizes, grouping factors, k-factors, UF table, and typical ampacities live in one Python `data/` module and one Dart `data.dart`; a CI script diffs their exported JSON dumps.
6. **Change protocol:** spec edit → Python change + vectors → Dart mirror → both CIs green → merge. A PR touching only one engine's formulas fails the parity job by design.

**Why not generate Dart from Python?** Codegen of engineering logic hides reviewability. Hand-mirrored pure functions + exhaustive vectors give stronger auditability for safety-relevant math, at acceptable cost for four calculators. Revisit if calculator count grows beyond ~15.

---

## 7. Offline-First Strategy

- **Phase 1:** 100% offline. All computation on-device (Dart engine), all persistence in SQLite, PDF on-device. No network permissions required for core flows; airplane-mode acceptance test (PRD AC-08) gates release.
- **Local DB design:** `saved_calculations` (id, title, type, created_at, engine_version, result_json, headline_json for list rendering) + `settings` (key/value). Writes are transactional; schema migrations are versioned and tested (DATABASE_SCHEMA.md §7).
- **Future sync (designed, not built):** local rows gain `sync_state` (local_only / pending / synced), `server_id`, `updated_at`, `deleted_at` (tombstone). Sync pushes result JSON to FastAPI; conflicts resolve last-write-wins per calculation with server audit copy retained. Standards data syncs down read-only with edition stamps; historical results keep their original edition/engine references forever (Blueprint §5).
- **Failure behavior:** sync failures never block calculation or local save; the UI shows sync state honestly (no fake “synced”).

---

## 8. Security and Privacy

**Phase 1 (on-device):**

- No accounts, no analytics, no ads SDKs, no network egress. Privacy posture is trivially strong: data never leaves the device except user-initiated PDF sharing via OS share sheet.
- SQLite file in app-private storage; rely on OS sandbox + device encryption. No secrets in code or assets.
- Input hardening: engine validates all ranges; PDF generation escapes user text (titles/names) to prevent layout injection.

**Future backend (requirements set now):**

- TLS everywhere; passwords hashed with Argon2id (never stored/logged in plaintext); short-lived access tokens + refresh rotation.
- Role-based authorization server-side (Student/Engineer/Professional/Admin); project membership checks on every project-scoped query.
- File uploads: type/size allowlists, virus scan, signed expiring URLs; drawings never publicly listable.
- Audit logs for standards edits, role changes, and project revisions (DATABASE_SCHEMA.md).
- Licensed standards content access-controlled per license terms; AI/RAG indexes only licensed/permitted text with citations.
- Backups: automated PostgreSQL backups + restore drills; RPO/RTO defined at backend launch.

---

## 9. Mobile Layering (Clean Architecture, pragmatic)

```text
Presentation (widgets, screens)  →  Riverpod providers (state, orchestration)
        ↓                                   ↓
Domain models (result object, inputs)  →  Engine (pure Dart) + Repositories
                                                ↓
                                        Data sources (SQLite DAOs)
```

- Widgets render state; they contain no engineering math and no SQL.
- Providers call engine + repositories; they map engine errors/warnings to localized UI state.
- Repositories hide SQLite; future API data source slots behind the same repository interfaces.
- Routing via `go_router`; theme/locale via Riverpod + `MaterialApp` wiring in `app.dart`; l10n via ARB files (`app_en.arb`, `app_ar.arb`) with a no-hardcoded-strings lint.

---

## 10. Future Backend Outline (for Phase 2 design)

FastAPI services mirror the module map: `auth`, `users/roles`, `projects`, `standards` (editions/clauses), `calculations` (imports the Python engine directly — the API never re-implements formulas), `products` (luminaires/datasheets), `reports`, `ai` (RAG over licensed content, pgvector). PostgreSQL schema: DATABASE_SCHEMA.md. The backend is out of Phase 1 scope; this outline exists so Phase 1 JSON contracts and IDs (UUIDs, engine versions) remain forward-compatible.

---

## 11. Architecture Decision Records (summary)

| ID | Decision | Consequence |
|---|---|---|
| ADR-01 | Python engine = source of truth; Dart = tested mirror | Formula changes cost 2 implementations + vectors; parity CI is mandatory |
| ADR-02 | Result object JSON is the universal contract (UI/SQLite/PDF/API) | No format drift; PDFs render from stored JSON exactly as saved |
| ADR-03 | Offline-first; backend additive | Phase 1 ships without accounts; sync designed into IDs/JSON from day one |
| ADR-04 | No LLM in calculation path, ever | AI explains/reviews engine outputs; safety math stays deterministic |
| ADR-05 | Typical tables flagged, licensed verification gated | Phase 1 usable for learning/preliminary work; professional release blocked until verification (Roadmap checklist) |
| ADR-06 | Monorepo (docs+engine+mobile+CI) | Atomic cross-cutting changes; single review surface for Mohamed |

Full ADRs, if expanded later, live in `docs/adr/`. Companion docs: PRD.md, DATABASE_SCHEMA.md, ENGINEERING_RULES.md, DEVELOPMENT_ROADMAP.md.
