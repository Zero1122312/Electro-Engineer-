// Phase 15B2 preview screenshots. Normal test runs only assert the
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

const _kitchenObjects = <PlacedObject>[
  PlacedObject(id: "OBJ1", modelId: "kitchen_counter", x: 1.8, y: 0.3),
  PlacedObject(
      id: "OBJ2",
      modelId: "kitchen_wall_cabinet",
      x: 1.8,
      y: 0.175,
      mountHeightM: 1.5),
  PlacedObject(id: "OBJ3", modelId: "fridge", x: 3.2, y: 0.35),
  PlacedObject(id: "OBJ4", modelId: "washing_machine", x: 0.35, y: 2.65),
  PlacedObject(
      id: "OBJ5",
      modelId: "cable_tray",
      mountHeightM: 2.6,
      points: [(0.3, 2.7), (3.3, 2.7)]),
];

const _bathroomObjects = <PlacedObject>[
  PlacedObject(id: "OBJ1", modelId: "basin", x: 0.6, y: 0.25),
  PlacedObject(id: "OBJ2", modelId: "wc", x: 1.3, y: 0.325),
  PlacedObject(id: "OBJ3", modelId: "bathtub", x: 1.2, y: 1.42),
  PlacedObject(
      id: "OBJ4",
      modelId: "water_heater",
      x: 2.1,
      y: 0.22,
      mountHeightM: 1.6),
  PlacedObject(
      id: "OBJ5",
      modelId: "mirror_cabinet",
      x: 0.6,
      y: 0.06,
      mountHeightM: 1.2),
];

FloorPlan _kitchenPlan() => FloorPlan(
      name: "مطبخ — معاينة 15B2",
      rooms: const [
        PlanRoom(
          id: "R1",
          name: "Kitchen",
          lengthM: 3.6,
          widthM: 3.0,
          ceilingHeightM: 3.0,
          useType: "custom",
          targetLux: 300,
          u0Target: 0.6,
        ),
      ],
      panels: const [PlanPanel(id: "P1", name: "DB-1", x: 0.3, y: 2.8)],
      circuits: const [
        PlanCircuit(id: "C1", panelId: "P1", name: "Power", breakerInA: 16),
      ],
      devices: [
        for (var i = 0; i < 4; i++)
          PlanDevice(
            id: "L${i + 1}",
            kind: "luminaire",
            roomId: "R1",
            circuitId: "C1",
            x: 0.9 + (i % 2) * 1.8,
            y: i < 2 ? 0.75 : 2.25,
            luminaireId: "led_panel_600x600_36w",
          ),
        const PlanDevice(
          id: "S1",
          kind: "socket",
          roomId: "R1",
          circuitId: "C1",
          x: 1.8,
          y: 0.05,
          mountingHeightM: 1.1,
        ),
      ],
      placedObjects: _kitchenObjects,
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

Future<void> _pumpEditor(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1440, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final repo = InMemoryPlanRepository();
  final stored = StoredPlan(
      id: "shot15b2", plan: _kitchenPlan(), updatedAt: DateTime(2026, 12, 5));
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

Future<void> _pump3d(
  WidgetTester tester, {
  required String title,
  required double lengthM,
  required double widthM,
  required List<PlacedObject> objects,
  required int rows,
  required int cols,
}) async {
  tester.view.physicalSize = const Size(1280, 1000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final lum = seedLuminaireById["led_panel_600x600_36w"]!;
  final outcome = calculatePointGrid(
    lengthM: lengthM,
    widthM: widthM,
    ceilingM: 3.0,
    workplaneM: 0.8,
    luminaire: lum,
    rows: rows,
    cols: cols,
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
            appBar: AppBar(title: Text(title)),
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: fm.Theme(
                data: fm.ThemeData(
                    fontFamily: "NotoSansArabic",
                    fontFamilyFallback: const ["Roboto"]),
                child: Room3DView(
                  outcome: outcome,
                  luminaire: lum,
                  ceilingM: 3.0,
                  workplaneM: 0.8,
                  strings: _ar,
                  height: 430,
                  initialAzimuth: 30,
                  initialElevation: 32,
                  initialMode: Room3DMode.realistic,
                  placedObjects: objects,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await _loadFonts();
  });

  testWidgets("screenshot: kitchen plan in Drawing Studio", (tester) async {
    await _pumpEditor(tester);
    final tile = find.byKey(const Key("cad_tree_object:OBJ1"));
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key("cad_insp_collision_badge")), findsOneWidget);
    await _capture(tester, "01-kitchen-plan.png");
    expect(tester.takeException(), isNull);
  });

  testWidgets("screenshot: kitchen realistic 3D", (tester) async {
    await _pump3d(tester,
        title: "ثلاثي الأبعاد — مطبخ",
        lengthM: 3.6,
        widthM: 3.0,
        objects: _kitchenObjects,
        rows: 2,
        cols: 2);
    expect(find.byKey(const Key("room3d_model_caveat")), findsOneWidget);
    await _capture(tester, "02-kitchen-3d.png");
    expect(tester.takeException(), isNull);
  });

  testWidgets("screenshot: bathroom realistic 3D", (tester) async {
    await _pump3d(tester,
        title: "ثلاثي الأبعاد — حمام",
        lengthM: 2.4,
        widthM: 1.8,
        objects: _bathroomObjects,
        rows: 1,
        cols: 2);
    expect(find.byKey(const Key("room3d_model_caveat")), findsOneWidget);
    await _capture(tester, "03-bathroom-3d.png");
    expect(tester.takeException(), isNull);
  });

  testWidgets("screenshot: 3D library catalog, kitchen category",
      (tester) async {
    await _pumpEditor(tester);
    final btn = find.byKey(const Key("cad_model_catalog_btn"));
    await tester.ensureVisible(btn);
    await tester.pumpAndSettle();
    await tester.tap(btn);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key("cad_model_chip_kitchen")));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key("cad_model_fridge")), findsOneWidget);
    await _capture(tester, "04-catalog.png");
    expect(tester.takeException(), isNull);
  });
}
