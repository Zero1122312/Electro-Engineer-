# Electro Engineer — Backend (Phase 2 skeleton)

FastAPI service providing the Codes Library read API, projects CRUD,
and the shared Python calculation engine over HTTP. Storage is SQLite
via the standard library; the production path (PostgreSQL per
`docs/DATABASE_SCHEMA.md`, auth, sync) is the next backend step.

## Run

From the repository root:

```bash
python -m venv .venv && .venv/bin/pip install -r backend/requirements.txt
.venv/bin/uvicorn backend.app.main:app --reload --port 8000
```

- Health: `GET /health`
- OpenAPI docs: `http://127.0.0.1:8000/docs`
- Persistent storage: set `ELECTRO_ENGINEER_DB=/path/to/app.db`
  (default is in-memory, reset on restart).

## Endpoints

| Method | Path | Purpose |
|---|---|---|
| GET | `/health` | Status, engine version, codes dataset version |
| GET | `/standards?country=&topic=` | List standards (metadata) |
| GET | `/standards/search?q=&country=&topic=&status=&verification_status=&calculator_id=` | AR/EN keyword search over standards + clauses |
| GET | `/standards/{id}` | One standard |
| GET | `/standards/{id}/clauses` | Clauses of a standard |
| GET | `/standards/clauses/{clause_id}` | One clause |
| POST/GET | `/projects` | Create / list projects |
| GET/PUT/DELETE | `/projects/{id}` | Read / update / delete a project |
| POST/GET | `/projects/{id}/calculations` | Save / list calculation results in a project |
| POST | `/calculations/run` | Run a calculator (`size_cable`, `voltage_drop`, `load_schedule`, `lumen_method`) — returns the full result incl. steps, warnings and linked clause refs |

Validation errors from the engine return HTTP 422 with
`{"field": ..., "message": ...}`.

## Tests

```bash
.venv/bin/pip install -r backend/requirements-dev.txt
.venv/bin/pytest tests/test_backend_api.py -q
```

(The API tests also run as part of the root `pytest tests -q` suite and
skip cleanly when FastAPI is not installed.)

## Design notes

- **Single formula source:** `/calculations/run` imports
  `calculation_engine` directly — no re-implementation.
- **Single codes source:** standards endpoints serve
  `knowledge_core/seed.json`, the same file bundled into the Flutter
  app. Metadata + originally-written summaries only; no reproduced
  code text (licensing rule, Roadmap §4.1).
- **Next steps:** PostgreSQL + Alembic migrations, auth (Argon2id,
  token rotation) + roles, saved-projects sync (client UUID
  idempotency, tombstones), S3 attachments, FCM notifications — see
  `docs/DEVELOPMENT_ROADMAP.md` §4.2 and `PHASE2_REPORT.md`.
