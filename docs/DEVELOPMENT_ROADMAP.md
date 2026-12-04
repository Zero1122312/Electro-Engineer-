# Electro Engineer — Development Roadmap

**Document version:** 1.0 — Phase 1  
**Status:** Execution plan (nothing publishes without Mohamed's decision)  
**Source:** Electro Engineer Project Blueprint v1.0, §12–§15, §18  
**Last updated:** 2026-12-04

---

## 1. How to Read This Roadmap

- Phases 0–9 map the Blueprint roadmap (§12) to concrete deliverables. **Phase 1 (this build)** is specified in executable detail (§3) with done-criteria tied to PRD acceptance criteria. Later phases are proposals with entry gates, not commitments.
- The Blueprint estimates 6–12 months for the complete system with a small-to-medium team (§12) — a planning estimate dependent on team size, standards licensing, and CAD/lighting-simulation complexity. Phase 1 is scoped to be shippable and verifiable on its own.
- **Release rule:** no phase publishes to app stores, and no calculation is presented for professional use, without Mohamed's explicit decision after the release checklist (§7) passes.

---

## 2. Phases 0–9 Map

| Phase | Name | Deliverable | Key contents |
|---|---|---|---|
| **0** | Discovery | Approved foundation documents | This five-document set (PRD, ARCHITECTURE, DATABASE_SCHEMA, ENGINEERING_RULES, ROADMAP); UX wireframes for shell + 4 calculators; risk analysis (§5). **Done when:** Mohamed approves documents + wireframes. |
| **1** | Foundation + Engineering Core (this build) | Mobile Foundation with 4 verified calculators | Flutter shell (5-tab nav, dashboard, AR/EN, themes), Python engine + Dart mirror, cable sizing / voltage drop / load schedule / lumen-method lighting, SQLite saved calculations, PDF export, shared test vectors + CI. Projects/AI placeholders. Detailed in §3. |
| **2** | Knowledge Core | Engineering Core (backend + Codes foundation) | FastAPI + PostgreSQL (DATABASE_SCHEMA.md), auth + roles, standards data model + admin ingestion, codes search (licensed content only), saved-projects sync design → build, calculation API reusing Python engine. Proposal in §4. |
| **3** | Lighting | Lighting Module | Luminaire database (manufacturers, datasheets, IES/LDT), point-by-point calculation, uniformity/UGR where data permits, room presets by activity, emergency-lighting basics. Lumen method remains as preliminary mode. |
| **4** | Power | Power Module | Full load/demand workflows, transformer/generator/UPS/capacitor sizing, fault-current + breaking-capacity checks, protection coordination basics, earthing calculators (IEC 60364-5-54 methods). |
| **5** | Panels | Distribution Module | MDB/SMDB/DB editors, circuit schedules, phase balancing UI, busbar/neutral/earth-bar sizing by verified method, breaker schedules, SLD generation (view/export). |
| **6** | AI | AI Engineer | RAG assistant over licensed/indexed content (pgvector), equation/step explanations, datasheet attribute extraction (review-gated), design-review findings with citations + verified/estimated/needs-review classification. Hard rule: no design approval, no invented code text. |
| **7** | Project Suite | Project Suite | BOQ takeoff (lighting/power/cable/panel/containment), costing where reliable pricing exists, calculation sheets + technical reports, PDF/Excel/CSV exports, project revisions + audit UI. |
| **8** | Advanced | Advanced Modules | Drawing Studio (PDF/DWG/DXF view → markup → symbols/quantities), Fire & ELV (per-system rules, e.g. NFPA 72 where applicable), Site & Testing (checklists, IR/continuity/earth/RCD tests, commissioning). |
| **9** | Release | Production Release | Security hardening + pen-test fixes, performance passes, store listings (AR/EN), privacy policy, specialist engineering review sign-off, staged rollout. Per-phase store releases may occur earlier (e.g., Phase 1 internal/beta) only by Mohamed's decision. |

Blueprint's “First Four Weeks” (§13) maps into Phases 0–1: Week 1 design/docs → Week 2 Flutter shell → Week 3 engine core + tests → Week 4 first calculators. This roadmap's Phase 1 extends that skeleton to four calculators + persistence + PDF, sequenced in §3.2.

---

## 3. Phase 1 — Detailed Plan (This Build)

### 3.1 Deliverables

1. **Docs:** the five core documents (Phase 0 output, prerequisite).
2. **Python calculation engine** (`calculation_engine/`): models, validation, 4 calculators per ENGINEERING_RULES.md, typical-data tables with verification flags, pytest suite.
3. **Shared reference vectors** (`tests/vectors/*.json`): ≥8 cases per calculator incl. edge/warning/rejection paths; ≥2 hand-verified cases per calculator.
4. **Flutter app** (`mobile/`): shell + dashboard + Tools catalog; 4 calculator form/result flows; Dart engine mirror; SQLite saved calculations + settings; AR/EN + Light/Dark/System; PDF export (AR RTL + EN LTR); Projects/AI placeholders; Profile/settings.
5. **CI:** GitHub Actions — Python tests, Flutter analyze/test, vector-parity + engine-version + table-mirror checks on every PR.
6. **QA evidence:** acceptance-criteria checklist (PRD §10) executed and recorded; airplane-mode + restart-persistence test logs; device matrix results.

### 3.2 Work sequence (dependency-ordered)

| Step | Work | Output / gate |
|---|---|---|
| 1.1 | Repo scaffold: monorepo layout (ARCHITECTURE.md §4), CI skeletons, l10n/theme tokens, routing | App boots to 5-tab shell in AR/EN, both themes |
| 1.2 | **Spikes (parallel):** Arabic PDF shaping with chosen library; SQLite (drift) migration test; mid-range Android perf baseline | Spike notes; PDF approach locked or fallback chosen before Step 1.6 |
| 1.3 | Python engine: models/validation/units + voltage drop (simplest) + vectors | pytest green; vectors format frozen |
| 1.4 | Python: cable sizing (incl. VD upsizing + optional SC check) + load schedule + lighting; full vector suite | All vectors green; hand-checks documented |
| 1.5 | Dart mirror engine + parity tests wired to same vectors | `flutter test` parity green; version/table CI checks active |
| 1.6 | Calculator UIs (form → result skeleton per PRD FR-CALC-04) ×4; dashboard/search/recents; placeholders | Widget tests green; AR/EN visual pass |
| 1.7 | Persistence: saved calculations (save/list/open/duplicate/delete+undo), settings (language/theme/role/defaults) | Integration test: save → restart → identical result |
| 1.8 | PDF export ×4 calculators ×2 languages; share sheet | PDF smoke tests + visual QA (RTL shaping, pagination) |
| 1.9 | Hardening: accessibility pass, 200% text-scale, tablet layout, error/empty states, performance vs NFR-PERF-01 | QA matrix complete |
| 1.10 | Acceptance run: PRD AC-01…AC-10 executed; defects fixed; Phase 1 demo to Mohamed | **Gate:** Mohamed's decision — internal beta / store submission / iterate |

Suggested staffing (small team): 1 Flutter engineer, 1 Python/engine engineer (may be same person sequenced), Mohamed as product + engineering reviewer. Solo execution follows the same order; Steps 1.3–1.5 must not be skipped or reordered after UI work begins (engine-first prevents UI-driven math drift).

### 3.3 Phase 1 done-criteria

Phase 1 is done **only when all** hold:

- [ ] PRD acceptance criteria AC-01…AC-10 pass with recorded evidence.
- [ ] Python + Dart vector suites green in CI on the release commit; engine versions equal; table mirrors identical.
- [ ] Airplane-mode full flow passes (calculate → save → export → restart → reopen) on Android + iOS.
- [ ] Arabic RTL + English LTR visual QA passed in Light + Dark on phone + tablet; no overflow at 200% text scale.
- [ ] PDFs for all 4 calculators verified in both languages (content + rendering).
- [ ] Verification flags for typical ampacity/UF values present in UI, results, and PDFs (ENGINEERING_RULES.md §1.4).
- [ ] No placeholder implies live functionality (Projects/AI copy honest; no fake data, no dead buttons).
- [ ] Mohamed has reviewed the build and decided the release path (internal / beta / store / iterate). **Nothing auto-publishes.**

### 3.4 Explicit non-goals (Phase 1)

Backend/accounts/sync, codes content, AI chat, panels/SLD, point-by-point lighting, BOQ/Excel, drawings, subscriptions, push. See PRD §5.2. Requests in these areas route to Phase 2+ planning, not Phase 1 scope creep.

---

## 4. Phase 2 Proposal — Knowledge Core

**Goal:** turn the offline calculator app into a synced engineering system with a trustworthy standards foundation — without weakening Phase 1's offline guarantees.

### 4.1 Codes Library foundation
- Standards data model live (DATABASE_SCHEMA.md §4): standards/editions/clauses with publisher, dates, status, requirement kind (mandatory/referenced/recommendation), source + license metadata.
- Admin ingestion workflow: metadata first; clause summaries authored originally; full licensed text only under confirmed license, access-controlled. Edition supersession flow (new edition → impact notices, historical results untouched).
- Search: by code/clause/topic, AR/EN keywords (PostgreSQL full-text + trigram); filters by jurisdiction/discipline; clause ↔ calculator linking (e.g., cable-sizing method → its governing clauses once verified).
- Comparison view across two editions/standards with differences highlighted (Blueprint §4.1).
- **Entry gate:** licensing path confirmed for at least one jurisdiction's content (Egyptian Electrical Code and/or IEC via licensed access). Without licensed content, Phase 2 ships the data model + metadata/search shell with clearly-labeled summaries only — never scraped standard text.

### 4.2 Backend + sync design
- FastAPI services: auth (Argon2id, token rotation), users/roles, projects + members, calculations API importing the Python engine (single formula source), standards read API, reports.
- PostgreSQL per DATABASE_SCHEMA.md with Alembic migrations; S3-compatible storage for attachments/reports; FCM for sync/edition notifications.
- **Saved-projects sync:** Phase 1 `saved_calculations` gain server sync (client UUID idempotency, `sync_state` machine, tombstones, last-write-wins + server audit). Projects (real CRUD) replace the placeholder: project pins `standard_edition_id`; calculations attach to projects; versions + audit trail visible.
- Offline remains first-class: sync failures never block local work; conflict UI is explicit.
- **Entry gates:** hosting + domain + store-account decisions by Mohamed; privacy policy drafted; backup/restore drill passed before any user data migrates.

### 4.3 Phase 2 done-criteria (sketch)
Auth + roles enforced server-side (tested); standards search returns only license-cleared content with edition stamps; Phase 1 local calculations sync losslessly (round-trip test); project CRUD + member permissions tested; offline flows still pass PRD AC-08.

---

## 5. Risks & Mitigations

From Blueprint §15, expanded with owner + concrete action. Owner key: **M** = Mohamed (product/engineering decisions), **E** = engineering owner (calculations/standards), **T** = technical owner (code/security/release). In Phase 1, M holds E+T unless delegated.

| ID | Risk | Impact | Mitigation | Owner / action |
|---|---|---|---|---|
| R-01 | Standards differ by jurisdiction/edition; wrong requirement applied | Unsafe/non-compliant designs | Separate requirements by jurisdiction + edition + scope; projects pin editions; results cite method + edition; defaults configurable (ENGINEERING_RULES §1.4) | E: maintain jurisdiction matrix; M: approve target editions |
| R-02 | Copyright/licensing breach (reproducing standard tables/text) | Legal exposure, store removal | Cite methods, use typical values flagged for verification; licensed text only under license; license metadata gates display | M: confirm licensing path before Phase 2 content; E: audit every table's provenance |
| R-03 | Calculation errors (formula/table/rounding bugs) | Wrong cable/breaker selections | UI-independent engine, shared vectors, hand-checks, specialist review, version stamps on every result | E: own vectors + hand-checks; T: parity CI must stay green |
| R-04 | Python↔Dart mirror drift | Offline results differ from reference | Single spec + same vectors + version/table CI checks; dual-change PR rule (ARCHITECTURE §6) | T: enforce CI; block single-engine formula PRs |
| R-05 | AI hallucinations (future phases) | Fabricated clauses, false approvals | RAG over licensed sources only, citations required, verified/estimated/needs-review labels, AI never approves designs or computes safety math | E+T: Phase 6 entry gate includes citation-coverage tests |
| R-06 | Arabic PDF shaping/RTL rendering fails in chosen library | Unusable Arabic exports | Week-1 spike (Step 1.2) with real Arabic strings; fallback library/server-render decision before UI build-out | T: spike report gates Step 1.8 |
| R-07 | Offline data loss / sync conflicts (Phase 2+) | Lost calculations, user distrust | Transactional SQLite, WAL, tombstones, idempotent sync, restore drills; Phase 1 airplane-mode gate | T: persistence integration tests; backup drill before sync launch |
| R-08 | Standards updates invalidate prior work silently | Historical results misread as current | Editions immutable; supersession shows impact notice; results keep original edition/engine stamps forever | E: edition-change playbook in Phase 2 |
| R-09 | Large CAD files / lighting-simulation complexity (Phases 3/8) | Performance failures, scope blowup | Separate processing, progressive loading, format/size limits; phone = view/markup first, not desktop-CAD replacement (Blueprint §4.9) | T: Phase 8 spike with worst-case files before committing |
| R-10 | Scope creep into Phase 1 (backend/AI/panels requests) | Late, unverified release | PRD §5.2 exclusions enforced; new requests logged to Phase 2+ backlog; engine-first sequence protected | M: sole scope-change approver |
| R-11 | Typical ampacity/UF values mistaken for licensed code values | Professional misuse | Persistent in-app + PDF verification flags; “preliminary” labeling; professional release blocked until licensed verification + specialist review (§7) | E: verification task before any professional positioning |
| R-12 | Store rejection (privacy, metadata, broken flows) | Release delay | Privacy-by-design Phase 1 (no accounts/analytics); store checklist in §7; beta track before production | T: pre-submission review; M: store accounts + listing approval |

---

## 6. Testing Strategy

### 6.1 Reference test vectors (core of the strategy)
- One JSON vector set per calculator in `calculation_engine/tests/vectors/` (format: ARCHITECTURE.md §6 / ENGINEERING_RULES.md §8): inputs, expected outputs, expected warning codes, tolerances, hand-check notes.
- The **same files** execute in Python (`pytest`) and Dart (`flutter test`). CI fails on: any vector mismatch, engine-version divergence, table-mirror divergence, or vector-copy divergence between engine and mobile assets.
- Coverage rule: ≥8 vectors/calculator (defaults, boundaries, upsizing paths, warning paths, rejections); every ENGINEERING_RULES §7 error code exercised; every warning code exercised. New formula behavior without a vector does not merge.

### 6.2 Test layers
| Layer | What | Tooling / gate |
|---|---|---|
| Engine unit | Formulas, validation, selection tie-breaks | pytest + Dart test; 100% vector pass required |
| Widget | Forms (validation messages AR/EN), result skeleton, placeholders, navigation | flutter test; golden files for result screens |
| Integration | Save → kill/restart → reopen identical; settings persist; duplicate-&-edit | flutter integration_test on Android + iOS |
| PDF | Generation smoke ×4×2 languages; text extraction contains inputs/steps/warnings; visual RTL check | Automated smoke + manual visual sign-off |
| Manual QA | PRD AC-01…AC-10 checklist; airplane mode; 200% text; tablet; AA contrast spot-checks | Recorded checklist per release candidate |
| Performance | NFR-PERF-01 budgets on mid-range Android (cold start, calc latency, 200-item schedule) | Profile build measurements logged |

### 6.3 CI (GitHub Actions)
- `engine-ci.yml`: Python lint + pytest (vectors) on `calculation_engine/**` changes.
- `mobile-ci.yml`: `flutter analyze`, Dart engine parity tests, widget tests, vector-hash + version + table-mirror checks on `mobile/**` changes.
- Branch rule: release branch requires both workflows green + Mohamed's approval. No `--no-verify` bypasses for engine changes.

### 6.4 Engineering review
Beyond automated tests: independent hand-verification of ≥2 vectors per calculator (documented in vector files), plus specialist review of ENGINEERING_RULES.md tables/formulas before professional release (§7). Test evidence (CI links, QA checklist, hand-check notes) is attached to the Phase 1 acceptance record.

---

## 7. Release Checklist

Applies to any external release (beta or store). **Nothing publishes without Mohamed's decision.** All boxes required unless Mohamed explicitly waives one in writing (waiver recorded with the release).

**Engineering correctness**
- [ ] Licensed-table verification completed: ampacities (§3.4) and UF values (§6.3) checked against licensed current IEC 60364-5-52 / Egyptian Electrical Code (and SBC 401 if Saudi positioning is claimed); data files updated + vectors re-run + engine version bumped. *Until this passes, releases are labeled preliminary/educational only.*
- [ ] Specialist engineering review signed off (formulas, defaults, warnings, guidance thresholds).
- [ ] Full vector suites green in Python + Dart on the exact release commit; hand-checks on file.

**Product & UX**
- [ ] PRD AC-01…AC-10 evidence attached; known-issues list reviewed by Mohamed.
- [ ] AR/EN store listings, screenshots (both languages/themes), app icon, support contact ready.
- [ ] In-app disclaimers + verification flags verified in UI and PDFs.

**Technical & store requirements**
- [ ] Privacy policy published (Phase 1: on-device only, no data collection — stated accurately); store data-safety forms match reality.
- [ ] Signed release builds (Android App Bundle + iOS archive); version/build numbers bumped; release notes AR/EN.
- [ ] Crash-free smoke on low/mid/high devices; upgrade-over-previous-version test (SQLite migration) passed.
- [ ] Google Play / App Store accounts, tax/banking (if paid), and review notes confirmed by Mohamed.

**Decision**
- [ ] Mohamed's explicit go decision recorded (channel: internal / closed beta / production; rollout % if staged).
- [ ] Rollback plan noted (previous build retained; SQLite migrations are forward-compatible with rollback build or rollback is store-halt only — stated explicitly).

---

## 8. Governance

- **Product owner:** Mohamed — scope, phase gates, release decisions, store accounts.
- **Engineering owner:** calculation rules, standards verification, vector hand-checks (Mohamed in Phase 1; specialist reviewer added before professional release).
- **Technical owner:** architecture, CI, security, releases (Mohamed or delegated engineer).
- Changes to ENGINEERING_RULES.md, PRD scope (§5), or this roadmap's gates require Mohamed's approval and a version bump in the affected document. Progress is tracked against §3.2 steps and §3.3 done-criteria; status reports cite CI/QA evidence, not estimates.

---

## 9. Phase 2 Status Update (2026-12-04)

Phase 2 (Knowledge Core) implementation started in parallel with the
Phase 1 build stabilisation, at Mohamed's direction. Delivered in this
increment (details in `PHASE2_REPORT.md`):

- **Codes Library foundation:** standards/editions/clauses data model
  (`knowledge_core/`), seed dataset (9 standards, 19 clauses: IEC 60364
  parts 1/4-41/4-43/5-52/5-53/5-54, EN 12464-1, Egyptian Code and
  SBC 401 at topic level), AR/EN keyword search with country/topic/
  status/verification/calculator filters, and calculator↔clause linking
  (every calculator result now carries `clause_refs`). Metadata +
  originally-written summaries only; all clause detail remains flagged
  `needs_licensed_verification` until licensed review.
- **Saved-projects local model:** Project entity (jurisdiction +
  pinned standard edition + calculations) with repository interface;
  Phase 2 persistence is SharedPreferences JSON (no new dependencies
  during build stabilisation); SQLite/drift migration is the documented
  next step. Projects UI replaces the placeholder; results can be saved
  into projects.
- **Backend skeleton:** FastAPI (`backend/`) — health, standards read
  API, projects CRUD (SQLite), calculation API reusing the Python
  engine, OpenAPI docs, pytest coverage. Auth/PostgreSQL/sync remain
  the gated next backend step (§4.2 entry gates unchanged).
- **Licensed-table verification pack:** `docs/TABLE_VERIFICATION.md`
  enumerates every Phase 1 table/guidance value with its verification
  target and a sign-off checklist for Mohamed as engineering reviewer.
  It also flags a doc↔engine ampacity discrepancy (§3.4 vs
  `units.py`) to resolve during verification.

Phase 2 done-criteria (§4.3) status: standards search returns only
metadata/summaries with edition stamps ✓; project CRUD tested ✓
(local + API); auth/roles and lossless sync NOT yet — they remain
behind the §4.2 entry gates (hosting/privacy decisions). Offline
Phase 1 flows unchanged ✓.

---

## 10. Phase 3 + 4 Status Update (2026-12-04)

At Mohamed's direction ("كمل بس شغل على كل المراحل"), Phases 3 and 4
were built in parallel with the Phase 1 build stabilisation (the app
is installed and running on Mohamed's phone).

**Phase 3 — Lighting depth** (details in the Phase 3 report):
point-by-point illuminance grids with heatmaps, luminaire photometry
database (seed + custom), photometric UF, layout assistant,
EN 12464-1 space-type targets, EN 1838 emergency-lighting checks,
lighting PDF reports, `/lighting` API.

**Phase 4 — Panel design** (details in `PHASE4_REPORT.md`):

- **Fault level:** Ik''/ip/κ from transformer uk% or utility fault
  data plus a supply cable chain (ohmic per-phase method, IEC 60909
  structure), 3-phase and 1-phase (L-N) fault values.
- **Panel schedules:** circuits with phase assignment + greedy
  balancing and a suggested reassignment, per-circuit demand,
  panel diversity, phase currents/imbalance, neutral-current estimate.
- **Protection checks per circuit:** Ib ≤ In ≤ Iz (Phase 1 cable
  rules reused), voltage drop, SC thermal withstand (far-end
  adiabatic with effective trip time), breaking capacity Icu ≥ Ik,
  disconnection-time check vs IEC 60364-4-41 structure (TN/TT/IT,
  MCB curve Ia thresholds, RCD fault-protection path incl. the TT
  Ra × Idn ≤ 50 V condition), RCD guidance, indicative selectivity
  by rating ratio.
- **Busbar + enclosure:** required/suggested busbar rating with
  derating, neutral-bar guidance, module-count enclosure estimate
  with spare capacity.
- **App:** Panels module (saved panels, editor with circuit dialog,
  results dashboard with phase-balance chart + check badges,
  save-to-project, Arabic panel-schedule PDF).
- **Backend:** `POST /panels/fault-level`, `POST /panels/calculate`
  (also via `/calculations/run`).
- Engine version 1.2.0; reference vectors P/Q/R lock Python↔Dart
  parity for the new calculators.

Phase 5 proposal (Mohamed's choice): **A — Power distribution depth**
(transformer/generator/UPS sizing, power-factor correction, earthing
calculators) or **B — Fire & ELV** (fire alarm basics, ELV systems).
Either way, the TABLE_VERIFICATION sign-off (now incl. §2.13 panel
values) gates any professional release.

---

## 10. Phase 3 Status Update (2026-12-04) — Lighting Depth

Phase 3 (Lighting depth, blueprint module 2) was built additively in
parallel with the Phase 1 APK build stabilisation, at Mohamed's
direction. Delivered (details in `PHASE3_REPORT.md`):

- **Photometry engine:** luminaire database (13 seed luminaires with
  typical analytic I(θ) distributions normalised to 1000 lm/klm +
  custom luminaires), point-by-point illuminance grids (direct +
  uniform interreflected component), photometric utilisation factor
  via the split-flux method (fixes the Phase 1 UF-table gap at its
  root), layout assistant (lumen start → grid-verified search meeting
  lux/U0/SHR targets), emergency-lighting checker (EN 1838 guidance:
  centre-line minimum, max:min ratio, max spacing, battery sizing),
  space-type targets linked to EN 12464-1. Python↔Dart parity locked
  by reference vectors I/J/K; engine version 1.1.0.
- **App:** Lighting hub (point-by-point, layout assistant, emergency,
  luminaire database, lumen method), lux heatmap + layout plan
  visualisations, route profile chart, custom-luminaire CRUD
  (SharedPreferences), lighting PDF report with heatmap table, AR/EN
  strings throughout, results save to projects with grid payloads.
- **Backend:** `/lighting/*` API — luminaire CRUD (seed read-only,
  custom persisted in SQLite), space-types, point-grid/layout/
  emergency endpoints reusing the engine; `/calculations/run` accepts
  the three new calculators.
- **Codes Library:** EN 1838 standard + 4 clauses added (dataset
  `phase3-seed-1`, 10 standards / 23 clauses); new calculators linked
  to EN 12464-1 / EN 1838 / Egyptian lighting topics.
- **Verification pack:** TABLE_VERIFICATION §2.9–2.12 + checklist
  rows 13–17 (seed photometry decision, split-flux UF comparison,
  EN 12464-1 targets, EN 1838 criteria) — professional release still
  gated on Mohamed's licensed sign-off.

### Phase 4 proposal — Panel Design (blueprint module 5)

Recommended next: panel schedules built on the Phase 1 load engine —
per-circuit breaker selection with the §3 coordination chain,
prospective fault-current estimation at the panel (transformer +
cable impedance), breaking-capacity verification, selectivity
indication between main and branch devices, phase-balance view per
panel, and a panel schedule PDF/BOQ export. Entry needs: verified
protection data (§2.1/§2.8 sign-off items) for breaking capacities;
fault-level inputs (utility Isc or transformer data) as explicit
design inputs. Alternative: Power-distribution depth (short-circuit
study, earthing calculator per IEC 60364-5-54) if Mohamed prefers
protection depth before panels.

---

## 11. Phase 5 Status Update (2026-12-04) — Power Distribution Depth

Phase 5 (power distribution depth, blueprint modules 3 + 6) was built
additively in parallel with the Phase 3–4 GitHub push/CI work, at
Mohamed's direction ("كمل بس شغل على كل المراحل"). Delivered (details
in `PHASE5_REPORT.md`):

- **Power calculators:** transformer sizing (loading target, growth,
  parallel units, typical losses/efficiency/annual loss energy, uk
  guidance, terminal Ik), generator sizing (running + largest-motor
  starting by method, step-acceptance, Xd″ voltage dip, fuel/runtime),
  UPS + battery sizing (autonomy, discharge/aging/temperature factors,
  12 V blocks/strings), PF correction (stepped bank, capacitor-duty
  breaker, resonance-order check with detuned-reactor guidance),
  earthing (rod/plate/grid resistance, required-rods search, TT/RCD
  Ra ≤ 50/Idn check feeding Phase 4 TT panels).
- **MCCB/ACB data:** extended incoming frames 800–3200 A with typical
  Icu, integrated into Phase 4 panel incoming selection + Icu check.
- **SLD generation:** structured data + SVG (Python) / CustomPainter
  (app) from a Phase 4 panel schedule; A4 landscape PDF sheet with
  feeder table.
- **App:** Power hub (load schedule + 6 entries), five calculator
  screens, SLD viewer; AR/EN strings; save-to-project + PDF via the
  shared result flow.
- **Backend:** `/power/*` API (API 0.5.0); `/calculations/run` accepts
  the six new calculators.
- **Codes Library:** dataset `phase5-seed-1` (26 clauses): 5-54:542
  earth electrodes, Egyptian earthing + power-source topics; Phase 5
  calculators linked.
- Engine version **1.3.0**; reference vectors S–X lock Python↔Dart
  parity. Python 242 tests, Dart 57 tests, all passing.
- **Verification pack:** TABLE_VERIFICATION §2.14–2.19 + checklist
  rows 25–31 — professional release still gated on Mohamed's licensed
  sign-off.

### Phase 6 proposal

- **A — Fire & ELV (recommended):** fire-alarm detector
  spacing/coverage guidance, loop + battery sizing, ELV load/UPS
  reuse (CCTV, access control, structured cabling counts).
- **B — Site & Testing:** insulation/earth-loop/RCD test-record
  calculators against Phase 4 limits, commissioning checklists and
  printable test certificates.

## 12. Phase 6 Status Update (2026-12-04) — Fire & ELV

Proposal A delivered (blueprint module 10). Engine **1.4.0**,
dataset `phase6-seed-1` (19 standards / 37 clauses), backend API
0.6.0. Tests: **277 Python + 73 Dart, all passing**; analyzer 0
errors/warnings.

### 12.1 Delivered

- **Engine** (`calculation_engine/fire_elv.py` + Dart mirror
  `mobile/lib/core/calc/fire_elv.dart`, parity vectors Y–AE):
  detector layout (EN 54-14 guidance bands, centred grid, corridor
  rule, beam/height warnings, plan coordinates), addressable loop
  design (capacity, isolators, quiescent/alarm currents, break-case
  voltage drop with cable-size recommendation), fire-alarm battery
  (24 h + 30 min × 1.25, charger sizing), sounder coverage
  (65 dB(A)/+5 dB/75 dB(A) criteria, VAD flag), CCTV budget (PoE
  classes, storage TB, UPS reuse), access-control budget
  (standby/peak currents, PSU + battery), structured cabling
  (90+10 m channel rules, PoE voltage-drop solver).
- **Codes Library:** 9 new standards (EN 54-14/-4/-3/-23, Egyptian
  fire code, TIA-568, IEEE 802.3, EN 60839-11, EN 62676) and 11 new
  clauses (metadata + original summaries, all
  `needs_licensed_verification`); calculator↔clause linking for all
  7 new calculators.
- **Backend:** `/fire/detector-layout|loop|battery|sounder` and
  `/elv/cctv|access-control|structured-cabling` endpoints +
  dispatch entries in `/calculations`.
- **App:** Fire & ELV module activated on the dashboard; hub with 7
  calculators; detector plan visualisation (coverage circles +
  numbered markers) and A4 plan PDF with detector schedule;
  save-to-project and generic PDF export via the shared ResultView;
  AR/EN strings throughout.

### 12.2 Limitations

- EN 54 spacing/battery/sounder values are guidance-level typical
  data pending Mohamed's licensed sign-off (TABLE_VERIFICATION
  §2.20–2.25, checklist rows 32–38); professional release stays
  gated.
- Loop voltage drop uses a lumped far-end alarm-current model, not
  per-device distributed simulation; manufacturer loop calculators
  remain authoritative for final design.
- Sounder model is open-area inverse-square with a flat room-loss
  allowance (no door/partition acoustics); detector layout covers
  rectangular rooms/corridors only (no voids, racks or sloped
  ceilings); CCTV storage is decimal-TB average-bitrate; access
  control does not model lock-cable voltage drop.

### 12.3 Phase 7 proposal

- **A — Site & Testing (recommended):** insulation-resistance,
  earth-fault-loop-impedance and RCD test calculators checked
  against Phase 4/5 limits (disconnection times, Ra×Idn ≤ 50 V),
  commissioning checklists, and printable test certificates
  (initial verification + periodic inspection records) reusing the
  PDF/report infrastructure.
- **B — BOQ & Reports (blueprint module 8):** bill-of-quantities
  generation from saved projects/panels (cables, devices, luminaires,
  detectors) with PDF/Excel export.
- **C — Drawing Studio (blueprint module 9):** 2D layout editor
  combining lighting plans, detector plans and SLDs on one canvas.

## 13. Phase 7 Status Update (2026-12-04) — Site & Testing

### 13.1 Delivered

- **Engine 1.5.0→1.6.0** (1.6.0 includes the concurrent Elsewedy
  Egyptian-reference integration): seven Phase 7 calculators —
  insulation-resistance evaluation (Table 6.1 bands, temperature
  correction), earth-fault loop impedance checking (Zs ≤ U0/Ia,
  80 % rule, RCD 50 V/IΔn criterion), RCD trip/ramp evaluation,
  earth-electrode fall-of-potential evaluation (62 % rule,
  seasonal factor), R1+R2 continuity expected values with Zs
  estimation, test-session summaries, and IEC 60364-6 commissioning
  checklists. Reference vectors AF–AL lock Python↔Dart parity.
- **Codes Library:** IEC 60364-6 added (20 standards / 45 clauses,
  dataset `phase7-seed-1`); seven verification clauses + Egyptian
  testing topic, all calculator-linked.
- **App:** Site & Testing module activated — five evaluator
  screens with pass/fail badges, a test-session recorder
  (locally persisted records, session summary saveable to
  projects), a checklist runner, and an Arabic/English test
  certificate PDF.
- **Backend 0.7.0:** `/testing/*` endpoints (seven calculators +
  structured checklist items) and the seven calculators on
  `/calculations/run`.

### 13.2 Limitations

- All test limits are guidance values pending licensed sign-off
  (TABLE_VERIFICATION §2.27–2.31, rows 47–52).
- No ring-final cross-connection (figure-8) continuity method, no
  insulation trend/PI-DAR analysis, no RCD type F/B waveforms, no
  electrode plateau (multi-point) analysis; records are local-only
  (no cloud sync or multi-user sign-off workflow yet).
- Checklist item texts are English in the engine; the app groups
  are localised but item wording awaits Arabic translation review.

### 13.3 Phase 8 proposal

- **A — BOQ & Reports depth (recommended):** quantity takeoff from
  saved projects (panel schedules → breakers/cables, lighting
  layouts → luminaires, detector plans → devices, test sessions →
  certificates), priced BOQ with unit rates and waste factors,
  PDF/Excel export, and a project report pack combining SLD,
  schedules and test certificates.
- **B — Drawing Studio:** 2D layout editor combining lighting
  plans, detector plans and SLDs on one canvas.
- **C — AI Engineer:** guided assistant over the Codes Library and
  calculators with cited clause references.

## 14. Phase 8 Status Update (2026-12-04) — BOQ & Reports

- **Status:** delivered (engine 1.6.0 → 1.7.0; Python 351 tests,
  Dart 125 tests, analyze 0 errors). See `PHASE8_REPORT.md`.
- **Delivered:** quantity takeoff from saved projects (panels →
  enclosures/incomers/breakers/RCDs/cables with waste, lighting →
  luminaires, fire/ELV → detectors/loops/batteries/cameras, power →
  transformer/generator/UPS/capacitors, earthing → rods/conductor);
  priced BOQ with a seed Egyptian rate library (editable budget
  estimates, pattern-generated cable/breaker rates), waste,
  contingency and optional VAT; cable schedule export; combined
  report pack (cover, contents, calculation summaries, panel
  schedules, cable schedule, BOQ, certificate summaries) as one
  Arabic/English PDF; BOQ CSV export in-app and `.xlsx` via the
  backend (`/boq/*` endpoints incl. a dependency-free XLSX writer);
  BOQ saveable to the project.
- **Limitations:** seed rates are typical market estimates, not
  live prices — every rate is editable and flagged for update
  before tender/purchase (sign-off row 53). Takeoff covers the
  mapped calculators; unmapped results are skipped with a warning.
  The report pack renders calculation summaries and tables, not
  the interactive diagrams; the in-app BOQ CSV is copied to the
  clipboard (xlsx is a backend endpoint). Accessory counts
  (conduit, boxes, trunking) are not yet derived from layouts.
- **Next — Phase 9 proposal (Drawing Studio):** a 2D floor-plan
  editor combining lighting layouts, detector plans and panel
  placement on one canvas, with device placement feeding the
  Phase 8 takeoff (accessories and cable routes), plus plan
  PDF/print export. Alternatives remain AI Engineer (guided
  assistant over the Codes Library) and Project Manager depth
  (multi-project dashboards, roles, sync).

## 15. Visual Upgrade Status Update (2026-12-04) — Drawings Everywhere

- **Status:** delivered (no engine change; Dart 125 tests incl. 25
  new visual tests, analyze 0 errors / 0 warnings). See
  `VISUALS_REPORT.md` and `VISUALS_NOTES.md`.
- **Trigger:** Mohamed's feedback that the app must not be
  text-only — drawings for panels, luminaires and everything.
- **Delivered:** a vector visual language (`CustomPainter`, no new
  dependencies, theme-aware light/dark, RTL-safe with LTR drawing
  convention): per-type luminaire drawings on picker/detail/form/
  room-field plus a polar I(θ) chart; a graphical panel front
  elevation (enclosure, incomer, phase-colored busbars, DIN rows
  of MCB/RCD/RCBO/MCCB/ACB glyphs, spare ways) on panel results
  and editor with breaker-tap circuit detail, thumbnails in panel
  lists; module illustrations replacing plain icons on the
  dashboard and all hubs; a diagram or chart on **every**
  calculator result (cable cross-section + Ib/In/Iz bars, voltage
  profile, phase-balance bars, PF power triangle, fault decay,
  battery discharge, earthing rod diagram, room plans, fire/ELV
  and site-test diagrams) via a `ResultVisuals` dispatcher shared
  by live and saved results; key diagrams embedded in the Arabic
  PDFs (generic results, panel elevation, lighting room plan,
  detector glyphs, SLD breaker detail). Phase 3/5/6 visuals
  enriched in place (heatmap glyphs, SLD breaker symbol, detector
  glyphs), not duplicated.
- **Limitations:** B/C/D curves, battery and fault-decay curves
  are indicative illustrations from calculated endpoints (not
  manufacturer/measured data); PDF diagrams are simplified vs the
  app; the Phase 8 report pack does not embed diagrams yet
  (`pdfResultVisuals`/`pdfPanelFront` are ready to adopt). Device
  runtime verification remains Mohamed's phone test, as before.
- **Next:** Drawing Studio (Phase 9 proposal above) can reuse
  `RoomPlan`, the luminaire/detector glyphs and the UI-independent
  `PanelFrontLayout` slot model.

## 16. Phase 9 — Drawing Studio (delivered 2026-12-04)

- **Status:** delivered (engine 1.7.0 → 1.8.0; Python 373 tests,
  Dart 136 tests, analyze 0 errors). See `PHASE9_REPORT.md`.
- **Delivered:** 2D floor-plan model (rooms rect/polygon, panels,
  circuits, six device kinds); auto-layout assist reusing the
  Phase 3 lighting grid + Phase 6 detector bands with 0.25 m snap;
  Manhattan cable routing (chain by distance from panel, drops +
  riser, bends) feeding the Phase 8 takeoff/schedule (routed
  lengths replace panel estimates for matching circuit names;
  trunking/conduit/junction-box/socket/switch quantities close the
  Phase 8 accessories gap); plan validation (containment, spacing,
  detector worst-point coverage, Ib vs In, Phase 4 panel checks
  with routed lengths, Phase 3 lux recomputation); SVG + DXF
  (R12 subset, per-system layers) export and A4/A3 plan PDF;
  Flutter canvas editor (pan/zoom, palette placement, drag with
  snap, circuit assignment, validation badges, routed overlay,
  lux heatmap); `/drawing/*` API (0.9.0). Vectors AS–AW.
- **Limitations:** Manhattan routing is an estimate (no obstacle
  avoidance, no shared-trunking optimisation); lux validation uses
  the majority luminaire type per room; DXF symbols are
  circle+text, not CAD blocks; guidance values pending Mohamed's
  sign-off (TABLE_VERIFICATION §2.33, row 54). Device runtime
  verification remains Mohamed's phone test.
- **Next (Phase 10 proposal):** AI Engineer — a natural-language
  design assistant over the engine + Codes Library: describe a
  space/load in Arabic or English, get a proposed design (lighting
  layout, panel, cable sizes) with every number produced by the
  existing calculators and cited to library clauses; guided
  Q&A over saved projects; no free-form engineering numbers
  outside the engine.

## 17. Phase 10 — AI Engineer (delivered 2026-12-04)

- **Status:** delivered (engine 1.8.0 → 1.9.0, API 0.9.0 → 0.10.0,
  codes dataset `phase10-seed-1`; Python 419 tests, Dart 169 tests,
  analyze 0 errors). See `PHASE10_REPORT.md`.
- **Delivered:** rule-based AR/EN brief parser (dimensions, space
  type, loads with hp conversion, sockets, supply, fault data;
  Arabic-Indic digits; missing essentials returned as questions,
  never guessed); design pipeline orchestrator (fault level →
  lighting layout → plan devices → detector layout → load schedule
  → panel pass 1 → Manhattan routing → Elsewedy cable sizing →
  final panel design with balance suggestion + upsize loop → plan
  validation → feeder with minimum-size rule → BOQ takeoff/pricing/
  cable schedule) returning one design package whose every number
  traces to a result_id (R1–R13) with clause refs; Codes Library
  Q&A (synonym-expanded search, answers assembled from library
  summaries only, always cited); project Q&A (deterministic lookups
  over stored results: incomer, failed circuits, cable sizes, BOQ
  total, demand, lighting, equipment, summary); number guard that
  strips any LLM sentence containing numbers absent from tool
  outputs; backend `/ai/*` API with key-gated `/ai/chat` (rule-based
  fallback without a key or on any LLM error); Flutter AI Engineer
  chat module (AR/EN RTL, free text + brief form, design-package
  view with plan preview, BOQ summary, per-calculator sections,
  save-to-project, open-in-Drawing-Studio, follow-up chips),
  fully offline. Vectors AX–BA.
- **Limitations:** the parser covers the documented load/space
  vocabulary — unusual phrasings fall back to missing-field
  questions or the brief form; the pipeline designs one space per
  brief (multi-room = one package per room); generic-load circuit
  lengths are centre estimates until placed on a plan; pipeline
  guidance defaults (socket 200 W/demand 0.5, grouping limits,
  incoming spare 1.25, feeder minimum 4 mm², parser pf/demand
  defaults) pending Mohamed's sign-off (TABLE_VERIFICATION §2.34,
  row 55). The LLM layer is backend-only and optional; the app
  never calls it directly. Device runtime verification remains
  Mohamed's phone test.
