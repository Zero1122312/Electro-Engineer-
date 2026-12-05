"""Calculator → Codes Library clause links (Phase 2).

The mapping itself lives in the Knowledge Core seed dataset
(``knowledge_core/seed.json``: each clause lists its ``calculator_ids``),
so the engine, the backend and the Flutter app all cite the same clause
IDs. This module resolves those links for a calculator result. If the
knowledge_core package is unavailable (engine used standalone), results
simply carry no clause refs — calculations are never affected.
"""

from __future__ import annotations

from typing import Any


# Phase 14 CAD calculators share the drawing_export clause links
# (same Drawing Studio surface; the seed dataset links clauses by
# calculator id, so the alias keeps one registration point).
_CALCULATOR_ALIASES = {
    "drawing_snap_point": "drawing_export",
    "drawing_dimension_value": "drawing_export",
    "drawing_close_walls": "drawing_export",
    "drawing_room_walls": "drawing_export",
    "drawing_layer_objects": "drawing_export",
    "drawing_transform": "drawing_export",
    # Phase 15B parametric 3D library shares the Drawing Studio links.
    "model3d_geometry": "drawing_export",
    "model3d_catalog": "drawing_export",
    "model3d_collisions": "drawing_export",
}


def clause_refs_for(calculator: str) -> list[dict[str, Any]]:
    """Return linked clause references for ``calculator`` as plain dicts."""
    calculator = _CALCULATOR_ALIASES.get(calculator, calculator)
    try:
        from knowledge_core import clause_refs_for_calculator, load_dataset
    except Exception:  # pragma: no cover - standalone-engine fallback
        return []
    try:
        return clause_refs_for_calculator(load_dataset(), calculator)
    except Exception:  # pragma: no cover - never break a calculation
        return []
