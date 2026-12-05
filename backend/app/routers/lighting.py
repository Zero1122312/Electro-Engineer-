"""Lighting API (Phase 3): luminaires, space types, lighting calculators.

Seed luminaires (``calculation_engine.SEED_LUMINAIRES``, typical
photometry) are read-only; custom luminaires are persisted via
:class:`~backend.app.store.LuminaireStore` and validated by the engine
(``Luminaire.from_dict``), so validation errors keep the engine's
``{field, message}`` shape. The calculation endpoints accept the same
``{"inputs": {...}}`` envelope as ``/calculations/run``; a
``luminaire_id`` naming a custom luminaire is resolved to its stored
dict before the engine runs, while seed ids pass through unchanged.
"""

from __future__ import annotations

from typing import Any, Optional

from fastapi import APIRouter, HTTPException, Request

from calculation_engine import (
    SEED_LUMINAIRES,
    SPACE_TYPES,
    ValidationError,
    daylight_calculation,
    emergency_lighting_check,
    lighting_isolux,
    lighting_layout,
    lighting_point_grid,
    ugr_calculation,
)

from ..schemas import (
    LightingRequest,
    LuminaireIn,
    LuminaireOut,
    SpaceTypeOut,
)
from ..store import LuminaireConflictError

router = APIRouter(prefix="/lighting", tags=["lighting"])

_SPACE_TYPE_CLAUSE_ID = "en12464-1:illuminance"
_SPACE_TYPE_VERIFICATION = "needs_licensed_verification"


def _store(request: Request):
    return request.app.state.luminaire_store


def _validation_error(exc: ValidationError) -> HTTPException:
    return HTTPException(
        status_code=422,
        detail={"field": exc.field, "message": exc.message, "code": exc.code},
    )


# -- Luminaires -----------------------------------------------------------


@router.get("/luminaires", response_model=list[LuminaireOut])
def list_luminaires(
    request: Request,
    luminaire_type: Optional[str] = None,
    custom: Optional[bool] = None,
) -> list[LuminaireOut]:
    items = [lum.to_dict() for lum in SEED_LUMINAIRES.values()]
    items += _store(request).list()
    if luminaire_type is not None:
        items = [i for i in items if i["luminaire_type"] == luminaire_type]
    if custom is not None:
        items = [i for i in items if i["custom"] is custom]
    return [LuminaireOut(**item) for item in items]


@router.get("/luminaires/{luminaire_id}", response_model=LuminaireOut)
def get_luminaire(luminaire_id: str, request: Request) -> LuminaireOut:
    seed = SEED_LUMINAIRES.get(luminaire_id)
    if seed is not None:
        return LuminaireOut(**seed.to_dict())
    custom_luminaire = _store(request).get(luminaire_id)
    if custom_luminaire is None:
        raise HTTPException(status_code=404, detail="luminaire not found")
    return LuminaireOut(**custom_luminaire)


@router.post("/luminaires", response_model=LuminaireOut, status_code=201)
def create_luminaire(payload: LuminaireIn, request: Request) -> LuminaireOut:
    try:
        created = _store(request).create(payload.model_dump(exclude_unset=True))
    except LuminaireConflictError as exc:
        raise HTTPException(status_code=409, detail=str(exc)) from exc
    except ValidationError as exc:
        raise _validation_error(exc) from exc
    return LuminaireOut(**created)


@router.put("/luminaires/{luminaire_id}", response_model=LuminaireOut)
def update_luminaire(
    luminaire_id: str, payload: LuminaireIn, request: Request
) -> LuminaireOut:
    if luminaire_id in SEED_LUMINAIRES:
        raise HTTPException(
            status_code=403, detail="seed luminaires are read-only"
        )
    try:
        updated = _store(request).update(
            luminaire_id, payload.model_dump(exclude_unset=True)
        )
    except ValidationError as exc:
        raise _validation_error(exc) from exc
    if updated is None:
        raise HTTPException(status_code=404, detail="luminaire not found")
    return LuminaireOut(**updated)


