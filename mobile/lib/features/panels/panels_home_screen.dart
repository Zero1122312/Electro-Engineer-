import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:intl/intl.dart" hide TextDirection;

import "../../core/calc/panel_design.dart";
import "../../core/l10n/app_strings.dart";
import "../../core/panels/panel_models.dart";
import "../../core/panels/panel_repository.dart";
import "panel_editor_screen.dart";
import "widgets/panel_front.dart";
import "widgets/panel_front_layout.dart";

/// Saved panels list (Phase 4). Panels can also be saved as calculation
/// results into Phase 2 projects from the results screen.
class PanelsHomeScreen extends ConsumerWidget {
  const PanelsHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final panels = ref.watch(panelsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(s.t("panel_title"))),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: Text(s.t("panel_new")),
        onPressed: () {
          final panel = SavedPanel(
            id: newPanelId(),
            config: const PanelConfig(name: "DB-1"),
            circuits: const [
              PanelCircuit(
                  name: "Lighting", loadKw: 2.3, pf: 0.95, phases: 1,
                  phase: "L1", lengthM: 30, breakerCurve: "B", rcdMa: 30),
            ],
            updatedAt: DateTime.now(),
          );
          Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => PanelEditorScreen(panel: panel)));
        },
      ),
      body: panels.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text("$e")),
        data: (list) {
          if (list.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(s.t("panel_empty"), textAlign: TextAlign.center),
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(s.t("panel_list_title"),
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              ...list.map((p) => Card(
                    child: ListTile(
                      leading: PanelFrontThumbnail(
                        layout: PanelFrontLayout.fromPanel(p),
                        strings: s,
                      ),
                      title: Text(p.config.name),
                      subtitle: Text(
                        "${p.circuits.length} ${s.t("panel_circuits")} • "
                        "${DateFormat("yyyy-MM-dd").format(p.updatedAt)}",
                        textDirection: TextDirection.ltr,
                      ),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline),
                        tooltip: s.t("panel_delete"),
                        onPressed: () =>
                            ref.read(panelsProvider.notifier).remove(p.id),
                      ),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                            builder: (_) => PanelEditorScreen(panel: p)),
                      ),
                    ),
                  )),
            ],
          );
        },
      ),
    );
  }
}
