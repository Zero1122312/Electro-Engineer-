"""Check (and optionally fix) codes-seed parity (Phase 15A).

The Flutter app ships a copy of the Codes Library seed at
``mobile/assets/data/codes_seed.json``. The single source of truth
is ``knowledge_core/seed.json``; the asset is generated from it by
``knowledge_core/export_seed.py`` and must stay byte-identical.

Usage (from the repo root):

    python tools/check_seed_parity.py           # check only
    python tools/check_seed_parity.py --fix     # regenerate asset

Exit code 0 means the asset matches the source byte for byte;
exit code 1 means drift (or a missing file) — run with ``--fix``
(or ``python -m knowledge_core.export_seed``) and commit the result.
CI runs this check before the Python test suite.
"""

from __future__ import annotations

import hashlib
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "knowledge_core" / "seed.json"
TARGET = ROOT / "mobile" / "assets" / "data" / "codes_seed.json"


def _sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main(argv: list[str]) -> int:
    fix = "--fix" in argv
    if not SOURCE.is_file():
        print(f"FAIL: source seed missing: {SOURCE}")
        return 1
    if fix:
        TARGET.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(SOURCE, TARGET)
        print(f"Regenerated {TARGET} from {SOURCE}")
    if not TARGET.is_file():
        print(f"FAIL: app asset missing: {TARGET}")
        print("Fix: python tools/check_seed_parity.py --fix")
        return 1
    src_hash = _sha256(SOURCE)
    dst_hash = _sha256(TARGET)
    if src_hash != dst_hash:
        print("FAIL: seed drift detected")
        print(f"  source {SOURCE.relative_to(ROOT)}  sha256={src_hash}")
        print(f"  asset  {TARGET.relative_to(ROOT)}  sha256={dst_hash}")
        print("Fix: python tools/check_seed_parity.py --fix")
        return 1
    size = TARGET.stat().st_size
    print(f"OK: seed parity holds ({size} bytes, sha256={src_hash})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
