// Phase 15C preview screenshots: the release-gate banner in the
// Verification screen (AR + EN) and the new earth-fault-loop
// calculator with a computed result. Normal test runs only assert
// the scenes render; pass --dart-define=SHOT_DIR=<dir> to also
// write PNGs for Mohamed's preview pack.
import "dart:io";
import "dart:typed_data";
import "dart:ui" as ui;

import "package:flutter/material.dart" as fm;
import "package:flutter/rendering.dart";
import "package:flutter/services.dart" show FontLoader, rootBundle;
import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:shared_preferences/shared_preferences.dart";
import "package:flutter_test/flutter_test.dart";

import "package:electro_engineer/core/l10n/app_strings.dart";
import "package:electro_engineer/features/calculators/earth_fault_loop_screen.dart";
import "package:electro_engineer/features/launch/verification_screen.dart";

const String _shotDir = String.fromEnvironment("SHOT_DIR");
final _shotKey = GlobalKey();

Future<void> _loadFonts() async {
  final arabic = FontLoader("NotoSansArabic");
  arabic.addFont(rootBundle.load("assets/fonts/NotoSansArabic-Regular.ttf"));
  arabic.addFont(rootBundle.load("assets/fonts/NotoSansArabic-Bold.ttf"));
  await arabic.load();

  const fontsDir = "../../tools/flutter/bin/cache/artifacts/material_fonts";
  Future<void> loadFile(String family, List<String> files) async {
    final loader = FontLoader(family);
    var added = false;
    for (final name in files) {
      final file = File("$fontsDir/$name");
      if (await file.exists()) {
        final bytes = await file.readAsBytes();
        loader.addFont(Future.value(ByteData.sublistView(bytes)));
        added = true;
      }
    }
    if (added) await loader.load();
  }

  for (final family in ["Roboto", "Ahem"]) {
    final loader = FontLoader(family);
    for (final name in ["Roboto-Regular.ttf", "Roboto-Bold.ttf"]) {
      final file = File("$fontsDir/$name");
      if (await file.exists()) {
        loader.addFont(
            Future.value(ByteData.sublistView(await file.readAsBytes())));
      }
    }
    loader.addFont(rootBundle.load("assets/fonts/NotoSansArabic-Regular.ttf"));
    loader.addFont(rootBundle.load("assets/fonts/NotoSansArabic-Bold.ttf"));
    await loader.load();
  }
  await loadFile("MaterialIcons", ["MaterialIcons-Regular.otf"]);
}

Future<void> _capture(WidgetTester tester, String fileName) async {
  if (_shotDir.isEmpty) return;
  await tester.runAsync(() async {
    final boundary =
        tester.renderObject(find.byKey(_shotKey)) as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1.0);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await Directory(_shotDir).create(recursive: true);
    await File("$_shotDir/$fileName")
        .writeAsBytes(bytes!.buffer.asUint8List(), flush: true);
    image.dispose();
  });
}

Future<void> _pump(WidgetTester tester, Widget home, String locale) async {
  tester.view.physicalSize = const Size(1100, 1500);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    RepaintBoundary(
      key: _shotKey,
      child: ProviderScope(
        overrides: [
          localeCodeProvider.overrideWith((ref) => locale),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
              brightness: Brightness.light,
              fontFamily: "NotoSansArabic",
              fontFamilyFallback: const ["Roboto"]),
          home: Directionality(
            textDirection:
                locale == "ar" ? TextDirection.rtl : TextDirection.ltr,
            child: home,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await _loadFonts();
  });

  testWidgets("verification screen shows the closed release gate (AR)",
      (tester) async {
    await _pump(tester, const VerificationScreen(), "ar");
    expect(find.text("بوابة الإصدار"), findsOneWidget);
    expect(find.text("نسخة تجريبية — بنود اعتماد مانعة مفتوحة"), findsOneWidget);
    await _capture(tester, "01-verification-release-gate-ar.png");
  });

  testWidgets("verification screen shows the closed release gate (EN)",
      (tester) async {
    await _pump(tester, const VerificationScreen(), "en");
    expect(find.text("Release gate"), findsOneWidget);
    expect(find.text("Preliminary — blocking verification items open"),
        findsOneWidget);
    await _capture(tester, "02-verification-release-gate-en.png");
  });

  testWidgets("earth-fault-loop calculator computes a TN result (AR)",
      (tester) async {
    await _pump(tester, const EarthFaultLoopScreen(), "ar");
    final calcButton = find.byType(FilledButton).first;
    await tester.ensureVisible(calcButton);
    await tester.tap(calcButton);
    await tester.pumpAndSettle();
    // Result card shows the loop impedance value label.
    expect(find.textContaining("Zs"), findsWidgets);
    await _capture(tester, "03-earth-fault-loop-result-ar.png");
  });
}
