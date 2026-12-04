"""Electro Engineer — engineering calculation engine (Phase 1).

Pure-Python calculators for cable sizing, voltage drop, load schedules and
lumen-method lighting design. Every calculator returns a
:class:`CalculationResult` carrying its inputs, worked steps, assumptions,
warnings and references, and raises :class:`ValidationError` for invalid
inputs. The engine is independent of any UI or backend so the same numbers
can be reproduced by the Dart mirror (see ``reference_vectors.json``).
"""

from .cables import size_cable
from .lighting import lumen_method
from .loads import load_schedule
from .result import ENGINE_VERSION, CalculationResult
from .validation import ValidationError
from .voltage_drop import voltage_drop

__all__ = [
    "ENGINE_VERSION",
    "CalculationResult",
    "ValidationError",
    "size_cable",
    "voltage_drop",
    "load_schedule",
    "lumen_method",
]
