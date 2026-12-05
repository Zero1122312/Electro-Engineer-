"""Input validation helpers for the Electro Engineer calculation engine.

All invalid inputs raise :class:`ValidationError` carrying the offending
``field`` name and a clear ``message`` so the UI (and the Dart mirror) can
point the user at the exact input that needs fixing.
"""

from __future__ import annotations

import math
from typing import Any, Iterable


class ValidationError(Exception):
    """Raised when a calculator input is missing or invalid.

    Attributes:
        field: Name of the offending input field (e.g. ``"pf"`` or
            ``"items[2].quantity"``).
        message: Human-readable explanation of what is wrong.
    """

    def __init__(self, field: str, message: str,
                 code: str = "err_validation") -> None:
        self.field = field
        self.message = message
        # Stable machine-readable error code (Phase 15C parity layer);
        # the Dart mirror's CalcValidationException carries the same
        # codes, and the shared reference vectors assert them.
        self.code = code
        super().__init__(f"{field}: {message}")


def _is_finite_number(value: Any) -> bool:
    return (
        isinstance(value, (int, float))
        and not isinstance(value, bool)
        and math.isfinite(float(value))
    )


def require_number(field: str, value: Any) -> float:
    """Return ``value`` as float, raising ValidationError if not a finite number."""
    if value is None:
        raise ValidationError(field, "is required", code="err_required")
    if not _is_finite_number(value):
        raise ValidationError(field, f"must be a finite number, got {value!r}", code="err_number")
    return float(value)


def require_positive(field: str, value: Any) -> float:
    """Require a number strictly greater than zero."""
    number = require_number(field, value)
    if number <= 0:
        raise ValidationError(field, f"must be greater than 0, got {number:g}", code="err_positive")
    return number


def require_non_negative(field: str, value: Any) -> float:
    """Require a number greater than or equal to zero."""
    number = require_number(field, value)
    if number < 0:
        raise ValidationError(field, f"must be 0 or greater, got {number:g}", code="err_non_negative")
    return number


def require_range(
    field: str,
    value: Any,
    minimum: float,
    maximum: float,
    *,
    min_inclusive: bool = True,
    max_inclusive: bool = True,
    code: str = "err_range",
) -> float:
    """Require a number inside [minimum, maximum] (bounds configurable)."""
    number = require_number(field, value)
    below = number < minimum if min_inclusive else number <= minimum
    above = number > maximum if max_inclusive else number >= maximum
    if below or above:
        left = "[" if min_inclusive else "("
        right = "]" if max_inclusive else ")"
        raise ValidationError(
            field,
            f"must be in range {left}{minimum:g}, {maximum:g}{right}, got {number:g}",
            code=code,
        )
    return number


def require_pf(field: str, value: Any) -> float:
    """Require a power factor in the half-open range (0, 1]."""
    number = require_number(field, value)
    if number <= 0 or number > 1:
        raise ValidationError(
            field, f"power factor must be in range (0, 1], got {number:g}",
            code="err_pf",
        )
    return number


def require_phases(field: str, value: Any) -> int:
    """Require a phase count of exactly 1 or 3."""
    if isinstance(value, bool) or value is None:
        raise ValidationError(field, f"must be 1 or 3, got {value!r}", code="err_range")
    if isinstance(value, float) and value.is_integer():
        value = int(value)
    if value not in (1, 3):
        raise ValidationError(field, f"must be 1 or 3, got {value!r}", code="err_range")
    return int(value)


def require_int_at_least(field: str, value: Any, minimum: int) -> int:
    """Require an integer greater than or equal to ``minimum``."""
    if isinstance(value, bool) or value is None:
        raise ValidationError(field, f"must be an integer >= {minimum}, got {value!r}", code="err_range")
    if isinstance(value, float):
        if not value.is_integer():
            raise ValidationError(
                field, f"must be an integer >= {minimum}, got {value:g}",
                code="err_range",
            )
        value = int(value)
    if not isinstance(value, int):
        raise ValidationError(field, f"must be an integer >= {minimum}, got {value!r}", code="err_range")
    if value < minimum:
        raise ValidationError(field, f"must be an integer >= {minimum}, got {value}", code="err_range")
    return value


def require_choice(field: str, value: Any, choices: Iterable[Any]) -> Any:
    """Require ``value`` to be one of ``choices``."""
    options = list(choices)
    if value not in options:
        pretty = ", ".join(repr(option) for option in options)
        raise ValidationError(field, f"must be one of {pretty}, got {value!r}", code="err_choice")
    return value


def require_non_empty_str(field: str, value: Any) -> str:
    """Require a non-empty string (after stripping whitespace)."""
    if not isinstance(value, str) or not value.strip():
        raise ValidationError(field, f"must be a non-empty string, got {value!r}", code="err_required")
    return value.strip()
