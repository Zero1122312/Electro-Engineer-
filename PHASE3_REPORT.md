# Electro Engineer — Phase 3 Report (Lighting Depth)

**Date:** 2026-12-04 · **Engine version:** 1.1.0 · **Codes dataset:** phase3-seed-1
**Scope:** Blueprint module 2 (Lighting Design) depth — the Phase 2 report's recommended Option A.
Built additively in parallel with the Phase 1 APK build stabilisation; nothing pushed to GitHub (build/CI agent owns pushes — see `PHASE3_NOTES.md`).

## 1. What was built

### 1.1 Calculation engine (Python, zero-dep; mirrored in Dart)

- **Luminaire database** (`calculation_engine/luminaires.py`): `Luminaire` model (id, AR/EN names, type, lumens, watts, efficacy, CCT, CRI, distribution, I(θ) table in cd/klm, dimensions, mounting, SHRmax, verification status). **13 seed luminaires** (600×600/1200×300 panels, 18 W/12 W downlights, batten, tube batten, 150 W/100 W highbays, street, flood, bulkhead, emergency 3 W, spot) with **typical photometry**: documented analytic distributions (cosine-power cos^n, batwing) numerically normalised so integrated flux = 1000 lm/klm. Every seed entry is flagged `typical_photometry`; the disclaimer rides on every result that uses one. Custom luminaires validate through the same model (named shape or explicit table).
- **Point-by-point grid** (`lighting_point_grid`): E = Σ I(θ)·cos³θ/hm²·MF over a cell-centre grid on the calculation area (default 0.5 m wall margin, EN 12464-1 task-area practice). Outputs Eavg/Emin/Emax, U0 = Emin/Eavg, U1, direct/indirect split, spacings/SHR, power/LPD, the full lux grid + positions, and target checks (lux, U0, SHR) that flip `ok`.
- **Photometric UF (split-flux)** (`photometric_uf`): UF = direct ratio (grid-integrated for a representative layout) + interreflected component (integrating-room flux balance). This fixes the Phase 1 UF-table gap at its root — UF now derives from the luminaire's own distribution + room index + reflectances. Grid Eavg (direct + uniform indirect) equals the lumen-method average for the representative layout, tying the two methods together.
- **Layout assistant** (`lighting_layout`): lumen start with photometric UF, then a deterministic search adds rows/columns (larger spacing-ratio axis first) until grid Eavg ≥ target, U0 ≥ target and SHR within guidance — hard luminaire cap, max 40 adjustments, failing checks named when it cannot converge.
- **Emergency lighting** (`emergency_lighting_check`): escape-route centre-line evaluation at floor level (direct only), Emin ≥ 1 lx and Emax/Emin ≤ 40:1 checks (EN 1838 guidance), maximum-spacing estimate, battery sizing (Wh/Ah for 1 h/3 h).
- **Space types**: 10 EN 12464-1 guidance targets (office 500/0.6 … hospital ward 100/0.6), clause-linked and flagged for licensed verification.
- **Codes Library**: EN 1838 standard + 3 clauses and an Egyptian emergency-lighting topic added (10 standards, 23 clauses); new calculators linked to EN 12464-1 illuminance/uniformity, EN 1838 and Egyptian lighting topics. Dataset `phase3-seed-1`; Flutter asset + Dart clause links regenerated.

### 1.2 Flutter app

- **Lighting hub** (dashboard Lighting card, Phase 3 badge): Point-by-point, Layout assistant, Emergency lighting, Luminaire database, plus the Phase 1 lumen method.
- **Visualisations**: lux heatmap (colour scale, cell values, luminaire markers, wall-margin guide, legend) for point-grid and layout results; centre-line profile chart for emergency routes; intensity-distribution chart on luminaire detail.
- **Luminaire database UI**: search + type filters, detail screen (specs, I(θ) chart/table), custom luminaire add/edit/delete (analytic shape or manual 7-point table), persisted via SharedPreferences behind a repository interface.
- **Reports & projects**: lighting PDF export (summary + colour heatmap table + steps/warnings/clauses); results save to projects with the full grid payload (`CalcResult.details`, additive field) so saved heatmaps re-render.
- **Localisation**: ~90 new AR/EN strings; RTL/LTR throughout; warning keys localised.

