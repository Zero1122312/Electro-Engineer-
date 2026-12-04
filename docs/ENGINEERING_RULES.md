# Electro Engineer — Engineering Rules

**Document version:** 1.0 — Phase 1 (shared calculation specification)  
**Status:** Normative spec for Python engine + Dart mirror  
**Last updated:** 2026-12-04

> This document is the single source of truth for every formula, constant, table, validation range, and warning implemented in Phase 1. Code that disagrees with this document is a bug. Changes require: spec edit + Python change + Dart mirror + updated reference vectors + engine-version bump (ARCHITECTURE.md §6).

---

## 1. General Rules (all calculators)

### 1.1 Units and precision

- **SI units everywhere, explicit on every value:** power W/kW (state which), current A, voltage V, length m (resistance derivations use Ω/km as noted), area m², conductor size mm², illuminance lux (lx), luminous flux lm.
- Internal computation in double precision; display rounding only at render: currents/voltages 2 dp, percentages 2 dp, kW/kVA 2 dp, lux 0 dp (integer), sizes exact standard values. Rounding never feeds back into subsequent steps.
- √3 = 1.7320508075688772 (full double `sqrt(3)`), never 1.73 in computation.

### 1.2 Result contract

Every calculation returns a result object containing: **inputs** (exact validated inputs incl. defaults applied), **outputs**, **steps** (ordered: title, equation, substitution, value, unit), **assumptions**, **warnings** (stable codes), **references** (method names + verification flags), **engine version**, timestamp. See ARCHITECTURE.md §5.1. A result without steps/assumptions/references is invalid output.

### 1.3 Validation vs engineering warnings

- **Validation errors** (input outside §7 ranges, missing required input, non-numeric): calculation is rejected; error carries field name + allowed range. No result object is produced.
- **Engineering warnings** (valid inputs, but a check fails or guidance is exceeded): result is produced with warnings attached. Warnings never suppress numbers, and a failed check is never rendered as a pass.

### 1.4 Standards honesty

- Never present a value as a **mandatory code requirement** unless its source, edition, and scope have been verified (Blueprint §4.1). Distinguish mandatory codes / referenced standards / recommendations in all copy.
- Cite method names (e.g., “IEC 60364-5-52 method”) without reproducing copyrighted tables verbatim.
- **Tabulated ampacities (§3.4) and utilization factors (§6.3) in this spec are typical published values** for preliminary/educational use. They **must be verified against the licensed current edition** of IEC 60364-5-52 and the applicable Egyptian Electrical Code (الكود المصري) / Saudi SBC 401 before any professional release. Every affected result carries this flag (warning code `TYPICAL_VALUES_VERIFY_LICENSED_EDITION`, informational).
- Formulas herein are standard engineering practice; jurisdiction-specific mandatory limits (e.g., voltage-drop limits in a local code) override defaults when the user selects them — Phase 1 exposes them as configurable inputs, not hard-coded law.

### 1.5 Determinism

Same inputs + same engine version ⇒ identical outputs, steps, and warning codes, in Python and Dart. No randomness, no locale-dependent math, no time-dependent branches. Tie-breaking rules are specified wherever selection is ambiguous (breaker/transformer “next size ≥”, phase assignment, grid arrangement).

---

## 2. Shared Data

### 2.1 Standard breaker ratings In (A)
`6, 10, 16, 20, 25, 32, 40, 50, 63, 80, 100, 125, 160, 200, 250, 315, 400, 500, 630`
Selection rule: smallest listed rating **≥** required current. If required > 630 A: validation-level engineering error `BREAKER_OUT_OF_RANGE` (Phase 1 range limit; larger devices are a later phase).

### 2.2 Standard conductor sizes (mm²)
`1.5, 2.5, 4, 6, 10, 16, 25, 35, 50, 70, 95, 120, 150, 185, 240, 300, 400, 500, 630`
Selection rule: smallest size satisfying the governing criterion (§3). If none satisfies: return largest size + warning (never extrapolate).

### 2.3 Standard transformer sizes (kVA)
`25, 50, 75, 100, 125, 160, 200, 250, 315, 400, 500, 630, 800, 1000, 1250, 1600, 2000, 2500`
Selection rule (§5.4): smallest listed size ≥ demand kVA × 1.25. If demand × 1.25 > 2500: warning `TRANSFORMER_OUT_OF_RANGE`, suggest parallel units (advisory text only).

### 2.4 Materials and insulation
| Material | ρ20 (Ω·mm²/m) | α (/°C) |
|---|---|---|
| Copper (Cu) | 0.0175 | 0.00393 |
| Aluminium (Al) | 0.0282 | 0.00403 |

| Insulation | Tmax (°C) | k Cu | k Al |
|---|---|---|---|
| PVC | 70 | 115 | 76 |
| XLPE | 90 | 143 | 94 |

k = short-circuit thermal factor (A·√s/mm²), §3.6. Conductor temperature for resistance defaults to insulation Tmax (§4).

---

## 3. Cable Sizing — IEC 60364-5-52 Method

Sizes a low-voltage cable for a single load/circuit: ampacity with correction factors, breaker coordination, voltage-drop verification, optional short-circuit thermal check.

### 3.1 Inputs
| Input | Symbol | Unit | Default | Range (§7) |
|---|---|---|---|---|
| System | — | 1-ph / 3-ph | 3-ph | — |
| Voltage | V | V | 230 (1-ph) / 400 (3-ph) | > 0 |
| Load power **or** load current (mode toggle) | P / I | kW / A | — (required) | > 0 |
| Power factor | pf | — | 0.85 | (0, 1] |
| Conductor material | — | Cu / Al | Cu | — |
| Insulation | — | PVC / XLPE | XLPE | — |
| Ambient temperature | Ta | °C | 30 | −10…60 |
| Grouped circuits count | n | — | 1 | ≥ 1 integer |
| Cable length (one-way) | L | m | — (required) | > 0 |
| Voltage-drop limit | ΔVlim | % | 5 | (0, 15] |
| Short-circuit check (optional) | Isc, t | kA, s | off | Isc > 0, t > 0 when on |

### 3.2 Design current Ib
- Power mode, single-phase: **Ib = P·1000 / (V · pf)** (P in kW).
- Power mode, three-phase: **Ib = P·1000 / (√3 · V · pf)**.
- Current mode: **Ib = I** (entered current is the design current; pf still required for voltage-drop step).

### 3.3 Breaker selection and correction factors
1. **In** = smallest standard rating (§2.1) with In ≥ Ib.
2. **Temperature correction** (air, reference 30 °C): **kt = √((Tmax − Ta) / (Tmax − 30))**, Tmax from §2.4. If Ta ≥ Tmax: error `AMBIENT_EXCEEDS_TMAX` (no valid correction). kt > 1 when Ta < 30 °C is permitted and matches the IEC correction-table trend (e.g., PVC at 10 °C: formula 1.22); the formula is applied as-is within the validated Ta range −10…60 °C.
3. **Grouping factor kg** by number of grouped circuits n (typical values for multicore cables in air/conduit grouping practice — verify with licensed tables):
   | n | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 12 | 16 | 20 |
   |---|---|---|---|---|---|---|---|---|---|---|---|---|
   | kg | 1.00 | 0.80 | 0.70 | 0.65 | 0.60 | 0.57 | 0.54 | 0.52 | 0.50 | 0.45 | 0.41 | 0.38 |
   For n between listed values, use the next higher listed n's factor (conservative). For n > 20: use 0.38 + warning `GROUPING_BEYOND_TABLE`.
