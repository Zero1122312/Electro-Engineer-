# Electro Engineer — Product Requirements Document (PRD)

**Document version:** 1.0 — Phase 1  
**Status:** Approved direction for implementation  
**Source:** Electro Engineer Project Blueprint v1.0 (2026-12-04)  
**Owner:** Mohamed (product owner)  
**Last updated:** 2026-12-04

---

## 1. Purpose

Electro Engineer («مهندس الكهرباء») is a complete electrical engineering assistant for Android and iOS. It brings together standards, engineering calculators, design workflows, design review, and project management in one bilingual (Arabic/English) mobile application.

This PRD defines the product vision, target users, the full 12-module map, and the precise Phase 1 scope that will be built and tested first. It is the shared contract between product, engineering, and QA. No feature is considered “done” unless it satisfies the acceptance criteria in §10.

> **Governing principle (Blueprint §1, §4.1):** Every engineering result must explain its calculation steps, assumptions, references, and warnings. A numeric output alone is never sufficient. A statement must not be presented as a mandatory code requirement unless its source, edition, and scope have been verified.

---

## 2. Vision and Objectives

**Vision:** Make correct, traceable electrical engineering work fast and accessible — from a student's first cable-sizing exercise to a consulting office's reviewed deliverable — in Arabic and English, online and offline.

**Objectives:**

1. Make applicable electrical codes and standards findable by country, publisher, and edition.
2. Reduce time on repetitive calculations and improve consistency across engineers.
3. Support selection of cables, breakers, luminaires, and distribution components with explained rationale.
4. Link every recommendation to a reviewable reference (method, standard, edition, clause where licensed).
5. Generate load schedules, bills of quantities (BOQ), reports, and exportable deliverables.
6. Provide an AI assistant grounded in licensed sources that explains and reviews — without ever approving designs or replacing professional engineering review.

**Delivery model:** The long-term target is the complete system. Delivery is incremental: architecture supports all 12 modules from day one; each module ships only when it can be tested and used reliably (Blueprint §1, §18).

---

## 3. Target Users and Roles

### 3.1 User segments (Blueprint §2)

| Segment | Primary needs |
|---|---|
| Engineering student (طالب هندسة) | Learning, worked examples, equations, basic calculators |
| Graduate engineer (مهندس حديث التخرج) | Component selection, design explanations, result checking |
| Design engineer (مهندس تصميم) | Calculations, schedules, design tools, reports, project management |
| Site engineer (مهندس موقع) | Inspection checklists, construction follow-up, testing & commissioning |
| Consulting engineer (مهندس استشاري) | Design review, standards verification, technical comments |
| Engineering office (مكتب هندسي) | Project/team management, revisions, standardized deliverables |

### 3.2 Application roles

Roles are configurable by Admin. Permissions are enforced server-side (future backend) and mirrored client-side for UI gating. A subscription model may be added later; essential safety references must never be paywalled (Blueprint §2).

| Role | Capabilities (full product) | Phase 1 behavior |
|---|---|---|
| **Student** | Calculators, worked examples, codes search (read), save personal calculations | Full calculator access; local saved calculations |
| **Engineer** | Student + projects, panels, BOQ, reports, exports | Full calculator access; local saved calculations |
| **Professional** | Engineer + design review, standards comparison, team projects, approvals | Same as Engineer in Phase 1 (no backend yet) |
| **Admin** | User/role management, standards & editions management, audit, feature flags | Not exposed in Phase 1 UI; role enum reserved |

**Phase 1 note:** Phase 1 is offline-first and single-user on-device. Role selection is stored locally as a profile preference (Student/Engineer/Professional) to tailor help text and defaults; it does not gate safety-critical content. Real authentication and multi-user permissions arrive with the FastAPI backend (Phase 2+ design, later build).

---

## 4. The 12-Module Map (Full Product)

