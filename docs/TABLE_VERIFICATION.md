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

### 2.20 Detector spacing guidance (Phase 6)

- **Engine data:** point-detector bands — smoke 60 m²/7.5 m (ceiling
  ≤ 6 m), 80 m²/8.5 m (≤ 12 m); heat 30 m²/5.0 m (≤ 6 m), 40 m²/5.5 m
  (≤ 7.5 m); wall limit = half spacing; corridor spacing 15 m (smoke)
  / 10 m (heat) for corridors ≤ 2 m wide; beam threshold 10% of
  ceiling height; minimum wall clearance 0.5 m
  (`DETECTOR_GUIDANCE` in `fire_elv.py`).
- **Verify against:** licensed EN 54-14 (detector siting tables,
  ceiling-height classes, beam/ceiling-void rules, corridor rules)
  and the Egyptian Code for Fire Protection of Buildings (adopted
  edition, detector placement and zoning requirements). Confirm
  whether national rules cap the area per detector below the EN 54-14
  guidance for any occupancy.

### 2.21 Fire-loop device data (Phase 6)

- **Engine data:** 126 devices/loop capacity, isolator every 32
  devices, quiescent 0.5 mA/device, detector alarm 15 mA, sounder
  alarm 20 mA, loop current limit 500 mA, 24 V supply / 17 V device
  minimum, cable sizes 1.0–6 mm², 1000 m loop-length warning.
- **Verify against:** the selected panel manufacturer's loop
  calculator and device datasheets (protocol capacities, isolator
  ratings per EN 54-17, sounder current vs tone/volume, cable
  capacitance limits). These values vary widely by manufacturer and
  must be replaced per project.

### 2.22 Fire-alarm battery basis (Phase 6)

- **Engine data:** 24 h standby + 30 min alarm, aging factor 1.25,
  12 V SLA block series 7–200 Ah (max 4 parallel strings), charger
  rule = quiescent + 80% recharge in 24 h.
- **Verify against:** licensed EN 54-4 (battery/charger requirements,
  recharge time, fault monitoring) and the governing fire code's
  standby duration (some occupancies require 72 h). Confirm block
  sizes and discharge behaviour with the battery manufacturer.

### 2.23 Sounder criteria (Phase 6)

- **Engine data:** 65 dB(A) minimum, ≥ 5 dB above ambient, 75 dB(A)
  sleeping areas, VAD threshold 85 dB(A) ambient, 120 dB(A) maximum,
  6 dB room-loss allowance, inverse-square falloff.
- **Verify against:** licensed EN 54-14 (audibility criteria), EN 54-3
  (sounder output data), EN 54-23 (VAD coverage classes) and national
  guidance for sleeping accommodation and hearing-impaired occupants.
  Confirm door-attenuation assumptions for enclosed rooms.

### 2.24 CCTV / PoE / structured-cabling data (Phase 6)

- **Engine data:** IEEE 802.3 PSE class powers (af 15.4 W, at 30 W,
  bt3 60 W, bt4 90 W), PD limits/minimum voltages, channel rules
  90 + 10 = 100 m, conductor resistance Cat5e/Cat6 9.4 Ω/100 m,
  Cat6A 8.2 Ω/100 m at 20 °C, UPS VA series and Phase 5 battery
  factors, 25% PoE/PSU spare-capacity guidance.
- **Verify against:** licensed IEEE 802.3 (PoE clauses), ANSI/TIA-568
  and ISO/IEC 11801 (channel limits, resistance, bundle-heating
  derating per TIA TSB-184), EN 62676 (recording/retention), and
  camera/switch manufacturer data (PSE voltage range, per-port
  budgets, storage calculators).

### 2.25 Access-control device data (Phase 6)

- **Engine data:** reader 100 mA, maglock 500 mA @ 100% duty, strike
  300 mA @ 10% duty, controller 300 mA, 2 doors/controller, PSU
  series 2–30 A, battery basis 4 h standby + 30 min alarm × 1.25.
