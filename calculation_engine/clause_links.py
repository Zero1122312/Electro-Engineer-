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


def clause_refs_for(calculator: str) -> list[dict[str, Any]]:
    """Return linked clause references for ``calculator`` as plain dicts."""
    try:
        from knowledge_core import clause_refs_for_calculator, load_dataset
    except Exception:  # pragma: no cover - standalone-engine fallback
        return []
    try:
        return clause_refs_for_calculator(load_dataset(), calculator)
    except Exception:  # pragma: no cover - never break a calculation
        return []
