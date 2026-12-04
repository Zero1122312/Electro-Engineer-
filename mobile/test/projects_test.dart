import "package:electro_engineer/core/calc/calc_result.dart";
import "package:electro_engineer/core/projects/project_models.dart";
import "package:electro_engineer/core/projects/project_repository.dart";
import "package:electro_engineer/core/projects/projects_provider.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:flutter_test/flutter_test.dart";

CalcResult _sampleResult() => const CalcResult(
      calculator: "voltage_drop",
      inputs: {"current_a": "40 A"},
      values: {"vd_v": 6.649, "vd_percent": 1.662},
      steps: ["step"],
      assumptions: [],
      warningKeys: [],
      references: [],
      ok: true,
    );

void main() {
  group("Project model", () {
    test("JSON round-trip preserves calculations and clause refs", () {
      final now = DateTime(2026, 12, 4);
      final project = Project(
        id: "p1",
        name: "Hospital",
        client: "Client",
        site: "Cairo",
        jurisdiction: "EG",
        standardEditionId: "eg-code",
        createdAt: now,
        updatedAt: now,
        calculations: [
          ProjectCalculation(
            id: "c1",
            title: "Feeder",
            createdAt: now,
            result: _sampleResult(),
          ),
        ],
      );
      final restored = Project.fromJson(project.toJson());
      expect(restored.name, "Hospital");
      expect(restored.standardEditionId, "eg-code");
      expect(restored.calculations.single.result.values["vd_v"], 6.649);
    });
  });

  group("ProjectsNotifier with in-memory repository", () {
    test("create, add calculation, delete", () async {
      final repo = InMemoryProjectRepository();
      final container = ProviderContainer(overrides: [
        projectRepositoryProvider.overrideWithValue(repo),
      ]);
      addTearDown(container.dispose);
      final notifier = container.read(projectsProvider.notifier);

      final project = await notifier.create(
        name: "Tower B",
        jurisdiction: "SA",
        standardEditionId: "sbc-401",
      );
      expect(container.read(projectsProvider).length, 1);

      await notifier.addCalculation(project.id, "VD check", _sampleResult());
      final updated = container.read(projectsProvider).single;
      expect(updated.calculations.length, 1);
      expect(updated.calculations.single.title, "VD check");

      // Persistence round-trip through the repository.
      final reloaded = await repo.loadAll();
      expect(reloaded.single.calculations.length, 1);

      await notifier.removeCalculation(
          project.id, updated.calculations.single.id);
      expect(
          container.read(projectsProvider).single.calculations, isEmpty);

      await notifier.delete(project.id);
      expect(container.read(projectsProvider), isEmpty);
    });

    test("addCalculationTo only touches the target project", () {
      final now = DateTime(2026, 12, 4);
      final projects = [
        Project(id: "a", name: "A", createdAt: now, updatedAt: now),
        Project(id: "b", name: "B", createdAt: now, updatedAt: now),
      ];
      final out = addCalculationTo(projects, "b", "T", _sampleResult());
      expect(out[0].calculations, isEmpty);
      expect(out[1].calculations.length, 1);
    });
  });
}
