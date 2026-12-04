import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";

import "../../core/l10n/app_strings.dart";
import "../../core/visuals/device_illustrations.dart";
import "detector_layout_screen.dart";
import "fire_screens.dart";

/// Fire & ELV hub (Phase 6): detector layout, loop design, fire-alarm
/// battery, sounder coverage, CCTV budget, access-control budget and
/// structured cabling / PoE checks.
class FireHomeScreen extends ConsumerWidget {
  const FireHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);

    Widget card({
      required String illustration,
      required String titleKey,
      required Widget screen,
    }) {
      return Card(
        child: ListTile(
          leading: ModuleIllustration(kind: illustration, size: 44, semanticsLabel: s.t(titleKey)),
          title: Text(s.t(titleKey)),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Chip(
                label: Text(s.t("phase6_badge"),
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
      appBar: AppBar(title: Text(s.t("fire_title"))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(s.t("fire_hub_sub"),
              style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 12),
          card(
            illustration: "detector",
            titleKey: "fire_detector",
            screen: const DetectorLayoutScreen(),
          ),
          card(
            illustration: "loop",
            titleKey: "fire_loop_t",
            screen: const FireLoopScreen(),
          ),
          card(
            illustration: "battery",
            titleKey: "fire_battery_t",
            screen: const FireBatteryScreen(),
          ),
          card(
            illustration: "sounder",
            titleKey: "fire_sounder_t",
            screen: const SounderScreen(),
          ),
          card(
            illustration: "cctv",
            titleKey: "fire_cctv",
            screen: const CctvScreen(),
          ),
          card(
            illustration: "access",
            titleKey: "fire_access",
            screen: const AccessControlScreen(),
          ),
          card(
            illustration: "cabling",
            titleKey: "fire_cabling",
            screen: const CablingScreen(),
          ),
        ],
      ),
    );
  }
}
