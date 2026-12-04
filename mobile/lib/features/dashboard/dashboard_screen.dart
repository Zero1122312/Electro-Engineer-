import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:intl/intl.dart" hide TextDirection;
import "../../core/l10n/app_strings.dart";
import "../../core/storage/saved_results_provider.dart";
import "../../core/visuals/device_illustrations.dart";
import "../calculators/cable_sizing_screen.dart";
import "../power/power_home_screen.dart";
import "../fire/fire_home_screen.dart";
import "../boq/boq_home_screen.dart";
import "../drawing/drawing_home_screen.dart";
import "../site/site_home_screen.dart";
import "../lighting/lighting_home_screen.dart";
import "../panels/panels_home_screen.dart";
import "../calculators/widgets/result_view.dart";
import "../codes/codes_screen.dart";
import "../launch/empty_state.dart";
import "../projects/projects_screen.dart";
import "../tools/tools_screen.dart";

class _Module {
  final String key;
  final String illustration;
  final bool active;
  const _Module(this.key, this.illustration, this.active);
}

const _modules = <_Module>[
  _Module("mod_codes", "codes", true),
  _Module("mod_lighting", "lighting", true),
  _Module("mod_power", "power", true),
  _Module("mod_cable", "cable", true),
  _Module("mod_panel", "panel", true),
  _Module("mod_tools", "tools", true),
  _Module("mod_ai", "ai", true),
  _Module("mod_boq", "boq", true),
  _Module("mod_drawing", "drawing", true),
  _Module("mod_fire", "fire", true),
  _Module("mod_site", "site", true),
  _Module("mod_project", "project", true),
];

String _illustrationForCalculator(String calculator) {
  return switch (calculator) {
    "cable_sizing" => "cable",
    "voltage_drop" => "vd",
    "load_schedule" => "load",
    "lighting" || "lighting_point_grid" || "lighting_layout" => "lighting",
    "emergency_lighting" => "emergency",
    "fault_level" || "panel_design" => "panel",
    "transformer_sizing" => "transformer",
    "generator_sizing" => "generator",
    "ups_sizing" || "fire_battery" => "ups",
    "pf_correction" => "pf",
    "earthing" || "earth_electrode_test" => "earthing",
    "sld_generation" => "sld",
    "detector_layout" => "detector",
    "fire_loop" => "loop",
    "sounder_coverage" => "sounder",
    "cctv_budget" => "cctv",
    "access_control" => "access",
    "structured_cabling" => "cabling",
    "insulation_test" => "insulation",
    "loop_impedance_test" => "loop_test",
    "rcd_test" => "rcd",
    "continuity_test" => "continuity",
    "test_session" => "records",
    "commissioning_checklist" => "checklist",
    "quantity_takeoff" || "boq_pricing" || "cable_schedule" || "report_pack" =>
      "boq",
    "drawing_suggest_layout" ||
    "drawing_route" ||
    "drawing_validate" ||
    "drawing_export" =>
      "drawing",
    "ai_parse_brief" ||
    "ai_design_package" ||
    "ai_codes_qa" ||
    "ai_project_qa" ||
    "ai_answer" ||
    "ai_number_guard" =>
      "ai",
    "pm_project_status" ||
    "pm_document_register" ||
    "pm_dashboard" ||
    "pm_progress_report" =>
      "project",
    _ => "tools",
  };
}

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
      case "mod_fire":
        screen = const FireHomeScreen();
        break;
      case "mod_site":
        screen = const SiteHomeScreen();
        break;
      case "mod_boq":
        screen = const BoqHomeScreen();
        break;
      case "mod_drawing":
        screen = const DrawingHomeScreen();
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
              leading: const ModuleIllustration(kind: "ai", size: 46),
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
                        ModuleIllustration(
                          kind: m.illustration,
                          size: 44,
                          active: m.active,
                          semanticsLabel: s.t(m.key),
                        ),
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
                                  s.t(m.key == "mod_project"
                                      ? "phase11_badge"
                                      : (m.key == "mod_ai"
                                      ? "phase10_badge"
                                      : (m.key == "mod_drawing"
                                      ? "phase14_badge"
                                      : (m.key == "mod_boq"
                                      ? "phase8_badge"
                                      : (m.key == "mod_site"
                                      ? "phase7_badge"
                                      : (m.key == "mod_fire"
                                          ? "phase6_badge"
                                          : (m.key == "mod_power"
                                              ? "phase5_badge"
                                              : (m.key == "mod_panel"
                                                  ? "phase4_badge"
                                                  : (m.key == "mod_lighting"
                                                      ? "phase3_badge"
                                                      : (m.key == "mod_codes" ||
                                                              m.key ==
                                                                  "mod_project"
                                                          ? "phase2_badge"
                                                          : "phase1_badge")))))))))),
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
              child: EmptyState(
                illustrationKind: "ai",
                title: s.t("empty_recent_title"),
                body: s.t("empty_recent_body"),
              ),
            )
          else
            ...saved.take(5).map((e) => Card(
                  child: ListTile(
                    leading: ModuleIllustration(
                      kind: _illustrationForCalculator(e.result.calculator),
                      size: 38,
                      semanticsLabel: e.title,
                    ),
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
