# Electro Engineer — Backend (Phase 4)

FastAPI service providing the Codes Library read API, projects CRUD,
the shared Python calculation engine over HTTP, the Phase 3
lighting API (luminaires, space types, point-by-point grids, layout
assistant, emergency-lighting checks) and the Phase 4 panel API
(fault level, panel schedules, protection checks). Storage is SQLite via the
standard library; the production path (PostgreSQL per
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
| POST | `/calculations/run` | Run a calculator (`size_cable`, `voltage_drop`, `load_schedule`, `lumen_method`, `lighting_point_grid`, `lighting_layout`, `emergency_lighting`, `fault_level`, `panel_design`) — returns the full result incl. steps, warnings and linked clause refs |

Validation errors from the engine return HTTP 422 with
`{"field": ..., "message": ...}`.

## Lighting endpoints (Phase 3)

| Method | Path | Purpose |
|---|---|---|
| GET | `/lighting/luminaires?luminaire_type=&custom=` | List luminaires (13 seed + custom), optionally filtered by type or `custom=true/false`; items carry the full photometry (`intensity_table` in cd/klm) |
| GET | `/lighting/luminaires/{id}` | One luminaire (seed or custom); 404 if unknown |
| POST | `/lighting/luminaires` | Create a custom luminaire (201). Body is a luminaire object validated by the engine (`Luminaire.from_dict`); omit `id` to generate `custom-<uuid8>`, or supply a `custom-…` id. Seed-id or duplicate-id collisions return 409 |
| PUT | `/lighting/luminaires/{id}` | Replace a custom luminaire; seed ids return 403, unknown ids 404 |
| DELETE | `/lighting/luminaires/{id}` | Delete a custom luminaire (204); seed ids return 403 |
| GET | `/lighting/space-types` | EN 12464-1 space-type guidance (target lux + U0 per space, each flagged `needs_licensed_verification` with clause `en12464-1:illuminance`) |
| POST | `/lighting/point-grid` | Point-by-point illuminance grid — body `{"inputs": {...}}`; returns grid lux values, statistics (Eavg/Emin/Emax, U0/U1), checks and clause refs |
| POST | `/lighting/layout` | Layout assistant — proposes rows/cols meeting the lux, uniformity and SHR targets (accepts `space_type` or explicit `target_lux`) |
| POST | `/lighting/emergency` | Escape-route emergency check (EN 1838 guidance: ≥1 lux, ≤40:1 max:min, battery estimate); defaults to the seed `led_emergency_3w` |

Notes:

- The three calculation endpoints accept the same `{"inputs": {...}}`
  envelope as `/calculations/run`. A `luminaire_id` naming a **custom**
  luminaire is resolved from the store on the `/lighting` routes; on
  `/calculations/run` only seed ids resolve (an inline `luminaire`
  object works on either route).
- Seed photometry is *typical* (analytic distributions, flagged
  `typical_photometry`); manufacturer IES/LDT data is required for
  detailed design. Custom luminaires are stored as
  `verification_status="user_defined"` unless the client supplies one.
- Engine validation errors return HTTP 422 with
  `{"field": ..., "message": ...}` (e.g. `luminaire.lumens`, `rows`).

## Panel endpoints (Phase 4)

| Method | Path | Description |
|---|---|---|
| POST | `/panels/fault-level` | Prospective short-circuit current at a panel — body `{"inputs": {...}}` mirroring `fault_level(...)` (transformer kVA/uk% or utility fault data + cable chain); returns Ik''/ip/κ, impedance breakdown and clause refs |
| POST | `/panels/calculate` | Full panel design/check — body `{"inputs": {"panel": {...}, "circuits": [...], "fault": {...}}}` (or `"ik_ka": ...`); returns panel totals, phase balance, per-circuit protection checks (coordination, Icu, disconnection, RCD, selectivity), busbar and enclosure results |
| POST | `/power/transformer` | Transformer sizing — body `{"inputs": {...}}` mirroring `size_transformer(...)` (demand kVA/kW, loading target, growth, parallel units); returns selected size, loading, losses/efficiency, uk, terminal Ik |
| POST | `/power/generator` | Generator sizing — running load + largest-motor starting case (method multiples, step acceptance, Xd″ dip, fuel/runtime) |
| POST | `/power/ups` | UPS + battery sizing — autonomy, discharge/aging/temperature factors, 12 V blocks/strings |
| POST | `/power/pf-correction` | Capacitor-bank sizing — stepped bank, capacitor-duty breaker, resonance-order check with detuned guidance |
| POST | `/power/earthing` | Earth-electrode resistance — rods/plate/grid (IEEE 80 Sverak), required-rods search, TT/RCD Ra ≤ 50/Idn check |
| POST | `/power/sld` | Single-line diagram — body `{"inputs": {"panel": {...}, "circuits": [...], "source": {...}}}`; returns structured `sld_data` + rendered `sld_svg` |
| POST | `/power/incoming-device` | Incoming MCCB/ACB frame selection (extended data above 630 A) — body `{"inputs": {"required_a": ..., "ik_ka": ...}}` |
| POST | `/fire/detector-layout` | Point-detector grid layout (EN 54-14 guidance) — room geometry + detector type; returns rows/cols, spacings, wall distances, positions |
| POST | `/fire/loop` | Addressable loop design — device counts, isolators, quiescent/alarm currents, end-of-line voltage check |
| POST | `/fire/battery` | Standby battery + charger sizing (EN 54-4 style: standby + alarm Ah × aging) |
| POST | `/fire/sounder` | Sounder coverage — required dB(A), coverage radius, sounder count, beacon flag |
| POST | `/elv/cctv` | CCTV budget — body `{"inputs": {"cameras": [{...}], ...}}`; PoE power vs switch budget, storage TB/disks, UPS backup |
| POST | `/elv/access-control` | Access-control budget — controllers/readers/locks currents, PSU loading, battery backup |
| POST | `/elv/structured-cabling` | Channel length rules (90 + 10 m) + PoE PD-voltage solve over channel resistance |
| POST | `/testing/insulation` | Insulation-resistance verdict — Table 6.1 minimum/test voltage, temperature correction, margin |
| POST | `/testing/loop-impedance` | Measured Zs vs Zs_max (MCB Ia or RCD 50 V/IΔn), PFC, 80 % rule, disconnection time |
| POST | `/testing/rcd` | RCD trip times at 1x/5x IΔn + ramp evaluation (general / S-type) |
| POST | `/testing/earth-electrode` | Fall-of-potential evaluation — target or TT 50 V/IΔn, probe distances, seasonal factor |
| POST | `/testing/continuity` | Expected R1+R2 (test + hot), measured verdict, estimated Zs vs Zs_max |
| POST | `/testing/session` | Test-session summary from structured records — pass/fail counts and verdict |
| POST | `/testing/checklist` | Commissioning checklist result (counts + ordered items as steps) |
| GET | `/testing/checklist-items` | Structured commissioning checklist items (`panel_type`, `earthing_system`, `has_rcd`, `phases`) |

Validation errors return HTTP 422 with the engine's
`{"field": ..., "message": ...}` envelope (e.g. `circuits[0].length_m`).

## Tests

```bash
.venv/bin/pip install -r backend/requirements-dev.txt
.venv/bin/pytest tests/test_backend_api.py tests/test_lighting_api.py tests/test_panels_api.py tests/test_power_api.py tests/test_fire_elv_api.py tests/test_site_testing_api.py -q
```

(The API tests also run as part of the root `pytest tests -q` suite and
skip cleanly when FastAPI is not installed.)

## BOQ endpoints (Phase 8)

| Method | Path | Purpose |
|---|---|---|
| GET | `/boq/rates` | Seed Egyptian rate library (editable budget estimates) |
| POST | `/boq/takeoff` | Quantity takeoff from saved calculation dicts |
| POST | `/boq/price` | Price a BOQ (rates, contingency, VAT) |
| POST | `/boq/cable-schedule` | Cable schedule from panel results |
| POST | `/boq/report-pack` | Report-pack manifest (sections, TOC, summary) |
| POST | `/boq/export/csv` | BOQ as CSV |
| POST | `/boq/export/xlsx` | BOQ as .xlsx (dependency-free writer) |

`quantity_takeoff`, `boq_pricing`, `cable_schedule` and `report_pack`
also run via `POST /calculations/run`.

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

## Drawing endpoints (Phase 9)

| Method | Path | Purpose |
|---|---|---|
| POST | `/drawing/suggest-layout` | Luminaire + detector placements for one room |
| POST | `/drawing/route` | Manhattan routing: per-circuit lengths + BOQ takeoff items |
| POST | `/drawing/validate` | Plan validation (coverage, lux, loading, panel checks) |
| POST | `/drawing/export` | SVG + DXF payload (strings in values) |
| POST | `/drawing/export/svg` | Plan as an SVG file download |
| POST | `/drawing/export/dxf` | Plan as a DXF file download (AutoCAD, metres) |

`drawing_suggest_layout`, `drawing_route`, `drawing_validate` and
`drawing_export` also run via `POST /calculations/run`.

## AI Engineer endpoints (Phase 10)

| Method | Path | Description |
|---|---|---|
| POST | `/ai/parse-brief` | Free-text brief (AR/EN) → structured brief + missing-field questions |
| POST | `/ai/design` | Structured brief or text → full design package (R1–R13 traced results, plan, BOQ) |
| POST | `/ai/codes-qa` | Question → cited Codes Library answers (library text only) |
| POST | `/ai/project-qa` | Question + stored project → deterministic answer from stored results |
| POST | `/ai/chat` | Conversational assistant over the tools above (see below) |

`ai_parse_brief`, `ai_design_package`, `ai_codes_qa`,
`ai_project_qa`, `ai_answer` and `ai_number_guard` also run via
`POST /calculations/run`. Every AI number traces to a calculator
result; missing brief essentials come back as questions, never
guesses.

`/ai/chat` always runs the deterministic tools first. When
`ELECTRO_AI_API_KEY` is set in the backend environment, the tool
outputs are handed to an OpenAI-compatible chat-completions
endpoint (`ELECTRO_AI_BASE_URL`, default
`https://api.openai.com/v1`; `ELECTRO_AI_MODEL`, default
`gpt-4o-mini`) instructed to rephrase only those outputs. The
reply then passes the number guard: any sentence containing a
number absent from the tool outputs is stripped, and if nothing
usable remains — or no key is configured, or the LLM call fails —
the deterministic answer is returned (`mode: "rule_based"` vs
`"llm"`). The API key never reaches the mobile app.

## Project Manager endpoints (Phase 11)

| Method | Path | Description |
|---|---|---|
| GET/POST | `/projects/{id}/tasks` | List / add tasks (status, due date, weight, linked results) |
| PUT/DELETE | `/projects/{id}/tasks/{task_id}` | Update / delete a task |
| GET/POST | `/projects/{id}/milestones` | List / add milestones (date, % complete) |
| PUT/DELETE | `/projects/{id}/milestones/{milestone_id}` | Update / delete a milestone |
| GET/POST | `/projects/{id}/site-progress` | List / add per-system site-progress entries |
| PUT/DELETE | `/projects/{id}/site-progress/{entry_id}` | Update / delete an entry |
| GET/PUT | `/projects/{id}/signoffs` | Pending TABLE_VERIFICATION rows for the project |
| GET | `/projects/{id}/status?today=` | Progress, schedule health, open-issues rollup |
| GET | `/projects/{id}/register` | Auto-collected versioned document register |
| GET | `/projects/{id}/progress-report?today=&format=json\|text` | Progress-report manifest or plain text |
| GET | `/projects/dashboard/summary?today=` | Multi-project dashboard (BOQ/demand totals, health) |

`pm_project_status`, `pm_document_register`, `pm_dashboard` and
`pm_progress_report` also run via `POST /calculations/run`. PM items
are validated by the engine validators (422 with `{field, message}`
on bad status/date/percent) and stored as engine-shaped JSON in
`project_pm_items`; deleting a project cascades its PM data.

## Launch endpoints & logging (Phase 12, API 0.12.0)

| Method | Path | Purpose |
|---|---|---|
| GET | `/meta/verification?module=` | Licensed-table sign-off gate status (rows 1-56; also on `/calculations/run` as `verification_status`) |

Every response carries an `x-request-id` header (echoed when the
client sends one). Logs are structured JSON lines
(`ts/level/logger/msg/request_id`) on the `electro_engineer`
logger; set `ELECTRO_LOG_FORMAT=text` for human-readable logs and
`ELECTRO_LOG_LEVEL` to adjust verbosity. Unhandled errors return
`{"detail": "internal error", "request_id": ...}` with HTTP 500
and are logged with a traceback.

## Photometry endpoints (Phase 13, API 0.13.0)

- `POST /photometry/import` — parse an IES LM-63 / EULUMDAT file
  (`{text, filename, luminaire_id?, watts_override?, save?}`); returns
  the library luminaire + integration checks. With `save: true` the
  luminaire persists in the luminaire store and resolves in the
  lighting calculators.
- `POST /lighting/ugr` — CIE 117 UGR glare rating for a layout.
- `POST /lighting/daylight` — BRE daylight factor + simplified LENI.
- `POST /lighting/isolux` — marching-squares isolux contours.
- `POST /drawing/import-dxf` — DXF linework as tracing background +
  detected rooms (scale factor or two-point calibration).
- `/calculations/run` also dispatches `photometry_import`,
  `lighting_ugr`, `lighting_daylight`, `lighting_isolux`,
  `drawing_dxf_import`.
