# Electro Engineer — Database Schema

**Document version:** 1.0 — Phase 1 (full-product PostgreSQL design + Phase 1 SQLite subset)  
**Status:** Design baseline; PostgreSQL built in Phase 2+, SQLite built in Phase 1  
**Source:** Electro Engineer Project Blueprint v1.0, §5, §9  
**Last updated:** 2026-12-04

---

## 1. Principles

1. **PostgreSQL is the full-product system of record** (future backend). **SQLite is the Phase 1 on-device subset** (saved calculations + settings). Both store the same result-object JSON (ARCHITECTURE.md §5.1) so sync is additive.
2. **Traceability over brevity:** every calculation result stores inputs, steps, assumptions, warnings, references, standard edition (when applicable), and engine version. Historical results are immutable; corrections create new versions.
3. **Edition integrity:** projects pin a `standard_edition_id`; publishing a new edition never mutates historical calculations (Blueprint §5).
4. **UUID primary keys** (`gen_random_uuid()`) for all syncable entities; `timestamptz` everywhere (UTC storage, local display); soft-delete (`deleted_at`) for user content; hard-delete only for ephemeral data.
5. **Licensing metadata is first-class:** standards/datasheets carry source + license fields; the API enforces access by license, not by convention.

Conventions: `snake_case` tables/columns; PK `id uuid`; FK `<entity>_id uuid`; audit columns `created_at`, `updated_at`; enums via `CHECK` constraints (portable, migration-friendly) unless noted.

---

## 2. Entity Overview (Full Product)

| Domain | Tables |
|---|---|
| Identity | `users`, `roles`, `user_roles`, `project_members` |
| Projects | `projects`, `project_versions`, `audit_logs` |
| References | `standards`, `standard_editions`, `standard_clauses` |
| Calculations | `calculation_methods`, `calculation_results`, `calculation_inputs` |
| Products | `manufacturers`, `luminaire_types`, `luminaires`, `product_datasheets` |
| Distribution | `electrical_loads`, `distribution_boards`, `circuits`, `cables`, `breakers` |
| Documents | `drawings`, `boq_items`, `reports`, `attachments` |

```mermaid
erDiagram
    users ||--o{ user_roles : has
    roles ||--o{ user_roles : grants
    users ||--o{ project_members : joins
    projects ||--o{ project_members : includes
    projects ||--o{ project_versions : versions
    projects ||--o{ calculation_results : contains
    calculation_methods ||--o{ calculation_results : computes
    calculation_results ||--o{ calculation_inputs : records
    standards ||--o{ standard_editions : editions
    standard_editions ||--o{ standard_clauses : clauses
    projects }o--|| standard_editions : "pins edition"
    manufacturers ||--o{ luminaires : makes
    luminaire_types ||--o{ luminaires : categorizes
    luminaires ||--o{ product_datasheets : documents
    projects ||--o{ distribution_boards : has
    distribution_boards ||--o{ circuits : feeds
    circuits ||--o{ electrical_loads : serves
    circuits ||--|| cables : uses
    circuits ||--|| breakers : protected_by
    projects ||--o{ drawings : holds
    projects ||--o{ boq_items : quantities
    projects ||--o{ reports : exports
    projects ||--o{ attachments : attaches
    users ||--o{ audit_logs : acts
```

---

## 3. PostgreSQL Tables — Identity & Projects

### 3.1 `users`
| Column | Type | Constraints / notes |
|---|---|---|
| id | uuid | PK, default gen_random_uuid() |
| email | citext | UNIQUE NOT NULL (login identity) |
| password_hash | text | NOT NULL (Argon2id; never plaintext) |
| display_name | text | NOT NULL |
| preferred_language | text | NOT NULL DEFAULT 'ar', CHECK IN ('ar','en') |
| preferred_theme | text | NOT NULL DEFAULT 'system', CHECK IN ('light','dark','system') |
| is_active | boolean | NOT NULL DEFAULT true |
| email_verified_at | timestamptz | NULL until verified |
| created_at / updated_at | timestamptz | NOT NULL DEFAULT now() |
| deleted_at | timestamptz | NULL (soft delete) |

Indexes: `UNIQUE(email)`; partial index on `email WHERE deleted_at IS NULL` if soft-delete reuse is needed.

