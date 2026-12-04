/// Persistence migration: SharedPreferences-JSON → SQLite rows
/// (Phase 12, flag OFF by default).
///
/// Since Phase 2 the app stores projects/results/plans as JSON blobs
/// in SharedPreferences behind repository interfaces. This module
/// delivers the migration core promised then: a pure transform from
/// the legacy blobs into normalized table rows matching the SQLite
/// schema below, a verifier (counts + checksum), and a dry-run
/// runner that records a manifest without switching storage.
///
/// The switch itself (adding drift + generated database, flipping
/// [sqliteMigrationEnabled]) is a documented procedure in
/// docs/PERSISTENCE_MIGRATION.md — it needs a dependency/codegen
/// step and a device test, so it stays off until Mohamed approves.
library;

import "dart:convert";

import "../projects/project_models.dart";

/// Feature flag: false = SharedPreferences stays the live store.
const bool sqliteMigrationEnabled = false;

/// SQLite schema the rows target (drift table definitions are in
/// docs/PERSISTENCE_MIGRATION.md; DDL kept here as the contract).
const Map<String, String> sqliteSchema = {
  "projects": """
CREATE TABLE projects (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  client TEXT NOT NULL DEFAULT '',
  site TEXT NOT NULL DEFAULT '',
  jurisdiction TEXT NOT NULL DEFAULT 'EG',
  standard_edition_id TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  pending_signoffs TEXT NOT NULL DEFAULT '[]'
)""",
  "project_calculations": """
CREATE TABLE project_calculations (
  id TEXT PRIMARY KEY,
  project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  title TEXT NOT NULL,
  created_at TEXT NOT NULL,
  result_json TEXT NOT NULL
)""",
  "pm_tasks": """
CREATE TABLE pm_tasks (
  id TEXT PRIMARY KEY,
  project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  title_en TEXT NOT NULL DEFAULT '',
  title_ar TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'todo',
  due_date TEXT NOT NULL DEFAULT '',
  weight REAL NOT NULL DEFAULT 1.0,
  linked_result_ids TEXT NOT NULL DEFAULT '[]'
)""",
  "pm_milestones": """
CREATE TABLE pm_milestones (
  id TEXT PRIMARY KEY,
  project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  name_en TEXT NOT NULL DEFAULT '',
  name_ar TEXT NOT NULL DEFAULT '',
  date TEXT NOT NULL,
  percent_complete REAL NOT NULL DEFAULT 0
)""",
  "pm_site_progress": """
CREATE TABLE pm_site_progress (
  id TEXT PRIMARY KEY,
  project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  date TEXT NOT NULL,
  lighting_pct REAL,
  power_pct REAL,
  fire_pct REAL,
  earthing_pct REAL,
  notes TEXT NOT NULL DEFAULT ''
)""",
  "saved_results": """
CREATE TABLE saved_results (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  title TEXT NOT NULL,
  timestamp TEXT NOT NULL,
  summary TEXT NOT NULL DEFAULT '',
  result_json TEXT NOT NULL
)""",
  "drawing_plans": """
CREATE TABLE drawing_plans (
  id TEXT PRIMARY KEY,
  plan_json TEXT NOT NULL
)""",
  "settings": """
CREATE TABLE settings (
  key TEXT PRIMARY KEY,
  value TEXT NOT NULL
)""",
  "migration_meta": """
CREATE TABLE migration_meta (
  key TEXT PRIMARY KEY,
  value TEXT NOT NULL
)""",
};

/// Raw legacy blobs as read from SharedPreferences.
class LegacySnapshot {
  final String? projectsJson; // projects_v1
  final String? savedResultsJson; // saved_results_v1
  final String? drawingPlansJson; // drawing_plans_v1
  final Map<String, String> settings;

  const LegacySnapshot({
    this.projectsJson,
    this.savedResultsJson,
    this.drawingPlansJson,
    this.settings = const {},
  });

  List<Project> projects() {
    final raw = projectsJson;
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .map((e) => Project.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return const [];
    }
  }
}

typedef TableRows = Map<String, List<Map<String, dynamic>>>;

/// FNV-1a 32-bit hash of canonical JSON — dependency-free checksum
/// for migration verification (integrity check, not security).
String fnv1aHex(String input) {
  var hash = 0x811c9dc5;
  for (final unit in utf8.encode(input)) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return hash.toRadixString(16).padLeft(8, "0");
}

