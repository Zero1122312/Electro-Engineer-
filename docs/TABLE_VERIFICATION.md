# Electro Engineer — Licensed-Table Verification Pack

**Purpose:** every numeric table and guidance value the Phase 1 engine
ships is listed here with its source, its current verification status,
and exactly what must be checked against a licensed copy of
**IEC 60364-5-52 / IEC 60364-4-43** and the **Egyptian Electrical Code**
(and **SBC 401** where Saudi positioning is claimed) before any
professional release. Until the checklist in §4 is signed off, all
releases are preliminary/educational only (Roadmap §7).

**Engineering reviewer:** Mohamed (electrical design engineer).
**Status date:** 2026-12-04.

---

## 1. How verification works

1. Obtain licensed current editions (IEC Webstore / HBRC Egyptian Code /
   SBC 401 via the Saudi Building Code National Committee). Record the
   exact edition + amendment state in §4.
2. For each table below: compare cell-by-cell, note every difference in
   the sign-off table, and update the engine data
   (`calculation_engine/units.py` + Dart mirror
   `mobile/lib/core/calc/constants.dart`) in the same change.
3. Re-run both test suites (Python `pytest tests -q`, Dart
   `flutter test`); update reference vectors whose expected values move;
   bump `ENGINE_VERSION` and record the change in the release notes.
4. Only then may the in-app/PDF "typical values" disclaimers be relaxed
   for the verified tables — per table, not globally.

## 2. Tables requiring licensed verification

### 2.1 Tabulated ampacity Iz0 — reference method C (CRITICAL)

- **Engine data:** `AMPACITY_IZ0_A` in `calculation_engine/units.py`;
  mirrors `ampCuPvc`, `ampCuXlpe`, `ampAlPvc`, `ampAlXlpe` in
  `mobile/lib/core/calc/constants.dart`.
- **Current source:** typical published values for reference method C
  (clipped direct, multicore, 30 °C ambient), flagged in code and in
  every cable result (`AMPACITY_DISCLAIMER`).
- **Verify against:** IEC 60364-5-52 ampacity tables for reference
  method C (Tables B.52.2–B.52.5 family in the annex structure of the
  current edition — confirm exact table numbers in the licensed copy),
  and the Egyptian Code's cable tables for the same method.
- **Known discrepancy to resolve first:** `docs/ENGINEERING_RULES.md`
  §3.4 prints a Cu/XLPE column (1.5 mm² → 18.5 A, 120 mm² → 269 A,
  sizes to 630 mm²) that does **not** match the implemented engine data
  (1.5 mm² → 18 A, 120 mm² → 259 A, sizes to 300 mm²). The engine values
  are what the reference vectors lock. The reviewer must decide the
  authoritative column from the licensed tables and align doc + engine
  + vectors together.
- **Also confirm:** aluminium minimum offered size (engine: 16 mm²);
  whether single-phase circuits should use two-loaded-conductor tables
  instead of the multicore table (Phase 1 is conservative and flags it);
  Egyptian Code ambient-temperature basis (Egyptian design ambients are
  often above 30 °C — confirm whether Iz0 should be re-based).

### 2.2 Grouping correction factors kg

- **Engine data:** `GROUPING_FACTORS` (units.py) / `groupingFactors`
  (constants.dart): n=1→1.00 … 20→0.38, next-higher-n rule between keys.
- **Verify against:** IEC 60364-5-52 grouping reduction-factor tables
  for the applicable arrangement (bunched/clipped, in air/conduit —
  the factor set differs by arrangement; confirm which arrangement the
  Phase 1 single-table simplification may claim, and whether separate
  tables per arrangement are needed).

### 2.3 Ambient-temperature correction kt

- **Engine:** formula `kt = sqrt((Tmax − Ta)/(Tmax − 30))`, Tmax = 70 °C
  (PVC) / 90 °C (XLPE).
- **Verify against:** IEC 60364-5-52 ambient-temperature correction
  tables (Table B.52.14 family). The formula reproduces the table trend;
  confirm tabulated values at 5 °C steps, especially below 30 °C where
  kt > 1, and the Egyptian Code's ambient basis.

