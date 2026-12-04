# Elsewedy Catalogue Extraction — Egyptian Cable Reference

**Dataset:** `knowledge_core/elsewedy_cables.json` (dataset id
`elsewedy-eg-1`), extracted 2026-12-04.
**Status of every value below:** APPROVED — Mohamed signed off on
2026-12-04 (`docs/TABLE_VERIFICATION.md` §2.26, rows 39–46).
`elsewedy_eg` is the engine default reference (installation default
`free_air`); `iec_typical` remains selectable. Manufacturer data
does not by itself establish Egyptian Code compliance (separate
future item).

## 1. Catalogue identification

| Item | Value |
|---|---|
| Title (cover + back cover) | **POWER CABLES CATALOGUE** — "Power to Rely on" |
| Publisher | Elsewedy Cables (Elsewedy Electric), Power Cables Division, Plot No. 13co3, Cairo Festival City, 5th Settlement, New Cairo, Egypt |
| Edition / year | **No printed edition or year anywhere in the catalogue** (cover, index p.3, clarification sheet p.164, back cover all checked). PDF metadata: created 2024-01-02 (Adobe InDesign 19.0), modified 2025-07-27. Cited in the app as "Elsewedy catalog (Power Cables Catalogue, PDF 2024)". |
| Pages | 170 (A4) |
| File | `workspace/user/files/_______________2_p672.pdf` (32,966,896 bytes) |
| Ampacity basis | IEC 60287 (p.18); cables to IEC 60502 / HD 603 where stated per family |
| Scope (index p.3) | General information & technical data p.8; Overhead conductors p.30; HTLS p.48; Low Voltage Cables p.60; Medium Voltage Cables p.114; High & Extra High Voltage p.146; Handling & Laying p.158; Clarification sheet p.164; Certifications p.166 |

Catalogue families: overhead AAC/AAAC/ACSR/ACSR-AW and HTLS
ACCC/ACSS/TACSR/STACIR; LV 450/750 V indoor + flexible wires;
0.6/1 (1.2) kV single-core (unarmoured/ATA/AWA) and multicore
(unarmoured/STA/SWA), Cu and Al, PVC and XLPE, 2/3/4-core and
4-core reduced-neutral; 1.8/3 kV families; MV XLPE 3.6/6–18/30 kV;
HV/EHV to 500 kV.

## 2. Extraction method

1. Text/tables extracted with the documents-skill extractor
   (`extract_pdf.py`; evidence in `~/workspace/documents/elsewedy-p672/`).
2. Key pages rendered and **read visually**: pp.1, 3, 18–22, 24, 26, 27,
   63, 70, 72, 88 (headers, column order, conditions, anomalies).
3. LV product tables (pp.61–99) parsed programmatically by product-code
   rows (903 rows), then validated: token counts per row, monotonicity
   of every rating column, and visual spot-checks on pp.63/70/72/88.
4. General tables (pp.18–27) transcribed from the page images and
   cross-checked against layout text.
5. `tests/test_elsewedy.py` locks spot values read from the page images
   (e.g. p.70 Cu/PVC 3-core 120 mm² free air = 270 A; p.27 Table 19
   Cu/PVC 120 mm² = 0.334 mV/A/m; p.19 Table 3 PVC 40 °C = 0.84;
   p.24 Cu/XLPE 120 mm² 1 s = 17.2 kA).

## 3. Rating conditions (p.18, §D.7–D.11)

- Ambient air **30 °C (shaded)**; ground **20 °C**; ground thermal
  resistivity **100 K·cm/W = 1.0 K·m/W**; burial depth **0.5 m**; duct
  inner diameter = 1.5 × cable/group outer diameter; soil drying
  ignored; 50 Hz; unity load factor.
- "All cables ampacities are based on IEC 60287." Deviating conditions:
  derating Tables 3–11.
- Short-circuit: Tables 13–17; Isc,t = Isc,1/√t.
- Voltage drop: 1-phase Vd = 2·I·ℓ·(R·cosφ + X·sinφ); 3-phase
  Vd = √3·I·ℓ·(R·cosφ + X·sinφ); LV drop should not exceed 3–5 %;
  data in Tables 18–19.

## 4. Tables captured in the dataset

