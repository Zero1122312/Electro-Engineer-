# Sign-off Dashboard — Licensed-Table Gate (Phase 12)

Generated from `calculation_engine/verification.py` (the same
data the app's Verification screen and `GET /meta/verification`
read). Regenerate after any sign-off or review-date change:
`python tools/generate_signoff_dashboard.py` plus
`python calculation_engine/export_verification_dart.py`.

## Gate status

- Rows: **61** total · **8 signed** · **53 open** (13.1% signed)
- Release-blocking open (rows 1-10): **10** — while > 0 every release stays labeled preliminary/educational
- High-priority open: **17**
- Signed: Elsewedy rows 39-46 (Mohamed, 2026-12-04). Manufacturer-data approval — Egyptian Code compliance is rows 11-12.

- **Last reviewed** column: date Mohamed last reviewed the row
  (Elsewedy rows 39-46 signed 2026-12-04; "—" = not yet reviewed).
  Rows reviewed long ago should be re-checked before signing.
- **Review by** column (Phase 15A): target date for Mohamed's
  licensed-source check of each blocking/high row, following the
  burn-down order below. Targets are planning dates only; a row
  stays open until it is actually checked and signed.

## Next review targets

| Review by | Rows |
|---|---|
| 2026-12-21 | 11 |
| 2026-12-28 | 1, 2, 53 |
| 2027-01-04 | 3, 4, 5, 18, 24 |
| 2027-01-11 | 6, 7, 16, 32, 47, 48, 49 |
| 2027-01-18 | 8, 9, 10, 12, 17, 31, 34, 35, 38, 52 |
| 2027-01-25 | 57 |

## Suggested burn-down order

1. **Rows 1-7 (IEC cable tables)** — unblocks the release gate; one licensed IEC 60364-5-52/-4-43 session.
2. **Row 11 (Egyptian Code edition)** — the code position behind every Egyptian claim; pair with rows 16/32 (fire code).
3. **Rows 18/24/47-49 (safety criteria)** — disconnection, TT, test limits: highest engineering-risk rows.
4. **Row 53 (BOQ rates)** — commercial risk; needs current supplier quotations, quick to close.
5. **Edition rows 12/17/31/38/52** — metadata-only, batch them.
6. **Remaining guidance rows** — module by module, any order.

## Per-module status

| Module | Phase | Rows | Signed | Open | Blocking | High |
|---|---|---|---|---|---|---|
| Cables & protection | 1 | 10 | 0 | 10 | 10 | 0 |
| Codes Library editions | 2 | 2 | 0 | 2 | 0 | 2 |
| Lighting design | 3 | 9 | 0 | 9 | 0 | 3 |
| Panel design | 4 | 7 | 0 | 7 | 0 | 2 |
| Power distribution | 5 | 7 | 0 | 7 | 0 | 1 |
| Fire & ELV | 6 | 7 | 0 | 7 | 0 | 4 |
| Elsewedy Egyptian reference | 2 | 8 | 8 | 0 | 0 | 0 |
| Site & testing | 7 | 6 | 0 | 6 | 0 | 4 |
| BOQ & reports | 8 | 1 | 0 | 1 | 0 | 1 |
| Drawing Studio | 9 | 2 | 0 | 2 | 0 | 0 |
| AI Engineer | 10 | 1 | 0 | 1 | 0 | 0 |
| Project Manager | 11 | 1 | 0 | 1 | 0 | 0 |

## Rows in detail

### Cables & protection — الكابلات والحماية (Phase 1)

