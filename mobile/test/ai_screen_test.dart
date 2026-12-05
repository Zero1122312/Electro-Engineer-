import "dart:convert";
import "dart:io";

import "package:cupertino_ui/cupertino_ui.dart";
import "package:electro_engineer/core/codes/codes_repository.dart";
import "package:electro_engineer/core/codes/standard_models.dart";
import "package:electro_engineer/features/ai/ai_screen.dart";
import "package:flutter_localizations/flutter_localizations.dart"
    hide GlobalMaterialLocalizations, GlobalCupertinoLocalizations;
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:shared_preferences/shared_preferences.dart";

/// Phase 10 AI Engineer screen smoke tests: the chat renders, a
/// design request produces the traced design package view, and a
/// codes question shows citations.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pumpScreen(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    // Load the codes dataset synchronously from the asset file so the
    // screen's awaited provider completes under fake async.
    final dataset = CodesDataset.fromJson(Map<String, dynamic>.from(
        jsonDecode(File("assets/data/codes_seed.json").readAsStringSync())
            as Map));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          codesDatasetProvider.overrideWith((ref) async => dataset),
        ],
        child: const MaterialApp(
          locale: Locale("ar"),
          supportedLocales: [Locale("ar"), Locale("en")],
          localizationsDelegates: [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: AiScreen(),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
  }

  /// Let the async send complete and the scroll-to-bottom animation
  /// finish so the newest message is built.
  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
  }

  testWidgets("header shows the rule-based transparency subtitle (15A)",
      (tester) async {
    await pumpScreen(tester);
    expect(find.text("محرك قواعد حتمي — بيشتغل أوفلاين"), findsOneWidget);
  });

  testWidgets("design request renders the design package", (tester) async {
    await pumpScreen(tester);
    await tester.enterText(
      find.byType(TextField).last,
      "صمم مكتب 6×4 ارتفاع 3 متر فيه 2 تكييف 1.5 حصان و6 برايز وسخان 2000 واط ثلاثي الفاز",
    );
    await tester.tap(find.text("ابعت"));
    await settle(tester);
    expect(tester.takeException(), isNull);
    // Headline BOQ total from the traced pipeline.
    expect(find.textContaining("48,680.89"), findsWidgets);
    // Per-calculator sections are present.
    expect(find.text("R8_panel_design"), findsOneWidget);
    expect(find.text("R12_boq_pricing"), findsOneWidget);
    // Follow-up suggestions render.
    expect(find.textContaining("القاطع الرئيسي كام أمبير؟"), findsWidgets);
  });

  testWidgets("codes question shows citations", (tester) async {
    await pumpScreen(tester);
    await tester.enterText(
        find.byType(TextField).last, "What RCD protection is required?");
    await tester.tap(find.text("ابعت"));
    await settle(tester);
    expect(tester.takeException(), isNull);
    // Drag the chat list (second ListView) so the answer is built.
    await tester.drag(find.byType(ListView).at(1), const Offset(0, -400));
    await tester.pump();
    expect(find.textContaining("IEC 60364-4-41"), findsWidgets);
  });

  testWidgets("brief form opens and designs", (tester) async {
    await pumpScreen(tester);
    await tester.tap(find.byIcon(Icons.edit_note));
    await tester.pump();
    expect(find.text("نموذج التصميم"), findsOneWidget);
    // Length, width, ceiling, lux, sockets are the first form fields
    // (the chat input is last in tree order).
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), "6");
    await tester.enterText(fields.at(1), "4");
    await tester.enterText(fields.at(4), "6"); // sockets
    // Drag the form list (third ListView) to reveal the design button.
    await tester.drag(find.byType(ListView).at(2), const Offset(0, -300));
    await tester.pump();
    await tester.drag(find.byType(ListView).at(2), const Offset(0, -300));
    await tester.pump();
    await tester.tap(find.text("صمّم"));
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.text("R8_panel_design"), findsOneWidget);
  });
}
