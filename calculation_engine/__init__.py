"""Electro Engineer — engineering calculation engine.

Pure-Python calculators for cable sizing, voltage drop, load schedules,
lumen-method lighting design, and (Phase 3) point-by-point lighting
grids, layout assistance and emergency-lighting checks backed by a
luminaire photometry database. Every calculator returns a
:class:`CalculationResult` carrying its inputs, worked steps, assumptions,
warnings and references, and raises :class:`ValidationError` for invalid
inputs. The engine is independent of any UI or backend so the same numbers
can be reproduced by the Dart mirror (see ``reference_vectors.json``).
"""

from .cables import size_cable
from .lighting import lumen_method
from .lighting_design import (
    SPACE_TYPES,
    emergency_lighting_check,
    lighting_layout,
    lighting_point_grid,
    photometric_uf,
    point_illuminance_direct,
)
from .loads import load_schedule
from .panels import design_panel, fault_level, required_disconnection_time_s
from .power import (
    earthing_resistance,
    generate_sld,
    pf_correction,
    select_incoming_device,
    size_generator,
    size_transformer,
    size_ups,
)
from .luminaires import (
    SEED_LUMINAIRES,
    Luminaire,
    get_seed_luminaire,
    resolve_luminaire,
)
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
    "fault_level",
    "design_panel",
    "required_disconnection_time_s",
    "size_transformer",
    "size_generator",
    "size_ups",
    "pf_correction",
    "earthing_resistance",
    "generate_sld",
    "select_incoming_device",
    "lumen_method",
    "lighting_point_grid",
    "lighting_layout",
    "emergency_lighting_check",
    "photometric_uf",
    "point_illuminance_direct",
    "SPACE_TYPES",
    "Luminaire",
    "SEED_LUMINAIRES",
    "get_seed_luminaire",
    "resolve_luminaire",
]
