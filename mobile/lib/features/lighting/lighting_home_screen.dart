import "package:flutter/material.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";

import "../../core/l10n/app_strings.dart";
import "../calculators/lighting_screen.dart";
import "emergency_screen.dart";
import "layout_screen.dart";
import "luminaire_picker_screen.dart";
import "point_grid_screen.dart";

/// Lighting module hub (Phase 3): lumen method, point-by-point grid,
/// layout assistant, emergency lighting and the luminaire database.
class LightingHomeScreen extends ConsumerWidget {
  const LightingHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);

    Widget card({
      required IconData icon,
      required String titleKey,
      required String descKey,
      required Widget screen,
      bool phase3 = true,
    }) {
      return Card(
        child: ListTile(
          leading: Icon(icon, size: 30),
          title: Text(s.t(titleKey)),
          subtitle: Text(s.t(descKey)),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Chip(
                label: Text(s.t(phase3 ? "phase3_badge" : "phase1_badge"),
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
      appBar: AppBar(title: Text(s.t("lighting_home_title"))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          card(
            icon: Icons.grid_on_outlined,
            titleKey: "lighting_point",
            descKey: "lighting_point_desc",
            screen: const PointGridScreen(),
          ),
          card(
            icon: Icons.auto_awesome_mosaic_outlined,
            titleKey: "lighting_layout",
            descKey: "lighting_layout_desc",
            screen: const LayoutScreen(),
          ),
          card(
            icon: Icons.emergency_outlined,
            titleKey: "lighting_emergency",
            descKey: "lighting_emergency_desc",
            screen: const EmergencyScreen(),
          ),
          card(
            icon: Icons.lightbulb_outlined,
            titleKey: "lighting_database",
            descKey: "lighting_database_desc",
            screen: const LuminairePickerScreen(),
          ),
          card(
            icon: Icons.calculate_outlined,
            titleKey: "lighting_lumen",
            descKey: "lighting_lumen_desc",
            screen: const LightingScreen(),
            phase3: false,
          ),
        ],
      ),
    );
  }
}
