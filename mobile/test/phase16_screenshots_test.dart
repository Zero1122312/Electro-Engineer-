// Phase 16 preview screenshots. Normal test runs only assert the
// scenes render; pass --dart-define=SHOT_DIR=<dir> to also write
// PNGs (and the lighting report PDF) for Mohamed's preview pack.
import "dart:io";
import "dart:typed_data";
import "dart:ui" as ui;

import "package:flutter/rendering.dart";
import "package:flutter/services.dart"
    show FontLoader, LogicalKeyboardKey, rootBundle;
import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:shared_preferences/shared_preferences.dart";
import "package:flutter_test/flutter_test.dart";

import "package:electro_engineer/core/calc/drawing.dart";
import "package:electro_engineer/core/calc/lighting_advisor.dart";
import "package:electro_engineer/core/drawing/plan_repository.dart";
import "package:electro_engineer/core/l10n/app_strings.dart";
import "package:electro_engineer/core/lighting/luminaire_seed.dart";
import "package:electro_engineer/features/drawing/cad/lighting_report_pdf.dart";
import "package:electro_engineer/features/drawing/drawing_editor_screen.dart";

const String _shotDir = String.fromEnvironment("SHOT_DIR");
final _shotKey = GlobalKey();

/// Apartment linework as a DXF tracing background (10 x 8 m).
const _backgroundSegments = <PlanBackgroundSegment>[
  PlanBackgroundSegment(x1: 0, y1: 0, x2: 10, y2: 0),
  PlanBackgroundSegment(x1: 10, y1: 0, x2: 10, y2: 8),
  PlanBackgroundSegment(x1: 10, y1: 8, x2: 0, y2: 8),
  PlanBackgroundSegment(x1: 0, y1: 8, x2: 0, y2: 0),
  PlanBackgroundSegment(x1: 6, y1: 0, x2: 6, y2: 5),
  PlanBackgroundSegment(x1: 6, y1: 5, x2: 10, y2: 5),
  PlanBackgroundSegment(x1: 0, y1: 5, x2: 4, y2: 5),
  PlanBackgroundSegment(x1: 4, y1: 5, x2: 4, y2: 8),
];

FloorPlan _apartmentPlan() => FloorPlan(
      name: "شقة — معاينة Lighting Studio Pro",
      rooms: const [
        PlanRoom(
          id: "R1",
          name: "مكتب",
          lengthM: 6,
          widthM: 5,
          ceilingHeightM: 3.0,
          workingPlaneHeightM: 0.75,
          useType: "office",
          targetLux: 500,
          u0Target: 0.6,
          polygon: [(0, 0), (6, 0), (6, 5), (0, 5)],
        ),
        PlanRoom(
          id: "R2",
          name: "مطبخ",
          x: 6,
          y: 0,
          lengthM: 4,
          widthM: 5,
          ceilingHeightM: 3.0,
          workingPlaneHeightM: 0.75,
          useType: "kitchen",
          targetLux: 300,
          u0Target: 0.6,
          polygon: [(6, 0), (10, 0), (10, 5), (6, 5)],
        ),
      ],
      panels: const [PlanPanel(id: "P1", name: "DB-1", x: 0.4, y: 4.6)],
      circuits: const [
        PlanCircuit(id: "C1", panelId: "P1", name: "Lighting", breakerInA: 16),
      ],
      devices: [
        PlanDevice(
          id: "L1",
          kind: "luminaire",
          roomId: "R1",
          circuitId: "C1",
          x: 3,
          y: 2.5,
          luminaireId: "philips-coreline-panel-rc132v-g6-36s-840-w60l60-oc",
        ),
        for (var i = 0; i < 4; i++)
          PlanDevice(
            id: "K${i + 1}",
            kind: "luminaire",
            roomId: "R2",
            circuitId: "C1",
            x: 7 + (i % 2) * 2,
            y: i < 2 ? 1.25 : 3.75,
            luminaireId: "philips-coreline-downlight-dn142b-20s-840-ugr19",
          ),
      ],
      background: const PlanBackground(
        source: "apartment.dxf",
        segments: _backgroundSegments,
      ),
    );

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