### 3.2 `roles` / `user_roles`
`roles`: `id uuid PK`, `name text UNIQUE NOT NULL CHECK IN ('student','engineer','professional','admin')`, `description text`.  
`user_roles`: `user_id uuid FK→users`, `role_id uuid FK→roles`, `granted_by uuid FK→users`, `granted_at timestamptz`; PK `(user_id, role_id)`. Permissions derive from roles server-side; Admin can configure (Blueprint §2).

### 3.3 `project_members`
| Column | Type | Constraints |
|---|---|---|
| project_id | uuid | FK→projects, PK part |
| user_id | uuid | FK→users, PK part |
| member_role | text | CHECK IN ('owner','editor','reviewer','viewer') NOT NULL |
| invited_by | uuid | FK→users |
| joined_at | timestamptz | NOT NULL DEFAULT now() |

PK `(project_id, user_id)`. Index `(user_id)`. Every project-scoped API query joins this table for authorization.

### 3.4 `projects`
| Column | Type | Constraints / notes |
|---|---|---|
| id | uuid | PK |
| owner_id | uuid | FK→users NOT NULL |
| name | text | NOT NULL |
| client_name / site_name | text | NULL |
| project_type | text | CHECK IN ('residential','commercial','industrial','hospital','education','infrastructure','other') |
| jurisdiction | text | NOT NULL DEFAULT 'EG' (ISO-like code: EG, SA, INTL…) |
| standard_edition_id | uuid | FK→standard_editions (pinned edition, §5) |
| status | text | CHECK IN ('draft','active','in_review','approved','archived') DEFAULT 'draft' |
| description | text | NULL |
| created_at / updated_at / deleted_at | timestamptz | audit + soft delete |

Indexes: `(owner_id)`, `(status)`, `(standard_edition_id)`.

### 3.5 `project_versions`
`id uuid PK`, `project_id FK`, `version_no int NOT NULL`, `snapshot jsonb NOT NULL` (full project state snapshot), `change_summary text`, `created_by FK→users`, `created_at`. UNIQUE `(project_id, version_no)`. Snapshots are immutable once written.

### 3.6 `audit_logs`
`id uuid PK`, `actor_id FK→users NULL` (NULL = system), `project_id FK NULL`, `action text NOT NULL` (e.g. `project.created`, `standard.edition_published`, `role.granted`), `entity_type text`, `entity_id uuid`, `details jsonb`, `ip_address inet NULL`, `created_at timestamptz DEFAULT now()`. Append-only: no UPDATE/DELETE grants for app role. Index `(project_id, created_at DESC)`, `(actor_id, created_at DESC)`.

---

## 4. PostgreSQL Tables — References (Standards)

### 4.1 `standards`
| Column | Type | Constraints / notes |
|---|---|---|
| id | uuid | PK |
| code | text | NOT NULL (e.g. 'IEC 60364-5-52', 'SBC 401') |
| title | text | NOT NULL |
| publisher | text | NOT NULL (IEC, SASO, Egyptian code authority…) |
| jurisdiction | text | NOT NULL ('EG','SA','INTL') |
| discipline | text | CHECK IN ('lighting','power','cables','protection','earthing','panels','fire','general') |
| description | text | NULL |
| created_at / updated_at | timestamptz | |

UNIQUE `(code, publisher)`. Index `(jurisdiction, discipline)`.

### 4.2 `standard_editions`
| Column | Type | Constraints / notes |
|---|---|---|
| id | uuid | PK |
| standard_id | uuid | FK→standards NOT NULL |
| edition_label | text | NOT NULL (e.g. '2009+A11:2017', '2024') |
| publication_date | date | NULL |
| effective_date | date | NULL |
| status | text | CHECK IN ('current','superseded','withdrawn','under_review') NOT NULL |
| source_url | text | NULL (record of provenance) |
| license_notes | text | NULL (usage rights; gates content display) |
| superseded_by_id | uuid | FK→standard_editions NULL (self) |
| created_at / updated_at | timestamptz | |

UNIQUE `(standard_id, edition_label)`. Partial unique: at most one `status='current'` per standard — `CREATE UNIQUE INDEX ... ON standard_editions(standard_id) WHERE status='current'`.