- **Next (Phase 11 proposal):** Project Manager depth — tasks and
  milestones per project, site-progress tracking linked to the
  Phase 7 test sessions/certificates, document register (report
  packs, plans, certificates), and a multi-project dashboard
  (status, BOQ totals, open failed checks, upcoming milestones).

## 18. Phase 11 — Project Manager depth (delivered)

- **Status:** delivered (engine 1.9.0 → 1.10.0, API 0.10.0 → 0.11.0;
  Python 434 tests, Dart 180 tests, analyze 0 errors). See
  `PHASE11_REPORT.md`.
- **Delivered:** project model upgrade (tasks with status/weight/
  due dates/linked results, milestones, per-system site-progress
  entries, pending sign-off rows — persisted in the existing
  project store, backward-compatible JSON); progress computation
  (weighted task %, latest-per-system site %, overall mean),
  schedule health (on-track/at-risk/overdue/no-schedule from
  milestone dates + task state), open-issues rollup (failed
  calculations, overdue/blocked tasks, pending sign-offs; failed
  circuits/records as detail); auto-collected versioned document
  register (report packs, BOQs, plans, certificates, design
  packages); multi-project dashboard (progress rings, health
  chips, BOQ/demand totals, alerts, next milestone); Arabic/
  English progress-report PDF (summary, milestone timeline, task
  table, site bars + series, register, issues); backend
  `/projects/*` PM extensions (tasks/milestones/site-progress
  CRUD, sign-offs, status, register, progress report, dashboard
  summary) + `pm_*` calculators on `/calculations/run`. Vectors
  BB–BE.
