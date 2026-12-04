import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:intl/intl.dart" hide TextDirection;

import "../../core/codes/codes_repository.dart";
import "../../core/l10n/app_strings.dart";
import "../../core/projects/project_models.dart";
import "../../core/projects/projects_provider.dart";
import "../launch/empty_state.dart";
import "../launch/sample_loader.dart";
import "pm_helpers.dart";
import "project_detail_screen.dart";

/// Project Manager dashboard (Phase 11): portfolio totals plus a card
/// per project with progress ring, health, BOQ/demand and alerts.
class ProjectsScreen extends ConsumerWidget {
  const ProjectsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final projects = ref.watch(projectsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(s.t("pm_title"))),
      body: projects.isEmpty
          ? EmptyState(
              illustrationKind: "project",
              title: s.t("empty_projects_title"),
              body: s.t("empty_projects_body"),
              actionLabel: s.t("ob_load_sample"),
              onAction: () async {
                await loadSampleProject(ref);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(s.t("ob_sample_loaded"))));
                }
              },
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _PortfolioCard(projects: projects, s: s),
                const SizedBox(height: 12),
                for (final p in projects) _ProjectCard(project: p, s: s),
              ],
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showProjectForm(context, ref),
        icon: const Icon(Icons.add),
        label: Text(s.t("project_create")),
      ),
    );
  }
}

class _PortfolioCard extends StatelessWidget {
  final List<Project> projects;
  final AppStrings s;
  const _PortfolioCard({required this.projects, required this.s});

  @override
  Widget build(BuildContext context) {
    final v = pmDashboardOf(projects).values;
    Widget stat(String label, String value) => Expanded(
          child: Column(children: [
            Text(value,
                textDirection: TextDirection.ltr,
                style: Theme.of(context).textTheme.titleMedium),
            Text(label, textAlign: TextAlign.center),
          ]),
        );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(s.t("pm_dashboard"),
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            Row(children: [
              stat(s.t("pm_portfolio_progress"),
                  "${(v["avg_progress_pct"] ?? 0).toStringAsFixed(0)}%"),
              stat(s.t("pm_portfolio_boq"),
                  "${(v["total_boq_egp"] ?? 0).toStringAsFixed(0)} EGP"),
              stat(s.t("pm_portfolio_demand"),
                  "${(v["total_demand_kw"] ?? 0).toStringAsFixed(1)} kW"),
              stat(s.t("pm_open_issues"),
                  (v["total_open_issues"] ?? 0).toStringAsFixed(0)),
            ]),
          ],
        ),
      ),
    );
  }
}

class _ProjectCard extends StatelessWidget {
  final Project project;
  final AppStrings s;
  const _ProjectCard({required this.project, required this.s});

  @override
  Widget build(BuildContext context) {
    final status = pmStatusOf(project);
    final v = status.values;
    final health = "${status.details["health"] ?? "no_schedule"}";
    final progress = (v["overall_progress_pct"] ?? 0) / 100;
    final issues = (v["open_issues_total"] ?? 0).toInt();
    final next = status.details["next_milestone"] as Map?;
    final healthColor = switch (health) {
      "on_track" => Colors.green,
      "at_risk" => Colors.orange,
      "overdue" => Colors.red,
      _ => Colors.grey,
    };
    return Card(
      child: ListTile(
        leading: SizedBox(
          width: 48,
          height: 48,
          child: Stack(alignment: Alignment.center, children: [
            CircularProgressIndicator(value: progress.clamp(0, 1), strokeWidth: 5),
            Text("${(progress * 100).toStringAsFixed(0)}%",
                style: const TextStyle(fontSize: 11)),
          ]),
        ),
        title: Row(children: [
          Expanded(child: Text(project.name)),
          Chip(
            label: Text(s.t(pmHealthKey(health))),
            backgroundColor: healthColor.withValues(alpha: 0.15),
            side: BorderSide(color: healthColor),
            visualDensity: VisualDensity.compact,
          ),
          if (issues > 0) ...[
            const SizedBox(width: 6),
            Badge(
                label: Text(issues.toString()),
                child: const Icon(Icons.warning_amber_outlined)),
          ],
        ]),
        subtitle: Text(
          [
            "${project.calculations.length} ${s.t("project_calculations_count")}",
            if ((v["boq_total_egp"] ?? -1) >= 0)
              "${v["boq_total_egp"]!.toStringAsFixed(0)} EGP",
            if ((v["demand_kw"] ?? -1) >= 0)
              "${v["demand_kw"]!.toStringAsFixed(1)} kW",
            if (next != null)
              "${s.t("pm_next_milestone")}: ${next["date"]} (${next["days_left"]} ${s.t("pm_days_left")})",
            DateFormat("yyyy-MM-dd").format(project.updatedAt),
          ].join(" \u2022 "),
          textDirection: TextDirection.ltr,
        ),
        trailing: const Icon(Icons.arrow_forward_ios, size: 16),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
              builder: (_) => ProjectDetailScreen(projectId: project.id)),
        ),
      ),
    );
  }
}

