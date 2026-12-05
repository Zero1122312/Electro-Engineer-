"""Validation-helper and result-structure tests."""

import json
from datetime import datetime

import pytest

from calculation_engine import ENGINE_VERSION, ValidationError, voltage_drop
from calculation_engine.validation import (
    require_choice,
    require_int_at_least,
    require_non_empty_str,
    require_non_negative,
    require_number,
    require_pf,
    require_phases,
    require_positive,
    require_range,
)


def test_validation_error_carries_field_and_message():
    err = ValidationError("pf", "power factor must be in range (0, 1], got 0")
    assert err.field == "pf"
    assert "range (0, 1]" in err.message
    assert str(err).startswith("pf: ")


def test_require_positive():
    assert require_positive("x", 2.5) == pytest.approx(2.5)
    for bad in (0, -1, None, "5", float("nan"), float("inf"), True):
        with pytest.raises(ValidationError) as excinfo:
            require_positive("x", bad)
        assert excinfo.value.field == "x"


def test_require_number_and_non_negative():
    assert require_number("x", -3) == pytest.approx(-3.0)
    assert require_non_negative("x", 0) == pytest.approx(0.0)
    with pytest.raises(ValidationError):
        require_number("x", None)
    with pytest.raises(ValidationError):
        require_non_negative("x", -0.1)


def test_require_range_bounds():
    assert require_range("x", 5, 0, 10) == pytest.approx(5.0)
    assert require_range("x", 0, 0, 10) == pytest.approx(0.0)  # inclusive
    with pytest.raises(ValidationError):
        require_range("x", 0, 0, 10, min_inclusive=False)
    with pytest.raises(ValidationError):
        require_range("x", 10, 0, 10, max_inclusive=False)
    with pytest.raises(ValidationError):
        require_range("x", 11, 0, 10)


def test_require_pf_boundaries():
    assert require_pf("pf", 1.0) == pytest.approx(1.0)
    assert require_pf("pf", 0.01) == pytest.approx(0.01)
    for bad in (0, 1.0001, 1.2, -0.5):
        with pytest.raises(ValidationError) as excinfo:
            require_pf("pf", bad)
        assert excinfo.value.field == "pf"


def test_require_phases():
    assert require_phases("phases", 1) == 1
    assert require_phases("phases", 3) == 3
    assert require_phases("phases", 3.0) == 3
    for bad in (0, 2, 4, None, "3", True):
        with pytest.raises(ValidationError):
            require_phases("phases", bad)


def test_require_int_at_least():
    assert require_int_at_least("n", 3, 1) == 3
    assert require_int_at_least("n", 3.0, 1) == 3
    for bad in (0, 2.5, None, "3", True):
        with pytest.raises(ValidationError):
            require_int_at_least("n", bad, 1)


def test_require_choice_and_non_empty_str():
    assert require_choice("phase", "L2", ("L1", "L2", "L3")) == "L2"
    with pytest.raises(ValidationError):
        require_choice("phase", "L4", ("L1", "L2", "L3"))
    assert require_non_empty_str("name", "  AC ") == "AC"
    for bad in ("", "   ", None, 42):
        with pytest.raises(ValidationError):
            require_non_empty_str("name", bad)


def test_result_structure_and_to_dict():
    result = voltage_drop(
        current_a=40, length_m=50, size_mm2=10, phases=3, voltage_v=400,
        pf=0.9, conductor_temp_c=70, limit_pct=5.0,
    )
    assert result.calculator == "voltage_drop"
    assert result.engine_version == ENGINE_VERSION == "1.15.0"
    assert result.ok is True
    assert result.inputs["current_a"] == pytest.approx(40)
    assert result.steps and result.assumptions and result.references

    # created_at must be a parseable ISO timestamp.
    parsed = datetime.fromisoformat(result.created_at)
    assert parsed.tzinfo is not None

    payload = result.to_dict()
    # Phase 15C: warning_codes joins the payload (parity contract).
    assert set(payload) == {
        "calculator", "inputs", "values", "steps", "assumptions", "warnings",
        "warning_codes", "references", "clause_refs", "ok", "engine_version",
        "created_at",
    }
    assert payload["warning_codes"] == result.warning_codes
    json.dumps(payload)  # must be JSON-serialisable for storage / Dart mirror

    # to_dict returns copies: mutating it must not affect the result.
    payload["values"]["drop_v"] = -1
    assert result.values["drop_v"] != -1
