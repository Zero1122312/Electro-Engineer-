"""Photometry API (Phase 13): IES/LDT import + validation.

``POST /photometry/import`` parses a manufacturer photometric file
(IES LM-63 or EULUMDAT) with the shared engine and returns the
library luminaire plus integration checks. With ``save: true`` the
luminaire is persisted through the same LuminaireStore the lighting
API uses, so imported products appear in ``GET /lighting/luminaires``
and resolve in the lighting calculators.
"""

from __future__ import annotations

from typing import Any

from fastapi import APIRouter, HTTPException, Request
from pydantic import BaseModel, Field

from calculation_engine import ValidationError, import_photometry

from ..store import LuminaireConflictError

router = APIRouter(prefix="/photometry", tags=["photometry"])


class PhotometryImportIn(BaseModel):
    text: str = Field(min_length=1)
    filename: str = ""
    luminaire_id: str | None = None
    watts_override: float | None = None
    save: bool = False


@router.post("/import")
def photometry_import(payload: PhotometryImportIn, request: Request) -> dict[str, Any]:
    try:
        result = import_photometry(
            text=payload.text,
            filename=payload.filename,
            luminaire_id=payload.luminaire_id,
            watts_override=payload.watts_override,
        )
    except ValidationError as exc:
        raise HTTPException(
            status_code=422,
            detail={"field": exc.field, "message": exc.message, "code": exc.code},
        ) from exc
    out = result.to_dict()
    if payload.save:
        store = request.app.state.luminaire_store
        try:
            saved = store.create(result.values["luminaire"])
        except LuminaireConflictError as exc:
            raise HTTPException(status_code=409, detail=str(exc)) from exc
        except ValidationError as exc:
            raise HTTPException(
                status_code=422,
                detail={"field": exc.field, "message": exc.message, "code": exc.code},
            ) from exc
        out["saved_luminaire"] = saved
    return out