/// Create/edit project dialog. Returns the saved project (create mode).
Future<Project?> showProjectForm(BuildContext context, WidgetRef ref,
    {Project? existing}) async {
  final s = ref.read(stringsProvider);
  final nameCtrl = TextEditingController(text: existing?.name ?? "");
  final clientCtrl = TextEditingController(text: existing?.client ?? "");
  final siteCtrl = TextEditingController(text: existing?.site ?? "");
  var jurisdiction = existing?.jurisdiction ?? "EG";
  var standardId = existing?.standardEditionId ?? "";
  final dataset = ref.read(codesDatasetProvider).valueOrNull;

  final saved = await showDialog<Project>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: Text(existing == null
            ? s.t("project_create")
            : s.t("project_edit")),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: InputDecoration(labelText: s.t("project_name")),
              ),
              TextField(
                controller: clientCtrl,
                decoration: InputDecoration(labelText: s.t("project_client")),
              ),
              TextField(
                controller: siteCtrl,
                decoration: InputDecoration(labelText: s.t("project_site")),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: jurisdiction,
                decoration:
                    InputDecoration(labelText: s.t("project_jurisdiction")),
                items: [
                  DropdownMenuItem(
                      value: "EG", child: Text(s.t("codes_country_eg"))),
                  DropdownMenuItem(
                      value: "SA", child: Text(s.t("codes_country_sa"))),
                  DropdownMenuItem(
                      value: "INT", child: Text(s.t("codes_country_int"))),
                ],
                onChanged: (v) => setState(() => jurisdiction = v ?? "EG"),
              ),
              if (dataset != null)
                DropdownButtonFormField<String>(
                  initialValue: standardId.isEmpty ? null : standardId,
                  decoration:
                      InputDecoration(labelText: s.t("project_standard")),
                  items: [
                    for (final std in dataset.standards)
                      DropdownMenuItem(
                          value: std.id,
                          child: Text(std.code,
                              textDirection: TextDirection.ltr)),
                  ],
                  onChanged: (v) => setState(() => standardId = v ?? ""),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(s.t("cancel")),
          ),
          FilledButton(
            onPressed: () async {
              if (nameCtrl.text.trim().isEmpty) return;
              final notifier = ref.read(projectsProvider.notifier);
              Project result;
              if (existing == null) {
                result = await notifier.create(
                  name: nameCtrl.text.trim(),
                  client: clientCtrl.text.trim(),
                  site: siteCtrl.text.trim(),
                  jurisdiction: jurisdiction,
                  standardEditionId: standardId,
                );
              } else {
                result = existing.copyWith(
                  name: nameCtrl.text.trim(),
                  client: clientCtrl.text.trim(),
                  site: siteCtrl.text.trim(),
                  jurisdiction: jurisdiction,
                  standardEditionId: standardId,
                );
                await notifier.update(result);
              }
              if (ctx.mounted) Navigator.of(ctx).pop(result);
            },
            child: Text(s.t("save")),
          ),
        ],
      ),
    ),
  );
  nameCtrl.dispose();
  clientCtrl.dispose();
  siteCtrl.dispose();
  return saved;
}