4. **Required tabulated ampacity:** **It = In / (kt · kg)**.

### 3.4 Tabulated ampacity Iz0 — typical values, verification required

Typical published current-carrying capacities for **reference method C (clipped direct, multicore cables, 70 °C PVC / 90 °C XLPE conductor, 30 °C ambient)**, tabulated explicitly for Cu/PVC, Cu/XLPE, Al/PVC and Al/XLPE in the engine data (aluminium offered from 16 mm² up). The same multicore table is applied to single-phase circuits in Phase 1, which is conservative relative to two-loaded-conductor tables and is flagged in Assumptions. **These typical values MUST be verified against the licensed current edition of IEC 60364-5-52 / Egyptian Electrical Code before professional release** (§1.4). The engine data file carries `source: "typical_reference_method_C", verification: "required"`.

| Size (mm²) | Cu/PVC Iz0 (A) | Cu/XLPE Iz0 (A) |
|---|---|---|
| 1.5 | 15.5 | 18.5 |
| 2.5 | 21 | 25 |
| 4 | 28 | 34 |
| 6 | 36 | 44 |
| 10 | 50 | 60 |
| 16 | 66 | 80 |
| 25 | 83 | 101 |
| 35 | 103 | 125 |
| 50 | 125 | 151 |
| 70 | 160 | 192 |
| 95 | 194 | 232 |
| 120 | 224 | 269 |
| 150 | 258 | 309 |
| 185 | 294 | 353 |
| 240 | 346 | 415 |
| 300 | 397 | 477 |
| 400 | 477 | 571 |
| 500 | 544 | 656 |
| 630 | 620 | 751 |

### 3.5 Size selection and coordination check
1. Select smallest standard size (§2.2) whose Iz0 ≥ It. Call it S, with tabulated Iz0(S).
2. Derated capacity: **Iz = Iz0(S) · kt · kg**.
3. Verify coordination: **Ib ≤ In ≤ Iz**. By construction In ≤ Iz holds when Iz0 ≥ It; the check is still computed and displayed as an explicit step (pass/fail). Failure (possible only via table-edge rounding) ⇒ warning `COORDINATION_FAIL` + advance to next size and re-verify.
4. **Voltage-drop check:** compute ΔV% at size S using §4 with I = Ib, conductor temperature = Tmax, X = 0.08 Ω/km default (shown in Assumptions; §4 input rules). If ΔV% ≤ ΔVlim: done. Else advance to next standard size and repeat (ampacity remains satisfied since Iz0 increases). Stop at first size satisfying ΔV% ≤ ΔVlim. If 630 mm² still fails: keep 630 mm² + warning `VD_EXCEEDS_LIMIT_AT_MAX_SIZE` with achieved ΔV% stated. The final size is the voltage-drop-governed size when upsizing occurred; step text states which criterion governed.
5. Guidance: default ΔVlim = 5% (total installation). For lighting final circuits, 3% is recommended practice — if the user selects load kind “lighting” (UI hint) the app suggests 3% but never overrides the entered limit.

### 3.6 Short-circuit thermal check (optional)
When enabled, with prospective fault current Isc (kA → A) and disconnection time t (s):
**Smin = Isc·1000 · √t / k**, k from §2.4 by material/insulation.
- If S ≥ Smin: pass (step shows both values).
- If S < Smin: upsize to smallest standard size ≥ Smin, re-run §3.5 step 4 (voltage drop can only improve), warning `UPSIZED_FOR_SHORT_CIRCUIT`. If Smin > 630 mm²: warning `SC_THERMAL_FAIL_AT_MAX_SIZE`.
- Scope note (shown in result): this checks conductor thermal withstand only (IEC 60364-4-43 principle). Breaking capacity, selectivity, and fault-level calculation are out of Phase 1 scope; Isc is user-supplied.

### 3.7 Outputs
Ib (A), In (A), kt, kg, It (A), selected size S (mm²), Iz0 (A), Iz (A), coordination verdict, ΔV (V), ΔV %, governing criterion (ampacity / voltage drop / short-circuit), optional Smin (mm²) + thermal verdict.

---

## 4. Voltage Drop

### 4.1 Inputs
System (1-ph/3-ph), V (V, default 230/400), current I (A) **or** power P (kW) + pf (mode toggle; power mode converts via §3.2 formulas), size S (mm², §2.2 list), material (Cu/Al), one-way length L (m), insulation (PVC/XLPE) or direct conductor temperature T (°C; default = Tmax), reactance X (Ω/km, default 0.08, configurable 0…0.30), limit ΔVlim % (default 5).

### 4.2 Formulas
- Resistance at temperature T: **ρT = ρ20 · (1 + α·(T − 20))** (Ω·mm²/m); **R = ρT · 1000 / S** (Ω/km).
- cosφ = pf; sinφ = √(1 − pf²).
- Three-phase: **ΔV = √3 · I · L/1000 · (R·cosφ + X·sinφ)** (V), L in m → km via /1000.
- Single-phase: **ΔV = 2 · I · L/1000 · (R·cosφ + X·sinφ)** (V). The factor 2 accounts for go + return conductors; L is one-way length (labeled in UI).
- **ΔV% = ΔV / V · 100**.

### 4.3 Verdict and advisory
- ΔV% ≤ ΔVlim ⇒ “Within limit”. Else warning `VD_EXCEEDS_LIMIT`.
- Advisory (only when exceeding): smallest standard size > S whose ΔV% ≤ ΔVlim at same I/L/T/X, computed by iterating §2.2 upward; if none, state so. Advisory is labeled as guidance, not an automatic redesign.
- X = 0.08 Ω/km is a typical LV multicore value; result Assumptions state the X used and that manufacturer data governs detailed design. For sizes ≤ 16 mm² the reactive term is small but is still included (no silent omission).

### 4.4 Outputs
R (Ω/km), ΔV (V), ΔV %, verdict, advisory size (when applicable).

---

## 5. Load Schedule

### 5.1 Inputs (per item)
Name (text), quantity q (integer ≥ 1), unit power Pw (W, > 0), demand factor df ∈ [0,1] (default 1.0; presets are editable suggestions), pf ∈ (0,1] (default 0.85), phase type: three-phase (balanced) or single-phase (auto-assigned or manual L1/L2/L3 override). Schedule-level: system voltage (default 400 V three-phase) for demand-current computation.

### 5.2 Per-item and totals
- Connected power: **Pconn = q · Pw** (W) → kW = /1000.
- Demand power: **Pdem = Pconn · df** (kW).
- Demand apparent power: **Sdem = Pdem / pf** (kVA).
- Totals: ΣPconn (kW), ΣPdem (kW), ΣSdem (kVA). Overall pf (display) = ΣPdem / ΣSdem.