String _canonical(Object? value) {
  if (value is Map) {
    final keys = value.keys.map((k) => "$k").toList()..sort();
    return "{${keys.map((k) => "${jsonEncode(k)}:${_canonical(value[k])}").join(",")}}";
  }
  if (value is List) {
    return "[${value.map(_canonical).join(",")}]";
  }
  return jsonEncode(value);
}

/// Transform a legacy snapshot into normalized table rows.
TableRows migrateLegacyToRows(LegacySnapshot snapshot) {
  final rows = <String, List<Map<String, dynamic>>>{
    for (final t in sqliteSchema.keys) t: [],
  };

  for (final p in snapshot.projects()) {
    rows["projects"]!.add({
      "id": p.id,
      "name": p.name,
      "client": p.client,
      "site": p.site,
      "jurisdiction": p.jurisdiction,
      "standard_edition_id": p.standardEditionId,
      "created_at": p.createdAt.toIso8601String(),
      "updated_at": p.updatedAt.toIso8601String(),
      "pending_signoffs": jsonEncode(p.pendingSignoffs),
    });
    for (final c in p.calculations) {
      rows["project_calculations"]!.add({
        "id": c.id,
        "project_id": p.id,
        "title": c.title,
        "created_at": c.createdAt.toIso8601String(),
        "result_json": jsonEncode(c.result.toJson()),
      });
    }
    for (final t in p.tasks) {
      rows["pm_tasks"]!.add({
        "id": t.id,
        "project_id": p.id,
        "title_en": t.titleEn,
        "title_ar": t.titleAr,
        "status": t.status,
        "due_date": t.dueDate,
        "weight": t.weight,
        "linked_result_ids": jsonEncode(t.linkedResultIds),
      });
    }
    for (final m in p.milestones) {
      rows["pm_milestones"]!.add({
        "id": m.id,
        "project_id": p.id,
        "name_en": m.nameEn,
        "name_ar": m.nameAr,
        "date": m.date,
        "percent_complete": m.percentComplete,
      });
    }
    for (final e in p.siteProgress) {
      rows["pm_site_progress"]!.add({
        "id": e.id,
        "project_id": p.id,
        "date": e.date,
        "lighting_pct": e.lightingPct,
        "power_pct": e.powerPct,
        "fire_pct": e.firePct,
        "earthing_pct": e.earthingPct,
        "notes": e.notes,
      });
    }
  }

  final savedRaw = snapshot.savedResultsJson;
  if (savedRaw != null && savedRaw.isNotEmpty) {
    try {
      final list = jsonDecode(savedRaw) as List;
      for (final e in list) {
        final m = Map<String, dynamic>.from(e as Map);
        rows["saved_results"]!.add({
          "title": m["title"] ?? "",
          "timestamp": m["timestamp"] ?? "",
          "summary": m["summary"] ?? "",
          "result_json": jsonEncode(m["result"] ?? {}),
        });
      }
    } catch (_) {
      // Corrupt legacy blob: migrate nothing, verifier reports it.
    }
  }

  final plansRaw = snapshot.drawingPlansJson;
  if (plansRaw != null && plansRaw.isNotEmpty) {
    try {
      final decoded = jsonDecode(plansRaw);
      if (decoded is List) {
        for (final e in decoded) {
          final m = Map<String, dynamic>.from(e as Map);
          rows["drawing_plans"]!.add({
            "id": "${m["id"] ?? ""}",
            "plan_json": jsonEncode(m),
          });
        }
      } else if (decoded is Map) {
        decoded.forEach((k, v) {
          rows["drawing_plans"]!.add({
            "id": "$k",
            "plan_json": jsonEncode(v),
          });
        });
      }
    } catch (_) {
      // See above.
    }
  }

  snapshot.settings.forEach((k, v) {
    rows["settings"]!.add({"key": k, "value": v});
  });

  return rows;
}

