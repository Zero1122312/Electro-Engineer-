import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:intl/intl.dart" hide TextDirection;

import "../../core/codes/codes_repository.dart";
import "../../core/l10n/app_strings.dart";
import "../../core/projects/projects_provider.dart";
import "../calculators/widgets/result_view.dart";
import "pm_sections.dart";
import "projects_screen.dart";

/// Project detail: metadata, governing standard, saved calculations.
class ProjectDetailScreen extends ConsumerWidget {
  final String projectId;
  const ProjectDetailScreen({super.key, required this.projectId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final projects = ref.watch(projectsProvider);
    final project = projects.where((p) => p.id == projectId).firstOrNull;
    if (project == null) {
      return Scaffold(
        appBar: AppBar(title: Text(s.t("projects_title"))),
        body: Center(child: Text(s.t("projects_empty"))),
      );
    }
    final dataset = ref.watch(codesDatasetProvider).valueOrNull;
    final standard = dataset?.standardById(project.standardEditionId);
    return Scaffold(
      appBar: AppBar(
        title: Text(project.name),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            tooltip: s.t("edit"),
            onPressed: () => showProjectForm(context, ref, existing: project),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: s.t("delete"),
            onPressed: () async {
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: Text(s.t("project_delete")),
                  content: Text(s.t("project_delete_confirm")),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(ctx).pop(false),
                      child: Text(s.t("cancel")),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.of(ctx).pop(true),
                      child: Text(s.t("delete")),
                    ),
                  ],
                ),
              );
              if (confirmed == true) {
                await ref.read(projectsProvider.notifier).delete(project.id);
                if (context.mounted) Navigator.of(context).pop();
              }
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (project.client.isNotEmpty)
                    _row(s.t("project_client"), project.client),
                  if (project.site.isNotEmpty)
                    _row(s.t("project_site"), project.site),
                  _row(s.t("project_jurisdiction"), project.jurisdiction,
                      ltr: true),
                  if (standard != null)
                    _row(s.t("project_standard"),
                        "${standard.code} — ${standard.edition}",
                        ltr: true),
                  _row(
                      s.t("project_calculations"),
                      "${project.calculations.length}",
                      ltr: true),
                ],
              ),
            ),
          ),
          PmSections(project: project),
          const SizedBox(height: 16),
          Text(s.t("project_calculations"),
              style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          if (project.calculations.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(s.t("project_no_calculations")),
              ),
            )
          else
            ...project.calculations.map((entry) => Card(
                  child: ListTile(
                    leading: Icon(entry.result.ok
                        ? Icons.check_circle_outline
                        : Icons.warning_amber_outlined),
                    title: Text(entry.title),
                    subtitle: Text(
                      DateFormat("yyyy-MM-dd HH:mm").format(entry.createdAt),
                      textDirection: TextDirection.ltr,
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline),
                      tooltip: s.t("delete"),
                      onPressed: () => ref
                          .read(projectsProvider.notifier)
                          .removeCalculation(project.id, entry.id),
                    ),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => Scaffold(
                          appBar: AppBar(title: Text(entry.title)),
                          body: ListView(
                            padding: const EdgeInsets.all(16),
                            children: [
                              ResultView(
                                  result: entry.result, title: entry.title),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                )),
        ],
      ),
    );
  }

  Widget _row(String label, String value, {bool ltr = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
                width: 140,
                child: Text(label,
                    style: const TextStyle(fontWeight: FontWeight.bold))),
            Expanded(
              child:
                  Text(value, textDirection: ltr ? TextDirection.ltr : null),
            ),
          ],
        ),
      );
}
