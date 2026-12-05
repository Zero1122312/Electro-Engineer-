# Phase 15C — Engineering Reliability — Report

Date: 2026-12-05 · Engine **1.15.0** · API **0.16.0** ·
App **1.4.0+7** (15C shipped in the reconciled 15C+15B2 commit
`9dbf200`; the app version combines 15C's 1.3.1+7 bump with
15B2's feature bump)
Base: GitHub main `1edc017` (Phase 15B1). Approved order (Mohamed,
2026-12-05): «ابدأ 15C الأول وبعدها 15B2».

Phase 15C is the reliability phase that follows the external
ChatGPT review: its verified-valid points (parity beyond numerics,
independent photometry validation, a formal release gate, a full
save/reopen test, Zs completion) became the five workstreams
below. No sign-off status changed; no formula changed except the
new Zs calculations and the documented parity-divergence fixes.

## Test results (exact)

| Suite | Baseline (15B1) | Reconciled 15C+15B2 tree (`9dbf200`) |
|---|---|---|
| Python (`pytest tests -q`) | 566 passed | **793 passed** |
| Dart (`flutter test`) | 385 passed | **557 passed** |
| `flutter analyze` | 0 errors | **0 errors** |

15C's own increment over the 15B1 baseline (measured on a
15C-only reconstruction against `1edc017`): Python 566 → 666,
with 65 new `C15_*` parity vectors (143 vector cases total in
the 15C-only tree; 155 in the reconciled tree including 15B2's
catalog vectors).

New tests: `test_earth_fault_loop.py` (11),
`test_photometry_reference.py` (12), `test_release_gate.py` (6),
`test_roundtrip.py` (5), reference vectors 78 → 143 cases,
Dart `parity_vectors_test.dart` (90 core cases),
`release_gate_test.dart` (4), `roundtrip_test.dart` (4),
`phase15c_screenshots_test.dart` (3).

## WS1 — Python↔Dart parity hardening

The shared reference-vector system now asserts identical numeric
results **and** identical warning/error codes in Python and Dart
(`docs/PARITY.md`, generated `docs/PARITY_SUMMARY.md`):

- `CalculationResult` gained `warning_codes` (stable codes paired
  with the human warning text via `add_warning`); validation
  errors carry stable codes (`err_required`, `err_positive`,
  `err_pf`, `err_choice`, …) end to end — engine, API 422 `code`
  field, Dart `CalcValidationException`.
- 65 new `C15_*` vectors cover boundary and invalid inputs for
  cables, voltage drop, lighting, loads, panels, power, earthing
  and the new earth-fault loop; the Dart harness
  (`mobile/test/parity_vectors_test.dart`) runs the same JSON.
- Out of parity scope (documented): fire_elv, boq, drawing,
  ai_engineer, site_testing keep text-only warnings for now.

### Divergences found and fixed (10)

1. Cable Ib > 630 A: Dart threw; now returns `ok=false` +
   `warn_no_size` (Python semantics).
2. Cable short-circuit upsize: Python now warns `warn_sc_upsize`
   (Dart already did).
3. Voltage-drop limit: Dart capped at 15 %; aligned to Python
   (> 0 only).
4. Load low-pf warning: Dart was per-item; aligned to overall
   demand pf; Dart gained `warn_no_size` / `warn_transformer_size`
   / `warn_zero_demand`.
5. Load `ok`: Python was always True; now gated on the 15 %
   phase-imbalance limit (vector D expectation updated with
   derivation).
6. Lumen `ok`: Python was always True; now fails when spacing
   exceeds SHRmax.
7. Panel IT disconnection: both sides now use
   `warn_it_first_fault`.
8. Panel Zs source impedance: the supply PE conductor is now
   counted (see WS5); Lighting If 432.21 → 430.91 A, hand-derived
   in the test.
9. Validation fields/codes aligned to Python input names across
   all core calculators; Dart gained material/insulation/curve/
   circuit-type choice validation.
10. Guidance warnings: Python panel/power now emit
    `warn_panel_guidance` / `warn_power_guidance` like Dart.

## WS2 — Photometry independent reference validation

`tests/test_photometry_reference.py` (12 tests) checks the engine
against physics, not against itself: point illuminance from the
inverse-square/cosine³ law (on-axis, 45°, distance-ratio,
two-source superposition), isotropic flux = 4πI and cosine-source
flux = πI0 through the IES parser, a lumen-method hand case with
transcribed UF table values, and CIE 117 UGR recomputed by hand
with the published Guth coefficients plus two structural
invariants (halving luminous area adds exactly 8·log10(2);
doubling luminaires at one position leaves UGR unchanged).

**Limit, stated plainly:** no DIALux licence or
manufacturer-software output is available in this environment, so
no case compares against DIALux. The references are analytic; a
DIALux cross-check remains open for the licensed-code sign-off
(rows 20–23).

