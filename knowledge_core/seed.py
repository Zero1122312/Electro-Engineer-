"""Seed dataset loading for the Codes Library.

The single source of truth is ``seed.json`` next to this module; the same
file is exported to the Flutter app as an asset
(``mobile/assets/data/codes_seed.json``) by ``export_seed.py`` so the
Python and Dart sides can never drift apart silently.
"""

from __future__ import annotations

import json
from pathlib import Path

from .models import Clause, CodesDataset, Standard

SEED_PATH = Path(__file__).with_name("seed.json")

_DATASET: CodesDataset | None = None


def load_dataset(path: Path | None = None) -> CodesDataset:
    """Load (and cache) the codes seed dataset."""
    global _DATASET
    if path is None and _DATASET is not None:
        return _DATASET
    raw = json.loads((path or SEED_PATH).read_text(encoding="utf-8"))
    dataset = CodesDataset(
        standards=[Standard.from_dict(s) for s in raw.get("standards", [])],
        clauses=[Clause.from_dict(c) for c in raw.get("clauses", [])],
    )
    if path is None:
        _DATASET = dataset
    return dataset


def dataset_version(path: Path | None = None) -> str:
    raw = json.loads((path or SEED_PATH).read_text(encoding="utf-8"))
    return str(raw.get("dataset_version", ""))