| Row | Status | Priority | Item | Mohamed must check | Where | Last reviewed | Review by |
|---|---|---|---|---|---|---|---|
| 1 | open | blocking | Iz0 Cu/PVC method C (§2.1) | Compare every engine Iz0 value with IEC 60364-5-52 Table B.52.2 (method C). | `calculation_engine/cables.py + constants` | — | 2026-12-28 |
| 2 | open | blocking | Iz0 Cu/XLPE method C (doc/engine discrepancy) (§2.1) | Resolve the 269 A (rules doc) vs 259 A (engine) 120 mm2 conflict against the licensed table. | `calculation_engine/cables.py; ENGINEERING_RULES §3.4` | — | 2026-12-28 |
| 3 | open | blocking | Iz0 Al/PVC + Al/XLPE method C (§2.1) | Compare aluminium Iz0 values with IEC 60364-5-52 Table B.52.2. | `calculation_engine/cables.py` | — | 2027-01-04 |
| 4 | open | blocking | Grouping factors kg (arrangement basis) (§2.2) | Confirm the kg arrangement basis against IEC 60364-5-52 Tables B.52.17-21. | `calculation_engine/cables.py` | — | 2027-01-04 |
| 5 | open | blocking | kt table vs formula (§2.3) | Confirm kt interpolation/formula against IEC 60364-5-52 Tables B.52.14-15. | `calculation_engine/cables.py` | — | 2027-01-04 |
| 6 | open | blocking | k factors (4 combinations) (§2.4) | Confirm k = 115/143/76/94 against IEC 60364-4-43 Table 43A. | `calculation_engine/cables.py` | — | 2027-01-11 |
| 7 | open | blocking | rho20 / alpha / Tmax constants (§2.5) | Confirm resistivity, temperature coefficient and max conductor temperatures. | `calculation_engine/cables.py` | — | 2027-01-11 |
| 8 | open | blocking | UF tables (luminaire basis recorded) (§2.6) | Record which luminaire basis the UF table assumes, or accept the split-flux path. | `calculation_engine/lighting.py` | — | 2027-01-18 |
| 9 | open | blocking | Standard size series (breakers/cables/transformers) (§2.7) | Confirm preferred size series against IEC 60059 / manufacturer ranges. | `calculation_engine/constants (Dart) + engine tables` | — | 2027-01-18 |
| 10 | open | blocking | Guidance values (Phase 1 defaults) (§2.8) | Review Phase 1 guidance defaults (VD limits, demand factors) against the Egyptian Code. | `docs/TABLE_VERIFICATION.md §2.8` | — | 2027-01-18 |

### Codes Library editions — إصدارات مكتبة الأكواد (Phase 2)

| Row | Status | Priority | Item | Mohamed must check | Where | Last reviewed | Review by |
|---|---|---|---|---|---|---|---|
| 11 | open | high | Egyptian Code edition confirmed + clause refs (§2.8) | Name the licensed Egyptian Code edition in hand and record clause refs per topic. | `knowledge_core/seed.json (eg-code)` | — | 2026-12-21 |
| 12 | open | high | SBC 401 edition confirmed (Saudi positioning only) (§2.8) | Only needed if Saudi positioning is claimed in the store listing. | `knowledge_core/seed.json (sbc-401)` | — | 2027-01-18 |

### Lighting design — تصميم الإضاءة (Phase 3)

| Row | Status | Priority | Item | Mohamed must check | Where | Last reviewed | Review by |
|---|---|---|---|---|---|---|---|
| 13 | open | normal | Seed luminaire photometry replaced/accepted (§2.9) | Replace the 13 analytic seed luminaires with manufacturer photometry, or accept as typical. | `calculation_engine/luminaires.py` | — | — |
| 14 | open | normal | Split-flux UF vs manufacturer CU comparison (§2.10) | Compare split-flux UF (0.61 at K=1.0) with manufacturer CU tables (0.52). | `calculation_engine/lighting_design.py` | — | — |
| 15 | open | normal | Space-type lux/U0 targets vs EN 12464-1 (§2.11) | Check the space-type target table against EN 12464-1 task tables. | `calculation_engine/lighting_design.py (SPACE_TYPES)` | — | — |
| 16 | open | high | Emergency criteria vs EN 1838 + Egyptian fire code (§2.12) | Confirm 1 lx centre-line, 40:1 uniformity and battery basis against EN 1838 and the Egyptian fire/building code. | `calculation_engine/lighting_design.py` | — | 2027-01-11 |
| 17 | open | high | EN 1838 edition confirmed + clause refs (§2.12) | Record the EN 1838 edition and clause refs in the Codes Library. | `knowledge_core/seed.json` | — | 2027-01-18 |
| 57 | open | high | UGR method + EN 12464-1 task limits (§2.36) | Confirm CIE 117 Guth position-index implementation, flux-balance Lb estimate, MF-on-luminance choice and per-task UGR limits (office 19 etc.) against CIE 117 / licensed EN 12464-1. | `calculation_engine/photometry.py (ugr_calculation); lighting_design SPACE_TYPES` | — | 2027-01-25 |
| 58 | open | normal | Daylight factor BRE split-flux method (§2.37) | Confirm BRE/Lynes DF formula application, sky/external/internal component fractions and depth-ratio uniformity guidance against EN 17037 / BRE guidance. | `calculation_engine/photometry.py (daylight_calculation)` | — | — |
| 59 | open | normal | LENI simplified factors (EN 15193) (§2.38) | Confirm DF-binned daylight dependency factors F_D and occupancy defaults against licensed EN 15193-1. | `calculation_engine/photometry.py (_LENI_FD_BINS)` | — | — |
| 60 | open | normal | IES/LDT parsing conventions + DXF import subset (§2.39) | Confirm LM-63 relative/absolute scaling, TILT=INCLUDE at 0 deg, EULUMDAT symmetry handling, and DXF room-detection rules against manufacturer files / CAD drawings. | `calculation_engine/photometry.py; calculation_engine/drawing.py (drawing_dxf_import)` | — | — |

