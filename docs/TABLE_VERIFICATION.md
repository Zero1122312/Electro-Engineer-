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

**Sign-off:** ______________________  **Date:** ____________

Until rows 1–10 are complete, the release checklist gate in
DEVELOPMENT_ROADMAP.md §7 keeps every release labeled
preliminary/educational.
