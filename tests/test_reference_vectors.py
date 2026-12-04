"""Cross-check the engine against the shared reference vectors.

``calculation_engine/reference_vectors.json`` holds hand-computed cases that
the Dart mirror is tested against; this test guarantees the Python engine
reproduces exactly the same numbers.
"""

import json
import os

import pytest

from calculation_engine import (
    design_panel,
    earthing_resistance,
    generate_sld,
    pf_correction,
    size_generator,
    size_transformer,
    size_ups,
    emergency_lighting_check,
    fault_level,
    lighting_layout,
    lighting_point_grid,
    load_schedule,
    lumen_method,
    size_cable,
    voltage_drop,
)

CALCULATORS = {
    "voltage_drop": voltage_drop,
    "size_cable": size_cable,
    "load_schedule": load_schedule,
    "lumen_method": lumen_method,
    "lighting_point_grid": lighting_point_grid,
    "lighting_layout": lighting_layout,
    "emergency_lighting": emergency_lighting_check,
    "fault_level": fault_level,
    "panel_design": design_panel,
    "transformer_sizing": size_transformer,
    "generator_sizing": size_generator,
    "ups_sizing": size_ups,
    "pf_correction": pf_correction,
    "earthing": earthing_resistance,
    "sld_generation": generate_sld,
}

VECTORS_PATH = os.path.join(
    os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
    "calculation_engine",
    "reference_vectors.json",
)


def _load_cases():
    with open(VECTORS_PATH, encoding="utf-8") as handle:
        document = json.load(handle)
    return document["cases"], document["tolerance"]["relative"]


CASES, REL_TOL = _load_cases()


@pytest.mark.parametrize("case", CASES, ids=[c["id"] for c in CASES])
def test_engine_matches_reference_vector(case):
    result = CALCULATORS[case["calculator"]](**case["inputs"])
    for key, expected in case["expected"].items():
        if key == "ok":
            assert result.ok is expected, f"{case['id']}: ok"
        elif isinstance(expected, bool) or expected is None:
            assert result.values[key] is expected, f"{case['id']}: {key}"
        elif isinstance(expected, int):
            assert result.values[key] == expected, f"{case['id']}: {key}"
        else:
            assert result.values[key] == pytest.approx(
                expected, rel=REL_TOL, abs=1e-9
            ), f"{case['id']}: {key}"
