"""Pydantic schemas for the Electro Engineer backend API (Phase 2)."""

from __future__ import annotations

from typing import Any, Optional

from pydantic import BaseModel, Field


class StandardOut(BaseModel):
    id: str
    code: str
    name_en: str
    name_ar: str
    country: str
    publisher_en: str
    publisher_ar: str
    edition: str
    status: str
    verification_status: str
    topics: list[str]
    note_en: str = ""
    note_ar: str = ""


class ClauseOut(BaseModel):
    id: str
    standard_id: str
    ref_label: str
    section: str
    title_en: str
    title_ar: str
    topic: str
    summary_en: str
    summary_ar: str
    applicability_en: str = ""
    applicability_ar: str = ""
    requirement_kind: str
    verification_status: str
    calculator_ids: list[str]


class SearchHitOut(BaseModel):
    kind: str
    score: int
    standard: Optional[StandardOut] = None
    clause: Optional[ClauseOut] = None


class ProjectIn(BaseModel):
    name: str = Field(min_length=1, max_length=200)
    client: str = ""
    site: str = ""
    jurisdiction: str = Field(default="EG", pattern="^(EG|SA|INT)$")
    standard_edition_id: str = ""


class ProjectOut(ProjectIn):
    id: str
    created_at: str
    updated_at: str
    calculation_count: int = 0


class ProjectCalculationIn(BaseModel):
    title: str = Field(min_length=1, max_length=200)
    result: dict[str, Any]


class ProjectCalculationOut(BaseModel):
    id: str
    project_id: str
    title: str
    result: dict[str, Any]
    created_at: str


class CalculationRequest(BaseModel):
    calculator: str = Field(
        pattern="^(size_cable|voltage_drop|load_schedule|lumen_method)$"
    )
    inputs: dict[str, Any]
