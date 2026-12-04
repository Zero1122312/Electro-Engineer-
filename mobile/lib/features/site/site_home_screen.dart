import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";

import "../../core/l10n/app_strings.dart";
import "../../core/visuals/device_illustrations.dart";
import "site_records_screen.dart";
import "site_screens.dart";

/// Site & Testing hub (Phase 7): insulation, loop impedance, RCD,
/// earth electrode and continuity evaluators, the test-session
/// recorder with certificate export, and the commissioning
/// checklist runner.
class SiteHomeScreen extends ConsumerWidget {
  const SiteHomeScreen({super.key});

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
                label: Text(s.t("phase7_badge"),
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
      appBar: AppBar(title: Text(s.t("site_title"))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(s.t("site_hub_sub"),
              style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 12),
          card(
            illustration: "insulation",
            titleKey: "site_insulation",
            screen: const InsulationTestScreen(),
          ),
          card(
            illustration: "loop_test",
            titleKey: "site_loop",
            screen: const LoopImpedanceTestScreen(),
          ),
          card(
            illustration: "rcd",
            titleKey: "site_rcd",
            screen: const RcdTestScreen(),
          ),
          card(
            illustration: "earth_test",
            titleKey: "site_earth",
            screen: const EarthElectrodeTestScreen(),
          ),
          card(
            illustration: "continuity",
            titleKey: "site_continuity",
            screen: const ContinuityTestScreen(),
          ),
          card(
            illustration: "records",
            titleKey: "site_records",
            screen: const SiteRecordsScreen(),
          ),
          card(
            illustration: "checklist",
            titleKey: "site_checklist",
            screen: const SiteChecklistScreen(),
          ),
        ],
      ),
    );
  }
}