### Panel design — تصميم اللوحات (Phase 4)

| Row | Status | Priority | Item | Mohamed must check | Where | Last reviewed | Review by |
|---|---|---|---|---|---|---|---|
| 18 | open | high | Disconnection times vs IEC 60364-4-41 (§2.13) | Confirm TN 0.4/5 s and TT 0.2/1 s limits against IEC 60364-4-41 tables. | `calculation_engine/panels.py` | — | 2027-01-04 |
| 19 | open | normal | Ia multiples + Icu/Ics policy vs device data (§2.13) | Confirm MCB magnetic multiples (B 5x, C 10x, D 20x upper) and Icu/Ics policy against device data. | `calculation_engine/panels.py` | — | — |
| 20 | open | normal | SC thermal t_eff vs manufacturer I2t (§2.13) | Compare adiabatic far-end check with manufacturer let-through I2t. | `calculation_engine/panels.py` | — | — |
| 21 | open | normal | Selectivity ratio rules vs manufacturer tables (§2.13) | Replace indicative selectivity ratios with manufacturer selectivity tables. | `calculation_engine/panels.py` | — | — |
| 22 | open | normal | Busbar/neutral ratings + Icw/Ipk vs IEC 61439 (§2.13) | Confirm busbar/neutral guidance against IEC 61439 assembly data. | `calculation_engine/panels.py` | — | — |
| 23 | open | normal | Enclosure module/space guidance (§2.13) | Confirm 20% spare, 150 mm/row guidance against enclosure manufacturer data. | `calculation_engine/panels.py` | — | — |
| 24 | open | high | TT Ra default + Ra x Idn <= 50 V policy (§2.13) | Confirm the TT earth-resistance default and 50 V touch-voltage policy. | `calculation_engine/panels.py` | — | 2027-01-04 |

### Power distribution — التوزيع الكهربائي (Phase 5)

| Row | Status | Priority | Item | Mohamed must check | Where | Last reviewed | Review by |
|---|---|---|---|---|---|---|---|
| 25 | open | normal | Transformer losses P0/Pk + uk guidance (§2.14) | Confirm typical P0/Pk and uk% guidance against IEC 60076 / manufacturer data. | `calculation_engine/power.py` | — | — |
| 26 | open | normal | Generator starting multiples / Xd'' / fuel curve (§2.15) | Confirm DOL 6x / star-delta 2x / soft 3x / VSD 1.2x, Xd'' dip and fuel model. | `calculation_engine/power.py` | — | — |
| 27 | open | normal | UPS battery factors + discharge tables (§2.16) | Confirm battery sizing factors against IEC 62040 / manufacturer discharge tables. | `calculation_engine/power.py` | — | — |
| 28 | open | normal | Capacitor steps / 1.5xIc rule / detuned policy (§2.17) | Confirm capacitor step series, resonance and detuned-reactor guidance (IEC 60831). | `calculation_engine/power.py` | — | — |
| 29 | open | normal | Earthing eta factors, soil ranges, Sverak grid (§2.18) | Confirm multi-rod eta, soil resistivity ranges and the IEEE 80 Sverak grid model. | `calculation_engine/power.py` | — | — |
| 30 | open | normal | MCCB/ACB frames + Icu/Ics policy (§2.19) | Confirm 800-3200 A frame series and breaking-capacity policy. | `calculation_engine/power.py` | — | — |
| 31 | open | high | IEC 60076 / 62040 / 60831 editions confirmed (§2.19) | Record editions and clause refs for the power standards in the Codes Library. | `knowledge_core/seed.json` | — | 2027-01-18 |

### Fire & ELV — الحريق والتيار الخفيف (Phase 6)

