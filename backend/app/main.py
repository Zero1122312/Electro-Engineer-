"""Electro Engineer backend (Phase 3).

Run from the repository root:

    uvicorn backend.app.main:app --reload --port 8000

OpenAPI docs are served at /docs. Storage is SQLite (stdlib); set
ELECTRO_ENGINEER_DB to a file path for persistence across restarts.
"""

from __future__ import annotations

import os
import sys
from pathlib import Path

# Make the repo root importable (calculation_engine, knowledge_core).
sys.path.insert(0, str(Path(__file__).resolve().parents[2]))

from fastapi import FastAPI  # noqa: E402

from calculation_engine import ENGINE_VERSION  # noqa: E402
from knowledge_core import dataset_version  # noqa: E402

from .routers import (  # noqa: E402
    ai,
    boq,
    calculations,
    drawing,
    elv,
    fire,
    lighting,
    panels,
    power,
    projects,
    standards,
    testing,
)
from .store import LuminaireStore, ProjectStore  # noqa: E402

app = FastAPI(
    title="Electro Engineer API",
    version="0.11.0",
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
        "multi-project dashboard, progress reports)."
    ),
)

_db_path = os.environ.get("ELECTRO_ENGINEER_DB", ":memory:")
app.state.store = ProjectStore(_db_path)
app.state.luminaire_store = LuminaireStore(_db_path)

app.include_router(standards.router)
app.include_router(projects.router)
app.include_router(calculations.router)
app.include_router(lighting.router)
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