| # | Module | Arabic | Main capabilities |
|---|---|---|---|
| 01 | Codes Library | مكتبة الأكواد | Standards, clauses, editions, search, comparison, bookmarks/notes |
| 02 | Lighting Design | تصميم الإضاءة | Lumen & point-by-point, luminaire placement, IES/LDT, UGR/uniformity |
| 03 | Power Distribution | توزيع القدرة | Loads, demand/diversity, SLD, transformer/generator/UPS/capacitor sizing |
| 04 | Cable & Protection | الكابلات والحماية | Cable sizing, breakers, voltage drop, short-circuit, coordination/selectivity |
| 05 | Panel Design | تصميم اللوحات | MDB/SMDB/DB, circuit schedules, phase balancing, busbar sizing |
| 06 | Engineering Tools | أدوات هندسية | Independent calculators & formula library across disciplines |
| 07 | AI Engineer | المهندس الذكي | Source-grounded assistant, explanations, design review (no auto-approval) |
| 08 | BOQ & Reports | جداول الكميات والتقارير | Quantity takeoff, costing, calculation sheets, PDF/Excel/CSV export |
| 09 | Drawing Studio | استوديو الرسومات | PDF/DWG/DXF view & markup, symbols, measurement, quantities |
| 10 | Fire & ELV | الحريق والتيار الخفيف | Fire alarm, voice evacuation, CCTV, data, access control, etc. |
| 11 | Site & Testing | الموقع والاختبارات | Checklists, punch lists, IR/continuity/earth/RCD tests, commissioning |
| 12 | Project Manager | إدارة المشاريع | Projects, revisions, drawings, calculations, audit trail |

Module boundaries are architectural, not just navigational: each module owns its feature folder, data models, and calculation methods (see ARCHITECTURE.md).

---

## 5. Phase 1 Scope

Phase 1 delivers a **usable, testable foundation**: app shell + four production calculators + local persistence + PDF export. It deliberately excludes backend, AI, and codes content so the calculation core can be verified first (Blueprint §12–§13, §18).

### 5.1 IN scope (must ship)

**App shell & UX**

- Flutter Android + iOS app, Riverpod state management.
- Bottom navigation (5 tabs): **Home, Projects, Tools, AI, Profile**.
  - Home: Engineering Hub dashboard (see FR-DASH).
  - Tools: calculator catalog (the four Phase 1 calculators live here).
  - Projects: **placeholder** screen (“Coming in Phase 2”) with empty-state illustration and roadmap note; no project CRUD yet.
  - AI: **placeholder** screen explaining the future source-grounded assistant; no chat, no LLM calls.
  - Profile: local profile (name, role preference, language, theme), saved-calculations entry, About/version.
- Dashboard (Home): greeting, quick-access cards for the 4 calculators, “Recent calculations” list (from local DB), module grid showing all 12 modules (4 active entry points mapped to calculators; 8 marked “Coming soon”), global search field (searches calculator names/keywords in Phase 1).
- Arabic (RTL) + English (LTR) full UI localization; language switchable in Profile and persisted; correct text direction, number/unit formatting per locale.
- Dark and Light themes, switchable + “System” option, persisted.
- Responsive layout for phones and tablets; accessible touch targets (≥48 dp), scalable text.

**Calculators (Engineering Tools / Modules 02–04 slices)**

1. **Cable Sizing** (حساب مقطع الكابل) — IEC 60364-5-52 method (see ENGINEERING_RULES.md §3).
2. **Voltage Drop** (هبوط الجهد) — standalone calculator (ENGINEERING_RULES.md §4).
3. **Load Schedule** (جدول الأحمال) — multi-item schedule with phase balancing (ENGINEERING_RULES.md §5).
4. **Lighting — Lumen Method** (الإضاءة بطريقة اللومن) — preliminary room lighting (ENGINEERING_RULES.md §6).

Each calculator: validated form → calculation → result screen showing inputs, step-by-step equations, assumptions, warnings, references, engine version → Save (local) → Export PDF.

**Persistence & export**

- Local SQLite: saved calculations (full result object incl. inputs/steps/warnings/version) + app settings (language, theme, role, defaults).
- Saved-calculations list: view, reopen (read-only result + “Duplicate & edit”), delete; survives app restart and OS kill.
- PDF export of a single calculation result (share sheet / save to files), bilingual header, units explicit.

**Quality**

- UI-independent calculation engine: Python reference implementation + Dart mirror for offline use, kept in sync by shared reference test vectors (ARCHITECTURE.md §6).
- All acceptance criteria in §10 pass; reference test vectors pass in both engines.

### 5.2 OUT of scope (explicitly excluded from Phase 1)

