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

  Future<void> _patchPm(
      String projectId, Project Function(Project) patch) async {
    await _ready;
    state = [
      for (final p in state)
        if (p.id == projectId) patch(p).copyWith(updatedAt: DateTime.now()) else p
    ];
    await _repo.saveAll(state);
  }

  Future<void> saveTask(String projectId, PmTask task) => _patchPm(projectId,
      (p) => p.copyWith(tasks: [
            for (final t in p.tasks)
              if (t.id == task.id) task else t,
            if (!p.tasks.any((t) => t.id == task.id)) task,
          ]));

  Future<void> deleteTask(String projectId, String taskId) => _patchPm(
      projectId,
      (p) => p.copyWith(
          tasks: p.tasks.where((t) => t.id != taskId).toList()));

  Future<void> saveMilestone(String projectId, PmMilestone milestone) =>
      _patchPm(projectId,
          (p) => p.copyWith(milestones: [
                for (final m in p.milestones)
                  if (m.id == milestone.id) milestone else m,
                if (!p.milestones.any((m) => m.id == milestone.id)) milestone,
              ]));

  Future<void> deleteMilestone(String projectId, String milestoneId) =>
      _patchPm(projectId,
          (p) => p.copyWith(
              milestones:
                  p.milestones.where((m) => m.id != milestoneId).toList()));

  Future<void> saveSiteProgress(String projectId, PmSiteProgress entry) =>
      _patchPm(projectId,
          (p) => p.copyWith(siteProgress: [
                for (final e in p.siteProgress)
                  if (e.id == entry.id) entry else e,
                if (!p.siteProgress.any((e) => e.id == entry.id)) entry,
              ]));

  Future<void> deleteSiteProgress(String projectId, String entryId) =>
      _patchPm(projectId,
          (p) => p.copyWith(
              siteProgress:
                  p.siteProgress.where((e) => e.id != entryId).toList()));

  Future<void> setPendingSignoffs(String projectId, List<int> rows) =>
      _patchPm(projectId, (p) => p.copyWith(pendingSignoffs: rows));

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