- **Verify against:** licensed EN 60839-11 (grading, standby
  requirements) and selected hardware datasheets (inrush currents,
  REX/exit devices, lock cable voltage-drop limits). Confirm the
  fire-release interface and escape-route locking rules with the
  Egyptian fire code and the project fire strategy.

### 2.26 Elsewedy Egyptian cable reference (APPROVED — Mohamed sign-off 2026-12-04)

- **Source:** Elsewedy Cables "Power Cables Catalogue" (no printed
  edition; PDF created 2024-01-02, 170 pp.) — full extraction report in
  `docs/ELSEWEDY_EXTRACTION.md`; structured dataset
  `knowledge_core/elsewedy_cables.json` (`elsewedy-eg-1`); engine data
  generated into `calculation_engine/elsewedy.py` +
  `mobile/lib/core/calc/elsewedy_data.dart`.
- **Status of every Elsewedy row below: APPROVED by Mohamed on
  2026-12-04** (his instruction: «اعتمد السويدي مرجع افتراضي»).
  `elsewedy_eg` is now the engine default reference (installation
  default `free_air`); `iec_typical` remains selectable. Elsewedy
  results cite "Elsewedy Power Cables Catalogue (PDF 2024), p.X —
  approved reference (Mohamed, 2026-12-04)" and no longer carry a
  pending-sign-off warning. Approval covers: catalogue edition
  acceptance (A5), the multicore 2-core/3-core + free-air-default
  mapping, kt Tables 3–4 interpolation/clamping, kg Tables 9–10
  choices with the duct IEC fallback, the VD R/X derivation from
  Table 19, the SC Tables 14–17 method, anomaly dispositions A1–A4
  (A1: p.63 "9" treated as 69 A print error — Cu/PVC 10 mm²
  free-air results carry an A1 warning; A2–A4 noted, engine paths
  unaffected as documented), and `elsewedy_eg` as default.
  **Manufacturer data ≠ Egyptian Code compliance:** code-edition
  confirmation and clause-level compliance sign-off remain a
  separate future item (rows 1–12 / Egyptian Code position).

| Engine data | Catalogue source | Status |
|---|---|---|
| Multicore unarmoured ratings (ground/duct/free air), Cu/Al × PVC/XLPE, 2/3-core, 1.5–300 mm² | pp.70, 72, 88, 90 | APPROVED 2026-12-04 (Mohamed) |
| Rating conditions (air 30 °C shaded, ground 20 °C, 1.0 K·m/W, 0.5 m, IEC 60287) | p.18 | APPROVED 2026-12-04 (Mohamed) |
| kt Tables 3–4 (linear interpolation, clamp 15–55 °C) | p.19 | APPROVED 2026-12-04 (Mohamed) |
| kg Table 10 (air, perforated touching 1 tray) / Table 9 (ground trefoil); duct = IEC fallback | p.21 | APPROVED 2026-12-04 (Mohamed) |
| R: DC20 + Table 1 α to Tmax; X derived from Table 19 (pf 0.8, √3 basis) | pp.19, 27 + product tables | APPROVED 2026-12-04 (Mohamed) |
| SC: Tables 14–17 1 s ratings + implied k (115.0/143.33/75.83/94.17) | pp.24–25 | APPROVED 2026-12-04 (Mohamed) |
| Dataset-only tables (5–8, 11–13, 18, single-core/armoured ratings, 400–500 mm²) | pp.20–26, 61–99 | APPROVED 2026-12-04 (Mohamed) |

