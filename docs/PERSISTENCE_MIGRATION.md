# Persistence Migration — SharedPreferences → SQLite (Phase 12)

Status: **migration core delivered, switch OFF**
(`sqliteMigrationEnabled = false` in
`mobile/lib/core/storage/migration.dart`). The live store remains
SharedPreferences-JSON behind the Phase 2 repository interfaces;
nothing user-visible changes until Mohamed approves the switch.

## What Phase 12 delivered

- **Schema contract** — `sqliteSchema` in `migration.dart`:
  `projects`, `project_calculations`, `pm_tasks`, `pm_milestones`,
  `pm_site_progress`, `saved_results`, `drawing_plans`, `settings`,
  `migration_meta` (FK cascade on project delete, mirroring the
  backend store).
- **Transform** — `migrateLegacyToRows(LegacySnapshot)` converts
  the legacy blobs (`projects_v1`, `saved_results_v1`,
  `drawing_plans_v1`, settings keys) into normalized rows.
  Corrupt blobs migrate as empty (the verifier reports counts).
- **Verifier** — `verifyMigration` reconstructs projects from
  rows (`rowsToProjects`) and checks counts + a canonical-JSON
  checksum per project; `MigrationReport` carries row counts and
  an FNV-1a checksum of the full row set.
- **Dry run** — `runMigrationDryRun` = transform + verify, no
  storage change. Covered by `mobile/test/launch_test.dart`
  (round-trip on the sample project, checksum stability, empty
  snapshot, schema coverage).

## Switch procedure (when approved)

1. Add dependencies: `drift`, `sqlite3_flutter_libs`, `path`,
   `path_provider`; dev: `drift_dev`, `build_runner`.
2. Declare drift tables matching `sqliteSchema` 1:1 (column names
   are already snake_case SQL names):

   ```dart
   class Projects extends Table {
     TextColumn get id => text()();
     TextColumn get name => text()();
     TextColumn get client => text().withDefault(const Constant(''))();
     // ... one column per sqliteSchema entry
     @override
     Set<Column> get primaryKey => {id};
   }
   ```

3. Run `dart run build_runner build` and commit the generated
   `*.g.dart`.
4. Implement `DriftProjectRepository implements ProjectRepository`
   (loadAll/saveAll over the tables; saveAll = transaction:
   delete + batch insert from `migrateLegacyToRows`-shaped rows).
   Same pattern for saved results and drawing plans.
5. First launch with the flag on: read legacy blobs → dry-run
   verify → insert rows → write `migration_meta` (checksum,
   counts, timestamp) → keep legacy blobs as backup for one
   release, then delete them in the next.
6. Flip `sqliteMigrationEnabled` to true and point
   `projectRepositoryProvider` (and the results/plans providers)
   at the drift implementations.
7. Device-test: upgrade install over existing data, confirm
   projects/results/plans survive, run the full test suite with
   a drift-backed repository override.

## Backend note

The FastAPI backend already stores in SQLite (stdlib) via
`backend/app/store.py`; `docs/DATABASE_SCHEMA.md` documents the
PostgreSQL target schema. Moving the backend to PostgreSQL is a
deployment change (connection string + store implementation),
not an app release blocker.
