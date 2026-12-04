# Electro Engineer — Phase 4 Report (Panel Design)

**Date:** 2026-12-04 · **Engine version:** 1.2.0 · **Status:** complete,
additive to Phases 1–3; nothing pushed to GitHub by this phase (see
`PHASE4_NOTES.md` for the CI agent).

Phase 4 delivers blueprint module 5 (panel design) end-to-end: engine
(Python + Dart mirror), Flutter UI, backend API, tests and docs. It was
built in parallel with the Phase 1 build stabilisation and Phase 3
(lighting depth), with merge-safe additive changes.

## 1. Calculation engine (`calculation_engine/panels.py`)

### Fault level — `fault_level(...)`
- Source impedance per phase from transformer data (kVA, uk%, X/R) or
  utility fault data (fault MVA or Ik, X/R), plus a supply cable chain
  (segments with material, parallel runs, reactance, conductor
  temperature; default 20 °C maximum-fault basis).
- `Ik'' = c·Uph/|Z|` (c default 1.05), `κ = 1.02 + 0.98·exp(−3R/X)`,
  `ip = κ·√2·Ik''`; reports 3-phase and 1-phase (L-N loop) fault
  currents, source-terminal fault level and the full R/X breakdown.
- Hand-verified: 500 kVA uk 5 % + 20 m 240 mm² Cu → Ik = 13.554 kA,
  κ = 1.461, ip = 28.014 kA (reference vector P).

### Panel design — `design_panel(panel, circuits, fault|ik_ka)`
- **Panel schedule:** per-circuit Ib (from kW/pf or direct current),
  demand factors, panel diversity, phase assignment (explicit, fixed,
  or greedy auto-balance), per-phase demand currents, imbalance %,
  and a **suggested reassignment** that moves only movable
  single-phase circuits.
- **Per-circuit protection checks** (each with pass/fail + warnings):
  - Coordination Ib ≤ In ≤ Iz with kt/kg corrections (Phase 1 cable
    rules reused; auto-select or check a given cable/breaker).
  - Voltage drop vs limit (auto-upsize when selecting).
  - Short-circuit thermal withstand: far-end adiabatic check with
    effective trip time (0.02 s when If ≥ Ia, else the required
    disconnection time) — see Limitations.
  - Breaking capacity: required Icu from the standard series
    (4.5–100 kA) vs Ik; checks a specified device Icu.
  - Disconnection time vs IEC 60364-4-41 structure (TN 0.4/5 s,
    TT 0.2/1 s, IT first-fault alarm): earth-fault current at the
    circuit end (0.95 voltage factor, hot conductor resistance,
    TT loop includes Ra), Ia = upper magnetic threshold of the MCB
    curve (B 5×, C 10×, D 20× In), Zs/Zs-max and maximum cable
    length for disconnection.
  - RCD guidance: 30 mA final circuits, 100–300 mA distribution/fire;
    RCD fault-protection path satisfies disconnection (incl. the TT
    Ra × Idn ≤ 50 V condition).
  - Selectivity vs the incoming device by rating ratio
    (≥2.0 likely / 1.6–2.0 partial / <1.6 unlikely) — indicative
    only, manufacturer tables required.
- **Incoming/busbar/neutral:** demand current (max phase), incoming
  rating (given or suggested with spare factor), busbar required/
  suggested rating with derating, neutral-current estimate
  (equal-pf assumption) and neutral-bar guidance.
- **Enclosure estimate:** module count (incoming by rating, MCB/RCBO
  modules), spare capacity %, rows and guidance dimensions.
- Every result carries inputs, steps, assumptions, warnings,
  references and Phase 2 clause refs (IEC 60364-4-41 §411/415,
  -4-43 §433/434, -5-53 §533, Egyptian Code/SBC protection topics —
  seed `calculator_ids` extended and Dart links regenerated).

## 2. Flutter app

- **Dart mirror** `mobile/lib/core/calc/panel_design.dart` — identical
  formulas/selection rules; `PanelOutcome` with typed per-circuit
  check outcomes for the UI.
