# Electro Engineer — Calculation Engine (Phase 1)

Pure-Python engineering calculation engine for the Electro Engineer app.
It is independent of any UI or backend: every calculator validates its
inputs, applies documented formulas, runs engineering checks, and returns a
structured result carrying its inputs, worked steps, assumptions, warnings,
references, engine version and timestamp (blueprint §6). Critical
calculations never depend on a language model.

Engine version: **1.0.0** · Python 3.12 · no runtime dependencies.

## API

```python
from calculation_engine import (
    size_cable, voltage_drop, load_schedule, lumen_method,
    CalculationResult, ValidationError, ENGINE_VERSION,
)
```

All calculators are keyword-only and return a `CalculationResult`.
Invalid inputs raise `ValidationError(field, message)` — check
`exc.field` to highlight the offending input. A calculation whose
engineering checks fail returns normally with `result.ok == False` and
explanatory `warnings` (e.g. no standard breaker can carry the load).

### `size_cable(...)` — cable sizing & protection coordination

Exactly one of `load_power_kw` / `design_current_a`. With power, `phases`
(1|3), `voltage_v` and `pf` are required; with design current, `voltage_v`
defaults to 400/230 V and `pf` to 1.0 for the voltage-drop check (noted in
assumptions). Other inputs: `material` (`Cu`|`Al`), `insulation`
(`PVC`|`XLPE`), `ambient_temp_c` (default 30, −10..60 and < Tmax),
`grouped_circuits` (default 1, 1..20), `length_m` (required),
`voltage_drop_limit_pct` (default 5.0), `reactance_ohm_per_km`
(default 0.08), optional `short_circuit_ka` + `disconnection_time_s`
(together).

Logic: Ib → smallest standard breaker In ≥ Ib → It = In/(kt·kg) → smallest
size with Iz0 ≥ It → short-circuit minimum S ≥ Isc·√t/k → upsize until the
voltage drop at Ib (conductor at Tmax) is within the limit → verify
Ib ≤ In ≤ Iz.

Values: `ib_a`, `breaker_in_a`, `kt`, `kg`, `it_a`, `selected_size_mm2`,
`iz0_a`, `iz_a`, `voltage_drop_v`, `voltage_drop_pct`, `coordination_ok`,
and `sc_min_size_mm2` when the short-circuit check is requested.

### `voltage_drop(...)` — voltage drop

Required: `current_a`, `length_m`, `size_mm2`, `voltage_v`, `pf`.
`material` (`Cu`|`Al`), `phases` (1|3), `conductor_temp_c` (default:
insulation Tmax if `insulation` given, else 70 °C), `reactance_ohm_per_km`
(default 0.08), optional `limit_pct`.

3-phase: ΔV = √3·I·L·(R·cosφ + X·sinφ); 1-phase: ΔV = 2·I·L·(R·cosφ + X·sinφ),
with R = ρT·1000/S and ρT = ρ20·(1 + α·(T − 20)).

Values: `r_ohm_per_km`, `x_ohm_per_km`, `drop_v`, `drop_pct`, and
`within_limit` when `limit_pct` is given (`ok` then reflects the check).
Warns when pf < 0.8.

### `load_schedule(items, voltage_v=400, overall_diversity=1.0)`

Each item: `name`, `quantity` (int > 0), `unit_power_w` (> 0), `pf` in
(0, 1], `demand_factor` in [0, 1] (default 1.0), `phases` (1|3), optional
`phase` (`L1`|`L2`|`L3`, single-phase only). `overall_diversity` in (0, 1]
is applied to the demand totals and per-phase demand sums.

Phase assignment (demand-kVA basis): 3-phase items split equally, explicit
phases are honoured, remaining single-phase items go greedily (largest
first) to the lightest phase.

Values: `connected_kw`, `connected_kva`, `demand_kw`, `demand_kva`,
`phase_l1_kva`, `phase_l2_kva`, `phase_l3_kva`, `imbalance_pct` (warns
> 15 %), `demand_current_a`, `suggested_breaker_a` (smallest standard ≥
demand current), `suggested_transformer_kva` (smallest standard ≥
demand kVA × 1.25), plus a per-item `items` breakdown with assigned
phase(s). Overflow beyond 630 A / 2500 kVA yields `None` + warning.

### `lumen_method(...)` — lighting (lumen method)

Required: `length_m`, `width_m`, `ceiling_height_m`,
`working_plane_height_m` (0 ≤ wp < ceiling), `target_lux`,
`luminaire_lumens`, `luminaire_watts`. Defaults: `maintenance_factor`
0.8, `reflectance_set` `"70/50/20"` (also `"50/30/20"`, `"30/10/10"`),
`shr_max` 1.5.

K = L·W/(hm·(L+W)); UF interpolated linearly (clamped with a warning
outside K = 0.6..5.0); N = ⌈E·A/(Φ·UF·MF)⌉; grid cols = ⌈√(N·L/W)⌉,
rows = ⌈N/cols⌉; warns when spacing/hm > `shr_max` or MF is outside
0.6..0.9.

Values: `room_index_k`, `uf`, `n_exact`, `n_required`, `rows`, `cols`,
`n_installed`, `spacing_x_m`, `spacing_y_m`, `wall_offset_x_m`,
`wall_offset_y_m`, `achieved_lux`, `total_power_w`, `lpd_w_per_m2`
(+ `area_m2`, `mounting_height_m`).

## Result object

`CalculationResult` fields: `calculator`, `inputs` (unit-bearing keys),
`values`, `steps` (worked equations with numbers substituted),
`assumptions`, `warnings`, `references`, `ok`, `engine_version`,
`created_at` (ISO-8601 UTC). `result.to_dict()` returns a
JSON-serialisable copy for storage or transport.

## Data disclaimers (important)

- Tabulated ampacities (Iz0) are **typical published values** for reference
  method C (clipped direct), multicore, 30 °C — verify against licensed
  current IEC 60364-5-52 / Egyptian code before professional release. The
  disclaimer is attached to every cable-sizing result.
- Utilisation factors are **typical values** for a direct-distribution
  luminaire; manufacturer photometry (IES/LDT) is required for detailed
  lighting design. The lumen method gives average illuminance only.
- Aluminium cable sizes below 16 mm² are not offered.
- Breaker/transformer suggestions are preliminary; fault level,
  selectivity, harmonics and starting currents must be checked separately.

## Reference vectors (Dart mirror)

`reference_vectors.json` contains hand-computed cases (inputs + expected
key outputs, relative tolerance 1e-3) shared with the Dart implementation:
the Dart mirror must reproduce the same numbers. The Python suite includes
`tests/test_reference_vectors.py` asserting the engine matches the file.

## Running the tests

From the project root (`electro-engineer/`):

```bash
python3 -m venv .venv            # once
.venv/bin/pip install pytest     # once
.venv/bin/python -m pytest tests -q
```

Test files: `test_cables.py`, `test_voltage_drop.py`, `test_loads.py`,
`test_lighting.py`, `test_validation.py`, `test_reference_vectors.py`.
Every expected value is computed independently inside the tests (hand
arithmetic from the specification), never by calling engine internals.

## Layout

```
calculation_engine/
  __init__.py          public exports, ENGINE_VERSION = "1.0.0"
  result.py            CalculationResult dataclass
  validation.py        ValidationError + input validators
  units.py             constants & reference tables (sizes, Iz0, kt/kg, UF)
  cables.py            size_cable
  voltage_drop.py      voltage_drop
  loads.py             load_schedule
  lighting.py          lumen_method
  reference_vectors.json
  README.md
tests/                 pytest suite (project root)
```