### 5.3 Phase allocation and imbalance
- Three-phase items: Sdem split equally: Sdem/3 to each of L1, L2, L3.
- Single-phase items (auto): sort descending by Sdem (ties: original list order); assign each to the phase with the smallest current accumulated kVA (ties: L1 → L2 → L3). Manual overrides are placed first (in list order) and excluded from auto-assignment; auto items then fill around them. The rule + any overrides are recorded in Assumptions.
- Phase totals: SL1, SL2, SL3 (kVA). Average = ΣSdem/3.
- **Imbalance % = (max − min) / average · 100**. If average = 0 (all df = 0): imbalance = 0, warning `ZERO_DEMAND`. Imbalance > 15% ⇒ warning `PHASE_IMBALANCE_HIGH` (15% is an engineering guidance threshold, labeled as such — not a code clause).

### 5.4 Demand current and suggested equipment
- Demand current (three-phase): **Idem = ΣSdem·1000 / (√3 · V)** (A), V = schedule voltage (default 400).
- Suggested main breaker: smallest standard rating (§2.1) ≥ Idem. If Idem > 630 A: warning `BREAKER_OUT_OF_RANGE` (suggest MCCB/ACB frame review in later phases; advisory text).
- Suggested transformer: smallest standard size (§2.3) ≥ ΣSdem × 1.25 (25% margin for growth/starting — stated in Assumptions as a design margin, adjustable in later phases; Phase 1 fixed 1.25). If > 2500 kVA: warning `TRANSFORMER_OUT_OF_RANGE`.
- Suggestions are labeled “suggested — verify with detailed design (starting currents, harmonics, future loads, utility requirements)”.

### 5.5 Outputs
Per-item Pconn/Pdem/Sdem + assigned phase; totals; per-phase kVA; imbalance %; Idem; suggested breaker; suggested transformer.

---

## 6. Lighting — Lumen Method (Preliminary)

Preliminary average-illuminance design only. Detailed design requires point-by-point calculation with manufacturer IES/LDT photometry, uniformity/UGR assessment, and verified targets (later phases). This limitation appears in every lighting result.

### 6.1 Inputs
Room length L (m), width W (m), ceiling height Hc (m), working-plane height Hw (m, default 0.75), target illuminance E (lux; presets are EN 12464-1-practice guidance, user-editable), luminaire flux Φ (lm, > 0), luminaire power (W, > 0), reflectance set (ceiling/wall/floor: 70/50/20, 50/30/20, or 30/10/10), maintenance factor MF (default 0.8), maximum spacing-to-height ratio SHRmax (default 1.5).

### 6.2 Geometry
- Area: **A = L · W** (m²).
- Mounting height above working plane: **hm = Hc − Hw** (m). Validation: hm > 0 (else error `MOUNTING_HEIGHT_INVALID`).
- Room index: **K = L·W / (hm · (L + W))**.

### 6.3 Utilization factor UF
Interpolated linearly in K from the table for the selected reflectance set. **Values are typical for direct-distribution luminaires — manufacturer photometry is required for detailed design** (flagged in result).

| K | 0.6 | 0.8 | 1.0 | 1.25 | 1.5 | 2.0 | 2.5 | 3.0 | 4.0 | 5.0 |
|---|---|---|---|---|---|---|---|---|---|---|
| UF 70/50/20 | 0.37 | 0.46 | 0.52 | 0.58 | 0.63 | 0.70 | 0.75 | 0.79 | 0.84 | 0.87 |
| UF 50/30/20 | 0.33 | 0.41 | 0.47 | 0.53 | 0.58 | 0.65 | 0.70 | 0.74 | 0.79 | 0.82 |
| UF 30/10/10 | 0.29 | 0.36 | 0.41 | 0.47 | 0.51 | 0.58 | 0.63 | 0.67 | 0.72 | 0.75 |

- K < 0.6: use UF(0.6) + warning `K_BELOW_TABLE`. K > 5.0: use UF(5.0) + warning `K_ABOVE_TABLE`. (Clamp + warn; never extrapolate silently.)

### 6.4 Number of luminaires and layout
- Required number: **N = E·A / (Φ · UF · MF)**, rounded **up** to the next integer (N ≥ 1).
- Grid: cols = ceil(√(N·L/W)), rows = ceil(N/cols) (aspect-aware deterministic layout). Final installed count Ninst = rows·cols (≥ N).
- Spacings: spacing along length **sL = L / cols**, along width **sW = W / rows**; wall offsets = sL/2, sW/2 (uniform-grid convention, stated in Assumptions).
- Spacing check: require sL ≤ SHRmax·hm and sW ≤ SHRmax·hm. If violated, the result carries warning `SPACING_RATIO_EXCEEDED` recommending more luminaires (Phase 1 does not silently change the count).

### 6.5 Achieved performance
- Achieved average illuminance: **Eavg = Ninst · Φ · UF · MF / A** (lux), reported as integer lux.
- Total power: **Ptot = Ninst · luminaire W**.
- Lighting power density: **LPD = Ptot / A** (W/m²).
- MF outside 0.6–0.9 ⇒ warning `MF_OUTSIDE_GUIDANCE` (guidance band, not a hard limit; MF ∈ (0,1] remains valid input).

### 6.6 Outputs
A, hm, K, UF, N (required), grid rows×cols, Ninst, sL/sW + wall offsets, Eavg, Ptot, LPD.

### 6.7 Luminaire photometry (Phase 3)

- A luminaire carries a luminous-intensity distribution **I(θ)** in cd/1000 lm against the angle θ from the downward vertical (0° = straight down), rotationally symmetric (single C-plane). Absolute intensity: **I(θ) = I_table(θ) · Φ / 1000** (cd). Linear interpolation between table points; beyond the last tabulated angle intensity is 0.
- **Seed photometry is typical**: 13 seed luminaires use documented analytic distributions (cosine-power shapes cos^n and a batwing shape), numerically normalised so the integrated flux equals 1000 lm per 1000 lm (2π∫I·sinθ dθ). Seed entries are flagged `typical_photometry`; manufacturer IES/LDT data is required for detailed design. Asymmetric optics (road lighting) are approximated symmetrically and flagged — road-lighting design is out of scope.
- Custom luminaires: named analytic shape or an explicit intensity table (angles strictly increasing, 0–180°, intensities ≥ 0, at least one > 0). Engine validation is authoritative; the app and API store the validated record.
- Luminaire SHRmax guidance is per-luminaire data (seed: 1.0–2.0 by type), replacing the Phase 1 global default when photometry is used.

### 6.8 Point-by-point illuminance (Phase 3)

