# Phase 6 Report — Fire & ELV (Blueprint Module 10)

**Date:** 2026-12-04 · **Engine:** 1.4.0 · **Dataset:** `phase6-seed-1`
(19 standards / 37 clauses) · **Backend API:** 0.6.0
**Tests:** 277 Python + 73 Dart, all passing · `flutter analyze`:
0 errors, 0 warnings (44 pre-existing info-level lints)

Phase 6 implements the Fire & ELV module: fire-alarm detector
layout, addressable loop design, fire-alarm battery sizing, sounder
coverage, CCTV power/storage budgets, access-control power budgets,
and structured-cabling / PoE channel checks — in the Python engine,
the Dart mirror, the FastAPI backend, and the Flutter UI, with
EN 54 / TIA-568 / IEEE 802.3 references in the Codes Library.

## Deliverables

### Calculation engine (`calculation_engine/fire_elv.py`)

Seven calculators, each returning the Phase 1 result contract
(inputs / values / steps / assumptions / warnings / references /
clause refs / engine version), all carrying the
`FIRE_ELV_GUIDANCE_DISCLAIMER`:

1. **`detector_layout`** — EN 54-14-style guidance bands (smoke
   60 m²/7.5 m ≤ 6 m ceiling, 80 m²/8.5 m ≤ 12 m; heat 30 m²/5.0 m,
   40 m²/5.5 m ≤ 7.5 m), wall limit = half spacing, centred
   rows×cols grid grown from the area estimate (Phase 3 pattern),
   corridor rule (single row, 15 m/10 m spacing for ≤ 2 m wide),
   deep-beam warnings with per-bay column forcing, above-band
   ceilings flagged for beam/aspirating detection. Outputs detector
   coordinates for the plan view.
2. **`fire_loop`** — device count vs loop capacity (default 126),
   isolator count (every 32), quiescent/alarm current budget,
   loop resistance and voltage drop (governing single-break case;
   intact-loop value = break/4), cable-size recommendation on
   voltage failure.
3. **`fire_battery`** — EN 54-4 style sizing:
   Ah = (Is×24 h + Ia×0.5 h) × 1.25 aging, standard 12 V SLA block
   selection (max 4 parallel strings), achieved standby solved
   back, charger minimum = Is + 0.8·Ah/24 h.
4. **`sounder_coverage`** — required level = max(65 dB(A),
   ambient + 5 dB), 75 dB(A) sleeping; inverse-square coverage
   radius with room-loss allowance; square-pattern count iterated
   to meet the minimum level; VAD recommendation at ≥ 85 dB(A)
   ambient; one sounder per enclosed room enforced.
5. **`cctv_budget`** — camera groups by watts or IEEE 802.3 PoE
   class (af/at/bt3/bt4), switch PoE budget check + 25% spare
   recommendation, storage TB from bitrate × hours × motion ×
   retention (+ overhead, disk count), NVR channel check, UPS
   sizing reusing Phase 5 battery factors.
6. **`access_control`** — controllers/readers/locks current budget
   (standby with lock duty, peak with all locks energised), PSU
   selection (peak × 1.25), battery backup on the fire formula,
   permanent fire-release interface warning.
7. **`structured_cabling`** — 90 m + 10 m = 100 m channel rules,
   category conductor resistance (temperature-corrected), PoE
   voltage-drop solver V² − Vpse·V + P·Reff = 0 for af/at/bt3/bt4,
   maximum deliverable PD power, bundle-heating warning for
   4-pair powering over long channels.

Reference vectors **Y–AE** (7 hand-computed cases) added to
`reference_vectors.json`; the Dart mirror
(`mobile/lib/core/calc/fire_elv.dart`) reproduces them exactly,
including a `DetectorLayoutOutcome` wrapper carrying plan
coordinates.

### Codes Library