### 1.3 Backend

- `/lighting/luminaires` CRUD (seed read-only → 403 on write; custom persisted in SQLite `custom_luminaires`, `custom-` id rule, 409 on collisions), `/lighting/space-types`, `/lighting/point-grid`, `/lighting/layout`, `/lighting/emergency` (custom `luminaire_id` resolved server-side), and the three calculators added to `/calculations/run`. App version 0.3.0.

## 2. Test results

| Suite | Result |
|---|---|
| Python engine + codes + vectors (excl. backend) | 163 passed |
| Backend API (`test_lighting_api.py` 16 + `test_backend_api.py` 7) | 23 passed |
| **Python total (Phases 1–3)** | **186 passed** (full-repo final check: 206 passed, incl. 22 panel tests added by a concurrent workstream) |
| Dart (`flutter test`, scratch copy) | 38 passed (incl. 14 new lighting tests) |
| `flutter analyze` | 0 errors (16 info-level SDK deprecations only, same class as Phase 2) |

Parity: reference vectors **I** (point grid, independently hand-computed), **J** (office layout), **K** (emergency route) lock Python↔Dart numbers; hand-computed point cases (75 lx below a 300 cd source at 2 m; 45° case) and flux-normalisation checks (∫I·sinθ ≈ 1000 lm/klm) anchor the photometry.

Worked example (vector J): 6×4 m office, 3.2 m ceiling, 600×600 panel → layout **2×4 = 8 panels**, Eavg **634 lx**, U0 **0.82**, UF 0.613, LPD 12.0 W/m².

## 3. Engineering decisions worth knowing

- **Wall margin 0.5 m default**: corner points cap U0 ≈ 0.57 at any luminaire density, so uniformity is assessed over the EN 12464-1 task area (inset), not the wall-adjacent strip. Margin is an explicit input (0 = full plane) and stated in every result's assumptions.
- **Split-flux UF runs optimistic** vs the Phase 1 typical table (0.61 vs 0.52 at K = 1.0, 70/50/20). It is method-consistent (grid-verified) but flagged in `docs/TABLE_VERIFICATION.md` §2.10 for comparison against manufacturer CU tables before professional release.
- **Rotationally symmetric photometry only**; street-light asymmetry is approximated and flagged. Glare (UGR), daylight and controls are explicitly out of scope and stated in assumptions.
- **Emergency model is centre-line, direct-only** — conservative and guidance-level; central-band/anti-panic verification and risk assessment remain detailed-design work.

## 4. Limitations

1. Seed photometry is typical analytic data — not manufacturer IES/LDT. Detailed design still needs real photometric files (DIALux-class verification).
2. Interreflected light is a uniform component (split-flux), not a radiosity solution; wall-adjacent and obstructed areas will differ.
3. No UGR/glare, daylight, controls, or road-lighting (EN 13201) calculations.
4. Custom luminaire tables are stored as entered (cd/klm); flux normalisation of manual tables is the engineer's responsibility (documented in the form).
5. All EN 12464-1/EN 1838 numeric guidance remains `needs_licensed_verification` until Mohamed's sign-off (checklist rows 13–17).

## 5. Phase 4 proposal

**Panel Design (blueprint module 5)** — panel schedules on the Phase 1 load engine: per-circuit breaker selection via the Ib ≤ In ≤ Iz chain, prospective fault current at the panel (transformer + feeder impedance), breaking-capacity checks, main/branch selectivity indication, per-panel phase balance, panel schedule PDF/BOQ export. Entry gate: protection-data sign-off (TABLE_VERIFICATION rows 1–10) for breaking capacities; fault-level source (utility Isc or transformer data) as explicit inputs.

Alternative: **Power-distribution depth** — short-circuit study across a radial network + earthing/protective-conductor calculator (IEC 60364-5-54), if protection depth is preferred before panels.

Either way, the licensed-table sign-off (rows 1–17) gates any professional release; Phase 3 adds rows 13–17 (seed photometry decision, split-flux comparison, EN 12464-1 targets, EN 1838 criteria, EN 1838 edition).