## WS3 — Release gate

`release_gate()` in `calculation_engine/verification.py` (Dart
mirror in `verification.dart`) derives issuance state from the
sign-off rows — the single source of truth:

- While any blocking row (1–10) is open: issuance state is
  `preliminary`; report packs, BOQ CSV/XLSX/text and every PDF
  (calculation, BOQ, report pack, panel schedule, drawing plan)
  carry «نسخة تجريبية — بنود اعتماد مانعة مفتوحة» /
  "Preliminary — blocking verification items open" (PDFs: status
  line under the title + footer on every page) and never present
  an approved state. The Verification screen shows a red gate
  banner with the open blocking count.
- When the blocking rows close, the same code opens the gate
  automatically (`issuance_state: issued`).

Proof (`test_release_gate.py` + `release_gate_test.dart`): gate
closed with the live registry (10 blocking open); gate opens with
a test-only fixture marking blocking rows signed; report pack,
CSV, XLSX and text outputs carry the preliminary status now and
the open status under the fixture. Real sign-off statuses were
not changed.

## WS4 — Save/reopen round-trip

End-to-end persistence tests over a project with loads, circuits,
panels, luminaires, placed 3D objects (edited dimensions,
rotation, panel/circuit links) and BOQ links:

- Python: plan validate → JSON → reopen → validate is
  field-equal and byte-stable; plan validation and
  routing→takeoff results identical after reopen; backend SQLite
  store persists project + calculation and returns them
  field-equal (`test_roundtrip.py`, 5 tests).
- Dart: `FloorPlan` JSON round-trip plus the real
  SharedPreferences plan/project repositories
  (`roundtrip_test.dart`, 4 tests).

**One real data-mutation bug found and fixed:** a room saved with
an explicit null `target_lux` (no lux target) silently reopened
with the space-type default (500 lx). `PlanRoom.fromJson` now
applies the space default only to legacy JSON missing the key.

## WS5 — Earth-fault loop completion (Zs)

New `earth_fault_loop()` calculator (Python + Dart mirror +
`POST /panels/earth-fault-loop` + in-app screen «حلقة العطل
الأرضي Zs»), IEC 60364-4-41 principles:

- Zs = |Z_source + Z_supply(phase+PE) + Z_circuit(phase+PE)|;
  circuit conductors hot at insulation Tmax, supply chain at its
  stated temperature; If = 0.95·U0/Zs; Ia from the breaker curve
  (B5/C10/D20 × In); check Zs·Ia ≤ 0.95·U0 with the required
  disconnection time by circuit type.
- TN, TT (Ra added to the loop; Ra×IΔn ≤ 50 V unified with the
  earthing study; RCD-required and touch-voltage checks), IT
  (first-fault alarm, no disconnection requirement).
- RCD rescue when If ≥ 5×IΔn; exact quadratic maximum circuit
  length; PE adiabatic check S ≥ If·√t/k.
- CalcResult-style steps, references and warning codes; 12
  reference vectors (incl. just-inside/just-outside Zs boundary)
  plus 11 hand-derived unit tests.
- Panel design's loop impedance now counts the supply PE
  conductor (divergence fix 8 above).

**Indicative pending sign-off:** disconnection-time tables,
curve multiples and the 0.95 voltage factor follow IEC 60364
practice as implemented; licensed-code confirmation is sign-off
rows 18/19/24/48 — those rows stay open, and the release gate
keeps all outputs preliminary until they (and the other blocking
rows) close. Manufacturer selectivity tables remain indicative
(as already flagged in-app).

## Versions

- Engine 1.14.0 → **1.15.0** (parity contract + Zs + gate).
- App 1.3.0+6 → **1.3.1+7** for 15C; the reconciled push
  carries **1.4.0+7** (15B2's feature bump on top).
- API 0.15.0 → **0.16.0** — minor bump justified by the new
  `/panels/earth-fault-loop` endpoint; 422 bodies gained the
  stable `code` field (additive).

## Remaining limits

- Photometry: analytic references only; no DIALux comparison
  (rows 20–23).
- Zs/disconnection: indicative pending licensed-code sign-off
  (rows 18/19/24/48); selectivity remains indicative without
  manufacturer tables.
- Parity scope: fire_elv, boq, drawing, ai_engineer and
  site_testing warnings are not yet code-paired.
- Release gate: correctly closed — 10 blocking rows open; BOQ
  seed prices still need Mohamed's market review; Play Store
  still needs his own keystore.

## 15B2 readiness

15C is complete and green. 15B2 was implemented in parallel and
reconciled with 15C in commit `9dbf200` (the parity harness,
release gate and round-trip tests built here run against the
full 25-model catalog there). Mohamed's review of 15C remains
the gate for professional release decisions; the release gate
itself stays closed until blocking sign-off rows 1–10 close.
