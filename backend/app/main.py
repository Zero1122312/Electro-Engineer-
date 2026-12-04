"""Electro Engineer backend (Phase 2 skeleton).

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

from .routers import calculations, projects, standards  # noqa: E402
from .store import ProjectStore  # noqa: E402

app = FastAPI(
    title="Electro Engineer API",
    version="0.2.0",
    description=(
        "Knowledge Core backend: standards library (metadata + original "
        "summaries), projects, and the shared calculation engine."
    ),
)

app.state.store = ProjectStore(os.environ.get("ELECTRO_ENGINEER_DB", ":memory:"))

app.include_router(standards.router)
app.include_router(projects.router)
app.include_router(calculations.router)


@app.get("/health", tags=["meta"])
def health() -> dict:
    return {
        "status": "ok",
        "engine_version": ENGINE_VERSION,
        "codes_dataset_version": dataset_version(),
    }