Future<void> _pumpEditor(WidgetTester tester, FloorPlan plan) async {
  tester.view.physicalSize = const Size(1440, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final repo = InMemoryPlanRepository();
  final stored =
      StoredPlan(id: "shot16", plan: plan, updatedAt: DateTime(2026, 12, 5));
  await repo.saveAll([stored]);
  await tester.pumpWidget(
    RepaintBoundary(
      key: _shotKey,
      child: ProviderScope(
        overrides: [
          planRepositoryProvider.overrideWithValue(repo),
          localeCodeProvider.overrideWith((ref) => "ar"),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
              brightness: Brightness.light,
              fontFamily: "NotoSansArabic",
              fontFamilyFallback: const ["Roboto"]),
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: DrawingEditorScreen(stored: stored),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
  await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await _loadFonts();
  });

  testWidgets("scene 1: CAD background with traced rooms", (tester) async {
    await _pumpEditor(tester, _apartmentPlan());
    expect(find.byKey(const Key("cad_canvas_paint")), findsOneWidget);
    await _capture(tester, "01-cad-traced-rooms.png");
  });

  testWidgets("scene 2: Philips catalog sheet", (tester) async {
    await _pumpEditor(tester, _apartmentPlan());
    await tester.tap(find.byKey(const Key("cad_catalog_btn")));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key("cad_catalog_grid")), findsOneWidget);
    await tester.tap(find.byKey(const Key("cad_catalog_filter_philips")));
    await tester.pumpAndSettle();
    await _capture(tester, "02-philips-catalog.png");
  });

  testWidgets("scene 3: advisor NEED MORE -> Apply -> PASS", (tester) async {
    final plan = FloorPlan(
      name: "مكتب — مستشار الإضاءة",
      rooms: const [
        PlanRoom(
          id: "R1",
          name: "مكتب",
          lengthM: 6,
          widthM: 4,
          ceilingHeightM: 3.0,
          workingPlaneHeightM: 0.75,
          useType: "office",
          targetLux: 500,
          u0Target: 0.6,
          polygon: [(0, 0), (6, 0), (6, 4), (0, 4)],
        ),
      ],
      panels: const [PlanPanel(id: "P1", name: "DB-1", x: 0.4, y: 3.6)],
      circuits: const [
        PlanCircuit(id: "C1", panelId: "P1", name: "Lighting", breakerInA: 16),
      ],
      devices: const [
        PlanDevice(
          id: "L1",
          kind: "luminaire",
          roomId: "R1",
          circuitId: "C1",
          x: 3,
          y: 2,
          luminaireId: "led_panel_600x600_36w",
        ),
      ],
    );
    await _pumpEditor(tester, plan);
    expect(find.byKey(const Key("advisor_panel")), findsOneWidget);
    await _capture(tester, "03-advisor-need-more.png");
    final apply = find.byKey(const Key("advisor_apply_need_more"));
    expect(apply, findsOneWidget);
    await tester.ensureVisible(apply);
    await tester.tap(apply);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await _capture(tester, "04-advisor-pass.png");
  });

  testWidgets("scene 4: lighting report PDF", (tester) async {
    final plan = _apartmentPlan();
    final room = plan.rooms.first;
    final lum =
        seedLuminaireById["philips-coreline-panel-rc132v-g6-36s-840-w60l60-oc"]!;
    final advisor = lightingAdvisorCalc(
      points: room.points,
      ceilingHeightM: room.ceilingHeightM,
      workingPlaneHeightM: room.workingPlaneHeightM,
      luminaire: lum,
      alternatives: seedLuminaires,
      spaceType: "office",
      rows: 2,
      cols: 3,
    );
    final bytes = await tester.runAsync(() => buildLightingReportPdf(
          room: room,
          luminaire: lum,
          advisor: advisor,
          strings: const AppStrings(AppStrings.ar),
          alternatives: seedLuminaires,
        ));
    expect(bytes, isNotNull);
    expect(bytes!.length, greaterThan(1000));
    expect(String.fromCharCodes(bytes.take(4)), "%PDF");
    if (_shotDir.isNotEmpty) {
      await tester.runAsync(() async {
        await Directory(_shotDir).create(recursive: true);
        await File("$_shotDir/lighting-report.pdf").writeAsBytes(bytes);
      });
    }
  });
}