### 4.3 `standard_clauses`
`id uuid PK`, `edition_id FK→standard_editions NOT NULL`, `clause_ref text NOT NULL` (e.g. '523.1'), `title text`, `topic text`, `applicability text`, `page_no int NULL`, `requirement_kind text CHECK IN ('mandatory','referenced','recommendation') NOT NULL`, `summary text` (original summary only — licensed full text stored only when license permits, in `licensed_text text NULL` with access control), `embedding vector(1536) NULL` (pgvector, future RAG over permitted text). UNIQUE `(edition_id, clause_ref)`. Indexes: `(edition_id)`, trigram/full-text on `(title, summary)` for AR/EN search, HNSW on `embedding` when RAG ships.

---

## 5. PostgreSQL Tables — Calculations

### 5.1 `calculation_methods`
`id uuid PK`, `code text UNIQUE NOT NULL` (e.g. `cable_sizing_iec60364_5_52`), `name_en text`, `name_ar text`, `module text` (codes/lighting/power/cables/…), `standard_edition_id FK NULL` (edition the method implements, when verified), `engine_version_min text`, `description text`, `is_active boolean DEFAULT true`.

### 5.2 `calculation_results`
The server twin of the Phase 1 result object. One row per executed calculation; immutable.

| Column | Type | Constraints / notes |
|---|---|---|
| id | uuid | PK (client-generated UUID accepted for sync idempotency) |
| project_id | uuid | FK→projects NULL (NULL = standalone/tool calculation) |
| created_by | uuid | FK→users NOT NULL |
| method_id | uuid | FK→calculation_methods NOT NULL |
| calculator_type | text | CHECK IN ('cable_sizing','voltage_drop','load_schedule','lighting_lumen', …) NOT NULL |
| title | text | NOT NULL |
| engine_version | text | NOT NULL (e.g. '1.0.0') |
| standard_edition_id | uuid | FK→standard_editions NULL (edition applied, if any) |
| outputs | jsonb | NOT NULL (headline values) |
| steps | jsonb | NOT NULL (ordered step array) |
| assumptions | jsonb | NOT NULL DEFAULT '[]' |
| warnings | jsonb | NOT NULL DEFAULT '[]' (codes + params) |
| references_json | jsonb | NOT NULL DEFAULT '[]' (method names, verification flags) |
| review_status | text | CHECK IN ('unreviewed','reviewed','approved','needs_revision') DEFAULT 'unreviewed' |
| client_created_at | timestamptz | device timestamp (offline provenance) |
| created_at / updated_at / deleted_at | timestamptz | server audit + soft delete |

Indexes: `(project_id, created_at DESC)`, `(created_by, created_at DESC)`, `(calculator_type)`, GIN on `outputs` for ad-hoc queries.

### 5.3 `calculation_inputs`
Normalized input record (one row per result; JSONB for forward-compatible fields + typed columns for common queries).

`id uuid PK`, `result_id FK→calculation_results UNIQUE NOT NULL`, `inputs jsonb NOT NULL` (exact validated inputs incl. defaults applied, SI units), `units_system text DEFAULT 'SI'`, `input_hash text` (SHA-256 of canonical inputs JSON — deduplication + reproducibility checks), `created_at`. Index `(input_hash)`.

> Design note: `inputs` JSONB + `input_hash` keeps Phase 1→server sync lossless for all four calculators without four wide tables. Typed columns are added only when a query need is proven (e.g., reporting by cable size), via generated columns over JSONB.

---

## 6. PostgreSQL Tables — Products & Distribution

### 6.1 Products
- **`manufacturers`**: `id uuid PK`, `name text UNIQUE NOT NULL`, `country text`, `website text`, timestamps.
- **`luminaire_types`**: `id uuid PK`, `code text UNIQUE` (downlight, panel, high_bay… per Blueprint §4.2 list), `name_en`, `name_ar`.
- **`luminaires`**: `id uuid PK`, `manufacturer_id FK`, `type_id FK→luminaire_types`, `model_no text NOT NULL`, `watt numeric(8,2)`, `lumens int`, `efficacy_lm_w numeric(6,2)` (generated `lumens/watt` when both present), `cct_k int`, `cri int CHECK (0..100)`, `beam_angle_deg numeric(5,1)`, `ip_rating text`, `ik_rating text`, `power_factor numeric(3,2) CHECK (0< pf ≤1)`, `thd_percent numeric(5,2)`, `driver text`, `dimming text`, `voltage_range text`, `dimensions_mm jsonb`, `weight_kg numeric(6,2)`, `mounting text`, `rated_lifetime_h int`, `ies_file_id FK→attachments NULL`, `ldt_file_id FK→attachments NULL`, timestamps. UNIQUE `(manufacturer_id, model_no)`. Indexes `(type_id)`, `(lumens)`.
- **`product_datasheets`**: `id uuid PK`, `luminaire_id FK NULL`, `product_kind text` (luminaire/cable/breaker…), `title text`, `file_id FK→attachments`, `source_url text`, `license_notes text`, `extracted_attributes jsonb` (AI/manual extraction, review-gated), `verified_by FK→users NULL`, timestamps.