| Excluded | Why / when |
|---|---|
| Backend API, accounts, cloud sync, multi-user projects | Phase 2 design; build later. Phase 1 is offline, single-device. |
| Codes Library content/search/comparison | Phase 2 (data model + licensing first). Only placeholder module card. |
| AI Engineer chat/review, RAG, LLM calls | Phase 6. Placeholder tab only. Critical calculations never depend on an LLM. |
| Panel Design (MDB/SMDB/DB schedules, SLD) | Phase 5. Load Schedule in Phase 1 is a standalone tool, not a panel editor. |
| Point-by-point lighting, IES/LDT, UGR, heatmaps | Phase 3+. Phase 1 lighting is lumen-method preliminary only. |
| Short-circuit fault-level study, selectivity, breaking-capacity verification | Phase 4/5. Phase 1 includes only the optional thermal withstand check S ≥ Isc·√t/k. |
| BOQ, costing, Excel/CSV export | Phase 7. Phase 1 exports PDF of one result only. |
| Drawing Studio, Fire & ELV, Site & Testing | Phase 8. |
| Transformer/generator/UPS detailed sizing, motor starting, earthing design | Later Engineering Tools expansion. Phase 1 load schedule only *suggests* transformer/breaker sizes. |
| Subscriptions/payments, push notifications | Post-release consideration. |
| Reproducing licensed standard tables verbatim | Never without license. Phase 1 uses typical values flagged for verification (ENGINEERING_RULES.md §2). |

Anything not listed in §5.1 is out of scope for Phase 1, even if it appears in the full-product module descriptions.

---

## 6. Functional Requirements — Phase 1

Requirement IDs are stable and referenced by tests and the roadmap.

### 6.1 App shell, navigation, dashboard

- **FR-SHELL-01** Bottom navigation with exactly five tabs: Home, Projects, Tools, AI, Profile. Icons + labels localized; selected state persists per session; back behavior returns to Home from top-level tabs.
- **FR-SHELL-02** Projects tab shows a placeholder: title, “Projects arrive in Phase 2” explanation, bullet list of planned capabilities, and a disabled/“Notify me later” affordance that does nothing network-related. No fake project data.
- **FR-SHELL-03** AI tab shows a placeholder: explains the future source-grounded assistant, states explicitly that AI will never approve designs, and offers a shortcut to Tools. No text input that implies live AI.
- **FR-DASH-01** Home dashboard shows: (a) app title + role-aware greeting, (b) search field filtering calculators by name/keyword in current language, (c) “Quick calculators” — 4 cards (Cable Sizing, Voltage Drop, Load Schedule, Lighting), (d) “Recent calculations” (max 5, newest first, tap to open result; empty state with CTA to Tools), (e) 12-module grid with status chips (Available / Coming soon).
- **FR-DASH-02** Tapping a module card: Available → opens its calculator/list; Coming soon → opens a detail sheet with planned capabilities and phase, no dead-end blank screen.
- **FR-NAV-01** Deep-linkable routes per calculator (`/tools/cable-sizing`, `/tools/voltage-drop`, `/tools/load-schedule`, `/tools/lighting`) and per saved result (`/saved/:id`); route guards not required in Phase 1 (no auth).

### 6.2 Common calculator behavior (all four calculators)

- **FR-CALC-01** Each calculator form groups inputs logically (e.g., Load / Installation / Protection), shows SI units beside every numeric field, and provides sensible defaults documented in ENGINEERING_RULES.md.
- **FR-CALC-02** Validation is field-level and immediate: invalid values block calculation and show a localized message stating the allowed range (e.g., “Power factor must be > 0 and ≤ 1”). No silent clamping.
- **FR-CALC-03** “Calculate” runs the Dart mirror engine synchronously (target < 100 ms on mid-range device) and navigates to a Result screen. “Reset” restores defaults after confirmation if the form is dirty.
- **FR-CALC-04** Result screen structure (identical skeleton for all calculators): Summary card (headline results) → Inputs recap → Calculation steps (each step: title, equation in text form, substituted values, result + unit) → Assumptions → Warnings (amber) / Errors (red) → References (method names + verification flags) → Footer (engine version, timestamp, calculation ID).
- **FR-CALC-05** Every result is a self-contained result object: `{id, calculatorType, engineVersion, createdAt, locale, inputs, steps[], assumptions[], warnings[], references[], outputs}`. The UI and PDF render only from this object (ARCHITECTURE.md §5).
- **FR-CALC-06** Warnings never hide the numeric result; errors (invalid input / impossible condition) prevent a result and explain why. Engineering warnings (e.g., voltage-drop limit exceeded, phase imbalance > 15%) are visually distinct from validation errors.
- **FR-CALC-07** “Save” persists the result object to SQLite with a user-editable title (default: “<Calculator> — <date time>”). “Export PDF” generates the PDF (FR-EXPORT-01) without requiring save first.
- **FR-CALC-08** Numbers display with engineering-appropriate precision (currents 2 dp, percentages 2 dp, sizes exact standard values) and locale-correct decimal separators; underlying values keep full double precision.