@router.delete("/luminaires/{luminaire_id}", status_code=204)
def delete_luminaire(luminaire_id: str, request: Request) -> None:
    if luminaire_id in SEED_LUMINAIRES:
        raise HTTPException(
            status_code=403, detail="seed luminaires are read-only"
        )
    if not _store(request).delete(luminaire_id):
        raise HTTPException(status_code=404, detail="luminaire not found")


# -- Space types ----------------------------------------------------------


@router.get("/space-types", response_model=list[SpaceTypeOut])
def list_space_types() -> list[SpaceTypeOut]:
    return [
        SpaceTypeOut(
            id=space_id,
            name_en=space["name_en"],
            name_ar=space["name_ar"],
            target_lux=space["target_lux"],
            u0_target=space["u0_target"],
            ugr_limit=space.get("ugr_limit", 19.0),
            clause_id=_SPACE_TYPE_CLAUSE_ID,
            verification_status=_SPACE_TYPE_VERIFICATION,
        )
        for space_id, space in SPACE_TYPES.items()
    ]


# -- Lighting calculators -------------------------------------------------


def _resolve_custom_luminaire(
    request: Request, inputs: dict[str, Any]
) -> dict[str, Any]:
    """Swap a custom ``luminaire_id`` for its stored dict.

    Seed ids (and unknown ids, which the engine rejects) pass through.
    When an inline ``luminaire`` is also present the inputs are left
    untouched so the engine reports the both-given error itself.
    """
    luminaire_id = inputs.get("luminaire_id")
    if not isinstance(luminaire_id, str) or inputs.get("luminaire") is not None:
        return inputs
    custom_luminaire = _store(request).get(luminaire_id)
    if custom_luminaire is None:
        return inputs
    resolved = dict(inputs)
    resolved["luminaire"] = custom_luminaire
    del resolved["luminaire_id"]
    return resolved


def _run(request: Request, payload: LightingRequest, fn) -> dict[str, Any]:
    inputs = _resolve_custom_luminaire(request, dict(payload.inputs))
    try:
        result = fn(**inputs)
    except ValidationError as exc:
        raise _validation_error(exc) from exc
    except TypeError as exc:  # unknown / missing input keys
        raise HTTPException(status_code=422, detail=str(exc)) from exc
    return result.to_dict()


@router.post("/point-grid")
def point_grid(payload: LightingRequest, request: Request) -> dict[str, Any]:
    return _run(request, payload, lighting_point_grid)


@router.post("/layout")
def layout(payload: LightingRequest, request: Request) -> dict[str, Any]:
    return _run(request, payload, lighting_layout)


@router.post("/emergency")
def emergency(payload: LightingRequest, request: Request) -> dict[str, Any]:
    return _run(request, payload, emergency_lighting_check)


@router.post("/ugr")
def ugr(payload: LightingRequest, request: Request) -> dict[str, Any]:
    """UGR glare rating (CIE 117) for a luminaire layout."""
    return _run(request, payload, ugr_calculation)


@router.post("/daylight")
def daylight(payload: LightingRequest, request: Request) -> dict[str, Any]:
    """Daylight factor (BRE) + simplified LENI estimate."""
    try:
        result = daylight_calculation(**payload.inputs)
    except ValidationError as exc:
        raise _validation_error(exc) from exc
    except TypeError as exc:
        raise HTTPException(status_code=422, detail=str(exc)) from exc
    return result.to_dict()


@router.post("/isolux")
def isolux(payload: LightingRequest, request: Request) -> dict[str, Any]:
    """Marching-squares isolux contours for a lux grid."""
    try:
        result = lighting_isolux(**payload.inputs)
    except ValidationError as exc:
        raise _validation_error(exc) from exc
    except TypeError as exc:
        raise HTTPException(status_code=422, detail=str(exc)) from exc
    return result.to_dict()
