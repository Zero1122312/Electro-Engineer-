# Phase 8 Report — BOQ & Reports (2026-12-04)

Blueprint module 8 delivered: quantity takeoff from saved projects,
priced BOQ with an editable Egyptian seed-rate library, cable
schedule, combined report-pack PDF, and CSV/XLSX export. Engine
1.6.0 → **1.7.0** (all sync points updated).

## What was built

### Engine (Python zero-dependency + Dart mirror, parity-locked)
- `calculation_engine/boq.py` (mirror `mobile/lib/core/calc/boq.dart`):
  - `quantity_takeoff` — from saved calculation results: panels →
    enclosure, incoming breaker, outgoing breakers grouped by
    rating/curve/poles, RCDs, cables per circuit (type/size/length
    with waste %, cores 3 single-phase / 5 three-phase); lighting →
    luminaires by type (layouts, lumen method, emergency); fire →
    detectors, sounders, panel, loop cable, batteries, VADs; ELV →
    cameras, NVRs, controllers/readers/locks, PoE switches; power →
    transformer, generator, UPS, capacitor bank; earthing → rods +
    conductor. Failed source checks and unmapped calculators raise
    warnings, never silent drops.
  - `price_boq` — BOQ items (code, AR/EN description, unit, qty,
    rate EGP, total), per-section subtotals, contingency % and
    optional VAT %. Money rounded to 2 dp per line for exact
    Python↔Dart parity.
  - Seed rate library — typical Egyptian market **budget estimates**
    (flagged `warn_rates_estimate`, every rate editable): fixed
    equipment rates + pattern-generated cable rates (3-core base
    table × core factor 1:0.42/2:0.72/3:1.0/4:1.28/5:1.55) and
    breaker rates (350 + 9×In, ×(1+0.55×(poles−1))). Items with no
    seed rate price at 0 with `warn_boq_missing_rate`.
  - `cable_schedule` — per panel circuit: from/to, type, size,
    route length + waste, breaker, phases.
  - `report_pack` — manifest with cover data, ordered sections
    (summary, calculations, panels, cables, BOQ, certificates),
    table of contents with estimated start pages, summary lines.
  - Exports: `boq_to_csv`, `boq_to_xlsx_bytes` (dependency-free
    XLSX writer: minimal OpenXML zip), `report_pack_text`.
- Reference vectors **AP/AQ/AR** (40 cases total): hand-computed
  sample project (panel DB-1: C1/C2 1φ C16 RCD 2.5 mm² 20/30 m,
  C3 3φ C32 6 mm² 15 m; 12 luminaires; 8 smoke detectors; waste
  10 %) → takeoff 9 items (CAB-2.5-3C 55 m, CAB-6-5C 16.5 m);
  pricing subtotal 64,914.05 EGP, contingency 5 % = 3,245.70,
  VAT 14 % = 9,542.37, grand total **77,702.12 EGP**; cable
  schedule 3 cables, 71.5 m. Engine output matched hand arithmetic
  exactly in Python and Dart.

### Flutter UI
- BOQ module activated on the dashboard (phase-8 badge):
  project picker → takeoff preview → editable BOQ table (qty/rate
  per item, live totals, waste/contingency/VAT fields) → save BOQ
  to the project, export PDF, copy CSV; cable-schedule view;
  report-pack builder (section checkboxes → combined PDF with
  cover, contents, calculation summaries, panel schedules, cable
  schedule, BOQ table, certificate summaries). AR/EN throughout;
  seed-rate disclaimer shown in-app and in PDFs.
- Additive change: `CircuitOutcome.lengthM` (+ `length_m` /
  `pe_size_mm2` in panel JSON) so Dart takeoff can read circuit
  cable lengths from saved panel results.

### Backend
- `/boq/rates|takeoff|price|cable-schedule|report-pack|export/csv|export/xlsx`
  (API 0.7.0 → 0.8.0); the four BOQ calculators also dispatch via
  `/calculations/run`.

## Tests
- Python: **351 passed** (incl. `tests/test_boq.py` 10 hand-computed
  tests, `tests/test_boq_api.py` 6, vectors AP–AR).
- Dart: **125 passed** (incl. `mobile/test/boq_test.dart` 7 parity +
  behaviour tests). `flutter analyze`: 0 errors, 0 warnings in
  Phase 8 files (113 pre-existing info-level deprecations elsewhere).
- No `flutter build` run (per instructions; APK comes from CI after
  the combined push).

## Limitations (honest list)
- Seed rates are typical market estimates, **not live prices** —
  update before tender/purchase (TABLE_VERIFICATION §2.32, sign-off
  row 53). Pattern formulas are approximations of real price curves.
- Takeoff covers mapped calculators; unmapped results (e.g. load
  schedules, point grids) are skipped with a warning. Accessories
  (conduit, trunking, boxes, switches/sockets) are not derived —
  planned with Phase 9 drawing data.
- Report-pack PDF renders summaries/tables, not the interactive
  diagrams (SLD/diagrams remain on their own screens/PDFs).
- In-app CSV export copies to the clipboard; `.xlsx` is served by
  the backend endpoint. Panel results saved before this phase lack
  `length_m` and contribute 0 m cable until re-run.

## Phase 9 proposal — Drawing Studio
2D floor-plan editor: room outlines, luminaire/detector placement
(from Phase 3/6 layout engines), panel placement and circuit
routing on one canvas; placed devices feed Phase 8 takeoff with
accessories and real cable-route lengths; plan PDF/print export.
Alternatives: AI Engineer (guided assistant over the Codes Library
with cited clauses), Project Manager depth (dashboards, roles,
cloud sync). Recommendation: Drawing Studio first — it completes
the design loop (calculate → draw → quantify → price).
