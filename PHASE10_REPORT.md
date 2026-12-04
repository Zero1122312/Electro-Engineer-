# Phase 10 Report — AI Engineer

**Delivered:** 2026-12-04 · Engine 1.8.0 → **1.9.0** · API 0.9.0 → **0.10.0**
· Codes dataset `phase9-seed-1` → **`phase10-seed-1`**
**Tests:** Python **419 passed** (373 + 32 AI engine + 10 AI API +
4 vectors AX–BA) · Dart **169 passed** (136 + 30 AI engine +
3 AI screen widget tests) · `flutter analyze` **0 errors**
(115 pre-existing info-level lints, none in Phase 10 files).

Phase 10 delivers blueprint module 7 (AI Engineer): a design
assistant that works strictly over the existing engine. It never
originates engineering numbers — every number it reports is
produced by a Phase 1–9 calculator or copied from a stored result,
and carries the producing run's `result_id` plus clause references.
Missing brief essentials come back as questions, never guesses.

## 1. Engine (`calculation_engine/ai_engineer.py` + Dart mirror)

**Brief parser (`ai_parse_brief`)** — rule-based AR/EN extraction
over digit-folded, search-normalised text (Arabic-Indic digits
supported): dimensions (`6×4`, `في`, `by`, length/width phrases),
area, ceiling height, space type (Phase 3 SPACE_TYPES + apartment),
target lux, supply (3φ/400 V or 1φ/230 V), transformer kVA/uk, Ik,
feeder length, detector on/off + heat, socket count, and loads from
a fixed load-type table (AC, heater, motor, pump, fridge, washer,
oven, computer, printer, TV) with per-type pf/demand defaults,
documented default unit powers (computer 300 W, printer 500 W,
TV 150 W) and 746 W/hp conversion. Each load's power and phases are
read from its own text segment, so one load's numbers never bleed
into the next and a trailing supply phrase is never misread as a
load phase. Missing essentials return AR/EN questions; `ok` only
when the brief is complete. Vectors AX (EN complete) and AY (AR
incomplete, 2 missing fields).

**Design pipeline (`ai_design_package`)** — one space per brief,
deterministic and parity-locked: R1 fault level (transformer/
utility, else brief Ik, else the Phase 9 6 kA default) → R2
lighting layout → R3 Drawing Studio suggested devices → R4 detector
layout → circuits (lighting groups ≤ 12 luminaires on 10 A; socket
groups ≤ 8 at 200 W, pf 0.9, demand 0.5, 16 A + 30 mA RCD; one
switch per lighting circuit; detectors on the first lighting
circuit; loads ≥ 1 kW/unit get one circuit per unit, smaller loads
aggregate) → R5 load schedule → panel pass 1 on estimated lengths
→ R6 Manhattan routing → R7 per-circuit cable sizing (Elsewedy
default; ampacity + VD — SC thermal/disconnection stay with the
panel design's far-end-fault basis) → final size = max(Elsewedy,
panel) → R8 final panel design on routed lengths with the panel
engine's phase-balance suggestion applied and an upsize loop
(≤ 3 rounds) → R9 plan validation → R10 feeder sized at the
incoming rating with a 4 mm² minimum (VD re-verified at the raised
size) → R11–R13 BOQ takeoff, pricing and cable schedule. Validation
issues map to bilingual fix suggestions; EN/AR summaries cite the
result_ids they quote. Package `ok` = panel ∧ validation ∧ feeder
∧ lighting.

**Hand-verified sample (vector AZ):** «صمم مكتب 6×4 ارتفاع 3 متر فيه
2 تكييف 1.5 حصان و6 برايز وسخان 2000 واط ثلاثي الفاز» → 8 luminaires,
Eavg 663.07 lx, U0 0.819, 2 detectors, 5 circuits all passing
(Lighting 10 A/1.5 mm², Sockets 16 A/2.5 mm², AC 1/AC 2 6 A/1.5 mm²,
Heater 10 A/1.5 mm²; 28.77 % phase imbalance flagged honestly),
demand 4.9022 kW / 5.3395 kVA (hand-checked: lighting 8×36 W +
sockets 6×200×0.5 + AC 2×1119×0.9 + heater 2000 W), panel demand
current 8.6603 A, incoming 16 A (spare 1.25), feeder 4 mm²
(minimum-size rule), routed length 50.7 m, plan errors 0, BOQ
17 items, grand total **48,680.89 EGP**, 16 traced results.
Warehouse structured brief (12×8, 100 kVA uk 4 %, 5.5 kW 3φ motor):
Ik 3.7889 kA (= 1.05·S/(√3·V·uk)), 12 luminaires, BOQ 78,494.90 EGP.

**Codes Q&A (`ai_codes_qa`)** — synonym-expanded (AR/EN) Phase 2
search; answers assembled from library summaries only, each citing
`ref_label (standard code)` with verification status and linked
calculators. No match returns guidance, never invented code text.