| Row | Status | Priority | Item | Mohamed must check | Where | Last reviewed | Review by |
|---|---|---|---|---|---|---|---|
| 32 | open | high | Detector spacing bands vs EN 54-14 + Egyptian fire code (§2.20) | Confirm smoke 60/80 m2, heat 30/40 m2 and corridor rules against EN 54-14 and the Egyptian fire code. | `calculation_engine/fire_elv.py` | — | 2027-01-11 |
| 33 | open | normal | Loop capacities/currents/isolators vs panel data (§2.21) | Confirm loop device/current/isolator guidance against panel manufacturer data. | `calculation_engine/fire_elv.py` | — | — |
| 34 | open | high | Fire battery basis (24 h + 30 min) vs EN 54-4 (§2.22) | Confirm Ah = (Is x 24 + Ia x 0.5) x 1.25 and charger rule against EN 54-4 and the fire code. | `calculation_engine/fire_elv.py` | — | 2027-01-18 |
| 35 | open | high | Sounder criteria + VAD thresholds vs EN 54-14/-3/-23 (§2.23) | Confirm 65 dB(A) / +5 dB / 75 dB(A) and VAD thresholds. | `calculation_engine/fire_elv.py` | — | 2027-01-18 |
| 36 | open | normal | PoE powers, channel rules, cable resistances (§2.24) | Confirm PoE class powers and TIA-568 channel rules against IEEE 802.3 / TIA-568. | `calculation_engine/fire_elv.py` | — | — |
| 37 | open | normal | Access-control currents/standby vs EN 60839-11 (§2.25) | Confirm controller/reader/lock currents and standby basis against EN 60839-11 and hardware data. | `calculation_engine/fire_elv.py` | — | — |
| 38 | open | high | EN 54 / 60839-11 / 62676 / TIA-568 editions (§2.25) | Record editions and clause refs for the fire/ELV standards. | `knowledge_core/seed.json` | — | 2027-01-18 |

### Elsewedy Egyptian reference — مرجع السويدي المصري (Phase 2)

| Row | Status | Priority | Item | Mohamed must check | Where | Last reviewed | Review by |
|---|---|---|---|---|---|---|---|
| 39 | signed 2026-12-04 | normal | Elsewedy catalogue edition accepted (A5) (§2.26) | Signed 2026-12-04: Power Cables Catalogue (PDF 2024, no printed edition) accepted. | `knowledge_core/elsewedy_cables.json` | 2026-12-04 | — |
| 40 | signed 2026-12-04 | normal | Elsewedy multicore ratings + 2/3-core mapping (§2.26) | Signed 2026-12-04: pp.70/72/88/90 ratings, free-air default. | `calculation_engine/elsewedy.py` | 2026-12-04 | — |
| 41 | signed 2026-12-04 | normal | Elsewedy kt Tables 3-4 interpolation/clamping (§2.26) | Signed 2026-12-04: p.19 Tables 3-4 with clamping outside 15-55 C. | `calculation_engine/elsewedy.py` | 2026-12-04 | — |
| 42 | signed 2026-12-04 | normal | Elsewedy kg Tables 9-10 + duct IEC fallback (§2.26) | Signed 2026-12-04: p.21 Tables 9-10; duct uses IEC fallback (approved). | `calculation_engine/elsewedy.py` | 2026-12-04 | — |
| 43 | signed 2026-12-04 | normal | Elsewedy VD R/X derivation from Table 19 (§2.26) | Signed 2026-12-04: p.27 Table 19 + DC20/alpha derivation. | `calculation_engine/elsewedy.py` | 2026-12-04 | — |
| 44 | signed 2026-12-04 | normal | Elsewedy SC Tables 14-17 method (§2.26) | Signed 2026-12-04: pp.24-25 Tables 14-17 (1 s + implied k). | `calculation_engine/elsewedy.py` | 2026-12-04 | — |
| 45 | signed 2026-12-04 | normal | Elsewedy anomalies A1-A4 disposition (§2.26) | Signed 2026-12-04: A1 9->69 A print error with in-result warning; A2-A4 noted. | `knowledge_core/elsewedy_cables.json` | 2026-12-04 | — |
| 46 | signed 2026-12-04 | normal | elsewedy_eg default + Egyptian Code position (§2.26) | Signed 2026-12-04: elsewedy_eg is DEFAULT; manufacturer data is not code compliance. | `calculation_engine/cables.py` | 2026-12-04 | — |

### Site & testing — الموقع والاختبارات (Phase 7)

