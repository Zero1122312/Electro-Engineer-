import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";

import "../../core/l10n/app_strings.dart";
import "../../core/projects/project_models.dart";
import "../../core/projects/projects_provider.dart";
import "../../core/visuals/device_illustrations.dart";
import "boq_screens.dart";

/// BOQ & Reports hub (Phase 8): pick a saved project, then run the
/// quantity takeoff / priced BOQ, the cable schedule, or build the
/// combined report pack from its saved calculations.
class BoqHomeScreen extends ConsumerStatefulWidget {
  const BoqHomeScreen({super.key});

  @override
  ConsumerState<BoqHomeScreen> createState() => _BoqHomeScreenState();
}

class _BoqHomeScreenState extends ConsumerState<BoqHomeScreen> {
  String? _projectId;

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final projects = ref.watch(projectsProvider);
    Project? project;
    for (final p in projects) {
      if (p.id == _projectId) project = p;
    }
    project ??= projects.isEmpty ? null : projects.first;

    Widget card({
      required String titleKey,
      required Widget screen,
      required bool enabled,
    }) {
      return Card(
        child: ListTile(
          leading: ModuleIllustration(
              kind: "boq", size: 44, semanticsLabel: s.t(titleKey)),
          title: Text(s.t(titleKey)),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Chip(
                label: Text(s.t("phase8_badge"),
                    style: const TextStyle(fontSize: 10)),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
              ),
              const Icon(Icons.arrow_forward_ios, size: 14),
            ],
          ),
          enabled: enabled,
          onTap: enabled
              ? () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => screen))
              : null,
        ),
      );
    }

    final hasCalcs = project != null && project.calculations.isNotEmpty;
    return Scaffold(
      appBar: AppBar(title: Text(s.t("boq_title"))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(s.t("boq_hub_sub"),
              style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 12),
          if (projects.isEmpty)
            Text(s.t("boq_no_projects"))
          else ...[
            DropdownButtonFormField<String>(
              initialValue: project!.id,
              decoration: InputDecoration(labelText: s.t("boq_pick_project")),
              items: [
                for (final p in projects)
                  DropdownMenuItem(value: p.id, child: Text(p.name)),
              ],
              onChanged: (id) => setState(() => _projectId = id),
            ),
            const SizedBox(height: 8),
            if (!hasCalcs) Text(s.t("boq_no_calculations")),
            const SizedBox(height: 12),
            card(
              titleKey: "boq_takeoff",
              screen: BoqScreen(project: project),
              enabled: hasCalcs,
            ),
            card(
              titleKey: "boq_cable_schedule",
              screen: CableScheduleScreen(project: project),
              enabled: hasCalcs,
            ),
            card(
              titleKey: "boq_report_pack",
              screen: ReportPackScreen(project: project),
              enabled: hasCalcs,
            ),
          ],
        ],
      ),
    );
  }
}
