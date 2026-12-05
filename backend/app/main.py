"""Electro Engineer backend (Phase 3).

Run from the repository root:

    uvicorn backend.app.main:app --reload --port 8000

OpenAPI docs are served at /docs. Storage is SQLite (stdlib); set
ELECTRO_ENGINEER_DB to a file path for persistence across restarts.
"""

from __future__ import annotations

import json
import logging
import os
import sys
import time
import uuid
from pathlib import Path

# Make the repo root importable (calculation_engine, knowledge_core).
sys.path.insert(0, str(Path(__file__).resolve().parents[2]))

from fastapi import FastAPI, Request  # noqa: E402
from fastapi.responses import JSONResponse  # noqa: E402

from calculation_engine import ENGINE_VERSION  # noqa: E402
from knowledge_core import dataset_version  # noqa: E402


class _JsonLogFormatter(logging.Formatter):
    """Structured (JSON-lines) log records for launch observability.

    Every record carries ts/level/logger/msg plus request_id when
    present. Set ELECTRO_LOG_FORMAT=text for human-readable logs.
    """

    def format(self, record: logging.LogRecord) -> str:
        payload = {
            "ts": self.formatTime(record, "%Y-%m-%dT%H:%M:%S%z"),
            "level": record.levelname,
            "logger": record.name,
            "msg": record.getMessage(),
        }
        request_id = getattr(record, "request_id", None)
        if request_id:
            payload["request_id"] = request_id
        if record.exc_info:
            payload["exc"] = self.formatException(record.exc_info)
        return json.dumps(payload, ensure_ascii=False)


def _configure_logging() -> logging.Logger:
    logger = logging.getLogger("electro_engineer")
    if not logger.handlers:
        handler = logging.StreamHandler()
        if os.environ.get("ELECTRO_LOG_FORMAT", "json") == "text":
            handler.setFormatter(logging.Formatter(
                "%(asctime)s %(levelname)s %(name)s %(message)s"))
        else:
            handler.setFormatter(_JsonLogFormatter())
        logger.addHandler(handler)
        logger.setLevel(os.environ.get("ELECTRO_LOG_LEVEL", "INFO"))
        logger.propagate = False
    return logger


log = _configure_logging()

from .routers import (  # noqa: E402
    ai,
    boq,
    calculations,
    drawing,
    elv,
    fire,
    lighting,
    panels,
    photometry,
    power,
    projects,
    standards,
    testing,
)
from .store import LuminaireStore, ProjectStore  # noqa: E402

app = FastAPI(
    title="Electro Engineer API",
    version="0.15.0",
    description=(
        "Knowledge Core backend: standards library (metadata + original "
        "summaries), projects, the shared calculation engine, the "
        "Phase 3 lighting API (luminaires, space types, point-by-point "
        "grids, layout assistant, emergency-lighting checks) and the "
        "Phase 4 panel API (fault level, panel schedules, protection "
        "checks, busbar and enclosure guidance) and the Phase 5 power "
        "API (transformer/generator/UPS sizing, PF correction, earthing, "
        "SLD generation) and the Phase 6 fire & ELV API (detector "
        "layout, loop/battery/sounder design, CCTV/access-control "
        "budgets, structured-cabling PoE checks) and the Phase 7 "
        "site & testing API (insulation, loop impedance, RCD, earth "
        "electrode and continuity evaluators, test sessions and "
        "commissioning checklists) and the Phase 8 BOQ & reports API "
        "(quantity takeoff, priced bills of quantities, cable "
        "schedules, report-pack manifests, CSV/XLSX exports) and the "
        "Phase 9 Drawing Studio API (floor-plan auto-layout, Manhattan "
        "cable routing, plan validation, SVG/DXF exports) and the "
        "Phase 10 AI Engineer API (rule-based brief parser, design "
        "pipeline, Codes Library and project Q&A, number-guarded "
        "optional LLM chat) and the Phase 11 Project Manager API "
        "(tasks, milestones, site progress, document register, "
        "multi-project dashboard, progress reports) and the Phase 12 "
        "launch API (licensed-table verification gate status, "
        "structured JSON logging with request ids) and the Phase 14 "
        "Drawing Studio Pro CAD API (snap, dimensions, wall closure, "
        "room walls, layer objects, transforms, CAD DXF round-trip)."
    ),
)


@app.middleware("http")
async def request_context(request: Request, call_next):
    """Attach a request id, log one structured line per request."""
    request_id = request.headers.get("x-request-id") or uuid.uuid4().hex[:16]
    request.state.request_id = request_id
    started = time.perf_counter()
    try:
        response = await call_next(request)
    except Exception:
        log.exception("request failed", extra={"request_id": request_id})
        raise
    elapsed_ms = (time.perf_counter() - started) * 1000
    response.headers["x-request-id"] = request_id
    log.info(
        "%s %s -> %s in %.1f ms",
        request.method, request.url.path, response.status_code, elapsed_ms,
        extra={"request_id": request_id},
    )
    return response


@app.exception_handler(Exception)
async def unhandled_error(request: Request, exc: Exception) -> JSONResponse:
    request_id = getattr(request.state, "request_id", "")
    log.exception("unhandled error", extra={"request_id": request_id})
    return JSONResponse(
        status_code=500,
        content={
            "detail": "internal error",
            "request_id": request_id,
        },
    )

_db_path = os.environ.get("ELECTRO_ENGINEER_DB", ":memory:")
app.state.store = ProjectStore(_db_path)
app.state.luminaire_store = LuminaireStore(_db_path)

app.include_router(standards.router)
app.include_router(projects.router)
app.include_router(calculations.router)
app.include_router(lighting.router)
app.include_router(photometry.router)
app.include_router(panels.router)
app.include_router(power.router)
app.include_router(fire.router)
app.include_router(elv.router)
app.include_router(testing.router)
app.include_router(boq.router)
app.include_router(drawing.router)
app.include_router(ai.router)


@app.get("/health", tags=["meta"])
def health() -> dict:
    return {
        "status": "ok",
        "engine_version": ENGINE_VERSION,
        "codes_dataset_version": dataset_version(),
    }


@app.get("/meta/verification", tags=["meta"])
def verification(module: str | None = None) -> dict:
    """Licensed-table sign-off gate status (Phase 12)."""
    from calculation_engine import verification_status

    return verification_status(module=module).to_dict()