- **Conflicts vs the IEC-typical engine data** (different installation
  basis — method C clipped direct vs Elsewedy free-air/ground/duct per
  IEC 60287; see ELSEWEDY_EXTRACTION.md §6 for the full table):
  120 mm² Iz0 — Cu/PVC 220 vs 270 (air) / 315 (ground) / 234 (duct);
  Cu/XLPE 259 vs 337/368/272; Al/PVC 172 vs 210/245/182; Al/XLPE 205
  vs 262/286/211. Free-air exceeds method C by +14–42 % depending on
  combo. kt Table 3 is slightly more conservative than the √ formula
  above 30 °C (PVC 40 °C: 0.84 vs 0.866); kg Table 10 is markedly less
  conservative than the engine grouping table (3 cables: 0.82 vs
  0.70). SC k factors agree within rounding. The §2.1 doc↔engine
  discrepancy (269 vs 259 A) is not resolved by Elsewedy.
- **Anomalies dispositioned 2026-12-04 (Mohamed):** A1 p.63 "9"
  treated as 69 A (print error; dataset stores 69 with the printed
  9 retained, and Cu/PVC 10 mm² free-air results carry an A1
  warning); A2 Table 11 non-monotonic entries noted (engine uses
  Table 10); A3 XLPE AC column ≤16 mm² noted (engine derives R
  from DC20 + α); A4 Table 18 column order noted (engine VD uses
  Table 19; verify before any single-core VD use); A5 no printed
  edition — catalogue (PDF 2024) accepted as the reference edition
  — see ELSEWEDY_EXTRACTION.md §7.
- **Confirmed (Mohamed, 2026-12-04):** this catalogue is the
  Egyptian reference edition; the 2-core/3-core + free-air-default
  mapping; grouping-table choices and the duct fallback; kt
  interpolation/clamping; the VD R/X derivation; the SC table
  method; anomaly dispositions above; and `elsewedy_eg` is the
  default reference. Egyptian Code position: manufacturer data
  does not replace code compliance — licensed-code verification
  remains open as a separate future item.

### 2.27 Insulation-resistance minima and test voltages (Phase 7)

- **Engine data:** SELV/PELV 0.5 MΩ @ 250 V DC; ≤ 500 V circuits
  0.5 MΩ @ 500 V; > 500 V 1.0 MΩ @ 1000 V; temperature correction
  halving per 10 °C to a 20 °C reference; < 2× margin warning.
- **Verify against:** licensed IEC 60364-6 Table 6.1 (bands,
  minima, test voltages, test application points) and IEC 61557-2
  (instrument requirements); confirm the temperature-correction
  rule and any Egyptian Code additions.

### 2.28 Loop-impedance criteria (Phase 7)

- **Engine data:** Zs_max = U0/Ia with Ia = curve upper magnetic
  threshold (B 5×, C 10×, D 20× In, as §2.13); RCD criterion
  50 V/IΔn; 80 % ambient-reading rule band; disconnection times
  reused from Phase 4.
- **Verify against:** licensed IEC 60364-4-41 (Zs ≤ U0/Ia, device
  Ia from manufacturer time-current curves where instantaneous
  trip is not assured), IEC 60364-6 (measurement methods, Zs at
  every point vs sampling), and the status of the 80 % rule of
  thumb in the governing code.

### 2.29 RCD trip-time and ramp limits (Phase 7)

- **Engine data:** general RCD ≤ 300 ms @ 1×IΔn, ≤ 40 ms @ 5×IΔn;
  S-type 130–500 ms @ 1×IΔn, ≤ 150 ms @ 5×IΔn; ramp trip in
  (0.5×IΔn, 1×IΔn].
- **Verify against:** licensed IEC 61008-1/-2-1 (break times by
  IΔn and type, incl. F/B types not yet modelled) and IEC 61557-6;
  confirm test points (0°/180°, half-wave) in the governing code.

### 2.30 Earth-electrode test rules (Phase 7)

- **Engine data:** fall-of-potential current probe ≥ 5× electrode
  length/depth, voltage probe at 62 %; TT limit Ra×IΔn ≤ 50 V;
  seasonal factor 1–5 applied multiplicatively.
- **Verify against:** licensed IEC 60364-5-54 / -6 and IEC 61557-5
  (probe placement for rod/ring/grid electrodes, plateau checks),
  and seasonal-correction practice for Egyptian soils.

