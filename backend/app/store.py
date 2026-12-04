"""SQLite-backed project store (Phase 2 skeleton).

Uses only the Python standard library. The schema mirrors the subset of
docs/DATABASE_SCHEMA.md needed for projects + saved calculations; the
production PostgreSQL migration path is described in backend/README.md.
"""

from __future__ import annotations

import json
import sqlite3
import threading
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any


def _now() -> str:
    return datetime.now(timezone.utc).isoformat()


class ProjectStore:
    """Thread-safe minimal store for projects and their calculations."""

    def __init__(self, db_path: str | Path = ":memory:") -> None:
        self._conn = sqlite3.connect(str(db_path), check_same_thread=False)
        self._conn.row_factory = sqlite3.Row
        self._lock = threading.Lock()
        with self._lock:
            self._conn.executescript(
                """
                CREATE TABLE IF NOT EXISTS projects (
                    id TEXT PRIMARY KEY,
                    name TEXT NOT NULL,
                    client TEXT NOT NULL DEFAULT '',
                    site TEXT NOT NULL DEFAULT '',
                    jurisdiction TEXT NOT NULL DEFAULT 'EG',
                    standard_edition_id TEXT NOT NULL DEFAULT '',
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );
                CREATE TABLE IF NOT EXISTS project_calculations (
                    id TEXT PRIMARY KEY,
                    project_id TEXT NOT NULL REFERENCES projects(id),
                    title TEXT NOT NULL,
                    result_json TEXT NOT NULL,
                    created_at TEXT NOT NULL
                );
                """
            )
            self._conn.commit()

    # -- projects ---------------------------------------------------------
    def create_project(self, data: dict[str, Any]) -> dict[str, Any]:
        project = {
            "id": uuid.uuid4().hex,
            "name": data["name"],
            "client": data.get("client", ""),
            "site": data.get("site", ""),
            "jurisdiction": data.get("jurisdiction", "EG"),
            "standard_edition_id": data.get("standard_edition_id", ""),
            "created_at": _now(),
            "updated_at": _now(),
        }
        with self._lock:
            self._conn.execute(
                "INSERT INTO projects VALUES (:id,:name,:client,:site,"
                ":jurisdiction,:standard_edition_id,:created_at,:updated_at)",
                project,
            )
            self._conn.commit()
        return {**project, "calculation_count": 0}

    def list_projects(self) -> list[dict[str, Any]]:
        with self._lock:
            rows = self._conn.execute(
                "SELECT p.*, COUNT(c.id) AS calculation_count FROM projects p "
                "LEFT JOIN project_calculations c ON c.project_id = p.id "
                "GROUP BY p.id ORDER BY p.updated_at DESC"
            ).fetchall()
        return [dict(r) for r in rows]

    def get_project(self, project_id: str) -> dict[str, Any] | None:
        with self._lock:
            row = self._conn.execute(
                "SELECT p.*, COUNT(c.id) AS calculation_count FROM projects p "
                "LEFT JOIN project_calculations c ON c.project_id = p.id "
                "WHERE p.id = ? GROUP BY p.id",
                (project_id,),
            ).fetchone()
        return dict(row) if row else None

    def update_project(
        self, project_id: str, data: dict[str, Any]
    ) -> dict[str, Any] | None:
        if self.get_project(project_id) is None:
            return None
        with self._lock:
            self._conn.execute(
                "UPDATE projects SET name=:name, client=:client, site=:site, "
                "jurisdiction=:jurisdiction, "
                "standard_edition_id=:standard_edition_id, updated_at=:now "
                "WHERE id=:id",
                {**data, "id": project_id, "now": _now()},
            )
            self._conn.commit()
        return self.get_project(project_id)

    def delete_project(self, project_id: str) -> bool:
        with self._lock:
            self._conn.execute(
                "DELETE FROM project_calculations WHERE project_id = ?",
                (project_id,),
            )
            cur = self._conn.execute(
                "DELETE FROM projects WHERE id = ?", (project_id,)
            )
            self._conn.commit()
        return cur.rowcount > 0

    # -- calculations -----------------------------------------------------
    def add_calculation(
        self, project_id: str, title: str, result: dict[str, Any]
    ) -> dict[str, Any] | None:
        if self.get_project(project_id) is None:
            return None
        entry = {
            "id": uuid.uuid4().hex,
            "project_id": project_id,
            "title": title,
            "result": result,
            "created_at": _now(),
        }
        with self._lock:
            self._conn.execute(
                "INSERT INTO project_calculations VALUES (?,?,?,?,?)",
                (
                    entry["id"],
                    project_id,
                    title,
                    json.dumps(result, ensure_ascii=False),
                    entry["created_at"],
                ),
            )
            self._conn.execute(
                "UPDATE projects SET updated_at = ? WHERE id = ?",
                (_now(), project_id),
            )
            self._conn.commit()
        return entry

    def list_calculations(self, project_id: str) -> list[dict[str, Any]] | None:
        if self.get_project(project_id) is None:
            return None
        with self._lock:
            rows = self._conn.execute(
                "SELECT * FROM project_calculations WHERE project_id = ? "
                "ORDER BY created_at DESC",
                (project_id,),
            ).fetchall()
        return [
            {
                "id": r["id"],
                "project_id": r["project_id"],
                "title": r["title"],
                "result": json.loads(r["result_json"]),
                "created_at": r["created_at"],
            }
            for r in rows
        ]
