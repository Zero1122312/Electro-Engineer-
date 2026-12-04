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

**Standing disclaimer (appears in-app and in PDFs):** Electro Engineer Phase 1 provides preliminary calculations based on standard engineering formulas and typical tabulated values. Verify all results against the licensed current editions of the applicable standards and project specifications, and obtain specialist review before construction or professional release.
