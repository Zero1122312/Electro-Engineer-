"""Standards read API: list, search, clause detail (Phase 2)."""

from __future__ import annotations

from fastapi import APIRouter, HTTPException, Query

from knowledge_core import SearchFilters, load_dataset, search

from ..schemas import ClauseOut, SearchHitOut, StandardOut

router = APIRouter(prefix="/standards", tags=["standards"])


def _standard_out(standard) -> StandardOut:
    data = standard.to_dict()
    data.pop("keywords_en", None)
    data.pop("keywords_ar", None)
    return StandardOut(**data)


def _clause_out(clause) -> ClauseOut:
    data = clause.to_dict()
    data.pop("keywords_en", None)
    data.pop("keywords_ar", None)
    return ClauseOut(**data)


@router.get("", response_model=list[StandardOut])
def list_standards(
    country: str | None = Query(default=None, pattern="^(EG|SA|INT)$"),
    topic: str | None = None,
) -> list[StandardOut]:
    dataset = load_dataset()
    out = []
    for standard in dataset.standards:
        if country and standard.country != country:
            continue
        if topic and topic not in standard.topics:
            continue
        out.append(_standard_out(standard))
    return out


@router.get("/search", response_model=list[SearchHitOut])
def search_standards(
    q: str = "",
    country: str | None = Query(default=None, pattern="^(EG|SA|INT)$"),
    topic: str | None = None,
    status: str | None = None,
    verification_status: str | None = None,
    calculator_id: str | None = None,
    limit: int = Query(default=50, ge=1, le=200),
) -> list[SearchHitOut]:
    dataset = load_dataset()
    hits = search(
        dataset,
        q,
        SearchFilters(
            country=country,
            topic=topic,
            status=status,
            verification_status=verification_status,
            calculator_id=calculator_id,
        ),
        limit=limit,
    )
    return [
        SearchHitOut(
            kind=hit.kind,
            score=hit.score,
            standard=_standard_out(hit.standard) if hit.standard else None,
            clause=_clause_out(hit.clause) if hit.clause else None,
        )
        for hit in hits
    ]


@router.get("/{standard_id}", response_model=StandardOut)
def get_standard(standard_id: str) -> StandardOut:
    standard = load_dataset().standard_by_id(standard_id)
    if standard is None:
        raise HTTPException(status_code=404, detail="standard not found")
    return _standard_out(standard)


@router.get("/{standard_id}/clauses", response_model=list[ClauseOut])
def list_clauses(standard_id: str) -> list[ClauseOut]:
    dataset = load_dataset()
    if dataset.standard_by_id(standard_id) is None:
        raise HTTPException(status_code=404, detail="standard not found")
    return [_clause_out(c) for c in dataset.clauses_for_standard(standard_id)]


@router.get("/clauses/{clause_id}", response_model=ClauseOut)
def get_clause(clause_id: str) -> ClauseOut:
    clause = load_dataset().clause_by_id(clause_id)
    if clause is None:
        raise HTTPException(status_code=404, detail="clause not found")
    return _clause_out(clause)