### 2.4 Short-circuit adiabatic k factors

- **Engine data:** Cu/PVC 115, Cu/XLPE 143, Al/PVC 76, Al/XLPE 94
  (`K_FACTORS`).
- **Verify against:** IEC 60364-4-43 §434 / IEC 60364-5-54 k-factor
  tables for the exact conductor/insulation combinations, including
  initial/final temperature assumptions.

### 2.5 Conductor constants

- **Engine data:** ρ20 Cu 0.0175, Al 0.0282 Ω·mm²/m; α Cu 0.00393,
  Al 0.00403 /°C; Tmax PVC 70 °C, XLPE 90 °C.
- **Verify against:** IEC 60364-5-52 conductor-resistance basis and
  IEC 60228 conductor classes (confirm whether class-2 stranded values
  should replace the solid-conductor resistivity for larger sizes).

### 2.6 Lighting utilisation factors UF

- **Engine data:** `UF_TABLES` — three reflectance sets
  (70/50/20, 50/30/20, 30/10/10), K = 0.6…5.0, linear interpolation,
  clamped outside with warning.
- **Verify against:** manufacturer photometry is the real fix (Phase 3
  luminaire database). Until then, confirm the typical UF set against a
  published direct-distribution luminaire table (CIES/IES/CIBSE lumen-
  method practice) and record which luminaire distribution it represents.
  Target lux guidance should be cross-checked with EN 12464-1 task
  tables and any Egyptian Code lighting levels.

### 2.7 Standard size series

- **Engine data:** breakers 6–630 A; cable sizes 1.5–300 mm² (engine)
  vs 1.5–630 mm² (ENGINEERING_RULES §2.2 — align); transformers
  25–2500 kVA.
- **Verify against:** IEC 60898/60947 preferred ratings availability in
  the Egyptian market, Egyptian standard cable sizes, and utility
  transformer size series. Decide the Phase 2+ upper cable range
  (400–630 mm²) and add ampacities only from verified tables.

### 2.8 Guidance values (engineering judgment, confirm explicitly)

| Value | Engine default | Confirm |
|---|---|---|
| Voltage-drop limit | 5% (3% suggested for lighting finals) | IEC 60364-5-52 §525 guidance + Egyptian Code limits per circuit type |
| Cable reactance X | 0.08 Ω/km | Typical LV multicore range; consider size-dependent X table |
| Phase-imbalance warning | > 15% | Utility/consultant practice threshold |
| Transformer margin | demand × 1.25 | Utility loading practice |
| SHRmax (spacing) | 1.5 | Luminaire-dependent; manufacturer SHR in Phase 3 |
| Maintenance factor range | warn outside 0.6–0.9 | EN 12464-1 / CIE maintenance practice |

### 2.9 Seed luminaire photometry (Phase 3)

- **Engine data:** `calculation_engine/luminaires.py` — 13 seed
  luminaires with analytic intensity distributions (cosine-power /
  batwing shapes normalised to 1000 lm/klm), typical lumens/watts/CCT/
  CRI/dimensions/SHRmax per type. Flagged `typical_photometry` in
  every result that uses one.
- **Verify against:** manufacturer IES/LDT photometry for the actual
  products to be specified. The seed set is for preliminary design and
  software verification; professional release needs either (a) a
  curated manufacturer-verified luminaire library, or (b) a release
  note restricting lighting results to preliminary estimates with
  mandatory DIALux/manufacturer verification. Decide with Mohamed
  which products (Egyptian-market brands) seed the verified library.

### 2.10 Photometric UF method (split-flux) vs typical UF table

- **Engine data:** `photometric_uf()` — direct ratio by grid
  integration + interreflected component by integrating-room flux
  balance (ENGINEERING_RULES §6.8). For the seed panel at K = 1.0,
  70/50/20 it gives UF ≈ 0.61 vs the §2.6 typical table's 0.52 —
  the split-flux value runs optimistic vs conservative tables.
