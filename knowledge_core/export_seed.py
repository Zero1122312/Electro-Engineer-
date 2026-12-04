"""Export the codes seed to the Flutter app asset (single source of truth).

Run:  python -m knowledge_core.export_seed
Copies knowledge_core/seed.json to mobile/assets/data/codes_seed.json.
"""

from __future__ import annotations

import shutil
from pathlib import Path

from .seed import SEED_PATH

TARGET = (
    Path(__file__).resolve().parent.parent
    / "mobile"
    / "assets"
    / "data"
    / "codes_seed.json"
)


def main() -> None:
    TARGET.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(SEED_PATH, TARGET)
    print(f"Exported {SEED_PATH} -> {TARGET}")


if __name__ == "__main__":
    main()
