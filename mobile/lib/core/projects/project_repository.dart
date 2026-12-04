/// Project persistence (Phase 2).
///
/// [ProjectRepository] is the storage contract. Phase 2 ships a
/// SharedPreferences JSON implementation (no new dependencies while the
/// Phase 1 build is being stabilised); the SQLite/drift migration path
/// is documented in docs/PHASE2_REPORT.md and only replaces
/// [SharedPrefsProjectRepository], not this interface.
library;

import "dart:convert";
import "dart:math";

import "package:shared_preferences/shared_preferences.dart";

import "../calc/calc_result.dart";
import "project_models.dart";

abstract class ProjectRepository {
  Future<List<Project>> loadAll();
  Future<void> saveAll(List<Project> projects);
}

class SharedPrefsProjectRepository implements ProjectRepository {
  static const _key = "projects_v1";

  @override
  Future<List<Project>> loadAll() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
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

  @override
  Future<void> saveAll(List<Project> projects) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _key, jsonEncode(projects.map((p) => p.toJson()).toList()));
  }
}

/// In-memory repository for tests.
class InMemoryProjectRepository implements ProjectRepository {
  List<Project> _projects = const [];

  @override
  Future<List<Project>> loadAll() async => List.of(_projects);

  @override
  Future<void> saveAll(List<Project> projects) async {
    _projects = List.of(projects);
  }
}

String newProjectId() {
  final now = DateTime.now().microsecondsSinceEpoch;
  final rand = Random().nextInt(1 << 32).toRadixString(16);
  return "p${now.toRadixString(16)}$rand";
}

/// Pure list operations shared by the provider and tests.
List<Project> addCalculationTo(
    List<Project> projects, String projectId, String title, CalcResult result) {
  return projects.map((p) {
    if (p.id != projectId) return p;
    final entry = ProjectCalculation(
      id: newProjectId(),
      title: title,
      createdAt: DateTime.now(),
      result: result,
    );
    return p.copyWith(
      calculations: [entry, ...p.calculations],
      updatedAt: DateTime.now(),
    );
  }).toList();
}
