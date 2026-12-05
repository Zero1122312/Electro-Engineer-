/// Phase 15A — per-result verification badge + review-by dates.
library;

import "package:cupertino_ui/cupertino_ui.dart";
import "package:electro_engineer/core/calc/cable_sizing.dart";
import "package:electro_engineer/core/calc/lighting.dart";
import "package:electro_engineer/core/calc/verification_data.dart";
import "package:electro_engineer/features/calculators/widgets/result_view.dart";
import "package:electro_engineer/features/calculators/widgets/verification_badge.dart";
import "package:electro_engineer/features/launch/verification_screen.dart";
import "package:flutter_localizations/flutter_localizations.dart"
    hide GlobalMaterialLocalizations, GlobalCupertinoLocalizations;
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:shared_preferences/shared_preferences.dart";

Future<void> pumpApp(WidgetTester tester, Widget home) async {
  SharedPreferences.setMockInitialValues({});
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale("ar"), Locale("en")],
        home: home,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group("badge summary (pure)", () {
    test("elsewedy module is fully approved", () {
      final s = summarizeVerification(["elsewedy"]);
      expect(s.total, 8);
      expect(s.signed, 8);
      expect(s.blockingOpen, 0);
      expect(s.state, VerificationBadgeState.approved);
    });

    test("cable family is partial: Elsewedy signed, IEC pending", () {
      final s = summarizeVerification(["cables", "elsewedy"]);
      expect(s.total, 18);
      expect(s.signed, 8);
      expect(s.blockingOpen, 10);
      expect(s.state, VerificationBadgeState.partial);
    });

    test("lighting module is pending review", () {
      final s = summarizeVerification(["lighting"]);
      expect(s.total, 9);
      expect(s.signed, 0);
      expect(s.highOpen, 3);
      expect(s.state, VerificationBadgeState.pending);
    });

    test("calculator mapping covers cable and lighting families", () {
      expect(verificationBadgeModules["cable_sizing"],
          ["cables", "elsewedy"]);
      expect(verificationBadgeModules["lighting"], ["lighting"]);
      expect(verificationBadgeModules["emergency_lighting"], ["lighting"]);
      expect(verificationBadgeModules["voltage_drop"], isNull);
    });
  });

  group("review-by dates (Phase 15A)", () {
    test("every blocking/high open row carries a target date", () {
      for (final r in verificationRowsData) {
        if (!r.signed && (r.priority == "blocking" || r.priority == "high")) {
          expect(r.reviewBy, isNotEmpty, reason: "row ${r.row}");
        }
        if (r.signed) expect(r.reviewBy, isEmpty);
      }
    });

    test("row 11 (Egyptian Code edition) is the earliest target", () {
      final dated = verificationRowsData
          .where((r) => r.reviewBy.isNotEmpty)
          .toList()
        ..sort((a, b) => a.reviewBy.compareTo(b.reviewBy));
      expect(dated.first.row, 11);
      expect(dated.first.reviewBy, "2026-12-21");
    });
  });

  group("badge widget", () {
    testWidgets("cable result header shows the partial badge (AR)",
        (tester) async {
      final result = calculateCableSizing(
        powerKw: 15,
        phases: 3,
        voltageV: 400,
        pf: 0.85,
        material: "Cu",
        insulation: "PVC",
        ambientC: 40,
        groupedCircuits: 1,
        lengthM: 30,
      );
      await pumpApp(
        tester,
        Scaffold(
          body: SingleChildScrollView(
            child: ResultView(result: result, title: "حجم الكابل"),
          ),
        ),
      );
      expect(find.byType(VerificationBadge), findsOneWidget);
      expect(find.textContaining("مصدر معتمد جزئيًا"), findsOneWidget);
      expect(find.textContaining("8/18"), findsOneWidget);
    });

    testWidgets("lighting result header shows the pending badge (AR)",
        (tester) async {
      final result = calculateLighting(
        lengthM: 6,
        widthM: 4,
        ceilingM: 3.2,
        workplaneM: 0.8,
        targetLux: 300,
        lumens: 3200,
        watts: 32,
        maintenanceFactor: 0.8,
      );
      await pumpApp(
        tester,
        Scaffold(
          body: SingleChildScrollView(
            child: ResultView(result: result, title: "الإضاءة"),
          ),
        ),
      );
      expect(find.byType(VerificationBadge), findsOneWidget);
      expect(find.textContaining("قيد مراجعة المهندس"), findsOneWidget);
      expect(find.textContaining("0/9"), findsOneWidget);
    });

    testWidgets("verification screen shows review-by dates", (tester) async {
      await pumpApp(tester, const VerificationScreen());
      // Cables module is first: its rows carry 2026-12-28 targets.
      expect(find.textContaining("2026-12-28"), findsWidgets);
      await tester.scrollUntilVisible(
          find.textContaining("2026-12-21"), 200);
      expect(find.textContaining("2026-12-21"), findsWidgets);
    });
  });
}