- Direct horizontal illuminance at a workplane point: **E = Σᵢ I(θᵢ)·cos³θᵢ / hm² · MF** (inverse-square + cosine law; θᵢ from luminaire i to the point; luminaires are point sources at the ceiling plane).
- Calculation grid: cell-centre points over the **calculation area inset by a wall margin** (default 0.5 m, EN 12464-1 task-area practice; 0 = full plane). Default grid density ≈ 0.5 m spacing, clamped to 5–41 points per axis; explicit counts 2–101.
- Statistics: Eavg, Emin, Emax over the grid; uniformity **U0 = Emin/Eavg**, **U1 = Emin/Emax**. Checks (when targets given): Eavg ≥ target, U0 ≥ U0 target, spacing ratios ≤ SHRmax; any failure sets `ok = false` with a named warning.
- **Photometric UF (split-flux / flux-balance)** replaces the §6.3 typical table when photometry is known: **UF = DR + IRC**, where the direct ratio DR is the fraction of luminaire flux reaching the workplane directly — computed by grid integration of the direct component for a representative regular layout (spacing ≈ hm) — and the interreflected component **IRC = (F_ceil·ρc + F_wall·ρw + F_wp·ρf) / (1 − ρ_avg) · (A_wp / A_total)** with F_* the direct flux fractions to ceiling/walls/workplane, ρ_avg the area-weighted mean reflectance, wall area taken over the room cavity (height hm). UF is clamped at 0.98 with a warning. The method is a documented approximation: expect values somewhat above conservative typical tables; verify against manufacturer CU data in detailed design.
- Grid illuminance adds the interreflected light as a uniform component **E_ind = N·Φ·IRC·MF / A** (can be disabled for a conservative direct-only result). With the representative layout on the full plane, grid Eavg equals the lumen-method average N·Φ·UF·MF/A exactly, tying §6.4 and §6.8 together.
- Space-type targets (EN 12464-1 metadata level, flagged for licensed verification): office 500 lx/U0 0.6; classroom 300/0.6; lecture hall 500/0.6; corridor 100/0.4; stairs 100/0.4; warehouse 200/0.4; retail 300/0.6; workshop 300/0.6; indoor parking 75/0.4; hospital ward 100/0.6.

### 6.9 Layout assistant (Phase 3)

- Start: lumen estimate **N = E·A / (Φ·UF·MF)** with the photometric UF; initial grid cols = ceil(√(N·L/W)), rows = ceil(N/cols) (same convention as §6.4). The luminaire cap (default 200) is a hard constraint: the start grid is shrunk to fit it.
- Iterate (max 40 adjustments): evaluate the grid (capped 21×21 during search); if Eavg, U0 or SHR checks fail, add a column or row to the axis with the larger spacing ratio (ties → columns), respecting the cap. Final evaluation on the full default grid.
- Result `ok` = all three checks pass on the final grid; otherwise the failing checks are named in warnings. The search is deterministic (identical in Python and Dart).

### 6.10 Emergency lighting (Phase 3, guidance level)

- Escape-route model: luminaires on the route centre line at uniform spacing (first at spacing/2), illuminance at floor level sampled every 0.25 m, **direct component only** (conservative).
- Checks (EN 1838 metadata-level guidance, flagged): centre-line **Emin ≥ 1 lx** (configurable), **Emax/Emin ≤ 40:1** (configurable). Routes wider than 2 m raise a warning (central band / anti-panic areas need detailed verification).
- Maximum spacing estimate: largest spacing in 0.5–30 m (0.1 m steps) keeping Emin ≥ min-lux on a 60 m reference route.
- Battery estimate per luminaire: **Wh = P · duration / (η_driver · aging)**, **Ah = Wh / V_batt**; defaults η = 0.85, aging = 0.8, V = 3.6 V. Rated durations 1 h or 3 h only. Luminaire lumens are the emergency-mode output maintained at end of duration (manufacturer data required).
- Final emergency design requires a risk assessment and the governing fire/building code; the checker is a preliminary spacing/battery aid.

### 6.11 Phase 3 outputs
Point grid: Eavg/Emin/Emax, U0/U1, direct/indirect split, photometric UF breakdown, spacings/SHR, power/LPD, full lux grid + positions. Layout: rows×cols, spacings/wall offsets, verified grid statistics, search iterations. Emergency: centre-line Emin/Emax, ratio, luminaire count, max spacing, battery Wh/Ah. All carry clause refs (EN 12464-1, EN 1838, Egyptian lighting topics).

---

## 7. Validation Ranges (authoritative)

| Parameter | Valid range | Error code |
|---|---|---|
| Power factor pf | (0, 1] | `PF_OUT_OF_RANGE` |
| Power / current / flux / luminaire watts | > 0 | `MUST_BE_POSITIVE` |
| Lengths, areas, room dims, heights | > 0 (hm > 0 additionally) | `MUST_BE_POSITIVE` / `MOUNTING_HEIGHT_INVALID` |
| Voltage V | > 0 | `MUST_BE_POSITIVE` |
| Demand factor df | [0, 1] | `DEMAND_FACTOR_OUT_OF_RANGE` |
| Ambient Ta | −10…60 °C (and Ta < Tmax for cable sizing) | `AMBIENT_OUT_OF_RANGE` / `AMBIENT_EXCEEDS_TMAX` |
| Voltage-drop limit | (0, 15] % | `VD_LIMIT_OUT_OF_RANGE` |
| Maintenance factor MF | (0, 1] | `MF_OUT_OF_RANGE` |
| Reflectances | [0, 1] each (Phase 1: fixed sets) | `REFLECTANCE_OUT_OF_RANGE` |
| Quantity q | integer ≥ 1 | `QUANTITY_INVALID` |
| Grouped circuits n | integer ≥ 1 | `GROUPING_INVALID` |
| Reactance X | [0, 0.30] Ω/km | `REACTANCE_OUT_OF_RANGE` |
| Isc / t (when SC check on) | > 0 | `MUST_BE_POSITIVE` |
| Target illuminance E | > 0 | `MUST_BE_POSITIVE` |
| SHRmax | (0, 3] | `SHR_OUT_OF_RANGE` |
| Uniformity target U0 | (0, 1] | `U0_OUT_OF_RANGE` |
| Wall margin (calculation inset) | [0, min(L,W)/2) | `WALL_MARGIN_OUT_OF_RANGE` |
| Grid counts | integer 2–101 per axis | `GRID_OUT_OF_RANGE` |
| Layout rows/cols, max luminaires | integer ≥ 1 | `MUST_BE_POSITIVE` |
| Luminaire intensity table | angles strictly increasing 0–180°, cd/klm ≥ 0, ≥ 1 value > 0 | `TABLE_INVALID` |
| Emergency duration | 1 h or 3 h | `DURATION_OUT_OF_RANGE` |
| Battery voltage / driver efficiency / aging | > 0 / (0, 1] / (0, 1] | `MUST_BE_POSITIVE` / `MF_OUT_OF_RANGE` |

Validation runs in the engine (authoritative) and is mirrored in the UI for instant feedback. Messages localize by error code; codes above are stable test identifiers.

---

## 8. Reference Test Vectors (summary)