### 2.31 Continuity tolerance and checklist content (Phase 7)

- **Engine data:** expected R1+R2 from ρ(T)/S×L (Phase 1 constants,
  row 7); acceptance at measured ≤ expected × (1 + 10 %); hot
  R1+R2 at insulation Tmax for Zs estimation; checklist item banks
  following the IEC 60364-6 inspection/test sequence.
- **Verify against:** licensed IEC 60364-6 (continuity methods,
  ring-circuit cross-connection tests not yet modelled, inspection
  schedule items) and IEC 61557-4; confirm the tolerance policy and
  the Egyptian Code / authority checklist additions.

### 2.32 BOQ seed rate library (Phase 8)

- **Current source:** typical Egyptian market budget estimates
  (EGP, 2026-12) embedded as the BOQ seed library; cable rates are
  pattern-generated from a 3-core base table × core factor,
  breaker rates from a rating/pole formula. Every result carries
  `warn_rates_estimate` and every rate is user-editable.
- **Verify against:** current supplier/contractor quotations
  before any tender or purchase; review the pattern formulas and
  the default waste (10 %), contingency (5 %) and VAT (14 %)
  assumptions against the project contract terms.

### 2.33 Drawing Studio guidance values (Phase 9)

- **Current source:** design-assist rules embedded in the drawing
  engine: detector coverage radius = EN 54-14 spacing limit / √2
  (square-pattern worst-point distance) evaluated on a 0.5 m grid
  inset by the room wall margin; minimum luminaire spacing 0.5 m;
  socket connected load 200 W (editable per plan/device); route
  height = ceiling − 0.3 m; conduit size class by circuit device
  count (≤4: 20 mm, ≤8: 25 mm, else 32 mm); default panel fault
  level Ik = 6 kA for Phase 4 checks when a plan panel states none.
  Every drawing result carries `warn_drawing_assist`.
- **Verify against:** the architectural drawings and the licensed
  EN 54-14 / EN 12464-1 / IEC 60364 criteria for the project;
  confirm socket load allowances, containment sizing (cable fill)
  and the real fault level at each panel before installation or
  ordering. Routed lengths are Manhattan estimates — measure final
  routes on issued drawings.

### 2.34 AI Engineer pipeline guidance defaults (Phase 10)

- **Current source:** design-assist rules embedded in the AI
  pipeline (all brief-overridable, all stated in result
  assumptions): socket load 200 W each at pf 0.9 with demand
  factor 0.5, socket circuits ≤ 8 outlets on 16 A + 30 mA RCD,
  lighting circuits ≤ 12 luminaires on 10 A at pf 0.95; loads of
  1 kW+ per unit get one circuit per unit; incoming device sized
  with spare factor 1.25 on demand current; feeder minimum size
  4 mm² (VD re-verified at the raised size); generic-load lengths
  estimated to the room centre with route-height allowances;
  detectors assigned to the first lighting circuit for plan
  routing (fire loop designed separately in Phase 6); parser
  defaults — 746 W/hp, per-load-type pf/demand factors, computer
  300 W / printer 500 W / TV 150 W when no power is stated;
  default fault level 6 kA when the brief states none (Phase 9
  default). Circuit cable sizing covers ampacity + VD with SC
  thermal/disconnection verified by the panel design; feeder SC
  thermal vs upstream let-through I²t is a stated verification
  item, not computed. Every AI result carries the Phase 10
  disclaimer (`warn_ai_assist` in the app).
- **Verify against:** project load data and nameplates (hp
  conversions, pf/demand defaults), the supply fault study,
  containment/cable-fill practice, and the licensed IEC 60364 /
  Egyptian Code criteria behind the underlying calculators
  (§2.1–§2.33). Confirm the grouping limits, spare factor and
  feeder minimum against company practice before adopting AI
  packages as issued designs.

### 2.35 Project Manager guidance defaults (Phase 11)

