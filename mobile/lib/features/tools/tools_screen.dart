import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "../../core/l10n/app_strings.dart";
import "../../core/visuals/device_illustrations.dart";
import "../calculators/cable_sizing_screen.dart";
import "../calculators/earth_fault_loop_screen.dart";
import "../calculators/lighting_screen.dart";
import "../calculators/load_schedule_screen.dart";
import "../calculators/voltage_drop_screen.dart";

class ToolsScreen extends ConsumerWidget {
  const ToolsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final items = <(String, String, String, Widget)>[
      ("cable", s.t("calc_cable"), s.t("calc_cable_desc"),
          const CableSizingScreen()),
      ("vd", s.t("calc_vd"), s.t("calc_vd_desc"),
          const VoltageDropScreen()),
      ("load", s.t("calc_loads"), s.t("calc_loads_desc"),
          const LoadScheduleScreen()),
      ("lighting", s.t("calc_lighting"),
          s.t("calc_lighting_desc"), const LightingScreen()),
      ("panel", s.t("calc_zs"), s.t("calc_zs_desc"),
          const EarthFaultLoopScreen()),
    ];
    return Scaffold(
      appBar: AppBar(title: Text(s.t("tools_title"))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(s.t("tools_sub"),
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          ...items.map((it) => Card(
                child: ListTile(
                  leading: ModuleIllustration(kind: it.$1, size: 44, semanticsLabel: it.$2),
                  title: Text(it.$2),
                  subtitle: Text(it.$3),
                  trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                  onTap: () => Navigator.of(context)
                      .push(MaterialPageRoute(builder: (_) => it.$4)),
                ),
              )),
        ],
      ),
    );
  }
}