**Project Q&A (`ai_project_qa`)** — intent keywords (AR/EN,
normalised) route to deterministic lookups over stored results:
incomer size, failed circuits, cable schedule, cable sizes, BOQ
total, demand, lighting, transformer/generator/UPS/PF/earthing
headlines, project summary. Answers copy stored values and report
their sources with clause refs.

**Number guard (`ai_number_guard`)** — allowed numbers are every
numeric value in the tool outputs, every number inside their
step/summary/answer strings, and every list length. A candidate
number is allowed only when it matches an allowed value within
display-rounding tolerance (0.5·10^-decimals); sentences containing
disallowed numbers are stripped and flagged. Vector BA.

**Chat routing (`ai_answer`)** — project intent → project Q&A;
brief-like text (dimensions, loads, sockets, or design hint +
space type) → design package; else Codes Q&A.

**Codes Library links:** `ai_design_package` added to the
calculator links of IEC 60364-5-52:523, IEC 60364-4-43:433,
IEC 60364-4-41:411, EN 12464-1:illuminance, EN 54-14:detector-siting
and the Egyptian Code protection clause (dataset `phase10-seed-1`;
mobile seed + Dart clause links regenerated).

## 2. Backend (`/ai/*`, API 0.10.0)

`POST /ai/parse-brief`, `/ai/design`, `/ai/codes-qa`,
`/ai/project-qa`, `/ai/chat`; the six AI calculators also run via
`/calculations/run`. `/ai/chat` always runs the deterministic tools
first. When `ELECTRO_AI_API_KEY` is configured, tool outputs go to
an OpenAI-compatible chat-completions endpoint
(`ELECTRO_AI_BASE_URL`, `ELECTRO_AI_MODEL`) instructed to rephrase
only those outputs; the reply passes the number guard, and any
stripped/empty result, LLM error, or missing key falls back to the
deterministic answer (`mode: "llm"` vs `"rule_based"`). The API key
never reaches the mobile app. API tests mock the LLM transport: an
invented-numbers reply falls back to rule-based with the guard's
disallowed list; a clean reply passes as `llm`.

## 3. Flutter UI (AI Engineer module, offline)

Chat-style screen (AR/EN, RTL): welcome + example chips, free-text
input, project selector (none / last design / saved projects feeding
project Q&A), and a brief form (space type incl. apartment,
dimensions, lux, sockets, supply, detectors, transformer, editable
load rows). Design-package view: bilingual summary, headline chips,
plan preview, BOQ summary with grand total, fix suggestions,
per-calculator sections (R1–R13) each expandable to its full traced
result, follow-up question chips, **Save design to project** (saves
every result + the package) and **Open in Drawing Studio** (creates
a plan from the package). Incomplete briefs show the missing-field
questions with a pre-filled form shortcut. Codes answers show
citation chips; project answers show source chips. The module works
fully offline on the rule-based layer. Dashboard module card
activated with a Phase 10 badge. Widget tests cover the design
flow, codes citations, and the brief form (they caught and fixed a
real form-height overflow on short screens and two ListTile/Material
ink issues).

## 4. Docs

`docs/ENGINEERING_RULES.md` §13 (grounding rule, parser, pipeline,
Q&A layers, number guard), `docs/TABLE_VERIFICATION.md` §2.34 +
sign-off row 55 (AI pipeline guidance defaults), roadmap §17,
backend README AI endpoints, root README Phase 10 line.

## 5. Limitations (documented in-app)

- The parser covers the documented load/space vocabulary; unusual
  phrasings fall back to missing-field questions or the brief form.
- One space per brief (multi-room = one package per room); generic
  load lengths are room-centre estimates until placed on a plan.
- Circuit cable sizing covers ampacity + VD; SC thermal and
  disconnection are verified by the panel design (far-end-fault
  basis). Feeder SC thermal vs upstream let-through I²t is a stated
  verification item, not computed.
- Pipeline guidance defaults (socket 200 W/demand 0.5, grouping
  limits 12/8, incoming spare 1.25, feeder minimum 4 mm², parser
  pf/demand + hp defaults, 6 kA default fault level) are pending
  Mohamed's sign-off (TABLE_VERIFICATION row 55); BOQ prices remain
  Phase 8 seed estimates (row 53).
- The LLM layer is backend-only and optional; the app never calls
  it directly. Device runtime verification remains Mohamed's phone
  test, as before.

## 6. Phase 11 proposal — Project Manager depth

Blueprint module 12 depth: tasks and milestones per project (title,
owner, due date, status), site-progress tracking linked to Phase 7
test sessions and certificates (progress % from completed checks),
a document register (report packs, plans, certificates, BOQs with
versions), and a multi-project dashboard (status, BOQ totals, open
failed checks, upcoming milestones). Deterministic rollups over the
existing project store; Arabic PDF progress report. This completes
the blueprint's 12 modules; a Phase 12 launch pass (store assets,
release signing, licensed-table verification gate) would follow.
