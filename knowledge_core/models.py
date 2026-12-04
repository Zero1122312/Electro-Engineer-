"""Data models for the Electro Engineer Codes Library (Phase 2).

The Codes Library stores *metadata* about standards and their clauses:
bibliographic facts (publisher, edition, status), structural references
(section / clause / page where known), topic tags, and short summaries
written originally for this project. It never stores reproduced text or
tables from the standards themselves; licensed full text is a future,
license-gated addition (see docs/DEVELOPMENT_ROADMAP.md §4.1).

Every record carries an explicit ``verification_status`` so the UI can
distinguish bibliographic facts confirmed from public catalogues from
details that still need checking against a licensed copy.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from enum import Enum
from typing import Any


class StandardStatus(str, Enum):
    """Lifecycle status of a standard edition."""

    CURRENT = "current"
    SUPERSEDED = "superseded"
    WITHDRAWN = "withdrawn"
    UNDER_REVIEW = "under_review"


class VerificationStatus(str, Enum):
    """How far a record has been verified.

    ``BIBLIOGRAPHIC`` — title / publisher / edition facts taken from public
    publisher catalogues. ``NEEDS_LICENSED_VERIFICATION`` — structural or
    clause-level detail that must be checked against a licensed copy of the
    standard before it is relied on professionally.
    """

    BIBLIOGRAPHIC = "bibliographic"
    NEEDS_LICENSED_VERIFICATION = "needs_licensed_verification"


class RequirementKind(str, Enum):
    """Nature of a clause's requirement (Blueprint §4.1 governing rule)."""

    MANDATORY_CODE = "mandatory_code"
    REFERENCED_STANDARD = "referenced_standard"
    RECOMMENDATION = "recommendation"


@dataclass(frozen=True)
class Standard:
    """A standard (one edition) known to the Codes Library."""

    id: str
    code: str  # e.g. "IEC 60364-5-52"
    name_en: str
    name_ar: str
    country: str  # "EG" | "SA" | "INT"
    publisher_en: str
    publisher_ar: str
    edition: str
    status: StandardStatus = StandardStatus.CURRENT
    verification_status: VerificationStatus = (
        VerificationStatus.NEEDS_LICENSED_VERIFICATION
    )
    topics: tuple[str, ...] = ()
    keywords_en: tuple[str, ...] = ()
    keywords_ar: tuple[str, ...] = ()
    note_en: str = ""
    note_ar: str = ""

    def to_dict(self) -> dict[str, Any]:
        return {
            "id": self.id,
            "code": self.code,
            "name_en": self.name_en,
            "name_ar": self.name_ar,
            "country": self.country,
            "publisher_en": self.publisher_en,
            "publisher_ar": self.publisher_ar,
            "edition": self.edition,
            "status": self.status.value,
            "verification_status": self.verification_status.value,
            "topics": list(self.topics),
            "keywords_en": list(self.keywords_en),
            "keywords_ar": list(self.keywords_ar),
            "note_en": self.note_en,
            "note_ar": self.note_ar,
        }

    @classmethod
    def from_dict(cls, data: dict[str, Any]) -> "Standard":
        return cls(
            id=data["id"],
            code=data["code"],
            name_en=data["name_en"],
            name_ar=data["name_ar"],
            country=data["country"],
            publisher_en=data["publisher_en"],
            publisher_ar=data["publisher_ar"],
            edition=data["edition"],
            status=StandardStatus(data.get("status", "current")),
            verification_status=VerificationStatus(
                data.get("verification_status", "needs_licensed_verification")
            ),
            topics=tuple(data.get("topics", ())),
            keywords_en=tuple(data.get("keywords_en", ())),
            keywords_ar=tuple(data.get("keywords_ar", ())),
            note_en=data.get("note_en", ""),
            note_ar=data.get("note_ar", ""),
        )


