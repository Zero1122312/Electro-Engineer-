// Phase 15B1 preview screenshots. Normal test runs only assert the
// scenes render; pass --dart-define=SHOT_DIR=<dir> to also write
// PNGs for Mohamed's preview pack.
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

import "package:electro_engineer/core/calc/drawing.dart";
import "package:electro_engineer/core/drawing/plan_repository.dart";
import "package:electro_engineer/core/l10n/app_strings.dart";
import "package:electro_engineer/core/lighting/lighting_design.dart";
import "package:electro_engineer/core/lighting/luminaire_seed.dart";
import "package:electro_engineer/features/drawing/drawing_editor_screen.dart";
import "package:electro_engineer/features/lighting/widgets/room3d_view.dart";

const String _shotDir = String.fromEnvironment("SHOT_DIR");
const _ar = AppStrings(AppStrings.ar);
final _shotKey = GlobalKey();

const _placed = <PlacedObject>[
  PlacedObject(id: "OBJ1", modelId: "desk", x: 2.2, y: 1.7),
  PlacedObject(id: "OBJ2", modelId: "office_chair", x: 2.2, y: 0.9),
  PlacedObject(id: "OBJ3", modelId: "bed_double", x: 4.7, y: 1.25),
  PlacedObject(
      id: "OBJ4",
      modelId: "panel_surface",
      x: 5.2,
      y: 3.85,
      rotationDeg: 180,
      mountHeightM: 0.8),
  PlacedObject(
      id: "OBJ5",
      modelId: "ac_indoor",
      x: 2.6,
      y: 3.85,
      rotationDeg: 180,
      mountHeightM: 2.4,
      materialOverrides: {"body": "grey_metal", "top": "grey_metal"}),
];

FloorPlan _plan() => FloorPlan(
      name: "مكتب — معاينة 15B1",
      rooms: const [
        PlanRoom(
          id: "R1",
          name: "Office",
          lengthM: 6,
          widthM: 4,
          ceilingHeightM: 3.2,
          useType: "office",
          targetLux: 500,
          u0Target: 0.6,
        ),
      ],
      panels: const [PlanPanel(id: "P1", name: "DB-1", x: 0.5, y: 0.5)],
      circuits: const [
        PlanCircuit(id: "C1", panelId: "P1", name: "Lighting", breakerInA: 10),
      ],
      devices: [
        for (var i = 0; i < 6; i++)
          PlanDevice(
            id: "L${i + 1}",
            kind: "luminaire",
            roomId: "R1",
            circuitId: "C1",
            x: 1.5 + (i % 3) * 1.5,
            y: i < 3 ? 1.0 : 3.0,
            luminaireId: "led_panel_600x600_36w",
          ),
      ],
      placedObjects: _placed,
    );

Future<void> _loadFonts() async {
  final arabic = FontLoader("NotoSansArabic");
  arabic.addFont(rootBundle.load("assets/fonts/NotoSansArabic-Regular.ttf"));
  arabic.addFont(rootBundle.load("assets/fonts/NotoSansArabic-Bold.ttf"));
  await arabic.load();

  // Latin + icon fonts from the Flutter SDK cache so widget-test
  // renders show real glyphs instead of test-font boxes.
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

  // Roboto/Ahem families also carry the Arabic font so canvas text
  // (which uses the default family) renders real glyphs in tests.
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

Future<void> _pumpEditor(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1440, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final repo = InMemoryPlanRepository();
  final stored = StoredPlan(
      id: "shot15b1", plan: _plan(), updatedAt: DateTime(2026, 12, 5));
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
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await _loadFonts();
  });

  testWidgets("screenshot: Drawing Studio with placed models", (tester) async {
    await _pumpEditor(tester);
    final tile = find.byKey(const Key("cad_tree_object:OBJ1"));
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key("cad_insp_model_width_m")), findsOneWidget);
    expect(find.byKey(const Key("cad_model_caveat_strip")), findsOneWidget);
    await _capture(tester, "01-drawing-studio-placed-models.png");
    expect(tester.takeException(), isNull);
  });

  testWidgets("screenshot: 3D library catalog", (tester) async {
    await _pumpEditor(tester);
    final btn = find.byKey(const Key("cad_model_catalog_btn"));
    await tester.ensureVisible(btn);
    await tester.pumpAndSettle();
    await tester.tap(btn);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key("cad_model_grid")), findsOneWidget);
    expect(find.byKey(const Key("cad_model_desk")), findsOneWidget);
    await _capture(tester, "02-model-catalog.png");
    expect(tester.takeException(), isNull);
  });

  testWidgets("screenshot: realistic 3D with placed models", (tester) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final lum = seedLuminaireById["led_panel_600x600_36w"]!;
    final outcome = calculatePointGrid(
      lengthM: 6,
      widthM: 4,
      ceilingM: 3.2,
      workplaneM: 0.8,
      luminaire: lum,
      rows: 2,
      cols: 3,
      maintenanceFactor: 0.8,
      reflectanceSet: "70/50/20",
    );
    await tester.pumpWidget(
      RepaintBoundary(
        key: _shotKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
              brightness: Brightness.light,
              fontFamily: "NotoSansArabic",
              fontFamilyFallback: const ["Roboto"]),
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              appBar: AppBar(title: const Text("ثلاثي الأبعاد — Office")),
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(12),
                child: fm.Theme(
                  data: fm.ThemeData(
                      fontFamily: "NotoSansArabic",
                      fontFamilyFallback: const ["Roboto"]),
                  child: Room3DView(
                    outcome: outcome,
                    luminaire: lum,
                    ceilingM: 3.2,
                    workplaneM: 0.8,
                    strings: _ar,
                    height: 430,
                    initialAzimuth: 30,
                    initialElevation: 32,
                    initialMode: Room3DMode.realistic,
                    placedObjects: _placed,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key("room3d_model_caveat")), findsOneWidget);
    await _capture(tester, "03-realistic-3d-placed-models.png");
    expect(tester.takeException(), isNull);
  });
}