### 6.2 Distribution
- **`distribution_boards`**: `id uuid PK`, `project_id FK NOT NULL`, `name text` (MDB-01…), `board_type text CHECK IN ('MDB','SMDB','DB')`, `voltage_v numeric(6,1) DEFAULT 400`, `phases int CHECK IN (1,3)`, `location text`, `parent_board_id FK→distribution_boards NULL` (hierarchy), timestamps. Index `(project_id)`.
- **`electrical_loads`**: `id uuid PK`, `project_id FK`, `circuit_id FK→circuits NULL`, `name text NOT NULL`, `load_kind text` (lighting/socket/ac/motor/other), `quantity int CHECK (>0)`, `unit_power_w numeric(10,2) CHECK (>0)`, `demand_factor numeric(4,3) CHECK (0..1)`, `power_factor numeric(4,3) CHECK (0< pf ≤1)`, `phase_type text CHECK IN ('single','three')`, `assigned_phase text CHECK IN ('L1','L2','L3') NULL`, timestamps.
- **`circuits`**: `id uuid PK`, `board_id FK→distribution_boards NOT NULL`, `circuit_no text`, `description text`, `design_current_a numeric(8,2)`, `cable_id FK→cables NULL`, `breaker_id FK→breakers NULL`, `length_m numeric(8,2) CHECK (>0)`, `installation_method text`, timestamps. UNIQUE `(board_id, circuit_no)`.
- **`cables`**: `id uuid PK`, `project_id FK NULL`, `material text CHECK IN ('Cu','Al')`, `insulation text CHECK IN ('PVC','XLPE')`, `cores int`, `size_mm2 numeric(6,1) CHECK (>0)`, `iz0_a numeric(8,2)` (tabulated ampacity + `iz0_source text` provenance/verification flag), `length_m numeric(8,2)`, timestamps.
- **`breakers`**: `id uuid PK`, `project_id FK NULL`, `device_type text CHECK IN ('MCB','MCCB','ACB','RCD','RCBO','fuse','motor_protection')`, `rating_a numeric(8,2)`, `poles int`, `breaking_capacity_ka numeric(6,2)`, `curve text` (B/C/D…), `manufacturer_id FK NULL`, `model_no text`, timestamps.

### 6.3 Documents
- **`drawings`**: `id uuid PK`, `project_id FK NOT NULL`, `title text`, `drawing_no text`, `revision text`, `file_id FK→attachments`, `format text CHECK IN ('pdf','dwg','dxf')`, `status text CHECK IN ('draft','issued','superseded')`, timestamps. UNIQUE `(project_id, drawing_no, revision)`.
- **`boq_items`**: `id uuid PK`, `project_id FK NOT NULL`, `item_code text`, `description text NOT NULL`, `unit text` (m, pcs, lot…), `quantity numeric(12,3) CHECK (≥0)`, `unit_price numeric(12,2) NULL` (NULL until reliable pricing exists), `source_kind text` (manual/calculation/drawing), `source_ref_id uuid NULL`, timestamps. Index `(project_id)`.
- **`reports`**: `id uuid PK`, `project_id FK NULL`, `result_id FK→calculation_results NULL`, `report_type text CHECK IN ('calculation_sheet','technical_report','inspection','export')`, `format text CHECK IN ('pdf','xlsx','csv')`, `file_id FK→attachments`, `generated_by FK→users`, `generated_at timestamptz`, `engine_version text NULL`.
- **`attachments`**: `id uuid PK`, `owner_type text` (project/drawing/datasheet/result…), `owner_id uuid`, `storage_key text UNIQUE NOT NULL` (S3 key), `file_name text`, `mime_type text`, `size_bytes bigint CHECK (≥0)`, `sha256 text`, `uploaded_by FK→users`, timestamps. Index `(owner_type, owner_id)`.