@dataclass(frozen=True)
class Clause:
    """One clause/section reference inside a standard.

    ``summary_en`` / ``summary_ar`` are short, originally-written topic
    summaries for navigation and learning — never reproduced code text.
    """

    id: str  # e.g. "iec60364-5-52:523"
    standard_id: str
    ref_label: str  # e.g. "IEC 60364-5-52 §523"
    section: str  # e.g. "523"
    title_en: str
    title_ar: str
    topic: str  # e.g. "cables"
    summary_en: str
    summary_ar: str
    applicability_en: str = ""
    applicability_ar: str = ""
    requirement_kind: RequirementKind = RequirementKind.REFERENCED_STANDARD
    verification_status: VerificationStatus = (
        VerificationStatus.NEEDS_LICENSED_VERIFICATION
    )
    keywords_en: tuple[str, ...] = ()
    keywords_ar: tuple[str, ...] = ()
    calculator_ids: tuple[str, ...] = ()

    def to_dict(self) -> dict[str, Any]:
        return {
            "id": self.id,
            "standard_id": self.standard_id,
            "ref_label": self.ref_label,
            "section": self.section,
            "title_en": self.title_en,
            "title_ar": self.title_ar,
            "topic": self.topic,
            "summary_en": self.summary_en,
            "summary_ar": self.summary_ar,
            "applicability_en": self.applicability_en,
            "applicability_ar": self.applicability_ar,
            "requirement_kind": self.requirement_kind.value,
            "verification_status": self.verification_status.value,
            "keywords_en": list(self.keywords_en),
            "keywords_ar": list(self.keywords_ar),
            "calculator_ids": list(self.calculator_ids),
        }

    @classmethod
    def from_dict(cls, data: dict[str, Any]) -> "Clause":
        return cls(
            id=data["id"],
            standard_id=data["standard_id"],
            ref_label=data["ref_label"],
            section=data["section"],
            title_en=data["title_en"],
            title_ar=data["title_ar"],
            topic=data["topic"],
            summary_en=data["summary_en"],
            summary_ar=data["summary_ar"],
            applicability_en=data.get("applicability_en", ""),
            applicability_ar=data.get("applicability_ar", ""),
            requirement_kind=RequirementKind(
                data.get("requirement_kind", "referenced_standard")
            ),
            verification_status=VerificationStatus(
                data.get("verification_status", "needs_licensed_verification")
            ),
            keywords_en=tuple(data.get("keywords_en", ())),
            keywords_ar=tuple(data.get("keywords_ar", ())),
            calculator_ids=tuple(data.get("calculator_ids", ())),
        )


@dataclass(frozen=True)
class ClauseRef:
    """A lightweight reference from a calculation result to a clause."""

    clause_id: str
    standard_id: str
    ref_label: str
    topic: str

    def to_dict(self) -> dict[str, Any]:
        return {
            "clause_id": self.clause_id,
            "standard_id": self.standard_id,
            "ref_label": self.ref_label,
            "topic": self.topic,
        }


@dataclass
class CodesDataset:
    """The full seed dataset: standards + clauses with lookup helpers."""

    standards: list[Standard] = field(default_factory=list)
    clauses: list[Clause] = field(default_factory=list)

    def standard_by_id(self, standard_id: str) -> Standard | None:
        for standard in self.standards:
            if standard.id == standard_id:
                return standard
        return None

    def clause_by_id(self, clause_id: str) -> Clause | None:
        for clause in self.clauses:
            if clause.id == clause_id:
                return clause
        return None

    def clauses_for_standard(self, standard_id: str) -> list[Clause]:
        return [c for c in self.clauses if c.standard_id == standard_id]

    def clauses_for_calculator(self, calculator_id: str) -> list[Clause]:
        return [c for c in self.clauses if calculator_id in c.calculator_ids]

    def clause_ref(self, clause: Clause) -> ClauseRef:
        return ClauseRef(
            clause_id=clause.id,
            standard_id=clause.standard_id,
            ref_label=clause.ref_label,
            topic=clause.topic,
        )