- **Panels module** (dashboard card activated, Phase 4 badge):
  - Saved panels list (SharedPreferences JSON repository, Phase 2
    pattern) — `core/panels/`.
  - Editor: panel settings (system, earthing TN/TT/IT, diversity,
    incoming/busbar overrides, ambient), supply source (transformer
    kVA/uk/X/R or utility Ik + feeder cable), circuit schedule with
    add/edit dialog (load kW or current, pf, phase/auto, curve,
    length, RCD).
  - Results dashboard: fault-level summary, phase-balance bar chart
    with phase colours, balance suggestion card, per-circuit cards
    with six protection-check badges, save-to-project (Phase 2),
    Arabic panel-schedule PDF export, and the standard result view
    (steps/assumptions/warnings/clause chips).
- AR/EN strings for all Phase 4 UI and warnings; result-value labels
  added to the shared result view.

## 3. Backend

- `POST /panels/fault-level` and `POST /panels/calculate`
  (`backend/app/routers/panels.py`); both calculators also available
  via `/calculations/run`. Engine validation errors surface as
  HTTP 422 `{field, message}`. API version 0.4.0; README updated.

## 4. Tests

- **Python: 211 passed** (full suite) — new `tests/test_panels.py`
  (17 tests: hand-computed fault level, panel totals, circuit checks,
  balance suggestion, Icu/TT/RCD/busbar failure paths, validation,
  clause linking) and `tests/test_panels_api.py` (5 tests).
- **Dart:** new `mobile/test/panel_design_test.dart` (9 tests) mirrors
  the same hand-computed vectors; full suite + analyze results are
  recorded in `PHASE4_NOTES.md`.
- **Reference vectors P/Q/R** added to `reference_vectors.json`
  (engine 1.2.0): transformer fault, utility fault, full panel —
  expected values computed independently of the engine and locked by
  both test suites.

## 5. Limitations (read before professional use)

1. **Guidance values, not licensed code values.** Disconnection
   times, Ia multiples, Icu series, selectivity ratios, busbar
   ratings and enclosure space are typical values pending the
   `docs/TABLE_VERIFICATION.md` §2.13 sign-off (Mohamed as reviewer).
   Ampacities remain Phase 1 typical values (§2.1).
2. **SC thermal check is simplified.** It uses the far-end fault with
   an effective trip time; final design must verify device
   let-through I²t against k²S² from manufacturer data (near-panel
   faults rely on MCB current limitation).
3. **Fault model simplifications:** ohmic per-phase method; no motor
   contribution, no arc resistance; 1-phase fault loop neglects
   zero-sequence/earth-return differences; TT Ra defaults to 20 Ω
   when not measured (never a substitute for measurement).
4. **Selectivity is indicative** (rating ratio only) — manufacturer
   selectivity tables decide.
5. **Neutral estimate** assumes equal pf angles and ignores harmonic
   neutral loading; busbar short-circuit withstand (Icw/Ipk) and
   enclosure heat dissipation are not verified (IEC 61439 data
   needed).
6. Breaker range capped at 630 A (Phase 1 series); larger panels
   need MCCB/ACB data (Phase 5 power depth).
7. Panels persist locally (SharedPreferences JSON); sync follows the
   Phase 2 backend gates. No SLD generation yet (roadmap Phase 5
   distribution item).

## 6. Phase 5 proposal (Mohamed's choice)

- **A — Power distribution depth (recommended):** transformer/
  generator/UPS sizing, power-factor correction (capacitor banks),
  earthing calculators (IEC 60364-5-54), MCCB/ACB device data above
  630 A, and SLD generation from panel schedules.
- **B — Fire & ELV:** fire-alarm basics (detector spacing, loop
  calculations), ELV systems (CCTV/access control power budgets).

Either way, the TABLE_VERIFICATION sign-off (rows 18–24 for panels)
gates any professional release.