---

## 7. SQL DDL — Core Tables (PostgreSQL)

```sql
CREATE EXTENSION IF NOT EXISTS pgcrypto;   -- gen_random_uuid()
CREATE EXTENSION IF NOT EXISTS citext;
-- CREATE EXTENSION IF NOT EXISTS vector;  -- pgvector, enable when RAG ships

CREATE TABLE users (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  email citext UNIQUE NOT NULL,
  password_hash text NOT NULL,
  display_name text NOT NULL,
  preferred_language text NOT NULL DEFAULT 'ar'
    CHECK (preferred_language IN ('ar','en')),
  preferred_theme text NOT NULL DEFAULT 'system'
    CHECK (preferred_theme IN ('light','dark','system')),
  is_active boolean NOT NULL DEFAULT true,
  email_verified_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  deleted_at timestamptz
);

CREATE TABLE standards (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code text NOT NULL,
  title text NOT NULL,
  publisher text NOT NULL,
  jurisdiction text NOT NULL,
  discipline text NOT NULL DEFAULT 'general'
    CHECK (discipline IN ('lighting','power','cables','protection',
                          'earthing','panels','fire','general')),
  description text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (code, publisher)
);

CREATE TABLE standard_editions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  standard_id uuid NOT NULL REFERENCES standards(id) ON DELETE RESTRICT,
  edition_label text NOT NULL,
  publication_date date,
  effective_date date,
  status text NOT NULL DEFAULT 'current'
    CHECK (status IN ('current','superseded','withdrawn','under_review')),
  source_url text,
  license_notes text,
  superseded_by_id uuid REFERENCES standard_editions(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (standard_id, edition_label)
);
CREATE UNIQUE INDEX one_current_edition_per_standard
  ON standard_editions (standard_id) WHERE status = 'current';

CREATE TABLE projects (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_id uuid NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
  name text NOT NULL,
  client_name text,
  site_name text,
  project_type text NOT NULL DEFAULT 'other'
    CHECK (project_type IN ('residential','commercial','industrial',
                            'hospital','education','infrastructure','other')),
  jurisdiction text NOT NULL DEFAULT 'EG',
  standard_edition_id uuid REFERENCES standard_editions(id),
  status text NOT NULL DEFAULT 'draft'
    CHECK (status IN ('draft','active','in_review','approved','archived')),
  description text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  deleted_at timestamptz
);
CREATE INDEX projects_owner_idx ON projects (owner_id);
CREATE INDEX projects_status_idx ON projects (status);

CREATE TABLE calculation_methods (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code text UNIQUE NOT NULL,
  name_en text NOT NULL,
  name_ar text NOT NULL,
  module text NOT NULL,
  standard_edition_id uuid REFERENCES standard_editions(id),
  engine_version_min text,
  description text,
  is_active boolean NOT NULL DEFAULT true
);

CREATE TABLE calculation_results (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  project_id uuid REFERENCES projects(id) ON DELETE SET NULL,
  created_by uuid NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
  method_id uuid NOT NULL REFERENCES calculation_methods(id),
  calculator_type text NOT NULL
    CHECK (calculator_type IN ('cable_sizing','voltage_drop',
                               'load_schedule','lighting_lumen')),
  title text NOT NULL,
  engine_version text NOT NULL,
  standard_edition_id uuid REFERENCES standard_editions(id),
  outputs jsonb NOT NULL,
  steps jsonb NOT NULL,
  assumptions jsonb NOT NULL DEFAULT '[]'::jsonb,
  warnings jsonb NOT NULL DEFAULT '[]'::jsonb,
  references_json jsonb NOT NULL DEFAULT '[]'::jsonb,
  review_status text NOT NULL DEFAULT 'unreviewed'
    CHECK (review_status IN ('unreviewed','reviewed','approved','needs_revision')),
  client_created_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  deleted_at timestamptz
);
CREATE INDEX calc_results_project_idx
  ON calculation_results (project_id, created_at DESC);
CREATE INDEX calc_results_creator_idx
  ON calculation_results (created_by, created_at DESC);

CREATE TABLE calculation_inputs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  result_id uuid UNIQUE NOT NULL
    REFERENCES calculation_results(id) ON DELETE CASCADE,
  inputs jsonb NOT NULL,
  units_system text NOT NULL DEFAULT 'SI',
  input_hash text,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX calc_inputs_hash_idx ON calculation_inputs (input_hash);
```