- **Current source:** management rollup rules embedded in the PM
  calculators (all stated in result assumptions, `warn_pm_guidance`
  in the app): task status completion done 100 % / in-progress
  50 % / todo and blocked 0 %, weighted by per-task weights
  (default 1); site progress = latest dated entry per system
  (lighting, power, fire, earthing), averaged over systems with
  data; overall progress = equal-weight mean of the task and site
  components; milestone at-risk window 14 days with an 80 %
  completion threshold; health precedence overdue > at-risk >
  on-track; open issues = failed calculations + overdue tasks +
  blocked tasks + pending sign-off rows (failed circuits/records
  counted as detail only). BOQ totals and demand are copied from
  stored results, never recomputed.
- **Verify against:** Mohamed's project-management practice —
  whether in-progress should count 50 %, whether task and site
  progress should weigh equally, the at-risk window/threshold,
  and whether blocked tasks should count as open issues. Site
  percentages remain self-reported entries: verify on site before
  external reporting.

### 2.36 UGR method and task limits (Phase 13)

- **Current source:** CIE 117 tabular UGR in
  `calculation_engine/photometry.py` (`ugr_calculation`): Guth
  position-index formula p(σ, τ) with σ the angle between the line
  of sight and the eye→source line and τ = atan(|lateral|/dz);
  luminaire luminance L = I(γ, φ)/(A·cos γ) with MF applied;
  solid angle ω = A·cos γ/d²; background luminance estimated by
  the room flux balance Lb = ρ_avg·Eavg/π (Eavg from the
  photometric-UF lumen method). Per-task limits in
  `SPACE_TYPES`: office/classroom/lecture/hospital ward 19,
  retail/workshop 22, corridor/stairs/warehouse/parking 25
  (EN 12464-1 metadata level). Observer defaults: room centre
  looking along +length and +width at 1.2 m eye height.
- **Verify against:** CIE 117 (position-index table vs formula
  implementation, Lb definition) and licensed EN 12464-1 UGR
  limits per task; confirm the MF-on-luminance choice and the
  default observer set against Mohamed's practice (e.g. UGR
  tables per luminaire vs point calculation).

### 2.37 Daylight factor BRE split-flux method (Phase 13)

- **Current source:** BRE/Lynes average daylight factor
  DF = T·Aw·θ·M/(A_total·(1−ρ_avg²)) in `daylight_calculation`;
  component split by flux fractions (vertical-window factor 0.5,
  45 % of direct entering flux to the workplane, obstruction
  reflectance for the externally reflected part, ρ/(1−ρ) flux
  balance internally), scaled to the BRE total; DFmin estimated
  from the depth/window-height ratio (0.4 up to 2.5, else 0.2).
- **Verify against:** EN 17037 daylight criteria and BRE
  split-flux guidance; confirm the 45 % workplane fraction and
  the depth-ratio uniformity guidance against a detailed
  daylight model for a reference room.

### 2.38 LENI simplified factors (Phase 13)

- **Current source:** EN 15193 simplified LENI =
  P·t·F_D·F_O/(1000·A) with DF-binned daylight dependency
  F_D (DF <1: 1.0; 1–2: 0.9; 2–3: 0.8; 3–5: 0.7; >5: 0.6),
  occupancy factor default 0.9, annual hours default 2500;
  parasitic/standby energy excluded.
- **Verify against:** licensed EN 15193-1 (F_D/F_O determination
  by daylight supply and controls); replace bins with the
  standard's method for professional energy reporting.

### 2.39 IES/LDT parsing conventions + DXF import subset (Phase 13)

- **Current source:** LM-63 relative photometry scaled by
  multiplier × ballast × lamp lumens/1000, absolute photometry
  (lumens = −1) as absolute candela, TILT=INCLUDE factor applied
  at 0° tilt, symmetry inferred from the stored C-plane range;
  EULUMDAT cd/klm scaled by conversion × lamp flux/1000 with
  symmetry-indicator expansion; flux by trapezoidal
  2π·Iavg(γ)·sin γ over stored γ nodes. DXF import reads
  LINE/LWPOLYLINE/POLYLINE/CIRCLE/TEXT, $INSUNITS scaling with
  two-point calibration override, rooms from closed polylines
  and A-ROOM rectangles.