- **Limitations:** PM guidance defaults (50 % in-progress, 14-day
  at-risk window, 80 % threshold, equal task/site weighting)
  pending Mohamed's sign-off (TABLE_VERIFICATION §2.35, row 56);
  site percentages are self-reported entries; task↔result links
  are recorded but do not auto-complete tasks; no assignees,
  comments or notifications yet. Device runtime verification
  remains Mohamed's phone test.
- **Next (Phase 12 proposal):** Launch — release signing and
  store readiness (Play listing assets AR/EN, screenshots from
  the visuals library, privacy/data-safety declarations),
  onboarding (first-run tour, sample project), the licensed-table
  verification gate checklist (TABLE_VERIFICATION rows 1–56
  burn-down with Mohamed), crash-reporting hooks, and the
  PostgreSQL/drift persistence migration path.

## 19. Phase 12 — Launch prep (delivered; blueprint complete)

- **Status:** delivered (engine 1.10.0 → 1.11.0, API 0.11.0 →
  0.12.0, app version 1.0.0+1; Python + Dart tests green, analyze
  0 errors). See `PHASE12_REPORT.md`.
- **Delivered:** first-run onboarding tour (5 pages AR/EN +
  disclaimer), one-tap sample project (Phase 10 office design +
  PM seed), illustrated empty states, brand assets (icon +
  adaptive icon + splash, generated by
  `tools/make_brand_assets.py`), local error log with global
  handlers and friendly error screen (no third-party SDK),
  backend structured JSON logging with request ids, the
  licensed-table gate as data (`calculation_engine/verification.py`
  + Dart mirror, vectors BF/BG) with an in-app Verification
  screen and `docs/SIGNOFF_DASHBOARD.md`, release documentation
  (`RELEASE_CHECKLIST.md`, `docs/STORE_LISTING.md` with labeled
  screenshot mockups in `docs/store-assets/`), and the
  SharedPreferences → SQLite migration core behind a default-off
  flag (`docs/PERSISTENCE_MIGRATION.md`).