| Row | Status | Priority | Item | Mohamed must check | Where | Last reviewed | Review by |
|---|---|---|---|---|---|---|---|
| 47 | open | high | Insulation minima/test voltages vs IEC 60364-6 (§2.27) | Confirm 0.5/0.5/1.0 MOhm minima, 250/500/1000 V test voltages and temperature correction vs Table 6.1. | `calculation_engine/site_testing.py` | — | 2027-01-11 |
| 48 | open | high | Zs criteria, Ia basis and 80% rule (§2.28) | Confirm Zs <= U0/Ia, Ia basis and the 80% rule band vs IEC 60364-4-41/-6. | `calculation_engine/site_testing.py` | — | 2027-01-11 |
| 49 | open | high | RCD trip-time/ramp limits vs IEC 61008 (§2.29) | Confirm 1x <=300 ms, 5x <=40 ms, S-type and ramp limits. | `calculation_engine/site_testing.py` | — | 2027-01-11 |
| 50 | open | normal | Fall-of-potential probe rules + seasonal factor (§2.30) | Confirm 62% rule probe placement and seasonal factor vs IEC 60364-5-54/-6. | `calculation_engine/site_testing.py` | — | — |
| 51 | open | normal | Continuity tolerance + checklist content (§2.31) | Confirm R1+R2 tolerance and commissioning checklist content vs IEC 60364-6. | `calculation_engine/site_testing.py` | — | — |
| 52 | open | high | IEC 60364-6 / 61008 / 61557 editions (§2.31) | Record editions and clause refs for the testing standards. | `knowledge_core/seed.json` | — | 2027-01-18 |

### BOQ & reports — حصر الكميات والتقارير (Phase 8)

| Row | Status | Priority | Item | Mohamed must check | Where | Last reviewed | Review by |
|---|---|---|---|---|---|---|---|
| 53 | open | high | BOQ seed rates + waste/contingency/VAT defaults (§2.32) | Replace seed EGP rates with current market quotations; confirm waste/contingency/VAT defaults. | `calculation_engine/boq.py (SEED_RATES)` | — | 2026-12-28 |

### Drawing Studio — استوديو الرسم (Phase 9)

| Row | Status | Priority | Item | Mohamed must check | Where | Last reviewed | Review by |
|---|---|---|---|---|---|---|---|
| 54 | open | normal | Drawing Studio guidance values (§2.33) | Confirm coverage radius, 200 W socket load, route height, conduit classes, default Ik 6 kA. | `calculation_engine/drawing.py` | — | — |
| 61 | open | normal | CAD/DIALux-style UI conventions + realistic-mode shading approximations (§2.40) | Confirm CAD conventions (snap priority endpoint>midpoint>center>grid, dimension geometry, wall-closure rule, DXF layer map incl. E-LITE) and realistic-mode Lambert shading approximations (0-1000 lx -> 0.25-1.0 brightness, glow sprites) against office CAD practice; shading is visualisation only, not a lighting calculation. | `calculation_engine/drawing.py; docs/ENGINEERING_RULES.md §13` | — | — |

### AI Engineer — المهندس الذكي (Phase 10)

| Row | Status | Priority | Item | Mohamed must check | Where | Last reviewed | Review by |
|---|---|---|---|---|---|---|---|
| 55 | open | normal | AI Engineer pipeline defaults (§2.34) | Confirm socket 200 W/demand 0.5, grouping limits, spare 1.25, feeder min 4 mm2, parser pf/demand defaults. | `calculation_engine/ai_engineer.py` | — | — |

### Project Manager — مدير المشاريع (Phase 11)

| Row | Status | Priority | Item | Mohamed must check | Where | Last reviewed | Review by |
|---|---|---|---|---|---|---|---|
| 56 | open | normal | Project Manager guidance defaults (§2.35) | Confirm 50% in-progress, 14-day at-risk window, 80% milestone threshold, equal task/site weighting. | `calculation_engine/project_manager.py` | — | — |

## How to sign a row

1. Check the item against the licensed source; record edition,
   date and differences in `docs/TABLE_VERIFICATION.md` §4.
2. If engine data changes: update the table, re-run vectors +
   full tests, bump `ENGINE_VERSION`.
3. Flip the row in `calculation_engine/verification.py`
   (priority -> "signed" with the date), regenerate the Dart
   data (`calculation_engine/export_verification_dart.py`) and
   this dashboard (`tools/generate_signoff_dashboard.py`).
4. The in-app Verification screen and the release gate update
   automatically from the same data.
