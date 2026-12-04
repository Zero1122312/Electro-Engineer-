"""Keyword search over the Codes Library (AR/EN, filters, ranking).

Scoring is deliberately simple and identical in the Dart mirror
(``mobile/lib/core/codes/codes_search.dart``):

- exact normalised phrase in a title/code: +100
- query token in a title/code: +10 per token
- query token in keywords: +6 per token
- query token in a summary/note: +2 per token

Results with score 0 are dropped. Ties break by (standard code, clause
section) so ordering is deterministic across Python and Dart.
"""

from __future__ import annotations

from dataclasses import dataclass

from .models import Clause, CodesDataset, Standard, VerificationStatus
from .textnorm import normalize_text, tokenize


@dataclass(frozen=True)
class SearchHit:
    kind: str  # "clause" | "standard"
    score: int
    clause: Clause | None = None
    standard: Standard | None = None

    @property
    def id(self) -> str:
        return (self.clause or self.standard).id  # type: ignore[union-attr]


@dataclass(frozen=True)
class SearchFilters:
    country: str | None = None  # "EG" | "SA" | "INT"
    topic: str | None = None
    status: str | None = None
    verification_status: str | None = None
    standard_id: str | None = None
    calculator_id: str | None = None


def _score(query_norm: str, tokens: list[str], title: str, keywords: str, body: str) -> int:
    title_n = normalize_text(title)
    keywords_n = normalize_text(keywords)
    body_n = normalize_text(body)
    score = 0
    if query_norm and query_norm in title_n:
        score += 100
    for token in tokens:
        if token in title_n:
            score += 10
        if token in keywords_n:
            score += 6
        if token in body_n:
            score += 2
    return score


def search(
    dataset: CodesDataset,
    query: str = "",
    filters: SearchFilters | None = None,
    limit: int = 50,
) -> list[SearchHit]:
    """Search clauses and standards; empty query lists everything filtered."""
    filters = filters or SearchFilters()
    query_norm = normalize_text(query).strip()
    tokens = tokenize(query)

    hits: list[SearchHit] = []

    for clause in dataset.clauses:
        standard = dataset.standard_by_id(clause.standard_id)
        if filters.standard_id and clause.standard_id != filters.standard_id:
            continue
        if filters.topic and clause.topic != filters.topic:
            continue
        if filters.calculator_id and filters.calculator_id not in clause.calculator_ids:
            continue
        if (
            filters.verification_status
            and clause.verification_status.value != filters.verification_status
        ):
            continue
        if standard is not None:
            if filters.country and standard.country != filters.country:
                continue
            if filters.status and standard.status.value != filters.status:
                continue
        if not tokens:
            hits.append(SearchHit("clause", 1, clause=clause, standard=standard))
            continue
        title = " ".join(
            [clause.ref_label, clause.title_en, clause.title_ar, clause.section]
        )
        keywords = " ".join([*clause.keywords_en, *clause.keywords_ar, clause.topic])
        body = " ".join(
            [
                clause.summary_en,
                clause.summary_ar,
                clause.applicability_en,
                clause.applicability_ar,
            ]
        )
        score = _score(query_norm, tokens, title, keywords, body)
        if score > 0:
            hits.append(SearchHit("clause", score, clause=clause, standard=standard))

    for standard in dataset.standards:
        if filters.standard_id and standard.id != filters.standard_id:
            continue
        if filters.country and standard.country != filters.country:
            continue
        if filters.status and standard.status.value != filters.status:
            continue
        if filters.topic and filters.topic not in standard.topics:
            continue
        if filters.calculator_id:
            continue  # calculator filter targets clauses only
        if (
            filters.verification_status
            and standard.verification_status.value != filters.verification_status
        ):
            continue
        if not tokens:
            hits.append(SearchHit("standard", 1, standard=standard))
            continue
        title = " ".join([standard.code, standard.name_en, standard.name_ar])
        keywords = " ".join(
            [*standard.keywords_en, *standard.keywords_ar, *standard.topics]
        )
        body = " ".join([standard.note_en, standard.note_ar])
        score = _score(query_norm, tokens, title, keywords, body)
        if score > 0:
            hits.append(SearchHit("standard", score, standard=standard))

    def sort_key(hit: SearchHit) -> tuple[int, str, str]:
        code = hit.standard.code if hit.standard else ""
        section = hit.clause.section if hit.clause else ""
        return (-hit.score, code, section)

    hits.sort(key=sort_key)
    return hits[:limit]


def clause_refs_for_calculator(
    dataset: CodesDataset, calculator_id: str
) -> list[dict]:
    """Linked clause references for a calculator, as plain dicts."""
    return [
        dataset.clause_ref(clause).to_dict()
        for clause in dataset.clauses_for_calculator(calculator_id)
    ]