- **Verify against:** manufacturer IES/LDT files for products
  Mohamed actually specifies (integrated flux vs datasheet
  lumens/LORL, C-plane orientation vs plan axes) and CAD
  drawings from a real project (units, block-exploded walls,
  room detection).

### 2.40 CAD conventions + realistic-mode shading approximations (Phase 14)

- **Current source:** original Drawing Studio Pro CAD model
  (ENGINEERING_RULES §13) built from published conventions only —
  DXF R12 ASCII entity/layer practice, CAD object-snap priority
  (endpoint > midpoint > center > grid), aligned/linear dimension
  geometry, wall-loop closure (every node degree 2, one cycle),
  door leaf + swing-arc and window triple-line symbols, and the
  DXF layer map (A-WALL/A-DOOR/A-WINDOW/A-ROOM/A-DIMS/A-LABEL,
  E-LITE/E-FIRE/E-POWER/E-ELV/E-CIRCUIT/E-TEXT). No AutoCAD or
  DIALux assets, blocks or code.
- **Realistic 3D mode** is a visualisation approximation, not a
  lighting calculation: Lambert-shaded solid faces with brightness
  from face mean illuminance (floor from the lux-grid mean, walls
  from wall band means, normalised 0–1000 lx → 0.25–1.0 factor),
  radial-gradient luminaire glow sprites scaled by flux, light-grey
  ceiling. It reuses the same point-by-point numbers as the
  false-colour view; it is not ray-traced and must never be quoted
  as a lux result.
- **Verify against:** office CAD practice on a real project —
  snap priorities and tolerances while drafting, dimension
  extension/tick/text placement, wall pairing and door/window
  attachment on imported architectural DXF files, layer naming
  when the exported DXF lands in AutoCAD, and that the realistic
  shading reads honestly (no face brighter than its computed
  illuminance justifies) next to the false-colour view.

### 2.41 Verification gate as data (Phase 12)

- The §4 checklist is mirrored in
  `calculation_engine/verification.py` (rows, module, priority,
  §-ref, bilingual titles, what-to-check, data location) and
  generated into the Dart mirror
  (`mobile/lib/core/calc/verification_data.dart`). Priorities:
  rows 1-10 release-blocking, edition/safety rows high, the rest
  normal; rows 39-46 signed.
- `verification_status` (vectors BF/BG) reports totals and the
  release gate; the app shows the same data on the Verification
  screen and the backend at `GET /meta/verification`.
  `docs/SIGNOFF_DASHBOARD.md` is the burn-down view.