- **Verify against:** manufacturer CU/UF tables for the seed panel
  distribution (cosine) across K = 0.6–5.0 and the three reflectance
  sets. If a systematic bias is confirmed, apply a documented
  correction or restrict the photometric UF to layouts verified by
  the point-by-point grid (which it already feeds). Record the
  comparison in this pack before professional release.

### 2.11 Space-type illuminance / uniformity targets (EN 12464-1)

- **Engine data:** `SPACE_TYPES` — 10 space types with target lux and
  U0 (office 500/0.6, classroom 300/0.6, lecture 500/0.6, corridor
  100/0.4, stairs 100/0.4, warehouse 200/0.4, retail 300/0.6,
  workshop 300/0.6, indoor parking 75/0.4, hospital ward 100/0.6),
  clause-linked to `en12464-1:illuminance`, flagged
  `needs_licensed_verification`.
- **Verify against:** licensed EN 12464-1 task/area tables (exact
  task rows: e.g. classroom vs lecture, warehouse aisle vs packing)
  and any Egyptian Code / SBC lighting levels that govern locally.
  Confirm U0 values per space (task-area uniformity) and whether the
  0.5 m wall-margin convention matches the adopted assessment rules.

### 2.12 Emergency-lighting criteria (EN 1838)

- **Engine data:** centre-line minimum 1 lx, max:min 40:1, durations
  1 h/3 h, battery defaults η = 0.85, aging 0.8, 3.6 V — all
  guidance-level, clause-linked to EN 1838 entries.
- **Verify against:** licensed EN 1838 (escape-route centre-line and
  central-band values, open-area anti-panic 0.5 lx, glare limits,
  duration selection rules) and the governing Egyptian fire/building
  code requirements (route widths, signage, testing). Battery sizing
  must be confirmed against chosen manufacturers' maintained-output
  and battery data.

### 2.13 Panel design values (Phase 4)

- **Engine data:** `calculation_engine/panels.py` +
  `mobile/lib/core/calc/panel_design.dart`.
- **Disconnection times** (IEC 60364-4-41 structure): TN 0.4 s (final
  ≤32 A) / 5 s; TT 0.2 s / 1 s; IT first-fault alarm. **Verify against:**
  licensed IEC 60364-4-41 disconnection-time tables for the actual
  nominal voltage and circuit classification, and Egyptian Code
  equivalents. Confirm the ≤32 A final-circuit boundary treatment.
- **Magnetic-trip multiples Ia:** B = 5×In, C = 10×In, D = 20×In (upper
  IEC 60898 thresholds). **Verify against:** IEC 60898-1 trip ranges and
  the actual device types used (MCB vs MCCB electronic trips differ).
- **Minimum-fault factor:** 0.95 × U0 with hot (Tmax) conductor
  resistance. **Verify against:** IEC 60364-4-41 / national guidance on
  conductor resistance correction for fault calculations.
- **SC thermal t_eff:** 0.02 s when If ≥ Ia, else the required
  disconnection time; far-end fault basis. **Verify against:**
  manufacturer let-through I²t tables for the selected devices — the
  adiabatic far-end check is a simplification; near-panel faults rely
  on device current limitation.
- **Icu series:** 4.5–100 kA typical device offerings. **Verify
  against:** IEC 60947-2 rated ultimate short-circuit breaking
  capacities available in the Egyptian market; confirm whether Ics
  (service breaking capacity) must also be checked per project spec.
- **Selectivity ratios:** ≥2.0 likely / 1.6–2.0 partial / <1.6 unlikely
  (rating-ratio only, indicative). **Verify against:** manufacturer
  selectivity (discrimination) tables for each device pair — ratio
  rules do not replace them.
- **Busbar ratings:** 63–4000 A standard series, derating factor input.
  **Verify against:** IEC 61439 busbar temperature-rise/short-circuit
  withstand (Icw/Ipk) data and enclosure-specific derating; neutral
  guidance ≥ max(estimated neutral current, 50 % of incoming) and the
  equal-pf neutral-current estimate need project-specific confirmation
  (harmonic neutral loading is NOT modelled).
