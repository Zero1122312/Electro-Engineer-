import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";

import "../../core/calc/drawing.dart";
import "../../core/drawing/plan_repository.dart";
import "../../core/l10n/app_strings.dart";
import "../../core/visuals/device_illustrations.dart";
import "drawing_editor_screen.dart";

/// Drawing Studio hub (Phase 9): saved floor plans, new-plan and
/// sample-plan entry points into the 2D editor.
class DrawingHomeScreen extends ConsumerWidget {
  const DrawingHomeScreen({super.key});

  Future<void> _newPlan(BuildContext context, WidgetRef ref, AppStrings s) async {
    final nameC = TextEditingController(text: "Plan");
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t("drawing_new_plan")),
        content: TextField(
          controller: nameC,
          decoration: InputDecoration(labelText: s.t("drawing_plan_name")),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(s.t("close"))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(s.t("drawing_new_plan"))),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final plan = FloorPlan(
      name: nameC.text.trim().isEmpty ? "Plan" : nameC.text.trim(),
      rooms: const [
        PlanRoom(
          id: "R1",
          name: "Room 1",
          lengthM: 5,
          widthM: 4,
          ceilingHeightM: 3.0,
          useType: "office",
          targetLux: 500,
          u0Target: 0.6,
        ),
      ],
      panels: const [PlanPanel(id: "P1", name: "DB-1", x: 0.5, y: 0.5)],
      circuits: const [
        PlanCircuit(id: "C1", panelId: "P1", name: "Lighting", breakerInA: 10),
      ],
    );
    final stored = await ref.read(plansProvider.notifier).create(plan);
    if (!context.mounted) return;
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => DrawingEditorScreen(stored: stored)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final plans = ref.watch(plansProvider);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.t("drawing_title"))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(children: [
            const ModuleIllustration(kind: "drawing", size: 46),
            const SizedBox(width: 12),
            Expanded(
              child: Text(s.t("drawing_hub_sub"),
                  style: theme.textTheme.bodyMedium),
            ),
            Chip(
              label: Text(s.t("phase9_badge"),
                  style: const TextStyle(fontSize: 10)),
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
            ),
          ]),
          const SizedBox(height: 16),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(
              icon: const Icon(Icons.add),
              label: Text(s.t("drawing_new_plan")),
              onPressed: () => _newPlan(context, ref, s),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.science_outlined),
              label: Text(s.t("drawing_sample_plan")),
              onPressed: () async {
                final stored =
                    await ref.read(plansProvider.notifier).create(samplePlan());
                if (!context.mounted) return;
                Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => DrawingEditorScreen(stored: stored)));
              },
            ),
          ]),
          const SizedBox(height: 16),
          if (plans.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(s.t("drawing_no_plans")),
              ),
            )
          else
            for (final stored in plans)
              Card(
                child: ListTile(
                  leading: const ModuleIllustration(kind: "drawing", size: 38),
                  title: Text(stored.plan.name),
                  subtitle: Text(
                    "${stored.plan.rooms.length} ${s.t("val_room_count")} · "
                    "${stored.plan.devices.length} ${s.t("val_device_count")} · "
                    "${stored.plan.circuits.length} ${s.t("val_circuit_count")}",
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.delete_outline),
                        tooltip: s.t("drawing_delete"),
                        onPressed: () =>
                            ref.read(plansProvider.notifier).delete(stored.id),
                      ),
                      const Icon(Icons.arrow_forward_ios, size: 14),
                    ],
                  ),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => DrawingEditorScreen(stored: stored))),
                ),
              ),
        ],
      ),
    );
  }
}