- Signing procedure: §4 record → engine update + tests →
  flip the row in verification.py → regenerate Dart data +
  dashboard (ENGINEERING_RULES §16.1).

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
| 32 | Detector spacing bands + corridor/beam rules vs EN 54-14 + Egyptian fire code (§2.20) | | | | |
| 33 | Loop capacities/currents/isolators vs panel manufacturer data (§2.21) | | | | |
| 34 | Fire battery basis (24 h + 30 min, charger rule) vs EN 54-4 + fire code (§2.22) | | | | |
| 35 | Sounder criteria + VAD thresholds vs EN 54-14/-3/-23 (§2.23) | | | | |
| 36 | PoE class powers, PD limits, channel rules, cable resistances vs IEEE 802.3 / TIA-568 (§2.24) | | | | |
| 37 | Access-control currents/standby vs EN 60839-11 + hardware data (§2.25) | | | | |
| 38 | EN 54 / EN 60839-11 / EN 62676 / TIA-568 editions confirmed + clause refs recorded | | | | |
| 39 | Elsewedy catalogue edition accepted as Egyptian reference (A5) (§2.26) | Elsewedy Power Cables Catalogue (PDF 2024; no printed edition — A5 accepted) | 2026-12-04 | see §2.26 | yes — tests green |
| 40 | Elsewedy multicore ratings + 2/3-core mapping + free-air default (§2.26) | Elsewedy catalogue pp.70/72/88/90 (multicore ratings) + p.18 conditions | 2026-12-04 | see §2.26 | yes — tests green |
| 41 | Elsewedy kt Tables 3–4 interpolation/clamping (§2.26) | Elsewedy catalogue p.19 Tables 3–4 | 2026-12-04 | see §2.26 | yes — tests green |
| 42 | Elsewedy kg Tables 9–10 choices + duct IEC fallback (§2.26) | Elsewedy catalogue p.21 Tables 9–10; duct = IEC fallback (approved) | 2026-12-04 | see §2.26 | yes — tests green |
| 43 | Elsewedy VD R/X derivation from Table 19 (§2.26) | Elsewedy catalogue p.27 Table 19 + DC20/Table 1 α | 2026-12-04 | see §2.26 | yes — tests green |
| 44 | Elsewedy SC Tables 14–17 method (§2.26) | Elsewedy catalogue pp.24–25 Tables 14–17 | 2026-12-04 | see §2.26 | yes — tests green |
| 45 | Elsewedy anomalies A1–A4 disposition (§2.26) | A1→69 A print error (warning in results); A2–A4 noted (see §2.26) | 2026-12-04 | see §2.26 | yes — tests green |
| 46 | elsewedy_eg default-reference decision + Egyptian Code position (§2.26) | elsewedy_eg = DEFAULT; manufacturer data ≠ Egyptian Code compliance (code sign-off separate) | 2026-12-04 | see §2.26 | yes — tests green |
| 47 | Insulation minima/test voltages + temperature correction vs IEC 60364-6 Table 6.1 (§2.27) | | | | |
| 48 | Zs criteria, Ia basis and 80 % rule vs IEC 60364-4-41/-6 (§2.28) | | | | |
| 49 | RCD trip-time/ramp limits vs IEC 61008 (§2.29) | | | | |
| 50 | Fall-of-potential probe rules + seasonal factor vs IEC 60364-5-54/-6 (§2.30) | | | | |
| 51 | Continuity tolerance + checklist content vs IEC 60364-6 (§2.31) | | | | |
| 52 | IEC 60364-6 / 61008 / 61557 editions confirmed + clause refs recorded | | | | |
| 53 | BOQ seed rate library + pattern formulas + waste/contingency/VAT defaults vs current market quotations (§2.32) | | | | |
| 54 | Drawing Studio guidance: coverage radius, socket load, route height, conduit classes, default Ik (§2.33) | | | | |
| 55 | AI Engineer pipeline defaults: socket 200 W/demand 0.5, grouping limits, spare 1.25, feeder min 4 mm², parser pf/demand + hp defaults, SC bases (§2.34) | | | | |
| 56 | Project Manager guidance: 50 % in-progress convention, task weights, 14-day at-risk window, 80 % milestone threshold, equal task/site weighting, open-issues composition (§2.35) | | | | |
| 57 | UGR method (CIE 117 Guth formula, flux-balance Lb, MF on luminance) + EN 12464-1 per-task limits (§2.36) | | | | |
| 58 | Daylight factor BRE split-flux fractions + depth-ratio uniformity guidance vs EN 17037 (§2.37) | | | | |
| 59 | LENI DF-binned F_D factors + occupancy/hours defaults vs EN 15193-1 (§2.38) | | | | |
| 60 | IES/LDT parsing conventions (scaling, symmetry, tilt) + DXF import subset/room detection vs manufacturer files and real CAD drawings (§2.39) | | | | |
| 61 | CAD/DIALux-style UI conventions + realistic-mode shading approximations (§2.40) | | | | |

**Sign-off:** ______________________  **Date:** ____________

Until rows 1–10 are complete, the release checklist gate in
DEVELOPMENT_ROADMAP.md §7 keeps every release labeled
preliminary/educational.