### 6.3 Cable Sizing (FR-CABLE)

Method: IEC 60364-5-52 sizing method as specified in ENGINEERING_RULES.md §3. Reference method C typical ampacities, flagged for licensed verification.

- **FR-CABLE-01 Inputs:** system (single-phase 230 V default / three-phase 400 V default, voltage editable), load power (kW) *or* load current (A) mode toggle, power factor, conductor material (Cu/Al), insulation (PVC 70 °C / XLPE 90 °C), ambient temperature Ta (°C, default 30), number of grouped circuits (default 1), cable length L (m), voltage-drop limit % (default 5, configurable), optional short-circuit check toggle + Isc (kA) + disconnection time t (s).
- **FR-CABLE-02 Outputs:** design current Ib, selected breaker In (standard size ≥ Ib), correction factors kt, kg, required tabulated ampacity It, selected cable size (mm²) + its Iz0, derated Iz, verification Ib ≤ In ≤ Iz (pass/fail), voltage drop at selected size (V and %), final size after voltage-drop upsizing, optional thermal check (required S vs selected S).
- **FR-CABLE-03** If voltage drop exceeds the limit, the engine automatically tries the next standard sizes until satisfied; if even the largest size fails, it returns the largest size with a prominent warning (never silently passes).
- **FR-CABLE-04** Result includes a persistent verification banner: “Tabulated ampacities are typical reference-method-C values — verify against the licensed current edition of IEC 60364-5-52 / Egyptian Electrical Code before professional use.”

### 6.4 Voltage Drop (FR-VD)

Method: ENGINEERING_RULES.md §4.

- **FR-VD-01 Inputs:** system (1-ph/3-ph), voltage, load current *or* power + pf mode, cable size (standard list), material (Cu/Al), length (m, one-way, labeled explicitly), conductor temperature (default = insulation Tmax; insulation selectable PVC/XLPE or direct temperature entry), reactance X (Ω/km, default 0.08), voltage-drop limit % (default 5).
- **FR-VD-02 Outputs:** R (Ω/km) at temperature, ΔV (V), ΔV %, limit verdict (within/exceeds), and — when exceeding — the minimum standard size that would satisfy the limit at the same current/length (advisory, clearly labeled).
- **FR-VD-03** Guidance text distinguishes total-installation 5% default from the 3% recommendation for lighting final circuits; the user limit always governs the verdict.

### 6.5 Load Schedule (FR-LOAD)

Method: ENGINEERING_RULES.md §5.

- **FR-LOAD-01** Item list editor: add/remove/duplicate rows; each row: name, quantity, unit power (W), demand factor (0–1, default 1.0 for sockets/lighting presets editable), power factor, phase type (single-phase auto-assigned / three-phase balanced). Preset chips (Lighting, Sockets, AC, Motor, Other) prefill demand factor + pf as *editable suggestions*, labeled as typical.
- **FR-LOAD-02 Outputs:** per-item connected kW, demand kW, demand kVA; totals (connected kW, demand kW, demand kVA); per-phase kVA (L1/L2/L3) with bar visualization; imbalance % with warning above 15%; demand current (3-ph at 400 V default, voltage editable); suggested main breaker (next standard ≥ demand current); suggested transformer (next standard kVA ≥ demand kVA × 1.25).
- **FR-LOAD-03** Single-phase auto-assignment is deterministic: largest demand kVA first → currently lightest phase (ties → L1, then L2). The assignment is shown per row and the rule is stated in Assumptions. Manual phase override per row is supported and re-runs totals without re-auto-assigning overridden rows.
- **FR-LOAD-04** Empty schedule (zero items) cannot be calculated; validation prompts to add at least one item. Schedules up to 200 items must calculate without perceptible lag.

### 6.6 Lighting — Lumen Method (FR-LIGHT)

Method: ENGINEERING_RULES.md §6. Preliminary design only.

