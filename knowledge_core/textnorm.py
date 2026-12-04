"""Arabic/English text normalisation shared by codes search.

Arabic matching is forgiving: diacritics (tashkeel) and tatweel are
removed, alef variants are unified, and ة/ى/ؤ/ئ are folded to their
common typed equivalents, so a query typed either way finds the entry.
The Dart mirror (``mobile/lib/core/codes/codes_search.dart``) implements
exactly the same rules.
"""

from __future__ import annotations

import re

# Arabic diacritics (fathatan..sukun), superscript alef, tatweel.
_DIACRITICS = re.compile(r"[ً-ٰٟـ]")

_FOLD = {
    "آ": "ا",  # آ -> ا
    "أ": "ا",  # أ -> ا
    "إ": "ا",  # إ -> ا
    "ى": "ي",  # ى -> ي
    "ة": "ه",  # ة -> ه
    "ؤ": "و",  # ؤ -> و
    "ئ": "ي",  # ئ -> ي
}

_TOKEN_SPLIT = re.compile(r"[^\w؀-ۿ]+", re.UNICODE)


def normalize_text(text: str) -> str:
    """Return the search-normalised form of ``text``."""
    cleaned = _DIACRITICS.sub("", text or "")
    for source, target in _FOLD.items():
        cleaned = cleaned.replace(source, target)
    return cleaned.lower()


def tokenize(text: str) -> list[str]:
    """Split text into normalised search tokens (order preserved)."""
    return [t for t in _TOKEN_SPLIT.split(normalize_text(text)) if t]
