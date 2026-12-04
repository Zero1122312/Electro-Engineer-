"""SQLite-backed stores (Phase 2 projects, Phase 3 custom luminaires).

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

from calculation_engine import SEED_LUMINAIRES, Luminaire, ValidationError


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
        self.pm = ProjectManagerStore(self._conn, self._lock)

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
        self.pm.delete_project_pm(project_id)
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


class LuminaireConflictError(Exception):
    """A custom luminaire id collides with a seed or existing custom id."""


class LuminaireStore:
    """Thread-safe store for user-defined (custom) luminaires.

    Seed luminaires live in ``calculation_engine.SEED_LUMINAIRES`` and are
    never written here; this store persists only custom entries, as the
    validated ``Luminaire.to_dict()`` JSON. The engine
    (:meth:`Luminaire.from_dict`) is the validation authority — invalid
    payloads raise :class:`ValidationError` unchanged.

    Id rules: a client-supplied id must start with ``"custom-"``; a
    missing/empty id generates ``"custom-<uuid8>"``. An id colliding with
    a seed id or an existing custom id raises
    :class:`LuminaireConflictError` (the router maps it to HTTP 409).
    Stored entries always carry ``custom=True`` and
    ``verification_status="user_defined"`` unless the client provided a
    verification status.
    """

    def __init__(self, db_path: str | Path = ":memory:") -> None:
        self._conn = sqlite3.connect(str(db_path), check_same_thread=False)
        self._conn.row_factory = sqlite3.Row
        self._lock = threading.RLock()
        with self._lock:
            self._conn.execute("PRAGMA busy_timeout = 5000")
            self._conn.execute(
                """
                CREATE TABLE IF NOT EXISTS custom_luminaires (
                    id TEXT PRIMARY KEY,
                    data_json TEXT NOT NULL,
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                )
                """
            )
            self._conn.commit()

    # -- helpers ----------------------------------------------------------
    def _exists(self, luminaire_id: str) -> bool:
        with self._lock:
            row = self._conn.execute(
                "SELECT 1 FROM custom_luminaires WHERE id = ?",
                (luminaire_id,),
            ).fetchone()
        return row is not None

    def _generate_id(self) -> str:
        while True:
            candidate = f"custom-{uuid.uuid4().hex[:8]}"
            if candidate not in SEED_LUMINAIRES and not self._exists(candidate):
                return candidate

    @staticmethod
    def _prepare(data: dict[str, Any]) -> dict[str, Any]:
        """Force custom flags, then validate via the engine."""
        prepared = dict(data)
        prepared["custom"] = True
        if not prepared.get("verification_status"):
            prepared["verification_status"] = "user_defined"
        luminaire = Luminaire.from_dict(prepared)
        return luminaire.to_dict()

    # -- CRUD -------------------------------------------------------------
    def create(self, data: dict[str, Any]) -> dict[str, Any]:
        payload = dict(data)
        raw_id = payload.get("id")
        if raw_id is None or (isinstance(raw_id, str) and not raw_id.strip()):
            payload["id"] = self._generate_id()
        else:
            if isinstance(raw_id, str) and raw_id.strip() in SEED_LUMINAIRES:
                raise LuminaireConflictError(
                    f"luminaire id {raw_id.strip()!r} collides with a seed "
                    "luminaire; seed luminaires are read-only"
                )
            if not isinstance(raw_id, str) or not raw_id.strip().startswith(
                "custom-"
            ):
                raise ValidationError(
                    "luminaire.id",
                    "custom luminaire ids must start with 'custom-' "
                    f"(or omit the id to generate one), got {raw_id!r}",
                )
            payload["id"] = raw_id.strip()
        stored = self._prepare(payload)
        now = _now()
        with self._lock:
            try:
                self._conn.execute(
                    "INSERT INTO custom_luminaires VALUES (?,?,?,?)",
                    (
                        stored["id"],
                        json.dumps(stored, ensure_ascii=False),
                        now,
                        now,
                    ),
                )
                self._conn.commit()
            except sqlite3.IntegrityError as exc:
                raise LuminaireConflictError(
                    f"custom luminaire {stored['id']!r} already exists"
                ) from exc
        return stored

    def get(self, luminaire_id: str) -> dict[str, Any] | None:
        with self._lock:
            row = self._conn.execute(
                "SELECT data_json FROM custom_luminaires WHERE id = ?",
                (luminaire_id,),
            ).fetchone()
        return json.loads(row["data_json"]) if row else None

    def list(self) -> list[dict[str, Any]]:
        with self._lock:
            rows = self._conn.execute(
                "SELECT data_json FROM custom_luminaires "
                "ORDER BY created_at ASC, id ASC"
            ).fetchall()
        return [json.loads(r["data_json"]) for r in rows]

    def update(
        self, luminaire_id: str, data: dict[str, Any]
    ) -> dict[str, Any] | None:
        if self.get(luminaire_id) is None:
            return None
        payload = dict(data)
        payload["id"] = luminaire_id
        stored = self._prepare(payload)
        with self._lock:
            self._conn.execute(
                "UPDATE custom_luminaires SET data_json = ?, updated_at = ? "
                "WHERE id = ?",
                (
                    json.dumps(stored, ensure_ascii=False),
                    _now(),
                    luminaire_id,
                ),
            )
            self._conn.commit()
        return stored

    def delete(self, luminaire_id: str) -> bool:
        with self._lock:
            cur = self._conn.execute(
                "DELETE FROM custom_luminaires WHERE id = ?",
                (luminaire_id,),
            )
            self._conn.commit()
        return cur.rowcount > 0


class ProjectManagerStore:
    """Phase 11 PM data: tasks, milestones, site progress, sign-offs.

    Items are stored as the engine-validated JSON dicts so the API and
    the app share one shape. Validation authority is the engine
    (``calculation_engine.project_manager`` validators).
    """

    _KINDS = ("task", "milestone", "site_progress")

    def __init__(self, conn: sqlite3.Connection, lock: threading.Lock) -> None:
        self._conn = conn
        self._lock = lock
        with self._lock:
            self._conn.executescript(
                """
                CREATE TABLE IF NOT EXISTS project_pm_items (
                    id TEXT PRIMARY KEY,
                    project_id TEXT NOT NULL REFERENCES projects(id),
                    kind TEXT NOT NULL,
                    data_json TEXT NOT NULL,
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );
                CREATE TABLE IF NOT EXISTS project_pm_meta (
                    project_id TEXT PRIMARY KEY REFERENCES projects(id),
                    pending_signoffs_json TEXT NOT NULL DEFAULT '[]'
                );
                """
            )
            self._conn.commit()

    def _validate(self, kind: str, data: dict[str, Any]) -> dict[str, Any]:
        from calculation_engine import (
            validate_milestones,
            validate_site_progress,
            validate_tasks,
        )

        validator = {
            "task": validate_tasks,
            "milestone": validate_milestones,
            "site_progress": validate_site_progress,
        }[kind]
        return validator([data])[0]

    def list_items(self, project_id: str, kind: str) -> list[dict[str, Any]]:
        with self._lock:
            rows = self._conn.execute(
                "SELECT data_json FROM project_pm_items "
                "WHERE project_id = ? AND kind = ? "
                "ORDER BY created_at ASC, id ASC",
                (project_id, kind),
            ).fetchall()
        return [json.loads(r["data_json"]) for r in rows]

    def add_item(self, project_id: str, kind: str,
                 data: dict[str, Any]) -> dict[str, Any]:
        item = self._validate(kind, data)
        if not item.get("id") or item["id"].endswith("-1"):
            item["id"] = uuid.uuid4().hex
        now = _now()
        with self._lock:
            self._conn.execute(
                "INSERT INTO project_pm_items VALUES (?,?,?,?,?,?)",
                (item["id"], project_id, kind,
                 json.dumps(item, ensure_ascii=False), now, now),
            )
            self._conn.commit()
        return item

    def update_item(self, project_id: str, kind: str, item_id: str,
                    data: dict[str, Any]) -> dict[str, Any] | None:
        item = self._validate(kind, {**data, "id": item_id})
        with self._lock:
            cur = self._conn.execute(
                "UPDATE project_pm_items SET data_json = ?, updated_at = ? "
                "WHERE id = ? AND project_id = ? AND kind = ?",
                (json.dumps(item, ensure_ascii=False), _now(),
                 item_id, project_id, kind),
            )
            self._conn.commit()
        return item if cur.rowcount > 0 else None

    def delete_item(self, project_id: str, kind: str, item_id: str) -> bool:
        with self._lock:
            cur = self._conn.execute(
                "DELETE FROM project_pm_items "
                "WHERE id = ? AND project_id = ? AND kind = ?",
                (item_id, project_id, kind),
            )
            self._conn.commit()
        return cur.rowcount > 0

    def get_signoffs(self, project_id: str) -> list[int]:
        with self._lock:
            row = self._conn.execute(
                "SELECT pending_signoffs_json FROM project_pm_meta "
                "WHERE project_id = ?", (project_id,),
            ).fetchone()
        return json.loads(row["pending_signoffs_json"]) if row else []

    def set_signoffs(self, project_id: str, rows: list[int]) -> list[int]:
        clean = [int(r) for r in rows]
        with self._lock:
            self._conn.execute(
                "INSERT INTO project_pm_meta VALUES (?,?) "
                "ON CONFLICT(project_id) DO UPDATE SET "
                "pending_signoffs_json = excluded.pending_signoffs_json",
                (project_id, json.dumps(clean)),
            )
            self._conn.commit()
        return clean

    def delete_project_pm(self, project_id: str) -> None:
        with self._lock:
            self._conn.execute(
                "DELETE FROM project_pm_items WHERE project_id = ?",
                (project_id,))
            self._conn.execute(
                "DELETE FROM project_pm_meta WHERE project_id = ?",
                (project_id,))
            self._conn.commit()