- **FR-LIGHT-01 Inputs:** room length L, width W, ceiling height, working-plane height (default 0.75 m), target illuminance E (lux; preset chips by room type — Office 500, Classroom 300, Corridor 100, Warehouse 200 — labeled “guidance per EN 12464-1 practice, verify for your jurisdiction”), luminaire luminous flux Φ (lm), luminaire power (W), reflectance set (70/50/20, 50/30/20, 30/10/10 ceiling/wall/floor), maintenance factor MF (default 0.8), SHRmax (default 1.5).
- **FR-LIGHT-02 Outputs:** room area, mounting height hm, room index K, utilization factor UF (interpolated), required number N (rounded up), grid arrangement (rows × cols, spacing along length/width, wall offsets), achieved average illuminance (lux), total power (W), lighting power density (W/m²).
- **FR-LIGHT-03 Warnings:** K outside UF table range (clamp + warn), spacing ratio exceeded (arrangement adjusted or warned), MF outside 0.6–0.9 guidance band. Persistent note: “Preliminary lumen-method result. Detailed design requires point-by-point calculation with manufacturer IES/LDT photometry.”
- **FR-LIGHT-04** UF values are labeled “typical direct-distribution luminaire values” wherever shown; manufacturer photometry is required for detailed design.

### 6.7 Saved calculations, settings, export

- **FR-SAVE-01** Saved list (Profile → Saved calculations, also Home recent): title, calculator type, date, headline result; swipe/button delete with undo snackbar; tap opens read-only result; “Duplicate & edit” loads inputs into a fresh form.
- **FR-SAVE-02** Data survives app close, OS kill, and device restart (SQLite, WAL mode). No account needed. Deleting the app deletes local data — stated in Profile → About.
- **FR-SET-01** Settings: Language (العربية / English), Theme (Light / Dark / System), Role preference (Student / Engineer / Professional), default voltage-drop limit %, default system voltage. All persisted and applied immediately (language/theme without restart).
- **FR-EXPORT-01** PDF export (single result): A4, app header + calculation title, inputs table, steps, assumptions, warnings, references, engine version + timestamp, page numbers, “Preliminary — verify against licensed standards” footer where applicable. Arabic PDFs render RTL correctly with embedded font; English LTR. Delivered via OS share sheet.
- **FR-I18N-01** All UI strings, validation messages, warnings, and PDF templates exist in Arabic and English. Engineering symbols/units (kW, A, mm², Ω/km, lux) remain Latin/SI in both locales; numerals follow locale conventions without changing values.

---

## 7. User Experience Requirements

- Professional, uncluttered engineering UI (Blueprint §10): clear units, generous spacing, no decorative clutter over data.
- Global search (Phase 1: calculators + saved titles) reachable from Home; keyboard-aware, RTL-correct.
- Calculator forms: sticky Calculate button, inline errors, numeric keyboards, unit suffixes, help (?) icons opening short method explanations.
- Result screens scannable in 5 seconds for the headline answer, with steps expandable for audit.
- Empty, loading, and error states designed for every list/screen; no blank screens.
- Accessibility: WCAG-AA contrast in both themes, 48 dp targets, screen-reader labels on icon buttons, text scaling to 200% without overlap (forms scroll).

---

## 8. Non-Functional Requirements

| ID | Area | Requirement (testable) |
|---|---|---|
| NFR-PERF-01 | Performance | Calculator result < 100 ms (Dart engine, mid-range Android); cold start to interactive Home < 2.5 s; 200-item load schedule recalculation < 200 ms. |
| NFR-ACC-01 | Accuracy | 100% of shared reference test vectors pass in Python and Dart within stated tolerances (ENGINEERING_RULES.md §8); any mismatch blocks release. |
| NFR-OFF-01 | Offline | All Phase 1 features work with zero connectivity (airplane-mode test). No network call on any Phase 1 path. |
| NFR-REL-01 | Reliability | No data loss on app kill during save (transactional SQLite writes); corrupted-row recovery skips row + logs, never crashes list. |
| NFR-SEC-01 | Security/Privacy | No analytics/ads SDKs in Phase 1; no personal data leaves device; PDFs generated locally. Future backend: TLS, hashed credentials, least-privilege roles (ARCHITECTURE.md §8). |
| NFR-LOC-01 | Localization | Arabic RTL and English LTR fully mirrored layouts; no hardcoded user-facing strings (l10n lint). |
| NFR-TRACE-01 | Traceability | Every saved/exported result carries engine version, timestamp, inputs, steps, assumptions, warnings, references. |
| NFR-SCALE-01 | Scalability | Adding a calculator = new engine module + feature folder + vectors; no shell rewrite. Adding a jurisdiction = new standards data, not code forks. |
| NFR-A11Y-01 | Accessibility | Contrast AA, scalable text, labeled controls (manual QA checklist). |
| NFR-COMPAT-01 | Compatibility | Android 8.0+ (API 26), iOS 13+; phones + tablets; portrait primary, landscape usable on tablets. |

---