- **All 12 blueprint modules are now delivered.** Remaining
  before a production store release is Mohamed-side: sign-off
  rows 1-10 (release gate), upload keystore + Play Console
  account, real device screenshots, and his phone runtime test.
- **Post-launch backlog:** multi-space AI briefs, Gantt view,
  DXF CAD blocks, live price feeds for BOQ rates, drift switch
  (flag flip), crash-reporting SDK decision, tablet screenshot
  sets, iOS build/signing.

## 20. Phase 13 — 3D & Photometry (DIALux-class lighting depth)

- **Status:** delivered (engine 1.11.0 → 1.12.0, API 0.12.0 →
  0.13.0, codes dataset phase13-seed-1; Python 484 tests green,
  Dart mirror + UI tests per PHASE13_REPORT.md). Mohamed's
  request: 3D engineering drawing like DIALux evo + the
  highest-value DIALux features (photometric files first).
- **Delivered:** IES LM-63 + EULUMDAT parsers (symmetry
  expansion, bilinear I(θ, φ), zonal flux; imported luminaires
  join the library and drive point-by-point + split-flux UF
  with file photometry); UGR glare rating (CIE 117 Guth
  position index, flux-balance Lb, EN 12464-1 task limits);
  isometric 3D false-colour room view (floor grid + wall
  illuminance bands, rotate/zoom, PDF export) with marching-
  squares isolux overlays; DXF import (units/calibration,
  room detection, tracing background in Drawing Studio,
  round-trips with our DXF export); BRE daylight factor with
  sky/external/internal split + simplified EN 15193 LENI;
  Codes Library additions (CIE 117, EN 15193-1, EN 17037);
  sign-off rows 57–60.