- **Diversity/demand defaults:** per-circuit demand factors and panel
  diversity are user inputs (default 1.0). **Verify against:** Egyptian
  Code / utility demand guidance per load type before professional use.
- **Enclosure space:** module counts (incoming 4/8/12/16 by rating;
  1ph MCB 1, RCBO 2, 3ph 3/4), 20 % spare default, 150 mm/row +
  width guidance. **Verify against:** manufacturer enclosure dimensions,
  heat-dissipation limits and IEC 61439 assembly verification.
- **TT earth electrode:** Ra default 20 Ω when not measured; Ra × Idn
  ≤ 50 V check. **Verify against:** measured Ra and IEC 60364-4-41 TT
  conditions; the default must never substitute for a measurement.

### 2.14 Transformer losses and uk guidance (Phase 5)

- **Engine data:** `TRANSFORMER_LOSSES_W` (P0/Pk for 100–2500 kVA,
  interpolated) and uk guidance (4 % ≤630 kVA, 5 % ≤1250, 6 % ≤2000,
  7 % above) in `calculation_engine/power.py` +
  `mobile/lib/core/calc/power_design.dart`.
- **Verify against:** IEC 60076 loss tiers / manufacturer test
  certificates for the actual units; Egyptian utility loss-evaluation
  practice if annual-loss economics are quoted. Confirm uk per rating
  and vector group before using terminal-Ik estimates.

### 2.15 Generator starting, Xd″ and fuel curve (Phase 5)

- **Engine data:** starting multiples (DOL 6×, star-delta 2×,
  soft-start 3×, VSD 1.2× motor kVA), step acceptance 0.60, Xd″ =
  0.12 pu, fuel model L/h = kW_rated × (0.06 + 0.21 × load fraction),
  standard genset series 10–2500 kVA.
- **Verify against:** motor nameplate locked-rotor kVA/code letters,
  genset manufacturer motor-starting curves and ISO 8528 performance
  classes, and site derating (altitude/temperature). Fuel figures
  must be replaced by the selected set's consumption table.

### 2.16 UPS battery factors (Phase 5)

- **Engine data:** inverter efficiency 0.92, discharge factor 0.85,
  aging 0.8, temperature 1.0 defaults; block-Ah series
  7–200 Ah; UPS series 1–1000 kVA.
- **Verify against:** battery manufacturer constant-power discharge
  tables at the actual autonomy/temperature (the single discharge
  factor is a stand-in), IEC 62040 autonomy/recharge requirements,
  and the chosen UPS topology efficiency at the actual load.

### 2.17 Capacitor bank data (Phase 5)

- **Engine data:** step series 5/10/20/25/50 kvar (≤12 steps),
  capacitor-duty breaker ≥ 1.5 × Ic, resonance order hr = √(Ssc/Qc)
  with ±0.5 proximity to the 5th/7th, detuned guidance 5.67 %/7 %.
- **Verify against:** IEC 60831/61921 capacitor ratings (harmonic
  current, inrush, back-to-back switching), utility pf tariff rules,
  and a harmonic survey where VFD/UPS loads dominate.

### 2.18 Earthing models and soil data (Phase 5)

- **Engine data:** rod formula R = ρ/(2πL)·ln(4L/d); utilisation
  factors η by rod count (1.00→0.65) with spacing adjustment
  (−0.05 below 1×L, +0.05 at ≥2×L); plate R = ρ/(4·r_eq); grid by
  IEEE 80 Sverak; soil ranges (wet clay 10–50, loam 50–100, sandy
  200–1000, rock >1000 Ω·m); TT check Ra ≤ 50/Idn.
- **Verify against:** measured Wenner resistivity (seasonal worst
  case), IEC 60364-5-54 electrode requirements, IEEE 80 step/touch
  criteria for grids, and corrosion/material rules for the chosen
  electrodes. The Phase 4 TT default Ra = 20 Ω must be replaced by
  measured/calculated values in real designs.

### 2.19 MCCB/ACB frame data above 630 A (Phase 5)

