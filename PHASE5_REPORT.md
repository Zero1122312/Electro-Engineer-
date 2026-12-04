# Electro Engineer — Phase 5 Report: Power Distribution Depth

Date: 2026-12-04 · Engine version **1.3.0** · Blueprint modules 3 + 6
(power distribution, engineering tools) · Built additively in parallel
with the Phase 3–4 GitHub push/CI work; nothing pushed (see
`PHASE5_NOTES.md`).

## 1. What was built

### Calculation engine (`calculation_engine/power.py`, zero-dependency)

| Calculator | Method (summary) |
|---|---|
| `size_transformer` | Demand kVA (or kW/pf) × (1+growth) / loading target → standard size (25–2500 kVA), per-unit for 1–4 parallel units; loading now/at design; rated current; typical losses P0/Pk (interpolated table), total loss P0+Pk·(loading)², efficiency, annual loss energy at load factor; uk guidance by rating; terminal Ik estimate |
| `size_generator` | Running kVA + largest-motor starting case: starting kVA = motor rated kVA × method multiple (DOL 6, star-delta 2, soft-start 3, VSD 1.2); required = max(running/target loading, starting step/step acceptance 0.60); standard genset series; starting voltage dip via Xd″ = 0.12 pu; diesel fuel model L/h = kW_rated·(0.06+0.21·load fraction); tank runtime |
| `size_ups` | Load kVA at max loading → standard UPS series; battery Wh = load energy/(η_inv·discharge·aging·temperature); Ah at DC bus; 12 V blocks + parallel strings from standard block-Ah series |
| `pf_correction` | Qc = P·(tan φ1 − tan φ2); automatic bank from standard steps (≤12 steps) or given step; achieved pf (signed for leading); capacitor current; capacitor-duty breaker ≥1.5·Ic via the extended device series; current reduction; resonance order hr=√(Ssc/Qc) with 5th/7th proximity + harmonics detuned-reactor guidance (5.67 %/7 %) |
| `earthing_resistance` | Single rod R=ρ/(2πL)·ln(4L/d); multi-rod R/(n·η) with utilisation table + spacing adjustment; required-rods search for a target; plate R=ρ/(4·r_eq); grid by IEEE 80 Sverak; TT/RCD check Ra ≤ 50/Idn; soil-resistivity guidance + Wenner note; achieved Ra feeds Phase 4 TT panel checks |
| `select_incoming_device` | Phase 1 series to 630 A + **MCCB/ACB frames 800–3200 A** with typical Icu (50/50/65/65/65/80/100 kA); wired into `design_panel` incoming selection + Icu check (`incoming_device_type`, `incoming_icu_ka`, `incoming_icu_ok` values) |
| `generate_sld` | Structured SLD (nodes/edges/labels) + deterministic SVG rendering from a Phase 4 panel schedule: source → incomer → busbar → feeders (breaker/cable/load labels, failed feeders red), title block |

Every result carries inputs, steps, assumptions, warnings, references,
Codes Library clause refs and the engine version, per the Phase 1
contract. Reference vectors **S–X** (hand-computed) lock Python↔Dart
parity for all six new calculators.

### Codes Library (dataset `phase5-seed-1`, 10 standards / 26 clauses)

- New clauses: `iec60364-5-54:542` (earth electrodes),
  `eg-code:earthing`, `eg-code:power-supply` (transformers/generators/
  UPS/PF topics) — metadata + original summaries only.
- Calculator links added on `iec60364-1:assessment`,
  `iec60364-5-53:533`, `iec60364-5-54:543`, `iec60364-4-41:411`,
  `eg-code:loads`, `eg-code:protection`, `sbc401:protection`.
- Mobile asset + Dart clause-link table regenerated via the export
  scripts.

### Flutter app

- `mobile/lib/core/calc/power_design.dart` — exact Dart mirror
  (including SLD layout numbers; the app renders the SLD with a
  `CustomPainter`, no new dependencies).
- Power module (`features/power/`): hub (load schedule + 6 Phase 5
  entries), five calculator screens sharing the Phase 1 form/result
  pattern (ResultView: values, steps, warnings, clause chips,
  save-to-project, PDF export), SLD screen (pick a saved panel →
  generate → zoomable diagram, failed feeders red → PDF sheet).
- SLD PDF: A4 landscape diagram (same layout) + feeder schedule table.
- Dashboard: Power Distribution module now opens the Phase 5 hub with
  a Phase 5 badge. Panel results gain the incoming MCCB/ACB frame +
  Icu values. AR/EN strings for all new UI; result value labels for
  all new keys.

### Backend (API 0.5.0)

`POST /power/transformer|generator|ups|pf-correction|earthing|sld|incoming-device`,
plus the six calculators on `/calculations/run`. Engine validation
errors surface as HTTP 422 `{field, message}` as before.

## 2. Tests

- Python: **242 passed** (211 Phase 1–4 + 31 Phase 5: hand-computed
  calculator tests, SLD structure/SVG tests, panel >630 A integration,
  API tests, vectors S–X).
- Dart: **10 new tests** (`power_design_test.dart`, vectors S–X +
  device selection); full suite 57/57. `flutter analyze`: 0 errors,
  0 warnings in Phase 5 code (info-level SDK deprecation notices only,
  same class as pre-existing).

## 3. Limitations (explicit)

- All typical-value tables (transformer losses/uk, starting multiples,
  Xd″, fuel curve, battery factors, capacitor steps, rod η, soil
  ranges, MCCB/ACB Icu) need licensed/manufacturer verification —
  `docs/TABLE_VERIFICATION.md` §2.14–2.19 + checklist rows 25–31.
- Transformer: no harmonic K-factor derating, no tap/voltage-regulation
  study; parallel load-sharing is guidance only.
- Generator: single largest-motor start; no sequential-starting
  optimisation, no altitude/temperature derating, no frequency-dip
  check; fuel model is a two-term typical curve.
- UPS: discharge factor is a single-value stand-in for manufacturer
  constant-power tables; no charger/recharge sizing.
- PF: single operating point (maximum load); light-load leading-pf
  behaviour is warned, not simulated; resonance uses bus Ssc only.
- Earthing: uniform-soil models; no two-layer soil, no step/touch
  voltage verification; grid formula is the Sverak simplification.
- SLD: one sheet, ≤60 feeders; PE/N not drawn; symbols are simplified
  rectangles (not full IEC 60617); the PDF is a preliminary sheet.
- Panel circuit breakers remain capped at 630 A (cable tables cap
  first); only the incoming device uses the extended frames.

## 4. Phase 6 proposal (Mohamed's choice)

- **A — Fire & ELV (recommended):** fire-alarm basics (detector
  spacing/coverage guidance, loop/battery sizing), ELV systems
  (structured cabling counts, CCTV/access-control load + UPS reuse),
  emergency-lighting integration with the Phase 3 checker.
- **B — Site & Testing:** test-record calculators (insulation
  resistance, earth-loop impedance vs Phase 4 Zs limits, RCD trip-time
  checks), commissioning checklists and printable test certificates.

Either way, the TABLE_VERIFICATION sign-off (now incl. §2.14–2.19)
gates any professional release.
