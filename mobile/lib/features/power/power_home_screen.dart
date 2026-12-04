import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";

import "../../core/l10n/app_strings.dart";
import "../calculators/load_schedule_screen.dart";
import "power_screens.dart";
import "sld_screen.dart";

/// Power distribution hub (Phase 5): load schedule (Phase 1) plus
/// transformer / generator / UPS sizing, PF correction, earthing and
/// single-line diagram generation from saved panels.
class PowerHomeScreen extends ConsumerWidget {
  const PowerHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);

    Widget card({
      required IconData icon,
      required String titleKey,
      required Widget screen,
      bool phase5 = true,
    }) {
      return Card(
        child: ListTile(
          leading: Icon(icon, size: 30),
          title: Text(s.t(titleKey)),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Chip(
                label: Text(s.t(phase5 ? "phase5_badge" : "phase1_badge"),
                    style: const TextStyle(fontSize: 10)),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
              ),
              const Icon(Icons.arrow_forward_ios, size: 14),
            ],
          ),
          onTap: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => screen)),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(s.t("power_title"))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(s.t("power_hub_sub"),
              style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 12),
          card(
            icon: Icons.list_alt_outlined,
            titleKey: "power_load_schedule",
            screen: const LoadScheduleScreen(),
            phase5: false,
          ),
          card(
            icon: Icons.transform_outlined,
            titleKey: "power_transformer",
            screen: const TransformerScreen(),
          ),
          card(
            icon: Icons.power_outlined,
            titleKey: "power_generator",
            screen: const GeneratorScreen(),
          ),
          card(
            icon: Icons.battery_charging_full_outlined,
            titleKey: "power_ups",
            screen: const UpsScreen(),
          ),
          card(
            icon: Icons.tune_outlined,
            titleKey: "power_pf",
            screen: const PfCorrectionScreen(),
          ),
          card(
            icon: Icons.flash_on_outlined,
            titleKey: "power_earthing",
            screen: const EarthingScreen(),
          ),
          card(
            icon: Icons.account_tree_outlined,
            titleKey: "power_sld",
            screen: const SldScreen(),
          ),
        ],
      ),
    );
  }
}