Dataset `phase6-seed-1`: 9 new standards (EN 54-14, EN 54-4,
EN 54-3, EN 54-23, Egyptian Code for Fire Protection of Buildings,
ANSI/TIA-568, IEEE 802.3, EN 60839-11, EN 62676) and 11 new clauses
(detector siting, loops, battery, sound level, VADs, Egyptian fire
alarm systems, PoE, channel, access power, recording, Egyptian ELV)
— metadata + original summaries only, all flagged
`needs_licensed_verification`. Calculator↔clause links regenerated
for all 7 new calculators; mobile seed asset re-exported.

### Backend

New routers `backend/app/routers/fire.py`
(`/fire/detector-layout|loop|battery|sounder`) and
`backend/app/routers/elv.py`
(`/elv/cctv|access-control|structured-cabling`), permissive
`{"inputs": {...}}` bodies, engine validation errors → HTTP 422.
The 7 calculator ids are also registered in the generic
`/calculations` dispatch. API version 0.6.0.

### Flutter UI

- Dashboard: **Fire & ELV module activated** (Phase 6 badge) →
  `FireHomeScreen` hub with 7 calculators.
- `DetectorLayoutScreen`: form (room/corridor, smoke/heat, beams,
  guidance overrides) + **detector plan** (`DetectorPlan`:
  coverage circles at the farthest-point radius, numbered markers,
  dimension/spacing labels, physical LTR orientation like the
  Phase 3 heatmap) + **A4 plan PDF** (`fire_pdf.dart`: plan
  drawing, detector schedule table, results/steps/warnings/refs).
- `fire_screens.dart`: loop, battery, sounder, CCTV (dynamic
  camera-group editor), access-control and cabling forms on a
  shared form base mirroring Phase 5; all results use the shared
  `ResultView` (values, steps, warnings, clause links,
  save-to-project, generic PDF export).
- Full AR/EN string coverage (hub, fields, value labels, 33 new
  warning texts).

### Tests

- Python: `tests/test_fire_elv.py` (hand-computed vectors +
  behaviour + validation) and `tests/test_fire_elv_api.py`
  (endpoints + 422 mapping). Suite: **277 passed** (242 + 35 new).
- Dart: `mobile/test/fire_elv_test.dart` — vectors Y–AE parity +
  9 behaviour checks (corridor rule, height failure, loop VD
  recommendation, charger failure, VAD flag, PoE/PSU/channel
  failures, clause refs). Suite: **73 passed** (57 + 16 new).
- `flutter analyze --no-fatal-infos --no-fatal-warnings`:
  **0 errors, 0 warnings**.

## Limitations

- **Guidance-level data:** EN 54 spacing bands, loop device
  currents/capacities, battery series, sounder criteria, PoE class
  powers and cable resistances are typical values pending Mohamed's
  licensed sign-off (TABLE_VERIFICATION §2.20–2.25, checklist rows
  32–38). Professional release remains gated; every result states
  this.
- **Loop model:** voltage drop lumps the alarm current at the far
  end (single-break worst case); per-device distributed simulation
  and manufacturer loop calculators remain authoritative.
- **Detector layout:** rectangular rooms/corridors only — no
  ceiling voids, racking, sloped ceilings or air-movement modelling.
- **Sounder model:** open-area inverse-square with a flat room-loss
  allowance; no door/partition attenuation modelling beyond the
  enclosed-room rule.
- **CCTV storage:** decimal TB, average bitrate with a motion
  factor; RAID is outside the overhead allowance.
- **Access control:** lock-cable voltage drop is not modelled
  (use the voltage-drop calculator for long runs).

## Phase 7 proposal

**A — Site & Testing (recommended):** insulation-resistance,
earth-fault-loop-impedance and RCD test calculators checked against
Phase 4/5 limits (disconnection times, Ra×Idn ≤ 50 V), commissioning
checklists, and printable test certificates (initial verification +
periodic inspection) reusing the PDF/report infrastructure.
**B — BOQ & Reports:** bill-of-quantities generation from saved
projects/panels with PDF/Excel export.
**C — Drawing Studio:** 2D layout editor combining lighting plans,
detector plans and SLDs.
