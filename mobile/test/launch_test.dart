import "dart:convert";

import "package:cupertino_ui/cupertino_ui.dart";
import "package:electro_engineer/core/calc/calc_result.dart";
import "package:electro_engineer/core/calc/verification.dart";
import "package:electro_engineer/core/calc/verification_data.dart";
import "package:electro_engineer/core/launch/error_log.dart";
import "package:electro_engineer/core/launch/onboarding_provider.dart";
import "package:electro_engineer/core/launch/sample_project.dart";
import "package:electro_engineer/core/projects/project_repository.dart";
import "package:electro_engineer/core/projects/projects_provider.dart";
import "package:electro_engineer/core/storage/migration.dart";
import "package:electro_engineer/features/launch/onboarding_screen.dart";
import "package:electro_engineer/features/launch/sample_loader.dart";
import "package:electro_engineer/features/launch/verification_screen.dart";
import "package:flutter_localizations/flutter_localizations.dart"
    hide GlobalMaterialLocalizations, GlobalCupertinoLocalizations;
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:shared_preferences/shared_preferences.dart";

/// Phase 12 launch tests: verification parity (BF/BG), sample
/// project, error log, migration round-trip, onboarding widgets.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group("verification gate (vectors BF/BG)", () {
    test("engine version is 1.16.0", () {
      expect(engineVersion, "1.16.0");
    });

    test("BF all modules", () {
      final r = verificationStatus();
      expect(r.values["total_rows"], closeTo(61, 1e-9));
      expect(r.values["signed_rows"], closeTo(8, 1e-9));
      expect(r.values["open_rows"], closeTo(53, 1e-9));
      expect(r.values["blocking_open"], closeTo(10, 1e-9));
      expect(r.values["high_open"], closeTo(17, 1e-9));
      expect(r.values["signed_pct"], closeTo(13.114754098360657, 1e-9));
      expect(r.values["release_gate_open"], closeTo(0, 1e-9));
      expect(r.ok, isFalse);
      expect(r.warningKeys, contains("warn_verification_blocking"));
    });

    test("BG cables module", () {
      final r = verificationStatus(module: "cables");
      expect(r.values["total_rows"], closeTo(10, 1e-9));
      expect(r.values["signed_rows"], closeTo(0, 1e-9));
      expect(r.values["blocking_open"], closeTo(10, 1e-9));
      expect(r.ok, isFalse);
    });

    test("elsewedy module fully signed", () {
      final r = verificationStatus(module: "elsewedy");
      expect(r.values["signed_pct"], closeTo(100, 1e-9));
      expect(r.ok, isTrue);
      expect(r.warningKeys, isEmpty);
    });

    test("rows 1-61 exactly once, signed are 39-46", () {
      expect(verificationRowsData.map((r) => r.row).toList(),
          List.generate(61, (i) => i + 1));
      expect(
          verificationRows(signed: true).map((r) => r.row).toList(),
          List.generate(8, (i) => i + 39));
    });
  });

  group("sample project", () {
    final now = DateTime(2026, 12, 4, 12);

    test("builds the Phase 10 office design with PM seed", () {
      final p = buildSampleProject(
          id: "sample1", now: now, name: "S", client: "C", site: "Office");
      expect(p.calculations.length, 17); // 16 traced results + package
      final package = p.calculations.last.result;
      expect(package.calculator, "ai_design_package");
      expect(package.values["boq_grand_total_egp"],
          closeTo(sampleBoqGrandTotalEgp, 50));
      expect(package.values["demand_kw"], closeTo(sampleDemandKw, 0.005));
      expect(package.values["circuits_failed"], closeTo(0, 1e-9));
      expect(p.tasks.length, 3);
      expect(p.milestones.length, 2);
      expect(p.siteProgress.length, 1);
      expect(p.pendingSignoffs, contains(53));
    });

    test("sample project JSON round-trips", () {
      final p = buildSampleProject(
          id: "sample1", now: now, name: "S", client: "C", site: "Office");
      final restored = buildSampleProject(
          id: "sample1", now: now, name: "S", client: "C", site: "Office");
      expect(jsonEncode(p.toJson()), jsonEncode(restored.toJson()));
    });
  });

  group("error log", () {
    test("append trims to max and newest first", () {
      var entries = <ErrorLogEntry>[];
      for (var i = 0; i < errorLogMaxEntries + 5; i++) {
        entries = appendEntry(
            entries,
            ErrorLogEntry(
                time: DateTime(2026, 1, 1), kind: "manual", message: "e$i"));
      }
      expect(entries.length, errorLogMaxEntries);
      expect(entries.first.message, "e${errorLogMaxEntries + 4}");
    });

    test("encode/decode round-trip and corrupt input", () {
      final entries = [
        ErrorLogEntry(
            time: DateTime(2026, 12, 4),
            kind: "flutter",
            message: "boom",
            stackExcerpt: "trace"),
      ];
      final decoded = decodeEntries(encodeEntries(entries));
      expect(decoded.single.message, "boom");
      expect(decodeEntries("not json"), isEmpty);
      expect(decodeEntries(null), isEmpty);
    });

    test("export format carries versions and entries", () {
      final text = formatLogExport(
        [
          ErrorLogEntry(
              time: DateTime(2026, 12, 4), kind: "zone", message: "x")
        ],
        appVersion: "1.0.0+1",
        engineVersion: engineVersion,
      );
      expect(text, contains("1.0.0+1"));
      expect(text, contains("1.16.0"));
      expect(text, contains("(zone) x"));
    });

    test("stack truncation", () {
      expect(truncateStack("a" * 3000).length, errorStackMaxChars + 1);
      expect(truncateStack("short"), "short");
    });
  });

  group("persistence migration (flag off)", () {
    test("flag defaults off", () {
      expect(sqliteMigrationEnabled, isFalse);
    });

    LegacySnapshot snapshot() {
      final p = buildSampleProject(
          id: "p1",
          now: DateTime(2026, 12, 4),
          name: "S",
          client: "C",
          site: "Office");
      return LegacySnapshot(
        projectsJson: jsonEncode([p.toJson()]),
        savedResultsJson: jsonEncode([
          {
            "title": "Cable",
            "timestamp": "2026-12-04T10:00:00",
            "summary": "ok",
            "result": {"calculator": "cable_sizing", "values": {}, "ok": true},
          }
        ]),
        drawingPlansJson: jsonEncode([
          {"id": "plan1", "rooms": []}
        ]),
        settings: const {"settings_locale": "ar"},
      );
    }

    test("dry-run verifies and round-trips projects", () {
      final snap = snapshot();
      final result = runMigrationDryRun(snap);
      expect(result.report.ok, isTrue, reason: "${result.report.problems}");
      expect(result.report.rowCounts["projects"], 1);
      expect(result.report.rowCounts["project_calculations"], 17);
      expect(result.report.rowCounts["pm_tasks"], 3);
      expect(result.report.rowCounts["saved_results"], 1);
      expect(result.report.rowCounts["drawing_plans"], 1);
      final rebuilt = rowsToProjects(result.rows);
      expect(rebuilt.single.calculations.length, 17);
      expect(rebuilt.single.tasks.length, 3);
      expect(rebuilt.single.pendingSignoffs, contains(53));
    });

    test("checksum is stable across runs", () {
      final snap = snapshot();
      expect(runMigrationDryRun(snap).report.checksum,
          runMigrationDryRun(snap).report.checksum);
    });

    test("empty snapshot migrates cleanly", () {
      final result = runMigrationDryRun(const LegacySnapshot());
      expect(result.report.ok, isTrue);
      expect(result.report.rowCounts["projects"], 0);
    });

    test("schema covers every row table", () {
      final rows = migrateLegacyToRows(snapshot());
      expect(rows.keys.toSet(), sqliteSchema.keys.toSet());
    });
  });

  group("widgets", () {
    Future<ProviderContainer> pumpApp(WidgetTester tester, Widget home,
        {List<Override> overrides = const []}) async {
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer(overrides: overrides);
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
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
      return container;
    }

    testWidgets("onboarding shows 5 pages and finishes", (tester) async {
      final container = await pumpApp(tester, const OnboardingScreen());
      expect(find.text("المهندس الكهربائي"), findsOneWidget);
      // Advance to the last page.
      for (var i = 0; i < 4; i++) {
        await tester.tap(find.text("التالي"));
        await tester.pumpAndSettle();
      }
      expect(find.text("تنبيه مهم"), findsOneWidget);
      expect(find.text("حمّل مشروع مثال"), findsOneWidget);
      await tester.tap(find.text("ابدأ"));
      await tester.pump(const Duration(milliseconds: 300));
      expect(container.read(onboardingProvider), isTrue);
    });

    testWidgets("onboarding skip marks seen", (tester) async {
      final container = await pumpApp(tester, const OnboardingScreen());
      await tester.tap(find.text("تخطي"));
      await tester.pump(const Duration(milliseconds: 300));
      expect(container.read(onboardingProvider), isTrue);
    });

    testWidgets("verification screen lists signed and open rows",
        (tester) async {
      await pumpApp(tester, const VerificationScreen());
      expect(find.textContaining("حالة التحقق"), findsWidgets);
      expect(find.textContaining("8/61"), findsOneWidget);
      await tester.scrollUntilVisible(find.textContaining("السويدي"), 300);
      expect(find.textContaining("معتمد"), findsWidgets);
    });

    testWidgets("sample loader is idempotent", (tester) async {
      final repo = InMemoryProjectRepository();
      late WidgetRef capturedRef;
      await pumpApp(
        tester,
        Consumer(builder: (context, ref, _) {
          capturedRef = ref;
          return const SizedBox.shrink();
        }),
        overrides: [projectRepositoryProvider.overrideWithValue(repo)],
      );
      final first = await loadSampleProject(capturedRef);
      final second = await loadSampleProject(capturedRef);
      expect(second.id, first.id);
      final stored = await repo.loadAll();
      expect(stored.length, 1);
      expect(stored.single.calculations.length, 17);
    });
  });
}
