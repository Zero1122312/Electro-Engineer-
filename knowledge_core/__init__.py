"""Electro Engineer — Knowledge Core (Phase 2).

Codes Library foundation: standards/editions/clauses metadata model,
AR/EN keyword search with filters, and calculator↔clause linking.
Metadata and originally-written summaries only — no reproduced code
text or tables (see models.py for the licensing rule).
"""

from .models import (
    Clause,
    ClauseRef,
    CodesDataset,
    RequirementKind,
    Standard,
    StandardStatus,
    VerificationStatus,
)
from .search import SearchFilters, SearchHit, clause_refs_for_calculator, search
from .seed import dataset_version, load_dataset

__all__ = [
    "Clause",
    "ClauseRef",
    "CodesDataset",
    "RequirementKind",
    "SearchFilters",
    "SearchHit",
    "Standard",
    "StandardStatus",
    "VerificationStatus",
    "clause_refs_for_calculator",
    "dataset_version",
    "load_dataset",
    "search",
]