## 9. Standards & Content Policy (applies to all phases)

1. Distinguish **mandatory codes**, **referenced standards**, and **engineering recommendations** in UI copy and result references. Never present a recommendation as a code clause.
2. Cite method names (e.g., “IEC 60364-5-52 method”) without reproducing copyrighted tables verbatim. Tabulated values used in Phase 1 are typical published values, flagged in-app and in ENGINEERING_RULES.md as requiring verification against licensed current editions (IEC / Egyptian Electrical Code «الكود المصري» / Saudi SBC 401 as applicable) before professional release.
3. Every project (future phases) links to a specific standard edition; historical calculations never change silently when a new edition appears — show an impact notice instead (Blueprint §5).
4. AI (future) must cite sources, classify outputs (verified / estimated / needs human review), and must never approve designs, issue compliance certificates, or invent code text (Blueprint §4.7).

---

## 10. Acceptance Criteria (Phase 1)

Derived from Blueprint §14, made testable. **All** must pass before Phase 1 is declared done. Each criterion maps to automated tests and/or a QA checklist item.

| ID | Criterion | How verified |
|---|---|---|
| AC-01 | Inputs are clear and validated: every field shows unit + range; invalid input (pf ≤ 0 or > 1, length ≤ 0, Ta outside −10…60 °C, MF outside (0,1], etc.) blocks calculation with a field-level localized message. | Widget tests per calculator + manual QA in AR & EN |
| AC-02 | Equations, references, and assumptions are documented: every result screen + PDF shows steps with equations, assumptions list, and references including verification flags. | Golden-file UI tests; PDF visual check AR/EN |
| AC-03 | Results match independently verified reference cases: shared Python↔Dart test vectors (≥ 8 per calculator incl. edge cases) pass within tolerance; at least 2 cases per calculator hand-checked independently. | CI: pytest + flutter test on same vector JSON |
| AC-04 | Invalid cases are rejected or clearly flagged: impossible conditions (e.g., no cable size satisfies voltage drop) produce explicit warnings, never silent passes. | Vector edge cases + QA checklist |
| AC-05 | Units and conversions are correct: SI throughout; kW↔W, m, mm², Ω/km conversions covered by vectors; one-way length labeled on voltage-drop inputs. | Vectors + code review |
| AC-06 | Results can be saved and reviewed with inputs and versions: save → kill app → reopen → result identical incl. engine version; duplicate-&-edit restores inputs. | Integration test + manual restart test |
| AC-07 | Exports work: PDF generates for all 4 calculators in AR (RTL) and EN (LTR), opens in standard viewers, contains inputs/steps/warnings/references/footer. | Automated PDF smoke test + visual QA |
| AC-08 | Data is not lost when the app closes or connectivity is interrupted: full Phase 1 flow passes in airplane mode; settings persist across restarts. | Manual airplane-mode script |
| AC-09 | Bilingual + themes: switching AR↔EN mirrors layout correctly (RTL/LTR) with no overflow at 200% text scale; Light/Dark/System themes meet AA contrast. | QA matrix: 2 languages × 2 themes × phone/tablet |
| AC-10 | Navigation contract: 5-tab bar exactly as specified; Projects/AI placeholders present with honest copy; no dead buttons. | Widget tests + QA |

---

## 11. Dependencies, Assumptions, Open Questions

**Dependencies:** Flutter SDK + Riverpod; SQLite (drift/sqflite); PDF generation library with Arabic shaping support (evaluate early — see Roadmap risk R-06); shared test-vector harness.

**Assumptions:**

- Phase 1 ships without accounts; “Profile” is local-only.
- Typical ampacity/UF data is acceptable for a *preliminary* Phase 1 provided verification flags are prominent; professional release requires licensed-table verification + specialist review (Roadmap release checklist).
- Mohamed is product owner and engineering reviewer for Phase 1 sign-off.

**Open questions (decide before Phase 2):** licensed standards sourcing (Egyptian code / IEC / SBC 401 access), backend hosting + auth provider, luminaire database sourcing, store accounts (Google Play / App Store) ownership.

---

## 12. Traceability

Blueprint → PRD mapping: §1→§2, §2→§3, §3→§4, §4.2/4.4/4.6→§6.3–6.6, §6→FR-CALC-05, §10→§7, §11→§8, §14→§10, §15→Roadmap risks, §17 decisions→§5. Companion docs: ARCHITECTURE.md, DATABASE_SCHEMA.md, ENGINEERING_RULES.md, DEVELOPMENT_ROADMAP.md.
