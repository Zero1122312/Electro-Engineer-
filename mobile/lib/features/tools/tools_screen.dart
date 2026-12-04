import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "../../core/l10n/app_strings.dart";
import "../calculators/cable_sizing_screen.dart";
import "../calculators/lighting_screen.dart";
import "../calculators/load_schedule_screen.dart";
import "../calculators/voltage_drop_screen.dart";

class ToolsScreen extends ConsumerWidget {
  const ToolsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final items = <(IconData, String, String, Widget)>[
      (Icons.cable, s.t("calc_cable"), s.t("calc_cable_desc"),
          const CableSizingScreen()),
      (Icons.trending_down, s.t("calc_vd"), s.t("calc_vd_desc"),
          const VoltageDropScreen()),
      (Icons.list_alt, s.t("calc_loads"), s.t("calc_loads_desc"),
          const LoadScheduleScreen()),
      (Icons.lightbulb_outline, s.t("calc_lighting"),
          s.t("calc_lighting_desc"), const LightingScreen()),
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
                  leading: Icon(it.$1, size: 30),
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