- **Engine data:** frames 800/1000 MCCB Icu 50 kA, 1250/1600 MCCB
  65 kA, 2000 ACB 65 kA, 2500 ACB 80 kA, 3200 ACB 100 kA
  (`EXTENDED_BREAKER_SERIES`), used by panel incoming selection.
- **Verify against:** IEC 60947-2 manufacturer frames available in
  the Egyptian market (Icu/Ics/Icw, trip-unit ranges, selectivity
  tables with downstream devices). Confirm whether Ics must also be
  checked per project specification.

## 3. What "verified" changes in the product

- Per-table: replace typical values with licensed values, keep the
  edition stamp in code (`source` + `edition` fields), re-run vectors,
  bump `ENGINE_VERSION`.
- UI/PDF: the disclaimer text narrows to the still-unverified tables.
- Codes Library: the corresponding clause entries move from
  `needs_licensed_verification` to verified metadata with edition +
  clause/page recorded (summaries remain original; tables themselves
  are never reproduced in the library).

## 4. Reviewer sign-off checklist (Mohamed)

| # | Item | Licensed source (edition/amendment) | Checked (date) | Differences found | Engine updated + tests green |
|---|---|---|---|---|---|
| 1 | Iz0 Cu/PVC method C | | | | |
| 2 | Iz0 Cu/XLPE method C (resolve §2.1 doc↔engine discrepancy) | | | | |
| 3 | Iz0 Al/PVC + Al/XLPE method C | | | | |
| 4 | Grouping factors kg (arrangement basis) | | | | |
| 5 | kt table vs formula | | | | |
| 6 | k factors (4 combinations) | | | | |
| 7 | ρ20 / α / Tmax constants | | | | |
| 8 | UF tables (luminaire basis recorded) | | | | |
| 9 | Standard size series (breakers/cables/transformers) | | | | |
| 10 | Guidance values (§2.8) | | | | |
| 11 | Egyptian Code edition confirmed + clause refs recorded | | | | |
| 12 | SBC 401 edition confirmed (only if Saudi positioning claimed) | | | | |
| 13 | Seed luminaire photometry replaced/accepted (§2.9 decision) | | | | |
| 14 | Split-flux UF vs manufacturer CU comparison (§2.10) | | | | |
| 15 | Space-type lux/U0 targets vs EN 12464-1 task tables (§2.11) | | | | |
| 16 | Emergency criteria vs EN 1838 + Egyptian fire/building code (§2.12) | | | | |
| 17 | EN 1838 edition confirmed + clause refs recorded | | | | |
| 18 | Disconnection times vs IEC 60364-4-41 tables (§2.13) | | | | |
| 19 | Ia multiples + Icu/Ics policy vs device data (§2.13) | | | | |
| 20 | SC thermal t_eff vs manufacturer I²t (§2.13) | | | | |
| 21 | Selectivity ratio rules vs manufacturer tables (§2.13) | | | | |
| 22 | Busbar/neutral ratings + Icw/Ipk vs IEC 61439 data (§2.13) | | | | |
| 23 | Enclosure module/space guidance vs manufacturer data (§2.13) | | | | |
| 24 | TT Ra default + Ra×Idn ≤ 50 V policy (§2.13) | | | | |
| 25 | Transformer losses P0/Pk + uk guidance (§2.14) | | | | |
| 26 | Generator starting multiples / Xd″ / fuel curve (§2.15) | | | | |
| 27 | UPS battery factors + discharge tables (§2.16) | | | | |
| 28 | Capacitor steps / 1.5×Ic rule / detuned policy (§2.17) | | | | |
| 29 | Earthing η factors, soil ranges, Sverak grid (§2.18) | | | | |
| 30 | MCCB/ACB frames + Icu/Ics policy (§2.19) | | | | |
| 31 | IEC 60076 / 62040 / 60831 editions confirmed + clause refs recorded | | | | |

**Sign-off:** ______________________  **Date:** ____________

Until rows 1–10 are complete, the release checklist gate in
DEVELOPMENT_ROADMAP.md §7 keeps every release labeled
preliminary/educational.
