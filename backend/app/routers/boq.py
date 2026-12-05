"""BOQ & reports API (Phase 8): quantity takeoff, BOQ pricing,
cable schedules, report-pack manifests and CSV/XLSX exports.

All endpoints delegate to the shared Python engine
(``calculation_engine.boq``) so API numbers match the mobile mirror.
Request bodies are permissive dicts; the engine is the validation
authority and its ``{field, message}`` errors surface as HTTP 422.
"""

from __future__ import annotations

from typing import Any

from fastapi import APIRouter, HTTPException
from fastapi.responses import PlainTextResponse, Response

from calculation_engine import (
    SEED_RATES,
    ValidationError,
    boq_to_csv,
    boq_to_xlsx_bytes,
    cable_schedule,
    price_boq,
    quantity_takeoff,
    report_pack,
    report_pack_text,
)

from ..schemas import BoqRequest

router = APIRouter(prefix="/boq", tags=["boq"])


def _run(fn, inputs: dict[str, Any]) -> dict[str, Any]:
    try:
        result = fn(**inputs)
    except ValidationError as exc:
        raise HTTPException(
            status_code=422,
            detail={"field": exc.field, "message": exc.message, "code": exc.code},
        ) from exc
    except TypeError as exc:  # unknown / missing input keys
        raise HTTPException(status_code=422, detail=str(exc)) from exc
    return result.to_dict()


@router.get("/rates")
def boq_rates() -> dict[str, Any]:
    """Seed Egyptian rate library (budget estimates, editable)."""
    return {"rates": list(SEED_RATES.values()), "currency": "EGP"}


@router.post("/takeoff")
def boq_takeoff(payload: BoqRequest) -> dict[str, Any]:
    """Quantity takeoff from saved calculation results."""
    return _run(quantity_takeoff, payload.inputs)


@router.post("/price")
def boq_price(payload: BoqRequest) -> dict[str, Any]:
    """Price BOQ items with seed/user rates, contingency and VAT."""
    return _run(price_boq, payload.inputs)


@router.post("/cable-schedule")
def boq_cable_schedule(payload: BoqRequest) -> dict[str, Any]:
    """Cable schedule (from/to/type/size/length) from panel results."""
    return _run(cable_schedule, payload.inputs)


@router.post("/report-pack")
def boq_report_pack(payload: BoqRequest) -> dict[str, Any]:
    """Combined project report-pack manifest (cover, TOC, sections)."""
    result = _run(report_pack, payload.inputs)
    result["values"]["pack_text"] = report_pack_text(result["values"])
    return result


@router.post("/export/csv", response_class=PlainTextResponse)
def boq_export_csv(payload: BoqRequest) -> PlainTextResponse:
    """Price then export the BOQ as CSV."""
    priced = _run(price_boq, payload.inputs)
    return PlainTextResponse(
        boq_to_csv(priced["values"]),
        media_type="text/csv",
        headers={"Content-Disposition": 'attachment; filename="boq.csv"'},
    )


@router.post("/export/xlsx")
def boq_export_xlsx(payload: BoqRequest) -> Response:
    """Price then export the BOQ as an .xlsx workbook."""
    priced = _run(price_boq, payload.inputs)
    return Response(
        boq_to_xlsx_bytes(priced["values"]),
        media_type=(
            "application/vnd.openxmlformats-officedocument"
            ".spreadsheetml.sheet"
        ),
        headers={"Content-Disposition": 'attachment; filename="boq.xlsx"'},
    )
