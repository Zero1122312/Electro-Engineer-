import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:intl/intl.dart" hide TextDirection;
import "../../core/l10n/app_strings.dart";
import "../../core/storage/saved_results_provider.dart";
import "../calculators/cable_sizing_screen.dart";
import "../power/power_home_screen.dart";
import "../lighting/lighting_home_screen.dart";
import "../panels/panels_home_screen.dart";
import "../calculators/widgets/result_view.dart";
import "../codes/codes_screen.dart";
import "../projects/projects_screen.dart";
import "../tools/tools_screen.dart";

class _Module {
  final String key;
  final IconData icon;
  final bool active;
  const _Module(this.key, this.icon, this.active);
}

const _modules = <_Module>[
  _Module("mod_codes", Icons.menu_book, true),
  _Module("mod_lighting", Icons.lightbulb_outline, true),
  _Module("mod_power", Icons.electrical_services, true),
  _Module("mod_cable", Icons.cable, true),
  _Module("mod_panel", Icons.dashboard_customize, true),
  _Module("mod_tools", Icons.handyman, true),
  _Module("mod_ai", Icons.smart_toy_outlined, false),
  _Module("mod_boq", Icons.receipt_long, false),
  _Module("mod_drawing", Icons.draw_outlined, false),
  _Module("mod_fire", Icons.fire_extinguisher_outlined, false),
  _Module("mod_site", Icons.construction, false),
  _Module("mod_project", Icons.folder_outlined, true),
];

class DashboardScreen extends ConsumerWidget {
  final VoidCallback onOpenAi;
  const DashboardScreen({super.key, required this.onOpenAi});

  void _openModule(BuildContext context, AppStrings s, _Module m) {
    Widget? screen;
    switch (m.key) {
      case "mod_codes":
        screen = const CodesScreen();
        break;
      case "mod_project":
        screen = const ProjectsScreen();
        break;
      case "mod_cable":
        screen = const CableSizingScreen();
        break;
      case "mod_lighting":
        screen = const LightingHomeScreen();
        break;
      case "mod_power":
        screen = const PowerHomeScreen();
        break;
      case "mod_panel":
        screen = const PanelsHomeScreen();
        break;
      case "mod_tools":
        screen = const ToolsScreen();
        break;
      case "mod_ai":
        onOpenAi();
        return;
    }
    if (screen != null) {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen!));
      return;
    }
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t("coming_soon")),
        content: Text(s.t("coming_soon_body")),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(s.t("close")),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final saved = ref.watch(savedResultsProvider);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.t("hub_title"))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(s.t("hub_welcome"), style: theme.textTheme.headlineSmall),
          const SizedBox(height: 4),
          Text(s.t("hub_welcome_sub"), style: theme.textTheme.bodyMedium),
          const SizedBox(height: 16),
          Card(
            color: theme.colorScheme.primaryContainer,
            child: ListTile(
              leading: const Icon(Icons.smart_toy_outlined, size: 32),
              title: Text(s.t("ai_card_title")),
              subtitle: Text(s.t("ai_card_sub")),
              trailing: const Icon(Icons.arrow_forward_ios, size: 16),
              onTap: onOpenAi,
            ),
          ),
          const SizedBox(height: 16),
          Text(s.t("modules_title"), style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
              childAspectRatio: 0.95,
            ),
            itemCount: _modules.length,
            itemBuilder: (ctx, i) {
              final m = _modules[i];
              return Card(
                child: InkWell(
                  onTap: () => _openModule(context, s, m),
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(m.icon, size: 28,
                            color: m.active
                                ? theme.colorScheme.primary
                                : theme.colorScheme.outline),
                        const SizedBox(height: 6),
                        Text(
                          s.t(m.key),
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                        if (m.active)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Chip(
                              label: Text(
                                  s.t(m.key == "mod_power"
                                      ? "phase5_badge"
                                      : (m.key == "mod_panel"
                                          ? "phase4_badge"
                                      : (m.key == "mod_lighting"
                                          ? "phase3_badge"
                                          : (m.key == "mod_codes" ||
                                                  m.key == "mod_project"
                                              ? "phase2_badge"
                                              : "phase1_badge")))),
                                  style: const TextStyle(fontSize: 10)),
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 16),
          Text(s.t("recent_title"), style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          if (saved.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(s.t("recent_empty")),
              ),
            )
          else
            ...saved.take(5).map((e) => Card(
                  child: ListTile(
                    leading: const Icon(Icons.calculate_outlined),
                    title: Text(e.title),
                    subtitle: Text(
                      "${DateFormat("yyyy-MM-dd HH:mm").format(e.timestamp)} • ${e.summary}",
                      textDirection: TextDirection.ltr,
                    ),
                    trailing: TextButton(
                      child: Text(s.t("view")),
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => Scaffold(
                              appBar: AppBar(title: Text(e.title)),
                              body: ListView(
                                padding: const EdgeInsets.all(16),
                                children: [
                                  ResultView(result: e.result, title: e.title),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                )),
        ],
      ),
    );
  }
}
