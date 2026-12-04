/// Riverpod state for saved projects (Phase 2).
library;

import "package:flutter_riverpod/flutter_riverpod.dart";

import "../calc/calc_result.dart";
import "project_models.dart";
import "project_repository.dart";

final projectRepositoryProvider = Provider<ProjectRepository>(
    (ref) => SharedPrefsProjectRepository());

class ProjectsNotifier extends StateNotifier<List<Project>> {
  final ProjectRepository _repo;
  late final Future<void> _ready;

  ProjectsNotifier(this._repo) : super(const []) {
    _ready = _load();
  }

  Future<void> _load() async {
    final loaded = await _repo.loadAll();
    // Merge-safe: never clobber projects created while loading.
    final createdDuringLoad =
        state.where((p) => !loaded.any((l) => l.id == p.id)).toList();
    state = [...createdDuringLoad, ...loaded];
  }

  Future<Project> create({
    required String name,
    String client = "",
    String site = "",
    String jurisdiction = "EG",
    String standardEditionId = "",
  }) async {
    await _ready;
    final now = DateTime.now();
    final project = Project(
      id: newProjectId(),
      name: name,
      client: client,
      site: site,
      jurisdiction: jurisdiction,
      standardEditionId: standardEditionId,
      createdAt: now,
      updatedAt: now,
    );
    state = [project, ...state];
    await _repo.saveAll(state);
    return project;
  }

  Future<void> update(Project project) async {
    await _ready;
    state = [
      for (final p in state)
        if (p.id == project.id)
          project.copyWith(updatedAt: DateTime.now())
        else
          p
    ];
    await _repo.saveAll(state);
  }

  Future<void> delete(String projectId) async {
    await _ready;
    state = state.where((p) => p.id != projectId).toList();
    await _repo.saveAll(state);
  }

  Future<void> addCalculation(
      String projectId, String title, CalcResult result) async {
    await _ready;
    state = addCalculationTo(state, projectId, title, result);
    await _repo.saveAll(state);
  }

  Future<void> removeCalculation(String projectId, String calculationId) async {
    await _ready;
    state = [
      for (final p in state)
        if (p.id == projectId)
          p.copyWith(
            calculations:
                p.calculations.where((c) => c.id != calculationId).toList(),
            updatedAt: DateTime.now(),
          )
        else
          p
    ];
    await _repo.saveAll(state);
  }
}

final projectsProvider =
    StateNotifierProvider<ProjectsNotifier, List<Project>>(
        (ref) => ProjectsNotifier(ref.watch(projectRepositoryProvider)));
