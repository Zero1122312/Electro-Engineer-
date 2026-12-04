import "../../core/calc/calc_result.dart";
import "../../core/calc/project_manager.dart";
import "../../core/projects/project_models.dart";

/// Phase 11 helpers: convert a stored [Project] into the engine's
/// JSON shape and run the PM calculators.

String pmTodayIso() {
  final now = DateTime.now();
  String two(int v) => v.toString().padLeft(2, "0");
  return "${now.year}-${two(now.month)}-${two(now.day)}";
}

/// Sign-off rows suggested from the project's saved results: 53 (BOQ
/// seed rates), 54 (drawing guidance), 55 (AI defaults), 56 (PM
/// guidance — always applies once PM data exists).
List<int> pmSuggestedSignoffs(Project project) {
  final rows = <int>{56};
  for (final c in project.calculations) {
    final calc = c.result.calculator;
    if (calc == "boq_pricing" || calc == "report_pack") rows.add(53);
    if (calc.startsWith("drawing_")) rows.add(54);
    if (calc.startsWith("ai_")) rows.add(55);
  }
  return rows.toList()..sort();
}

Map<String, dynamic> pmProjectJson(Project project) => {
      "id": project.id,
      "name": project.name,
      "client": project.client,
      "site": project.site,
      "jurisdiction": project.jurisdiction,
      "tasks": project.tasks.map((t) => t.toJson()).toList(),
      "milestones": project.milestones.map((m) => m.toJson()).toList(),
      "site_progress":
          project.siteProgress.map((e) => e.toJson()).toList(),
      "calculations": [
        for (final c in project.calculations)
          {
            "id": c.id,
            "title": c.title,
            "created_at": c.createdAt.toIso8601String(),
            "result": {
              "calculator": c.result.calculator,
              "values": c.result.values,
              "ok": c.result.ok,
            },
          }
      ],
      "pending_signoffs": project.pendingSignoffs,
    };

CalcResult pmStatusOf(Project project) =>
    pmProjectStatus(project: pmProjectJson(project), today: pmTodayIso());

CalcResult pmRegisterOf(Project project) => pmDocumentRegister(
    calculations: pmProjectJson(project)["calculations"] as List<dynamic>);

CalcResult pmDashboardOf(List<Project> projects) => pmDashboard(
    projects: projects.map(pmProjectJson).toList(), today: pmTodayIso());

CalcResult pmReportOf(Project project) =>
    pmProgressReport(project: pmProjectJson(project), today: pmTodayIso());

String pmHealthKey(String health) => switch (health) {
      "on_track" => "pm_health_on_track",
      "at_risk" => "pm_health_at_risk",
      "overdue" => "pm_health_overdue",
      _ => "pm_health_no_schedule",
    };
