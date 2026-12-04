/// Shared one-tap sample-project loader (Phase 12).
library;

import "package:flutter_riverpod/flutter_riverpod.dart";

import "../../core/l10n/app_strings.dart";
import "../../core/launch/sample_project.dart";
import "../../core/projects/project_models.dart";
import "../../core/projects/projects_provider.dart";

/// Load (or return the existing) sample project. Idempotent by name.
Future<Project> loadSampleProject(WidgetRef ref) async {
  final s = ref.read(stringsProvider);
  final name = s.t("sample_project_name");
  final existing =
      ref.read(projectsProvider).where((p) => isSampleProject(p, name));
  if (existing.isNotEmpty) return existing.first;

  final notifier = ref.read(projectsProvider.notifier);
  final created = await notifier.create(
    name: name,
    client: s.t("sample_project_client"),
    site: s.t("sample_project_site"),
    jurisdiction: "EG",
    standardEditionId: "eg-code",
  );
  final built = buildSampleProject(
    id: created.id,
    now: created.createdAt,
    name: name,
    client: s.t("sample_project_client"),
    site: s.t("sample_project_site"),
  );
  await notifier.update(built);
  return built;
}