- **Not DIALux:** implemented from published standards/formats
  only; no ray-traced rendering (mobile false-colour 3D is the
  engineering-readable substitute), no BIM/IFC, furniture
  shading remains backlog.
- **Backlog:** IFC import, furniture/obstacle shading in lux
  grids, UGR table method per luminaire family, daylight
  hourly simulation, DXF blocks/splines, real device
  screenshots of the 3D view for the store listing.

## 21. Phase 14 — Drawing Studio Pro (CAD + DIALux-style UI)

- **Status:** delivered (engine 1.12.0 → 1.13.0, API 0.13.0 →
  0.14.0, app 1.0.0+1 → 1.1.0+2; Python tests green incl.
  vectors BM–BZ, Dart mirror + UI per PHASE14_REPORT.md).
  Mohamed's request: rebuild the drawing experience as a
  CAD/DIALux-evo-style workspace.
- **Delivered (engine/backend):** CAD plan model (layers, walls,
  dimensions, labels, rotation/scale, door hinge/swing) with
  six new calculators — snap (endpoint > midpoint > center >
  grid), dimension values, wall-loop closure, room walls, layer
  objects, rotate/mirror/array transforms; DXF round-trip
  upgrade (A-WALL double lines, A-DOOR leaf + swing ARC,
  A-WINDOW triple lines, A-DIMS full dimension geometry,
  A-LABEL rotated text, E-LIGHT renamed E-LITE; import
  reconstructs walls/openings/dimensions); SVG CAD rendering;
  `/drawing/snap|dimension|close-walls|room-walls|layer-objects|transform`
  API routes + dispatch; sign-off row 61 (CAD conventions +
  realistic-mode shading approximations, §2.40).
- **Delivered (app):** Drawing Studio Pro workspace — ribbon
  tool groups, layers + object tree, properties inspector,
  canvas snap markers/selection/drag-box, wall/door/window/
  dimension/label tools, undo/redo, live Eavg/U0/UGR/LENI
  strip, luminaire catalog + array placement, room templates,
  rulers/status bar/north arrow/scale bar/print frame; 3D
  realistic mode (Lambert shading from computed illuminance,
  glow sprites, orbit/viewpoints, wall-height + section
  controls) alongside the false-colour view.
- **Not AutoCAD/DIALux:** original implementation from published
  conventions (DXF R12 ASCII, EN 12464-1, CIE 117, EN 15193)
  only; realistic shading is a visualisation approximation, not
  ray tracing; plans remain design-assist, not
  issued-for-construction.
- **Backlog:** DXF blocks/splines, IFC, furniture shading,
  multi-room wall networks with T-junctions, dimension styles,
  real device screenshots for the store listing.