Remaining tables (§3, §6) follow the same patterns: UUID PK, FKs with `ON DELETE RESTRICT` for reference data and `SET NULL`/`CASCADE` only where ownership is exclusive (inputs→result), CHECK enums, `(project_id, …)` indexes, soft-delete on user content.

---

## 8. Phase 1 Local SQLite Subset (On-Device)

Phase 1 uses **only** these tables. The schema is intentionally sync-ready: client UUIDs, engine versions, and full result JSON map 1:1 to `calculation_results` + `calculation_inputs` later.

```sql
PRAGMA journal_mode = WAL;
PRAGMA foreign_keys = ON;

CREATE TABLE saved_calculations (
  id TEXT PRIMARY KEY,                    -- client UUID (v4)
  title TEXT NOT NULL,
  calculator_type TEXT NOT NULL
    CHECK (calculator_type IN ('cable_sizing','voltage_drop',
                               'load_schedule','lighting_lumen')),
  engine_version TEXT NOT NULL,
  created_at TEXT NOT NULL,               -- ISO-8601 UTC
  updated_at TEXT NOT NULL,
  headline_json TEXT NOT NULL,            -- outputs subset for list UI
  result_json TEXT NOT NULL,              -- full result object (ARCH §5.1)
  -- Sync-ready (unused in Phase 1, reserved):
  sync_state TEXT NOT NULL DEFAULT 'local_only'
    CHECK (sync_state IN ('local_only','pending','synced')),
  server_id TEXT,
  deleted_at TEXT
);
CREATE INDEX saved_calc_created_idx
  ON saved_calculations (created_at DESC) WHERE deleted_at IS NULL;
CREATE INDEX saved_calc_type_idx
  ON saved_calculations (calculator_type, created_at DESC);

CREATE TABLE settings (
  key TEXT PRIMARY KEY,                   -- language, theme, role,
                                          -- vd_limit_percent, system_voltage…
  value TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE TABLE schema_meta (
  key TEXT PRIMARY KEY,                   -- schema_version, installed_engine_version
  value TEXT NOT NULL
);
```

Rules:

- Writes wrapped in transactions; list queries read `headline_json` only (fast), detail reads `result_json`.
- Soft-delete (`deleted_at`) powers Undo; a periodic purge hard-deletes tombstones older than 30 days (local-only in Phase 1).
- Settings defaults seeded on first launch: language = device locale if ar/en else 'ar' (primary audience) — final default confirmed in UX review; theme = 'system'; vd_limit_percent = '5'.

---

## 9. Migrations

**SQLite (Phase 1):** versioned migrations via drift (or sqflite `onUpgrade`) with `schema_version` in `schema_meta`. Each migration: forward-only SQL + a test that upgrades a seeded v(n−1) database and verifies row counts + result JSON integrity. Never drop user calculations in a migration; transform in place with backup table rename pattern.

**PostgreSQL (Phase 2+):** Alembic (SQLAlchemy) migrations in `backend/migrations/`, one revision per schema change, reviewed like code. Seed data (roles, calculation methods, standard metadata shells without licensed text) in `backend/seed_data/` as idempotent scripts. Production rule: expand → migrate → contract (add nullable → backfill → constrain) so deploys never require downtime or data loss.

**Cross-store contract:** any change to the result-object JSON shape bumps `engineVersion` (ARCHITECTURE.md §6) and adds a SQLite + PostgreSQL migration note in the same PR. Old stored results remain readable forever: renderers tolerate missing optional fields; stored JSON is never rewritten in place.

---

## 10. Data Integrity & Retention Notes

- Calculation results + inputs are **append-only** in normal operation; edits create new results (duplicate-&-edit), preserving audit history.
- Standards editions: `RESTRICT` deletes prevent orphaning pinned projects; superseding an edition updates `status` + `superseded_by_id`, never deletes.
- Audit logs retained indefinitely; attachments retained while their owner exists; backups tested by restore drill before backend launch.
- Personal data minimization: Phase 1 stores no accounts/PII beyond a local display name the user types; future backend collects only account essentials (ARCHITECTURE.md §8).