Vectors live in `calculation_engine/reference_vectors.json` (8 hand-computed cases A–H) and run identically in Python (`tests/test_reference_vectors.py`) and Dart (`mobile/test/calc_test.dart`) (ARCHITECTURE.md §6). Minimum coverage per calculator: 8 cases including defaults, boundaries (pf = 1, df = 0/1, Ta = −10/60), upsizing paths (voltage-drop-governed cable, SC-governed cable), warning paths (imbalance > 15%, K out of table, spacing exceeded), and rejection paths (each §7 error at least once across the suite). Tolerances: A/V/kW/kVA ±0.01, % ±0.01 pp, lux ±1, sizes/counts/warning-code sets exact. At least two cases per calculator are hand-verified independently of the code (worked in the vector file's `handCheck` note).

**Worked sanity anchors (must hold):**
- 3-ph, P = 15 kW, V = 400, pf = 0.85 ⇒ Ib = 25.47 A ⇒ In = 32 A.
- Voltage drop: 3-ph, I = 25.47 A, L = 50 m, Cu 6 mm², T = 90 °C, pf = 0.85, X = 0.08 ⇒ ρT = 0.0223 Ω·mm²/m, R = 3.72 Ω/km, ΔV ≈ 7.1 V (≈ 1.77%).
- Lighting: L=6, W=4, Hc=3.0, Hw=0.75, E=500, Φ=3600, 70/50/20, MF=0.8 ⇒ K = 1.07, UF ≈ 0.54, N = 8 (7.77→8; grid 4×2). Primary lighting vector C: L=6, W=4, Hc=3.2, Hw=0.8, E=300, Φ=3200, MF=0.8 ⇒ K = 1.0, UF = 0.52, N = 6 (3×2), achieved 332.8 lx, LPD 8.0 W/m².

---

## 9. References

- **IEC 60364-5-52** — Selection and erection of electrical equipment: wiring systems (conductor sizing method, reference methods, correction-factor approach). *Method cited; tables require licensed-edition verification (§1.4).*
- **IEC 60364-4-43** — Protection against overcurrent (Ib ≤ In ≤ Iz coordination principle; short-circuit thermal withstand S ≥ Isc·√t/k).
- **IEC 60364-5-54** — Earthing arrangements and protective conductors (later phases; listed for roadmap continuity).
- **CIE lumen-method practice / EN 12464-1** — average-illuminance lumen method and illuminance-target guidance for indoor workplaces. Targets in-app are guidance presets, verified per jurisdiction/activity by the designer.
- **Egyptian Electrical Code (الكود المصري للتركيبات الكهربية)** and **Saudi Building Code SBC 401** — target jurisdictions; Phase 1 defaults (5% total voltage drop, 3% lighting guidance) are configurable to match the governing local requirements once verified editions are adopted.

---

## 10. Fire & ELV Methods (Phase 6)

All Phase 6 values are guidance-level typical data pending licensed
verification (docs/TABLE_VERIFICATION.md §2.20–2.25). Every result
carries the `FIRE_ELV_GUIDANCE_DISCLAIMER` assumption and EN 54 /
TIA-568 / IEEE 802.3 clause references.

### 10.1 Detector layout (`detector_layout`)

- Guidance bands by ceiling height: smoke 60 m²/7.5 m (≤ 6 m),
  80 m²/8.5 m (≤ 12 m); heat 30 m²/5.0 m (≤ 6 m), 40 m²/5.5 m
  (≤ 7.5 m). Wall-distance limit = spacing/2. Inputs may override
  area/spacing/wall limits (wall override also caps spacing at
  2 × wall limit).
- Centred rows×cols grid: start from `ceil(area / areaLimit)`,
  grow the axis with the larger spacing ratio until area, spacing
  and wall limits all pass (cap `max_detectors`, default 400).
  Outputs include detector coordinates, wall distances and the
  farthest ceiling-point distance (coverage radius on the plan).
- Corridors ≤ 2 m wide: single row at 15 m (smoke) / 10 m (heat)
  spacing, still subject to the area limit. Beams deeper than 10%
  of ceiling height warn; `beam_bays` forces at least one detector
  column per bay. Ceilings above the top band fail with an
  aspirating/beam-detection warning.

### 10.2 Addressable loop design (`fire_loop`)

- Loops = ceil(total devices / capacity); busiest loop carries
  ceil(total / loops) devices; isolators = ceil(devices per loop /
  isolator interval) per loop.
- Currents: quiescent = devices × mA/device; alarm adds detectors in
  alarm and all loop sounders. Loop resistance R = 2ρL/A (copper,
  temperature-corrected). Governing voltage drop is the single-break
  case (alarm current through the full loop resistance); the intact
  loop midpoint drop is one quarter of that. End voltage must stay
  ≥ device minimum; on failure the next standard cable size that
  satisfies the drop is recommended.

### 10.3 Fire-alarm battery (`fire_battery`)

- Required Ah = (Is × standby h + Ia × alarm h) × aging (default
  24 h + 30 min, aging 1.25 — the reciprocal of the Phase 5 UPS
  aging factor 0.8). Standard 12 V SLA blocks in series strings
  (max 4 parallel); achieved standby is solved back from the
  selection. Charger minimum = Is + 0.8 × selected Ah / 24 h.

### 10.4 Sounder coverage (`sounder_coverage`)

- Required level = max(65 dB(A), ambient + 5 dB); 75 dB(A) for
  sleeping areas. Coverage radius r = 10^((L1m − room loss −
  required)/20); square pattern spacing √2·r (worst point = cell
  corner); count iterated until the minimum level is met. Enclosed
  rooms force ≥ 1 sounder each; ambient ≥ 85 dB(A) recommends VADs.

### 10.5 CCTV budget (`cctv_budget`)

- Per camera group: PoE demand from watts or IEEE 802.3 class
  (af 15.4 W, at 30 W, bt3 60 W, bt4 90 W PSE). Storage (decimal
  TB) = bitrate × 3600 × record hours × motion factor / 8 / 1000
  GB/day × retention days, plus overhead; disks from disk size.
  UPS VA = (PoE + NVR + switch watts) / pf / max loading, selected
  from the standard series; battery Wh reuses Phase 5 factors
  (0.92 × 0.85 × 0.8).

### 10.6 Access control (`access_control`)

- Controllers = ceil(doors / doors per controller). Standby current
  applies lock duty (maglock 100%, strike 10% typical); peak
  current energises every lock. PSU recommended = smallest standard
  ≥ peak × 1.25. Battery uses the §10.3 formula (default 4 h
  standby). The fire-release interface warning is always raised.

### 10.7 Structured cabling & PoE (`structured_cabling`)

- Channel rules: horizontal ≤ 90 m, patch ≤ 10 m, channel ≤ 100 m.
  Loop resistance from category data (Cat5e/Cat6 9.4, Cat6A
  8.2 Ω/100 m per conductor at 20 °C, temperature-corrected);
  effective resistance divides by powered pairs (2 or 4).
- PD voltage solves V² − Vpse·V + P·Reff = 0 (upper root); maximum
  deliverable PD power = min(class PD limit, Vmin·(Vpse − Vmin) /
  Reff). Checks: PD voltage ≥ standard minimum, PD power ≤ class
  limit, PSE power ≤ class maximum.


## 11. Site & testing (Phase 7)

Verification evaluators following the IEC 60364-6 structure; all
limits are guidance values (TABLE_VERIFICATION §2.27–2.31).

### 11.1 Insulation resistance (`insulation_test`)

- Bands: SELV/PELV 0.5 MΩ @ 250 V DC; ≤ 500 V 0.5 MΩ @ 500 V;
  > 500 V 1.0 MΩ @ 1000 V (overridable minimum). Optional
  temperature correction to 20 °C: R_ref = R_meas × 2^((T−20)/10)
  (halving per 10 °C). Verdict on the corrected value; margin
  < 2× warns; test voltage below the band recommendation warns.

### 11.2 Earth fault loop impedance (`loop_impedance_test`)

- MCB: Zs_max = U0/Ia, Ia = curve upper magnetic threshold
  (B 5×, C 10×, D 20× In — §9 basis). RCD fault protection:
  Zs_max = 50 V/IΔn. PFC = U0/Zs. Required disconnection time from
  §9 (TN 0.4/5 s, TT 0.2/1 s, IT alarm philosophy). Ambient
  readings above 0.8×Zs_max pass with a marginal warning (80 %
  rule).

### 11.3 RCD test (`rcd_test`)

- General: ≤ 300 ms @ 1×IΔn, ≤ 40 ms @ 5×IΔn. S-type: 130–500 ms
  @ 1×IΔn, ≤ 150 ms @ 5×IΔn. Ramp must trip in (0.5×IΔn, 1×IΔn].
  At least one measurement required; any failure fails the test.

### 11.4 Earth electrode (`earth_electrode_test`)

- Fall-of-potential: current probe ≥ 5× electrode length/depth,
  voltage probe at 62 %. Target: explicit, else TT limit
  Ra ≤ 50 V/IΔn; touch voltage Ra×IΔn reported. Optional seasonal
  factor (1–5) multiplies the measured value before comparison.

### 11.5 Continuity R1+R2 (`continuity_test`)

- Expected R1+R2 = (ρ_T/S_phase + ρ_T/S_cpc) × L at test
  temperature; hot value at insulation Tmax. Measured passes at
  ≤ expected × (1 + tolerance), default +10 %. With Ze: estimated
  Zs = Ze + (R1+R2)_hot checked against Zs_max (§11.2).

### 11.6 Records, sessions and checklists

- A test record: type, verdict, project/panel/circuit, instrument,
  tester, date, measured readings, notes. A session passes only
  when every record passes; per-type counts and pass rate are
  reported, failures listed for rectification/retest.
- Commissioning checklists follow the IEC 60364-6 sequence:
  visual inspection, then continuity → insulation → polarity →
  earth electrode → Zs → RCD → functional, with panel-type
  additions (main/distribution/final), RCD items dropped when no
  RCD is fitted, phase-sequence items on 3-phase boards only.


## 12. Drawing Studio (Phase 9)

### 12.1 Plan model

Rooms (rectangle or polygon, dimensions, ceiling/workplane heights,
use type → EN 12464-1 target lux/U0, wall margin, door/window
openings), panels (position, mounting height, Ik, phases), circuits
(panel, breaker In/curve, phases, pf, optional cable/PE size) and
devices (luminaire, detector, sounder, socket, switch, camera —
position, room, circuit, optional load/height). Coordinates are
metres in plan space; polygon area by shoelace; containment by
ray-casting (boundary counts as inside).

### 12.2 Auto-layout (`drawing_suggest_layout`)

Luminaires: the Phase 3 layout assistant grid for the room target,
positions offset to plan coordinates and snapped to a 0.25 m grid
(round half up). Detectors: the Phase 6 EN 54-14 guidance grid.
Suggested devices carry no circuit assignment.

### 12.3 Routing (`drawing_route`)

Per circuit: Manhattan chain panel → devices ordered by Manhattan
distance from the panel (ties by device id). Horizontal legs at the
route height (default highest ceiling − 0.3 m) run in trunking;
each device adds a vertical drop |route height − device height|
(ceiling devices at the ceiling; socket 0.3 m, switch 1.2 m,
camera 2.6 m defaults) and each circuit one panel riser. Bends =
legs with both dx, dy ≠ 0, plus one per drop and one panel exit;
junction boxes = bends. Takeoff: TRUNK-50 = horizontal total,
CONDUIT-20/25/32 = drops + risers (size class by device count),
CAB items for circuits stating a cable size. In the Phase 8
takeoff/schedule, routed lengths replace panel length estimates
for circuits with matching names.

### 12.4 Validation (`drawing_validate`)

Containment and circuit-assignment checks; luminaire spacing
warning below 0.5 m; detector area/spacing/wall-distance against
the Phase 6 bands and worst-point coverage on a 0.5 m grid
(radius = spacing/√2); circuit loading Ib = P/(V·pf) (1φ) or
P/(√3·V·pf) (3φ) vs breaker In (error above In, warning above
80 % In; socket load 200 W default); full Phase 4 `design_panel`
checks per panel with routed lengths and the panel Ik (default
6 kA); lux recomputation per room with the Phase 3 point grid
from placed luminaires (majority type when mixed) vs target/U0.

### 12.5 Export (`drawing_export`)

SVG: rooms, walls, openings, dimensions, labels, device symbols,
circuit labels, legend, title block (AR/EN). DXF: minimal ASCII
R12 subset (LINE/CIRCLE/TEXT/ARC, metres; layer map in §13.4) for
AutoCAD handoff — device symbols are circles with text tags, not
blocks. The app renders the A4/A3 landscape plan PDF (title
block, legend, optional lux heatmap and validation summary) from
the same model.

## 13. Drawing Studio Pro CAD model (Phase 14)

### 13.1 Plan layers and object mapping

The plan carries CAD layers (`walls`, `openings`, `lighting`,
`fire`, `power`, `elv`, `dimensions`, `labels`, `circuits`,
`background` — injected with default colours when absent; colour
must be `#rrggbb`). Walls (segment + thickness/height), dimensions
(aligned/linear), labels (rotated text), device/panel
rotation + scale, room wall thickness and door hinge/swing extend
the Phase 9 model; every field is optional and defaults preserve
Phase 9 behaviour. Effective layer: rooms→walls, openings→
openings, luminaires→lighting, detectors/sounders→fire,
sockets/switches/panels→power, cameras→elv, circuits→circuits,
background→background; walls/dimensions/labels carry their own
layer (`drawing_layer_objects`).

### 13.2 Snap priority (`drawing_snap_point`)

Candidates: endpoints (room vertices, wall and dimension
endpoints), midpoints (room-edge and wall midpoints), centers
(room bbox centers, device/panel positions), generated rooms →
walls → dimensions → devices → panels. The nearest candidate
within tolerance wins; ties (Δ ≤ 1e-9 m) break endpoint >
midpoint > center, then generation order. Otherwise grid snap
(round half up); a grid snap that does not move the point reports
`snap_type = none`.

### 13.3 Dimension geometry, wall closure, transforms

Aligned value = hypot(dx, dy); linear = |dx| (axis x) or |dy|
(axis y); display text is 2-decimal. The dimension line sits at
the measured points shifted along the unit normal (−dy, dx)/len
by `offset_m` (linear: y1+offset / x1+offset), with extension
lines overshooting 0.2 m, 0.15 m ticks at 45° centred on the
dimension points, and the value text 0.1 m along the offset
normal. Wall closure: nodes are endpoints rounded to 3 decimals;
closed iff ≥ 3 walls, every node degree == 2, and one cycle from
the first wall's start covers all walls (area by shoelace).
Transforms: rotate CCW-positive about a centre, mirror across
x = at / y = at, rectangular arrays row-major
(`drawing_transform`).

### 13.4 DXF layer map and CAD round-trip

Layers: A-WALL, A-DOOR, A-WINDOW, A-ROOM, A-DIMS, A-LABEL,
E-LITE (renamed from E-LIGHT in Phase 14), E-FIRE, E-POWER,
E-ELV, E-CIRCUIT, E-TEXT. Walls export as double lines offset
±thickness/2 on A-WALL (explicit plan walls, else one wall per
room edge); doors as leaf LINE + swing ARC on A-DOOR (hinge at
the opening offset, leaf into the room, arc rotating toward the
closed position by `swing_deg`); windows as three lines across
the wall on A-WINDOW; dimensions as extension/dimension/tick
lines + value TEXT on A-DIMS; labels as rotated TEXT on A-LABEL;
panels as rotated rectangles (half-size 0.25·scale), devices as
circles (r = 0.15·scale) with rotated symbol text. Opening
offsets measure from the edge start corner (south/north: west
corner eastward; west/east: south corner northward). Import
reconstructs: A-WALL parallel pairs (cosine > 0.999, overlap
> 50%, distance 0.05–0.6 m) become walls at the pair distance
(unpaired: 0.2 m); A-DOOR arcs become doors (hinge = arc centre,
width = radius) and A-WINDOW midpoint clusters (≤ 0.3 m) become
windows, attached to the nearest rectangular room edge within
1.0 m; A-DIMS numeric texts pair with the nearest line whose
length matches within 0.05 m. Arcs also appear in the tracing
background as 8-segment approximations.

### 13.5 Realistic-mode shading approximation

The 3D realistic mode is a visualisation of the same
point-by-point numbers, not a rendering engine: Lambert-shaded
solid faces whose brightness factor comes from face mean
illuminance (floor from the lux-grid mean, walls from wall band
means, normalised 0–1000 lx → 0.25–1.0), radial-gradient glow
sprites at luminaire positions scaled by flux, light-grey
ceiling, faint workplane grid. False-colour remains the
engineering-readable view; neither view may be quoted as a
measured lux result — the grid values are the result. The
design-assist disclaimer (§12) is unchanged: plans, dimensions
and shading are design aids, not issued-for-construction
drawings. Sign-off: TABLE_VERIFICATION §2.40, row 61.

## 14. AI Engineer (Phase 10)

### 14.1 Grounding rule

The AI Engineer never originates engineering numbers. Every number
it reports is produced by a Phase 1–9 calculator or copied from a
stored calculation result / Codes Library entry, and carries the
`result_id` of the producing run plus that run's clause references.
When an essential brief field is missing, the assistant returns
questions instead of guessing. An optional backend LLM may only
rephrase tool outputs: the number guard (§14.5) strips any sentence
whose numbers do not appear in the tool outputs.

### 14.2 Brief parser (`ai_parse_brief`)

Rule-based AR/EN extraction over digit-folded, search-normalised
text (Arabic-Indic digits supported): dimensions (`6×4`, `في`,
`by`, length/width phrases), area, ceiling height, space type
(SPACE_TYPES + apartment), target lux, supply (3φ/400 V or
1φ/230 V), transformer kVA/uk, Ik, feeder length, detector
on/off + heat, socket count, and loads from a fixed load-type
table (AC, heater, motor, pump, fridge, washer, oven, computer,
printer, TV) with per-type pf/demand defaults and documented
default unit powers for computer (300 W), printer (500 W) and TV
(150 W). Horsepower converts at 746 W/hp. Each load's power and
phases are read from its own text segment (boundaries at load/
socket keywords); a load is 3-phase only when the phase phrase
sits between its keyword and its power value, so a trailing supply
phrase is never misread as a load phase. Missing essentials
(dimensions, space type or target lux, loads, load power) are
returned as AR/EN questions; `ok` only when complete.

### 14.3 Design pipeline (`ai_design_package`)

One space per brief. Sequence: R1 fault level (transformer/
utility, else brief Ik, else the 6 kA Phase 9 default) → R2
lighting layout → R3 Drawing Studio suggested devices → R4
detector layout → circuits (lighting groups ≤ 12 luminaires with
10 A breakers; socket groups ≤ 8 at 200 W, pf 0.9, demand 0.5,
16 A + 30 mA RCD; one switch per lighting circuit; detectors on
the first lighting circuit; brief loads ≥ 1 kW/unit get one
circuit per unit, smaller loads aggregate) → R5 load schedule →
panel pass 1 on estimated lengths (Manhattan to farthest device /
room centre + route-height riser/drop allowances) → R6 Manhattan
routing → R7 per-circuit cable sizing (Elsewedy default;
ampacity + VD — SC thermal/disconnection stay with the panel
design's far-end-fault basis, not double-applied) → final size =
max(Elsewedy, panel) → R8 final panel design on routed lengths
with the panel engine's phase-balance suggestion applied and an
upsize loop (≤ 3 rounds) for failed circuits → R9 plan validation
→ R10 feeder sized at the incoming rating with a 4 mm² minimum
(VD re-verified at the raised size; SC thermal vs upstream
let-through I²t remains a stated verification item) → R11–R13
BOQ takeoff, pricing and cable schedule. Validation issues map to
bilingual fix suggestions. Package `ok` = panel ∧ validation ∧
feeder ∧ lighting.

### 14.4 Q&A layers

Codes Q&A (`ai_codes_qa`): synonym-expanded (AR/EN) Phase 2
search; answers are assembled from library summaries only, each
citing `ref_label (standard code)` with verification status and
linked calculators; no match returns guidance, never invented
code text. Project Q&A (`ai_project_qa`): intent keywords
(AR/EN, normalised) route to deterministic lookups over stored
results — incomer, failed circuits, cable schedule, cable sizes,
BOQ total, demand, lighting, transformer/generator/UPS/PF/
earthing headlines, project summary; answers copy stored values
and report sources with clause refs. Chat routing (`ai_answer`):
project intent → project Q&A; brief-like text (dimensions, loads,
sockets, or design hint + space type) → design package; else
Codes Q&A.

### 14.5 Number guard (`ai_number_guard`)

Allowed numbers = every numeric value in the tool outputs, every
number inside their step/summary/answer strings, and every list
length. A number in candidate text is allowed when it matches an
allowed value within display-rounding tolerance (0.5·10^-decimals).
Sentences containing disallowed numbers are stripped and flagged;
if nothing usable remains, the deterministic answer is used. The
backend `/ai/chat` applies the guard to every LLM reply and falls
back to the rule-based answer without a key, on LLM error, or when
the guard leaves nothing usable.

## 15. Project Manager (Phase 11)

### 15.1 Progress computation (`pm_project_status`)

Task progress is the weighted mean of status completion (done
100 %, in-progress 50 %, todo/blocked 0 %; per-task weights, default
1). Site progress takes, per system (lighting, power, fire,
earthing), the latest dated entry and averages the systems that
have data. Overall progress is the mean of the available
components (task %, site %); with neither, overall is 0 and
`warn_pm_no_progress` is raised. Absent BOQ/demand values are
reported as -1 sentinels (copied from the latest stored
`boq_pricing` / `load_schedule` results when present).

### 15.2 Schedule health and open issues

Milestone status: complete (>= 100 %), overdue (date before
`today` and < 100 %), at-risk (due within 14 days and < 80 %),
else on-track. Project health: overdue when any milestone is
overdue; at-risk when any milestone is at-risk, any task is
overdue (due date before `today`, not done) or blocked; on-track
otherwise; no-schedule with no tasks and no milestones. Open
issues = failed calculations + overdue tasks + blocked tasks +
pending sign-off rows; failed circuits and failed test records
are detail counts (they already sit inside failed calculations).
`today` is an explicit input so results are reproducible.

### 15.3 Document register (`pm_document_register`)

Stored results auto-collect into kinds — report_pack, boq, plan
(drawing_*), certificate (site-testing calculators),
design_package (ai_design_package), calculation (everything else)
— plus caller-supplied documents (e.g. Drawing Studio plans).
Repeated (kind, title) pairs are versioned chronologically; the
newest is flagged current.

### 15.4 Dashboard and progress report

`pm_dashboard` runs the §15.1–15.2 rollup per project and totals
BOQ (EGP), demand (kW), open issues and average progress.
`pm_progress_report` emits the report manifest (cover, summary,
milestone timeline, task table, site-progress series, document
register, open issues) that the app renders to an Arabic/English
PDF with progress bars; a plain-text rendering serves the API.

Management guidance defaults (50 % in-progress, 14-day window,
80 % threshold, equal task/site weighting) are pending Mohamed's
sign-off (TABLE_VERIFICATION §2.35, row 56).

**Standing disclaimer (appears in-app and in PDFs):** Electro Engineer Phase 1 provides preliminary calculations based on standard engineering formulas and typical tabulated values. Verify all results against the licensed current editions of the applicable standards and project specifications, and obtain specialist review before construction or professional release.

## 16. Launch rules (Phase 12)

### 16.1 Verification gate as data

`docs/TABLE_VERIFICATION.md` §4 is mirrored as structured data in
`calculation_engine/verification.py` (Dart:
`mobile/lib/core/calc/verification_data.dart`, generated — never
hand-edit). `verification_status` reports signed/open/blocking
counts; `ok` is true only when no release-blocking row (1-10) is
open. Signing a row means: licensed check recorded in
TABLE_VERIFICATION §4, engine data updated + tests green if
values changed, row flipped in verification.py, Dart data
regenerated. The in-app Verification screen shows the same state
to users — the gate is transparency, not marketing.

### 16.2 Error handling

The app captures Flutter/platform/zone errors into a bounded
on-device log (50 entries, stack truncated) with a friendly
bilingual error screen; nothing is transmitted. The backend logs
structured JSON lines with request ids (`ELECTRO_LOG_FORMAT=text`
for human logs) and returns `{detail, request_id}` on unhandled
errors. No third-party crash SDK ships without Mohamed's choice
(RELEASE_CHECKLIST.md §6).

### 16.3 Versioning

App semver (`1.0.0+build`), engine version and API version move
independently (RELEASE_CHECKLIST.md §0). Engine data changes
always bump `ENGINE_VERSION` and re-run the reference vectors.

### 16.4 Persistence migration

SharedPreferences-JSON remains the live store. The SQLite
migration transform + verifier live in
`mobile/lib/core/storage/migration.dart` behind
`sqliteMigrationEnabled = false`; the switch procedure is
`docs/PERSISTENCE_MIGRATION.md`. Legacy blobs are kept as backup
for one release after any future switch.

## 17. Photometry, UGR, daylight, DXF import (Phase 13)

### 17.1 Manufacturer photometry (IES LM-63 / EULUMDAT)

Imported files become a photometry dict of absolute candela on a
(phi, gamma) grid. IES relative photometry scales by
multiplier × ballast × lamp lumens/1000; `lumens = -1` is
absolute photometry; TILT=INCLUDE applies the factor at 0° tilt.
LDT candela (cd/klm) scales by conversion × lamp flux/1000.
Symmetry expansion mirrors phi into the stored range (axial /
quadrant / half / full / C0-C180 / C90-C270) before bilinear
interpolation; phi = 0 is plan +x, increasing towards +y, and
the point-by-point engine evaluates I(theta, phi) with
phi = atan2(dy, dx) of the luminaire→point direction. Flux
integrates 2π·Iavg(γ)·sin γ (trapezoidal over stored γ nodes,
φ-averaged intensity); the split-flux UF consumes the file's
down/up zonal split. Imported luminaires carry
`verification_status = manufacturer_file` and the
rotationally averaged cd/klm table for table-based paths.
Synthetic sample files in `calculation_engine/samples/` are
test fixtures, never manufacturer data.

### 17.2 UGR (CIE 117)

UGR = 8·log10((0.25/Lb)·Σ L²ω/p²) over luminaires with
forward distance > 0.05 m from the observer. L =
I(γ, φ)·MF/(A·cos γ), ω = A·cos γ/d², p from the CIE 117 Guth
formula p(σ, τ) (σ: angle between line of sight and
eye→source line; τ = atan(|lateral|/dz)), clamped ≥ 1.
Lb = ρ_avg·Eavg/π with Eavg from the photometric-UF lumen
method. Limits are per-task EN 12464-1 guidance
(`SPACE_TYPES.ugr_limit`), metadata level — §2.36 sign-off.

### 17.3 Daylight and LENI

DF_avg = T·Aw·θ·M/(A_total·(1−ρ_avg²)) [%] (BRE/Lynes).
Components split by flux fractions (vertical-window factor
0.5, 45 % of direct entering flux to the workplane, obstruction
reflectance externally, ρ/(1−ρ) internally), scaled to the BRE
total. DFmin guidance from depth/window-height ratio (0.4 up
to 2.5, else 0.2). LENI = P·t·F_D·F_O/(1000·A) with DF-binned
F_D — §2.37/§2.38 sign-off. Daylight outputs are estimates;
detailed design needs a daylight model.

### 17.4 Isolux, wall illuminance, 3D view

Isolux contours: marching squares on the lux grid (linear edge
interpolation, centre-average saddle decider). Wall
illuminance: E_v = Σ I(γ, φ)·cos(incidence)/d² on the vertical
wall plane. The app's isometric 3D false-colour view renders
the workplane grid (capped 40×40) plus wall bands from
`wall_illuminance_direct`; it is a visualisation of the same
point-by-point numbers, not a ray-traced render.

### 17.5 DXF import

Subset: LINE/LWPOLYLINE/POLYLINE+VERTEX/CIRCLE/TEXT/ARC with
$INSUNITS scaling; explicit scale factor or two-point
calibration (points in raw file units) overrides. Rooms are
detected from closed polylines and A-ROOM axis-aligned
rectangles (horizontal-pair + vertical-coverage rule, so
adjacent rooms sharing a wall resolve); all linework returns
as a plan `background` tracing layer preserved through
validation, SVG and the editor. Phase 14 additionally
reconstructs walls, openings and dimensions from the CAD
layers (§13.4). Blocks/splines/hatches are not imported —
§2.39/§2.40 sign-off.
