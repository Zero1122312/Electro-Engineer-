import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";

import "../../core/calc/calc_result.dart";
import "../../core/l10n/app_strings.dart";
import "../../core/projects/projects_provider.dart";
import "projects_screen.dart";

/// "Save to project" action for a calculation result (Phase 2).
/// Opens a project picker; can create a project inline.
class SaveToProjectButton extends ConsumerWidget {
  final CalcResult result;
  final String title;
  const SaveToProjectButton(
      {super.key, required this.result, required this.title});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    return OutlinedButton.icon(
      icon: const Icon(Icons.folder_outlined),
      label: Text(s.t("save_to_project")),
      onPressed: () async {
        final projects = ref.read(projectsProvider);
        final chosen = await showModalBottomSheet<String>(
          context: context,
          builder: (ctx) => SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(title: Text(s.t("choose_project"))),
                ...projects.map((p) => ListTile(
                      leading: const Icon(Icons.folder_outlined),
                      title: Text(p.name),
                      onTap: () => Navigator.of(ctx).pop(p.id),
                    )),
                ListTile(
                  leading: const Icon(Icons.add),
                  title: Text(s.t("project_create")),
                  onTap: () => Navigator.of(ctx).pop("__create__"),
                ),
              ],
            ),
          ),
        );
        if (chosen == null || !context.mounted) return;
        String? projectId = chosen;
        if (chosen == "__create__") {
          final created = await showProjectForm(context, ref);
          projectId = created?.id;
          if (projectId == null) return;
        }
        await ref
            .read(projectsProvider.notifier)
            .addCalculation(projectId, title, result);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(s.t("saved_to_project"))),
          );
        }
      },
    );
  }
}