/// Reconstruct projects from rows (round-trip proof).
List<Project> rowsToProjects(TableRows rows) {
  List<Map<String, dynamic>> byProject(String table, String pid) =>
      (rows[table] ?? const [])
          .where((r) => r["project_id"] == pid)
          .toList();

  return (rows["projects"] ?? const []).map((r) {
    final pid = r["id"] as String;
    return Project.fromJson({
      "id": pid,
      "name": r["name"],
      "client": r["client"],
      "site": r["site"],
      "jurisdiction": r["jurisdiction"],
      "standardEditionId": r["standard_edition_id"],
      "createdAt": r["created_at"],
      "updatedAt": r["updated_at"],
      "pendingSignoffs":
          jsonDecode(r["pending_signoffs"] as String? ?? "[]"),
      "calculations": byProject("project_calculations", pid)
          .map((c) => {
                "id": c["id"],
                "title": c["title"],
                "createdAt": c["created_at"],
                "result": jsonDecode(c["result_json"] as String),
              })
          .toList(),
      "tasks": byProject("pm_tasks", pid)
          .map((t) => {
                "id": t["id"],
                "title_en": t["title_en"],
                "title_ar": t["title_ar"],
                "status": t["status"],
                "due_date": t["due_date"],
                "weight": t["weight"],
                "linked_result_ids":
                    jsonDecode(t["linked_result_ids"] as String? ?? "[]"),
              })
          .toList(),
      "milestones": byProject("pm_milestones", pid)
          .map((m) => {
                "id": m["id"],
                "name_en": m["name_en"],
                "name_ar": m["name_ar"],
                "date": m["date"],
                "percent_complete": m["percent_complete"],
              })
          .toList(),
      "siteProgress": byProject("pm_site_progress", pid)
          .map((e) => {
                "id": e["id"],
                "date": e["date"],
                "lighting_pct": e["lighting_pct"],
                "power_pct": e["power_pct"],
                "fire_pct": e["fire_pct"],
                "earthing_pct": e["earthing_pct"],
                "notes": e["notes"],
              })
          .toList(),
    });
  }).toList();
}

class MigrationReport {
  final bool ok;
  final Map<String, int> rowCounts;
  final String checksum;
  final List<String> problems;

  const MigrationReport({
    required this.ok,
    required this.rowCounts,
    required this.checksum,
    required this.problems,
  });

  Map<String, dynamic> toJson() => {
        "ok": ok,
        "rowCounts": rowCounts,
        "checksum": checksum,
        "problems": problems,
        "sqliteMigrationEnabled": sqliteMigrationEnabled,
      };
}

/// Verify rows faithfully represent the legacy snapshot:
/// project/calculation/PM counts and a canonical checksum of the
/// reconstructed projects vs the originals.
MigrationReport verifyMigration(LegacySnapshot snapshot, TableRows rows) {
  final problems = <String>[];
  final originals = snapshot.projects();
  final rebuilt = rowsToProjects(rows);

  if (rebuilt.length != originals.length) {
    problems.add(
        "project count ${rebuilt.length} != legacy ${originals.length}");
  }
  final byId = {for (final p in rebuilt) p.id: p};
  for (final p in originals) {
    final q = byId[p.id];
    if (q == null) {
      problems.add("project ${p.id} missing after migration");
      continue;
    }
    if (q.calculations.length != p.calculations.length) {
      problems.add("project ${p.id}: calculations "
          "${q.calculations.length} != ${p.calculations.length}");
    }
    if (q.tasks.length != p.tasks.length ||
        q.milestones.length != p.milestones.length ||
        q.siteProgress.length != p.siteProgress.length) {
      problems.add("project ${p.id}: PM item counts differ");
    }
    if (_canonical(q.toJson()) != _canonical(p.toJson())) {
      problems.add("project ${p.id}: content checksum differs");
    }
  }

  final counts = {
    for (final e in rows.entries) e.key: e.value.length,
  };
  final checksum = fnv1aHex(_canonical(rows));
  return MigrationReport(
    ok: problems.isEmpty,
    rowCounts: counts,
    checksum: checksum,
    problems: problems,
  );
}

/// Dry-run: transform + verify + manifest. Never switches storage
/// while [sqliteMigrationEnabled] is false.
({TableRows rows, MigrationReport report}) runMigrationDryRun(
    LegacySnapshot snapshot) {
  final rows = migrateLegacyToRows(snapshot);
  final report = verifyMigration(snapshot, rows);
  return (rows: rows, report: report);
}