| Catalogue table | Page | Dataset key | Engine use |
|---|---|---|---|
| Table 1 metal properties (ρ, α) | 19 | `metal_properties_table1_p19` | R temperature correction (α Cu 0.00393, Al 0.00403) |
| Table 3 air-temperature derating | 19 | `derating.table3...` | kt for free-air (interp. 15–55 °C) |
| Table 4 ground-temperature derating | 19 | `derating.table4...` | kt for ground/duct |
| Table 5 burial-depth derating | 20 | `derating.table5...` | dataset only |
| Table 6 soil resistivity derating | 20 | `derating.table6...` | dataset only |
| Table 7 PVC rated-temperature factors | 20 | `derating.table7...` | dataset only |
| Table 8 single-core ground grouping | 20 | `derating.table8...` | dataset only |
| Table 9 multicore ground grouping | 21 | `derating.table9...` | kg for ground (touching trefoil) |
| Table 10 multicore air grouping | 21 | `derating.table10...` | kg for free air (perforated trays touching, 1 tray) |
| Table 11 single-core air grouping | 22 | `derating.table11...` | dataset only (see A2) |
| Table 12 separation distances | 23 | `derating.table12...` | dataset only |
| Table 13 max SC temperatures | 23 | `derating.table13...` | dataset only |
| Tables 14–17 SC currents (0.1–5 s) | 24–25 | `short_circuit_tables14_17` | 1 s ratings + implied k; SC check |
| Table 18 VD single-core (mV/A/m) | 26 | `voltage_drop.table18...` | dataset only (see A4) |
| Table 19 VD multicore (mV/A/m) | 27 | `voltage_drop.table19...` | X derivation (below) |
| LV product tables: ratings, Rdc20, Rac, Ø, weight | 61–99 | `lv_families` (903 rows) | multicore unarmoured ratings + Rdc20 wired |

LV families extracted in full (ratings ground/duct/free-air for
multicore; ground flat/trefoil/duct + air flat-sep/flat-touched/
trefoil-touched for single-core): 450/750 V indoor (p.61) and flexible
(p.62); 0.6/1 kV single-core Cu/Al × PVC/XLPE × unarmoured/ATA/AWA
(pp.63–69, 82–87); multicore Cu/Al × PVC/XLPE × unarmoured/STA/SWA,
2/3/4-core + reduced-neutral (pp.70–81, 88–99).

**Catalogued but not extracted into the engine** (out of LV engine
scope; page refs kept in the dataset): overhead conductors pp.30–47,
HTLS pp.48–59, 1.8/3 kV pp.100–113, MV pp.114–145, HV/EHV pp.146–157.

## 5. Engine integration decisions (for sign-off)

1. **Reference option:** `size_cable(..., reference="iec_typical" |
   "elsewedy_eg", installation="free_air" | "ground" | "duct")`.
   Default is `elsewedy_eg` (approved 2026-12-04). Python + Dart mirror; results cite
   "Elsewedy catalog (Power Cables Catalogue, PDF 2024), p.X".
2. **Cable form:** multicore unarmoured; 3-phase → 3-core table,
   1-phase → 2-core table. Single-core and armoured data are in the
   dataset for future use, not wired yet.
3. **Installation default:** free air (shaded) — the closest catalogue
   analogue to an in-air installation; ground/duct selectable.
4. **kt:** Table 3 (air) / Table 4 (ground+duct), linear interpolation,
   clamped outside 15–55 °C with a warning. For buried/duct the input
   ambient is treated as ground temperature (stated in assumptions).
5. **kg:** Table 10 perforated-trays-touching 1-tray row for air
   (conservative next-higher cable count; >9 clamped + warning);
   Table 9 touching-trefoil for ground (>6 clamped + warning);
   **duct has no catalogue grouping table** → IEC-typical kg fallback,
   stated in assumptions.
6. **Voltage drop:** R from catalogue DC20 corrected with Table 1 α to
   Tmax; X derived per size from Table 19 at pf 0.8 via
   mV/A/m = √3·(R·cosφ + X·sinφ)·1000. Derived X range 0.074–0.110
   Ω/km (physically sane; reproduces Table 19 exactly at pf 0.8 —
   locked by test). The user reactance input is ignored on the
   Elsewedy path.
7. **Short-circuit:** adiabatic check with k implied by the catalogue
   1 s table at 120 mm² (Cu/PVC 115.0, Cu/XLPE 143.33, Al/PVC 75.83,
   Al/XLPE 94.17) **and** the selected size must satisfy the catalogue
   1 s table directly (Isc,1s ≥ Isc·√t).
8. **Size range:** engine sizes 1.5–300 mm² intersected with catalogue
   availability (Al from 16 mm²). Catalogue 400/500 mm² rows are in
   the dataset; engine cap stays 300 mm² (breaker range 630 A).

## 6. Conflicts with the current IEC-typical engine data

Elsewedy ratings are **not** the same installation basis as the
engine's method C (clipped direct) table, so differences are expected
and must not be read as errors in either dataset:

