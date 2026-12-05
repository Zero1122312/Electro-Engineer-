import "dart:convert";
import "dart:io";

import "package:cupertino_ui/cupertino_ui.dart";
import "package:electro_engineer/core/calc/calc_result.dart";
import "package:electro_engineer/core/calc/project_manager.dart";
import "package:electro_engineer/core/codes/codes_repository.dart";
import "package:electro_engineer/core/codes/standard_models.dart";
import "package:electro_engineer/core/projects/project_models.dart";
import "package:electro_engineer/core/projects/project_repository.dart";
import "package:electro_engineer/core/projects/projects_provider.dart";
import "package:electro_engineer/features/projects/pm_helpers.dart";
import "package:electro_engineer/features/projects/project_detail_screen.dart";
import "package:electro_engineer/features/projects/projects_screen.dart";
import "package:flutter_localizations/flutter_localizations.dart"
    hide GlobalMaterialLocalizations, GlobalCupertinoLocalizations;
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:shared_preferences/shared_preferences.dart";

/// Phase 11 Project Manager tests: reference-vector parity (BB-BE),
/// behaviour, model round-trip and dashboard/detail widget smoke.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Map<String, dynamic> towerB() => {
        "name": "Tower B",
        "client": "C",
        "site": "Cairo",
        "tasks": [
          {"id": "t1", "title_en": "Design", "status": "done", "due_date": "2026-12-01", "weight": 1},
          {"id": "t2", "title_en": "Panels", "status": "in_progress", "due_date": "2026-12-20", "weight": 2},
          {"id": "t3", "title_en": "Cables", "status": "todo", "due_date": "2026-12-05", "weight": 1},
          {"id": "t4", "title_en": "Testing", "status": "blocked", "due_date": "2026-12-15", "weight": 1},
        ],
        "milestones": [
          {"id": "m1", "name_en": "Design freeze", "date": "2026-12-05", "percent_complete": 100},
          {"id": "m2", "name_en": "Panels delivered", "date": "2026-12-20", "percent_complete": 50},
          {"id": "m3", "name_en": "First fix", "date": "2026-11-30", "percent_complete": 80},
        ],
        "site_progress": [
          {"date": "2026-12-01", "lighting_pct": 20, "power_pct": 10, "fire_pct": 0, "earthing_pct": 0},
          {"date": "2026-12-08", "lighting_pct": 60, "power_pct": 40, "fire_pct": 20, "earthing_pct": 80},
        ],
        "calculations": [
          {"id": "c1", "title": "Panel DB-1", "created_at": "2026-12-02", "result": {"calculator": "panel_design", "values": {"circuits_failed": 2}, "ok": false}},
          {"id": "c2", "title": "Loads", "created_at": "2026-12-02", "result": {"calculator": "load_schedule", "values": {"demand_kw": 12.5}, "ok": true}},
          {"id": "c3", "title": "BOQ", "created_at": "2026-12-03", "result": {"calculator": "boq_pricing", "values": {"grand_total_egp": 100000}, "ok": true}},
          {"id": "c4", "title": "Tests", "created_at": "2026-12-04", "result": {"calculator": "test_session", "values": {"failed_records": 3}, "ok": false}},
        ],
        "pending_signoffs": [53, 55],
      };

  group("reference vectors BB-BE", () {
    test("BB pm_project_status", () {
      final r = pmProjectStatus(project: towerB(), today: "2026-12-10");
      expect(r.values["overall_progress_pct"], closeTo(45.0, 1e-9));
      expect(r.values["task_progress_pct"], closeTo(40.0, 1e-9));
      expect(r.values["site_progress_pct"], closeTo(50.0, 1e-9));
      expect(r.values["tasks_overdue"], 1);
      expect(r.values["tasks_blocked"], 1);
      expect(r.values["milestones_overdue"], 1);
      expect(r.values["milestones_at_risk"], 1);
      expect(r.values["failed_calculations"], 2);
      expect(r.values["failed_circuits"], 2);
      expect(r.values["failed_test_records"], 3);
      expect(r.values["open_issues_total"], 6);
      expect(r.values["health_code"], 2);
      expect(r.values["boq_total_egp"], closeTo(100000, 1e-9));
      expect(r.values["demand_kw"], closeTo(12.5, 1e-9));
      expect(r.values["next_milestone_days"], 10);
      expect(r.ok, isFalse);
      expect(r.details["health"], "overdue");
    });

    test("BC pm_document_register", () {
      final r = pmDocumentRegister(calculations: [
        {"id": "d1", "title": "BOQ", "created_at": "2026-12-01", "result": {"calculator": "boq_pricing", "values": {}, "ok": true}},
        {"id": "d2", "title": "BOQ", "created_at": "2026-12-03", "result": {"calculator": "boq_pricing", "values": {}, "ok": true}},
        {"id": "d3", "title": "Pack", "created_at": "2026-12-04", "result": {"calculator": "report_pack", "values": {}, "ok": true}},
        {"id": "d4", "title": "Plan A", "created_at": "2026-12-02", "result": {"calculator": "drawing_export", "values": {}, "ok": true}},
        {"id": "d5", "title": "Tests", "created_at": "2026-12-05", "result": {"calculator": "test_session", "values": {}, "ok": true}},
        {"id": "d6", "title": "Feeder", "created_at": "2026-12-02", "result": {"calculator": "size_cable", "values": {}, "ok": true}},
      ]);
      expect(r.values["document_count"], 6);
      expect(r.values["boq_count"], 2);
      expect(r.values["current_count"], 5);
      final docs = (r.details["documents"] as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      final boqs = docs.where((d) => d["kind"] == "boq").toList();
      expect(boqs.map((d) => (d["version"], d["current"])).toList(),
          [(2, true), (1, false)]);
    });

    test("BD pm_dashboard", () {
      final p2 = {
        "name": "Villa",
        "tasks": [
          {"id": "x", "title_en": "All", "status": "done", "due_date": "2026-12-01"}
        ],
        "milestones": [
          {"id": "y", "name_en": "Done", "date": "2027-01-01", "percent_complete": 100}
        ],
        "site_progress": [
          {"date": "2026-12-09", "lighting_pct": 100, "power_pct": 100, "fire_pct": 100, "earthing_pct": 100}
        ],
        "calculations": [
          {"title": "L", "created_at": "2026-12-01", "result": {"calculator": "load_schedule", "values": {"demand_kw": 5}, "ok": true}},
          {"title": "B", "created_at": "2026-12-01", "result": {"calculator": "boq_pricing", "values": {"grand_total_egp": 50000}, "ok": true}},
        ],
      };
      final r = pmDashboard(projects: [towerB(), p2], today: "2026-12-10");
      expect(r.values["project_count"], 2);
      expect(r.values["total_boq_egp"], closeTo(150000, 1e-9));
      expect(r.values["total_demand_kw"], closeTo(17.5, 1e-9));
      expect(r.values["avg_progress_pct"], closeTo(72.5, 1e-9));
      expect(r.values["projects_overdue"], 1);
      expect(r.ok, isFalse);
    });

    test("BE pm_progress_report", () {
      final r = pmProgressReport(project: towerB(), today: "2026-12-10");
      expect(r.values["overall_progress_pct"], closeTo(45.0, 1e-9));
      expect(r.values["document_count"], 4);
      expect(r.values["open_issues_total"], 6);
      expect((r.details["toc"] as List).length, 7);
      expect((r.details["site_series"] as List).length, 2);
    });
  });

  group("behaviour", () {
    test("empty project is no_schedule with sentinels", () {
      final r = pmProjectStatus(project: {"name": "New"}, today: "2026-12-10");
      expect(r.details["health"], "no_schedule");
      expect(r.values["boq_total_egp"], -1.0);
      expect(r.warningKeys, contains("warn_pm_no_progress"));
    });

    test("validation rejects bad status and pct", () {
      expect(
          () => pmProjectStatus(project: {
                "name": "X",
                "tasks": [
                  {"status": "doing"}
                ]
              }, today: "2026-12-10"),
          throwsA(isA<CalcValidationException>()));
      expect(
          () => pmProjectStatus(project: {
                "name": "X",
                "site_progress": [
                  {"date": "2026-12-01", "lighting_pct": 140}
                ]
              }, today: "2026-12-10"),
          throwsA(isA<CalcValidationException>()));
    });

    test("engine version is 1.13.1", () {
      expect(engineVersion, "1.13.1");
    });
  });

  group("project model PM round-trip", () {
    test("tasks/milestones/site/signoffs survive JSON", () {
      final now = DateTime(2026, 12, 4);
      final project = Project(
        id: "p1",
        name: "Tower B",
        createdAt: now,
        updatedAt: now,
        tasks: const [
          PmTask(id: "t1", titleEn: "Panels", status: "in_progress",
              dueDate: "2026-12-20", weight: 2, linkedResultIds: ["c1"])
        ],
        milestones: const [
          PmMilestone(id: "m1", nameEn: "First fix", date: "2026-11-30",
              percentComplete: 80)
        ],
        siteProgress: const [
          PmSiteProgress(id: "s1", date: "2026-12-08", lightingPct: 60,
              powerPct: 40, firePct: 20, earthingPct: 80, notes: "ok")
        ],
        pendingSignoffs: const [53, 56],
      );
      final restored = Project.fromJson(project.toJson());
      expect(restored.tasks.single.weight, 2);
      expect(restored.tasks.single.linkedResultIds, ["c1"]);
      expect(restored.milestones.single.percentComplete, 80);
      expect(restored.siteProgress.single.earthingPct, 80);
      expect(restored.pendingSignoffs, [53, 56]);
      // Legacy JSON without PM keys still loads.
      final legacy = Project.fromJson({
        "id": "old",
        "name": "Old",
        "createdAt": now.toIso8601String(),
        "updatedAt": now.toIso8601String(),
        "calculations": [],
      });
      expect(legacy.tasks, isEmpty);
    });

    test("provider PM mutations persist", () async {
      final repo = InMemoryProjectRepository();
      final container = ProviderContainer(overrides: [
        projectRepositoryProvider.overrideWithValue(repo),
      ]);
      addTearDown(container.dispose);
      final notifier = container.read(projectsProvider.notifier);
      final project = await notifier.create(name: "Tower B");
      await notifier.saveTask(
          project.id,
          const PmTask(
              id: "t1", titleEn: "Panels", status: "in_progress",
              dueDate: "2026-12-20", weight: 2));
      await notifier.setPendingSignoffs(project.id, [56]);
      final updated = container.read(projectsProvider).single;
      expect(updated.tasks.single.status, "in_progress");
      expect(updated.pendingSignoffs, [56]);
      final status = pmStatusOf(updated);
      expect(status.values["task_progress_pct"], closeTo(50.0, 1e-9));
      expect(pmSuggestedSignoffs(updated), [56]);
    });
  });

  group("widgets", () {
    Future<void> pump(WidgetTester tester, Widget home,
        InMemoryProjectRepository repo) async {
      SharedPreferences.setMockInitialValues({});
      final dataset = CodesDataset.fromJson(Map<String, dynamic>.from(
          jsonDecode(File("assets/data/codes_seed.json").readAsStringSync())
              as Map));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            codesDatasetProvider.overrideWith((ref) async => dataset),
            projectRepositoryProvider.overrideWithValue(repo),
          ],
          child: MaterialApp(
            locale: const Locale("ar"),
            supportedLocales: const [Locale("ar"), Locale("en")],
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: home,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    }

    testWidgets("dashboard card shows progress and health", (tester) async {
      final repo = InMemoryProjectRepository();
      final now = DateTime.now();
      await repo.saveAll([
        Project(
          id: "p1",
          name: "Tower B",
          createdAt: now,
          updatedAt: now,
          tasks: const [
            PmTask(id: "t1", titleEn: "Design", status: "done"),
            PmTask(id: "t2", titleEn: "Panels", status: "in_progress"),
          ],
          siteProgress: [
            PmSiteProgress(
                id: "s1",
                date: pmTodayIso(),
                lightingPct: 60,
                powerPct: 40,
                firePct: 20,
                earthingPct: 80),
          ],
        ),
      ]);
      await pump(tester, const ProjectsScreen(), repo);
      expect(find.text("Tower B"), findsOneWidget);
      // task 75% + site 50% -> overall 62.5 -> ring shows 63%? toStringAsFixed(0) of 62.5 = 63 (banker's? Dart rounds half away? 62.5 -> 63)
      expect(find.textContaining("63%"), findsWidgets);
      expect(find.text("لوحة المشاريع"), findsOneWidget);
    });

    testWidgets("detail shows PM sections", (tester) async {
      final repo = InMemoryProjectRepository();
      final now = DateTime.now();
      await repo.saveAll([
        Project(
          id: "p1",
          name: "Tower B",
          createdAt: now,
          updatedAt: now,
          tasks: const [
            PmTask(id: "t1", titleEn: "Panels", titleAr: "اللوحات",
                status: "blocked", dueDate: "2026-12-20"),
          ],
          pendingSignoffs: const [56],
        ),
      ]);
      await pump(tester, const ProjectDetailScreen(projectId: "p1"), repo);
      expect(find.text("التقدم الإجمالي"), findsWidgets);
      expect(find.text("اللوحات"), findsOneWidget);
      expect(find.text("تقرير التقدم PDF"), findsOneWidget);
      // scroll to register/signoffs
      await tester.scrollUntilVisible(find.text("سجل المستندات"), 300);
      expect(find.text("سجل المستندات"), findsOneWidget);
      await tester.scrollUntilVisible(find.text("اعتمادات معلقة"), 300);
      expect(find.text("اعتمادات معلقة"), findsWidgets);
    });
  });
}
