import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:intl/intl.dart" hide TextDirection;

import "../../core/codes/codes_repository.dart";
import "../../core/l10n/app_strings.dart";
import "../../core/projects/project_models.dart";
import "../../core/projects/projects_provider.dart";
import "project_detail_screen.dart";

/// Saved projects (Phase 2): list, create, edit, delete.
class ProjectsScreen extends ConsumerWidget {
  const ProjectsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final projects = ref.watch(projectsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(s.t("projects_title"))),
      body: projects.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.folder_outlined, size: 72),
                    const SizedBox(height: 16),
                    Text(s.t("projects_empty"), textAlign: TextAlign.center),
                  ],
                ),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: projects.length,
              itemBuilder: (ctx, i) {
                final p = projects[i];
                return Card(
                  child: ListTile(
                    leading: const Icon(Icons.folder_outlined),
                    title: Text(p.name),
                    subtitle: Text(
                      "${p.jurisdiction} • ${p.calculations.length} ${s.t("project_calculations_count")} • "
                      "${DateFormat("yyyy-MM-dd").format(p.updatedAt)}",
                      textDirection: TextDirection.ltr,
                    ),
                    trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                          builder: (_) => ProjectDetailScreen(projectId: p.id)),
                    ),
                  ),
                );
              },
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showProjectForm(context, ref),
        icon: const Icon(Icons.add),
        label: Text(s.t("project_create")),
      ),
    );
  }
}

/// Create/edit project dialog. Returns the saved project (create mode).
Future<Project?> showProjectForm(BuildContext context, WidgetRef ref,
    {Project? existing}) async {
  final s = ref.read(stringsProvider);
  final nameCtrl = TextEditingController(text: existing?.name ?? "");
  final clientCtrl = TextEditingController(text: existing?.client ?? "");
  final siteCtrl = TextEditingController(text: existing?.site ?? "");
  var jurisdiction = existing?.jurisdiction ?? "EG";
  var standardId = existing?.standardEditionId ?? "";
  final dataset = ref.read(codesDatasetProvider).valueOrNull;

  final saved = await showDialog<Project>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: Text(existing == null
            ? s.t("project_create")
            : s.t("project_edit")),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: InputDecoration(labelText: s.t("project_name")),
              ),
              TextField(
                controller: clientCtrl,
                decoration: InputDecoration(labelText: s.t("project_client")),
              ),
              TextField(
                controller: siteCtrl,
                decoration: InputDecoration(labelText: s.t("project_site")),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: jurisdiction,
                decoration:
                    InputDecoration(labelText: s.t("project_jurisdiction")),
                items: [
                  DropdownMenuItem(
                      value: "EG", child: Text(s.t("codes_country_eg"))),
                  DropdownMenuItem(
                      value: "SA", child: Text(s.t("codes_country_sa"))),
                  DropdownMenuItem(
                      value: "INT", child: Text(s.t("codes_country_int"))),
                ],
                onChanged: (v) => setState(() => jurisdiction = v ?? "EG"),
              ),
              if (dataset != null)
                DropdownButtonFormField<String>(
                  initialValue: standardId.isEmpty ? null : standardId,
                  decoration:
                      InputDecoration(labelText: s.t("project_standard")),
                  items: [
                    for (final std in dataset.standards)
                      DropdownMenuItem(
                          value: std.id,
                          child: Text(std.code,
                              textDirection: TextDirection.ltr)),
                  ],
                  onChanged: (v) => setState(() => standardId = v ?? ""),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(s.t("cancel")),
          ),
          FilledButton(
            onPressed: () async {
              if (nameCtrl.text.trim().isEmpty) return;
              final notifier = ref.read(projectsProvider.notifier);
              Project result;
              if (existing == null) {
                result = await notifier.create(
                  name: nameCtrl.text.trim(),
                  client: clientCtrl.text.trim(),
                  site: siteCtrl.text.trim(),
                  jurisdiction: jurisdiction,
                  standardEditionId: standardId,
                );
              } else {
                result = existing.copyWith(
                  name: nameCtrl.text.trim(),
                  client: clientCtrl.text.trim(),
                  site: siteCtrl.text.trim(),
                  jurisdiction: jurisdiction,
                  standardEditionId: standardId,
                );
                await notifier.update(result);
              }
              if (ctx.mounted) Navigator.of(ctx).pop(result);
            },
            child: Text(s.t("save")),
          ),
        ],
      ),
    ),
  );
  nameCtrl.dispose();
  clientCtrl.dispose();
  siteCtrl.dispose();
  return saved;
}