| Combo (3-core, 120 mm²) | Engine Iz0 method C | Elsewedy free air | Elsewedy ground | Elsewedy duct |
|---|---|---|---|---|
| Cu/PVC | 220 A | 270 A | 315 A | 234 A |
| Cu/XLPE | 259 A | 337 A | 368 A | 272 A |
| Al/PVC | 172 A | 210 A | 245 A | 182 A |
| Al/XLPE | 205 A | 262 A | 286 A | 211 A |

Across all sizes, Elsewedy free-air exceeds method C by +14–29 %
(Cu/PVC), +25–42 % (Cu/XLPE), +16–28 % (Al/PVC), +22–30 % (Al/XLPE).
Ground ratings are higher still (20 °C ground, 1.0 K·m/W). Selecting
`elsewedy_eg` therefore typically selects one size smaller than the
IEC-typical path for the same load (e.g. vector AM: 50 mm² vs 70 mm²).

- **kt:** catalogue Table 3 is slightly more conservative than the
  engine √ formula at high ambients (PVC 40 °C: 0.84 vs 0.866;
  XLPE 40 °C: 0.90 vs 0.913) and less generous below 30 °C.
- **kg:** catalogue Table 10 is markedly less conservative than the
  engine grouping table (2 cables 0.88 vs 0.80; 3 cables 0.82 vs
  0.70; 9 cables 0.73 vs 0.50) — different arrangement basis
  (perforated tray, single layer).
- **VD:** engine X = 0.08 Ω/km fixed vs catalogue-derived
  0.074–0.110 Ω/km; R bases agree closely (catalogue DC20 ≈ IEC 60228
  class-2 maxima).
- **SC k:** catalogue-implied k matches the engine k factors
  (115/143/76/94) within rounding — no conflict.
- The §2.1 doc↔engine discrepancy (ENGINEERING_RULES Cu/XLPE
  120 mm² = 269 A vs engine 259 A) is **not** resolved by Elsewedy
  (337 A free air is a different method); it stays open for licensed
  IEC verification.

## 7. Anomalies — flagged, not guessed

- **A1 (p.63):** Cu/PVC single-core 10 mm² free-air "Flat Touched"
  prints **9** (sequence 37, 48, 9, 85 — a dropped digit).
  **Dispositioned 2026-12-04:** treated as **69 A** (print error);
  dataset stores 69 with the printed 9 retained
  (`air_flat_touched_printed`). Engine multicore path does not use
  this single-core row; Cu/PVC 10 mm² free-air results carry an
  A1 warning.
- **A2 (p.22):** Table 11 perforated trefoil spaced, 2 trays:
  0.97, 0.93, **0.98** (non-monotonic); vertical perforated 2 trays:
  1.00, 0.90, 0.80. Stored as printed; engine grouping uses Table 10.
- **A3 (p.88):** Cu/XLPE AC resistance at 90 °C for sizes ≤16 mm²
  equals the PVC AC-at-70 °C values (1.5 mm²: 14.6 Ω/km); from
  25 mm² the 90 °C column is consistent (DC × ≈1.275). Engine derives
  R from DC20 + α instead of the printed AC column.
- **A4 (p.26):** Table 18 header grid is dense (12 numeric columns);
  column order transcribed from the header layout and stored for
  reference. Engine VD uses Table 19. Verify Table 18 columns before
  any future single-core VD use.
- **A5:** no printed edition/year (see §1). Mohamed to confirm this
  catalogue is the edition he wants as the Egyptian reference.
- Reduced-neutral rows (144) were parsed with paired phase/neutral
  resistances; a small number of 4-core reduced-neutral AC values in
  the catalogue differ slightly between the 4-core and reduced-neutral
  tables for the same phase size (manufacturing tolerance note applies
  catalogue-wide: "data is approximate and subjected to manufacturing
  tolerance").

## 8. Sign-off record (Mohamed, 2026-12-04)

Mohamed approved («اعتمد السويدي مرجع افتراضي»): catalogue edition
acceptance (A5); multicore/2-core–3-core mapping; free-air default +
ground/duct options; Table 10/9 grouping choices and the duct kg
fallback; kt interpolation/clamping; VD R/X derivation and Table 19
√3 basis; SC table+k method; anomalies A1–A4 disposition (A1: p.63
"9" treated as 69 A print error, with an in-result A1 warning on
Cu/PVC 10 mm² free-air selections; A2–A4 noted); and `elsewedy_eg`
as the default reference. Recorded in `docs/TABLE_VERIFICATION.md`
§2.26 checklist rows 39–46. Egyptian Code compliance sign-off
remains a separate future item.
