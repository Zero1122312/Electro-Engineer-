import "dart:ui" as ui;

import "package:electro_engineer/core/calc/drawing.dart";
import "package:electro_engineer/core/l10n/app_strings.dart";
import "package:electro_engineer/core/lighting/lighting_design.dart";
import "package:electro_engineer/core/lighting/luminaire_models.dart";
import "package:electro_engineer/core/lighting/luminaire_seed.dart";
import "package:electro_engineer/core/visuals/visual_style.dart";
import "package:electro_engineer/features/drawing/cad/cad_tools.dart";
import "package:electro_engineer/features/lighting/widgets/room3d_view.dart";
import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";

/// Phase 15B2 tests (child C scope): kitchen/bathroom room
/// templates, socket mounting-height presets + device JSON,
/// luminaire ceiling bodies and socket/switch wall plates in 3D.

const _ar = AppStrings(AppStrings.ar);
const _en = AppStrings(AppStrings.en);

Luminaire get _panel => seedLuminaireById["led_panel_600x600_36w"]!;
Luminaire get _downlight => seedLuminaireById["led_downlight_18w"]!;
Luminaire get _batten => seedLuminaireById["led_batten_1200_40w"]!;

LightingOutcome _outcome() => calculatePointGrid(
      lengthM: 6,
      widthM: 4,
      ceilingM: 3.2,
      workplaneM: 0.8,
      luminaire: _panel,
      rows: 2,
      cols: 3,
      maintenanceFactor: 0.8,
      reflectanceSet: "70/50/20",
    );

const _palette = VisualPalette(
  primary: Colors.blue,
  secondary: Colors.teal,
  tertiary: Colors.deepPurple,
  surface: Colors.white,
  surfaceMuted: Color(0xFFEEEEEE),
  outline: Colors.grey,
  text: Colors.black,
  mutedText: Colors.black54,
  error: Colors.red,
  success: Colors.green,
  warning: Colors.amber,
  brightness: Brightness.light,
);

double _minZ(List<Room3DQuad> quads) => quads
    .expand((q) => q.points)
    .map((p) => p.$3)
    .fold(double.infinity, (a, b) => a < b ? a : b);

double _maxZ(List<Room3DQuad> quads) => quads
    .expand((q) => q.points)
    .map((p) => p.$3)
    .fold(0.0, (a, b) => a > b ? a : b);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group("Room templates (Phase 15B2)", () {
    test("kitchen template: 300 lx, 3.6x3.0 m", () {
      final kitchen =
          cadRoomTemplates.firstWhere((t) => t.id == "kitchen");
      expect(kitchen.targetLux, 300);
      expect(kitchen.lengthM, closeTo(3.6, 1e-9));
      expect(kitchen.widthM, closeTo(3.0, 1e-9));
      expect(kitchen.labelKey, "cad_template_kitchen");
    });

    test("bathroom template: 200 lx, 2.4x1.8 m", () {
      final bathroom =
          cadRoomTemplates.firstWhere((t) => t.id == "bathroom");
      expect(bathroom.targetLux, 200);
      expect(bathroom.lengthM, closeTo(2.4, 1e-9));
      expect(bathroom.widthM, closeTo(1.8, 1e-9));
    });

    test("Phase 14 templates keep their EN 12464 targets", () {
      final byId = {for (final t in cadRoomTemplates) t.id: t};
      expect(byId.keys.toSet(), {
        "office",
        "classroom",
        "shop",
        "corridor",
        "warehouse",
        "kitchen",
        "bathroom",
      });
      expect(byId["office"]!.targetLux, 500);
      expect(byId["classroom"]!.targetLux, 300);
      expect(byId["shop"]!.targetLux, 300);
      expect(byId["corridor"]!.targetLux, 100);
      expect(byId["warehouse"]!.targetLux, 200);
      for (final t in cadRoomTemplates) {
        expect(t.lengthM, greaterThan(0), reason: t.id);
        expect(t.widthM, greaterThan(0), reason: t.id);
        expect(t.targetLux, greaterThan(0), reason: t.id);
      }
    });

    test("every template label resolves in Arabic and English", () {
      for (final t in cadRoomTemplates) {
        expect(_ar.t(t.labelKey), isNot(t.labelKey), reason: t.labelKey);
        expect(_en.t(t.labelKey), isNot(t.labelKey), reason: t.labelKey);
      }
      expect(_en.t("cad_template_kitchen"), contains("300"));
      expect(_en.t("cad_template_bathroom"), contains("200"));
    });

    test("kitchen/bathroom templates build valid rooms", () {
      for (final id in ["kitchen", "bathroom"]) {
        final t = cadRoomTemplates.firstWhere((e) => e.id == id);
        final room = PlanRoom(
          id: "R1",
          name: id,
          lengthM: t.lengthM,
          widthM: t.widthM,
          useType: t.useType,
          targetLux: t.targetLux,
        );
        final round = PlanRoom.fromJson(room.toJson());
        expect(round.targetLux, t.targetLux, reason: id);
        expect(round.lengthM, closeTo(t.lengthM, 1e-9), reason: id);
        expect(round.widthM, closeTo(t.widthM, 1e-9), reason: id);
      }
    });
  });

  group("Mounting-height presets + device JSON", () {
    const room = PlanRoom(id: "R1", name: "Kitchen", lengthM: 3.6, widthM: 3);

    PlanDevice device(String kind, {double? mount}) => PlanDevice(
          id: "D1",
          kind: kind,
          roomId: "R1",
          x: 1,
          y: 0.1,
          mountingHeightM: mount,
        );

    test("preset values: general 0.30, kitchen 1.10, bathroom 1.20", () {
      expect(socketMountGeneralM, 0.30);
      expect(socketMountKitchenM, 1.10);
      expect(socketMountBathroomM, 1.20);
      expect(switchMountDefaultM, 1.20);
      expect(
        socketMountPresets.map((p) => p.$2).toList(),
        [0.30, 1.10, 1.20],
      );
      for (final (key, _) in socketMountPresets) {
        expect(_ar.t(key), isNot(key), reason: key);
        expect(_en.t(key), isNot(key), reason: key);
      }
      expect(_ar.t("cad_mount_presets"), isNot("cad_mount_presets"));
      expect(_en.t("cad_mount_presets"), isNot("cad_mount_presets"));
    });

    test("absent mounting_height_m falls back to kind defaults", () {
      final socket = PlanDevice.fromJson({
        "id": "S1",
        "kind": "socket",
        "room_id": "R1",
        "x": 1.0,
        "y": 0.1,
      });
      expect(socket.mountingHeightM, isNull);
      expect(deviceMountHeightM(socket, room), 0.30);
      expect(deviceMountHeightM(device("switch"), room), 1.20);
      expect(deviceMountHeightM(device("luminaire"), room), 3.0);
    });

    test("explicit mounting height round-trips through JSON", () {
      final socket = device("socket", mount: socketMountKitchenM);
      final json = socket.toJson();
      expect(json["mounting_height_m"], 1.10);
      final back = PlanDevice.fromJson(json);
      expect(back.mountingHeightM, 1.10);
      expect(deviceMountHeightM(back, room), 1.10);
      final bath = PlanDevice.fromJson(
          device("socket", mount: socketMountBathroomM).toJson());
      expect(deviceMountHeightM(bath, room), 1.20);
    });

    test("plan JSON round-trip keeps device mounting heights", () {
      final plan = FloorPlan(
        name: "15B2",
        rooms: [room],
        devices: [
          device("socket", mount: 1.10),
          const PlanDevice(
              id: "SW1", kind: "switch", roomId: "R1", x: 0.2, y: 1),
        ],
      );
      final back = FloorPlan.fromJson(plan.toJson());
      expect(back.devices.length, 2);
      expect(back.devices[0].mountingHeightM, 1.10);
      expect(back.devices[1].mountingHeightM, isNull);
      expect(deviceMountHeightM(back.devices[1], room), 1.20);
    });
  });

  group("Luminaire body specs", () {
    test("panel / downlight / batten dimensions (plan 3.4)", () {
      final panel = luminaireBodySpec3d("panel");
      expect(panel.cylinder, isFalse);
      expect(panel.widthM, 0.60);
      expect(panel.depthM, 0.60);
      expect(panel.heightM, 0.05);

      final down = luminaireBodySpec3d("downlight");
      expect(down.cylinder, isTrue);
      expect(down.widthM / 2, closeTo(0.09, 1e-9));

      final batten = luminaireBodySpec3d("batten");
      expect(batten.cylinder, isFalse);
      expect(batten.widthM, 1.20);
      expect(batten.depthM, 0.15);
      expect(batten.heightM, 0.06);
    });

    test("seed types and unknown types resolve to a body", () {
      for (final lum in [_panel, _downlight, _batten]) {
        final spec = luminaireBodySpec3d(lum.luminaireType);
        expect(spec.heightM, greaterThan(0), reason: lum.id);
      }
      expect(luminaireBodySpec3d("highbay").cylinder, isTrue);
      expect(luminaireBodySpec3d("spot").cylinder, isTrue);
      expect(luminaireBodySpec3d("something-new").widthM, 0.60);
    });
  });

  group("Luminaire body quads", () {
    List<Room3DQuad> bodies(
      String type, {
      bool section = false,
      bool falseColour = false,
      double azimuth = 35,
      double elevation = 35,
    }) =>
        buildLuminaireBodyQuads3d(
          luminaireType: type,
          positions: _outcome().positions,
          floorMeanLux: 500,
          glowTint: cctTint3d(4000),
          roomLengthM: 6,
          roomWidthM: 4,
          ceilingM: 3.2,
          azimuthDeg: azimuth,
          elevationDeg: elevation,
          section: section,
          falseColour: falseColour,
        );

    test("panel bodies sit flush under the ceiling", () {
      final quads = bodies("panel");
      expect(quads, isNotEmpty);
      expect(
          quads.every((q) => q.kind == "luminaire-body:panel"), isTrue);
      expect(_maxZ(quads), closeTo(3.2, 1e-9));
      expect(_minZ(quads), closeTo(3.2 - 0.05, 1e-9));
      // 6 positions x 6 box faces, minus backfaces.
      expect(quads.length, lessThanOrEqualTo(36));
      for (var i = 1; i < quads.length; i++) {
        expect(quads[i - 1].depth, greaterThanOrEqualTo(quads[i].depth));
      }
    });

    test("housing faces are Lambert-shaded, underside culled from above",
        () {
      // The orbit camera stays above the room (elevation 5-85
      // deg), so the downward emitting underside is backface-
      // culled and the glow sprite carries the emission; the
      // visible housing faces shade by orientation.
      final quads = bodies("panel");
      expect(quads, isNotEmpty);
      expect(quads.every((q) => q.color != room3dSilhouetteColor), isTrue);
      final luminances =
          quads.map((q) => q.color.computeLuminance()).toSet();
      expect(luminances.length, greaterThan(1));
    });

    test("downlight bodies are cylinders (8 side faces + caps)", () {
      final quads = bodies("downlight");
      expect(quads, isNotEmpty);
      expect(_minZ(quads), closeTo(3.2 - 0.10, 1e-9));
      // Bottom caps are 8-point polygons.
      expect(quads.any((q) => q.points.length == 8), isTrue);
    });

    test("batten bodies span 1.20 m along x", () {
      final quads = bodies("batten");
      final xs = quads.expand((q) => q.points).map((p) => p.$1);
      final positions = _outcome().positions;
      final firstX = positions.map((p) => p.$1).reduce((a, b) => a < b ? a : b);
      expect(xs.reduce((a, b) => a < b ? a : b), closeTo(firstX - 0.6, 1e-9));
      expect(_minZ(quads), closeTo(3.2 - 0.06, 1e-9));
    });

    test("section cut drops ceiling bodies above 1.2 m", () {
      expect(bodies("panel", section: true), isEmpty);
      expect(bodies("downlight", section: true), isEmpty);
    });

    test("false-colour bodies are neutral grey silhouettes", () {
      final quads = bodies("panel", falseColour: true);
      expect(quads, isNotEmpty);
      expect(quads.every((q) => q.color == room3dSilhouetteColor), isTrue);
    });

    test("no positions -> no bodies", () {
      final quads = buildLuminaireBodyQuads3d(
        luminaireType: "panel",
        positions: const [],
        floorMeanLux: 500,
        glowTint: cctTint3d(4000),
        roomLengthM: 6,
        roomWidthM: 4,
        ceilingM: 3.2,
        azimuthDeg: 35,
        elevationDeg: 35,
      );
      expect(quads, isEmpty);
    });
  });

  group("Socket/switch plates", () {
    test("nearest-wall selection", () {
      expect(plateWall3d(3, 0.1, 6, 4), "south");
      expect(plateWall3d(3, 3.9, 6, 4), "north");
      expect(plateWall3d(0.1, 2, 6, 4), "west");
      expect(plateWall3d(5.9, 2, 6, 4), "east");
      expect(plateWall3d(3, 2, 6, 4), "south"); // centre tie -> south
    });

    List<Room3DQuad> plates(
      List<Room3DPlatePoint> pts, {
      bool section = false,
      bool falseColour = false,
      double azimuth = 35,
      double elevation = 35,
    }) =>
        buildDevicePlateQuads3d(
          plates: pts,
          floorMeanLux: 500,
          roomLengthM: 6,
          roomWidthM: 4,
          ceilingM: 3.2,
          azimuthDeg: azimuth,
          elevationDeg: elevation,
          section: section,
          falseColour: falseColour,
        );

    test("socket plate flush to the south wall at 0.30 m", () {
      final quads = plates(const [
        Room3DPlatePoint(x: 3, y: 0.05, heightM: 0.30, kind: "socket"),
      ]);
      expect(quads, isNotEmpty);
      expect(quads.every((q) => q.kind == "plate:socket"), isTrue);
      final ys = quads.expand((q) => q.points).map((p) => p.$2);
      expect(ys.reduce((a, b) => a < b ? a : b), closeTo(0, 1e-9));
      // From azimuth 35 the south plate front faces away (culled);
      // the box still spans the full 0.02 m depth.
      expect(ys.reduce((a, b) => a > b ? a : b),
          closeTo(room3dPlateDepthM, 1e-9));
      expect(_minZ(quads), closeTo(0.30 - 0.04, 1e-9));
      expect(_maxZ(quads), closeTo(0.30 + 0.04, 1e-9));
      // From the opposite azimuth the front + inset face show.
      final front = plates(
        const [Room3DPlatePoint(x: 3, y: 0.05, heightM: 0.30, kind: "socket")],
        azimuth: 215,
      );
      final frontYs = front.expand((q) => q.points).map((p) => p.$2);
      expect(frontYs.reduce((a, b) => a > b ? a : b),
          closeTo(room3dPlateDepthM + 0.0015, 1e-9));
    });

    test("switch plate at 1.20 m on the west wall", () {
      final quads = plates(const [
        Room3DPlatePoint(x: 0.05, y: 2, heightM: 1.20, kind: "switch"),
      ]);
      expect(quads, isNotEmpty);
      expect(quads.every((q) => q.kind == "plate:switch"), isTrue);
      final xs = quads.expand((q) => q.points).map((p) => p.$1);
      expect(xs.reduce((a, b) => a < b ? a : b), closeTo(0, 1e-9));
      expect(_minZ(quads), closeTo(1.20 - 0.04, 1e-9));
      expect(_maxZ(quads), closeTo(1.20 + 0.04, 1e-9));
    });

    test("kitchen socket preset height reaches the plate", () {
      final quads = plates(const [
        Room3DPlatePoint(
            x: 5.9, y: 2, heightM: socketMountKitchenM, kind: "socket"),
      ]);
      expect(_minZ(quads), closeTo(1.10 - 0.04, 1e-9));
      final xs = quads.expand((q) => q.points).map((p) => p.$1);
      expect(xs.reduce((a, b) => a > b ? a : b), closeTo(6, 1e-9));
    });

    test("section keeps the socket plate, clips the switch top", () {
      final socket = plates(
        const [Room3DPlatePoint(x: 3, y: 0.05, heightM: 0.30, kind: "socket")],
        section: true,
      );
      expect(socket, isNotEmpty);
      final switchSection = plates(
        const [Room3DPlatePoint(x: 3, y: 0.05, heightM: 1.20, kind: "switch")],
        section: true,
      );
      // Side/front faces cross the 1.2 m cut and stay (whole-face
      // rule); the top face at 1.24 m drops out.
      expect(switchSection, isNotEmpty);
      expect(_maxZ(switchSection), closeTo(1.24, 1e-9));
      final switchFull = plates(
        const [Room3DPlatePoint(x: 3, y: 0.05, heightM: 1.20, kind: "switch")],
      );
      expect(switchSection.length, lessThan(switchFull.length));
    });

    test("false-colour plates are neutral grey", () {
      final quads = plates(
        const [Room3DPlatePoint(x: 3, y: 0.05, heightM: 0.30, kind: "socket")],
        falseColour: true,
      );
      expect(quads, isNotEmpty);
      expect(quads.every((q) => q.color == room3dSilhouetteColor), isTrue);
    });

    test("room3dPlatePoints filters kinds/rooms and localises", () {
      const room =
          PlanRoom(id: "R1", name: "K", x: 10, y: 5, lengthM: 3.6, widthM: 3);
      final pts = room3dPlatePoints([
        const PlanDevice(
            id: "S1", kind: "socket", roomId: "R1", x: 11, y: 5.1,
            mountingHeightM: 1.10),
        const PlanDevice(
            id: "SW1", kind: "switch", roomId: "R1", x: 10.2, y: 6),
        const PlanDevice(
            id: "L1", kind: "luminaire", roomId: "R1", x: 11, y: 6),
        const PlanDevice(
            id: "S2", kind: "socket", roomId: "R2", x: 11, y: 5.1),
      ], room);
      expect(pts.length, 2);
      expect(pts[0].kind, "socket");
      expect(pts[0].x, closeTo(1, 1e-9));
      expect(pts[0].y, closeTo(0.1, 1e-9));
      expect(pts[0].heightM, 1.10);
      expect(pts[1].kind, "switch");
      expect(pts[1].heightM, 1.20);
    });
  });

  group("Painter integration", () {
    final sharedOutcome = _outcome();

    Room3DPainter painterFor({
      Room3DMode mode = Room3DMode.realistic,
      List<Room3DPlatePoint> platePoints = const [],
      bool section = false,
    }) {
      final outcome = sharedOutcome;
      final (mn, mx) = gridMinMax3d(outcome.grid);
      return Room3DPainter(
        outcome: outcome,
        luminaire: _panel,
        wallGrids: const {},
        ceilingM: 3.2,
        workplaneM: 0.8,
        azimuth: 35,
        elevation: 35,
        zoom: 1,
        minLux: mn,
        maxLux: mx,
        palette: _palette,
        mode: mode,
        section: section,
        platePoints: platePoints,
      );
    }

    void paintOnce(Room3DPainter painter) {
      final recorder = ui.PictureRecorder();
      painter.paint(Canvas(recorder), const Size(420, 340));
      recorder.endRecording().dispose();
    }

    const samplePlates = [
      Room3DPlatePoint(x: 3, y: 0.05, heightM: 0.30, kind: "socket"),
      Room3DPlatePoint(x: 0.05, y: 2, heightM: 1.20, kind: "switch"),
    ];

    test("realistic painter renders bodies + plates", () {
      paintOnce(painterFor(platePoints: samplePlates));
      paintOnce(painterFor(platePoints: samplePlates, section: true));
    });

    test("false-colour painter renders silhouettes", () {
      paintOnce(painterFor(
          mode: Room3DMode.falseColour, platePoints: samplePlates));
      paintOnce(painterFor(mode: Room3DMode.falseColour));
    });

    test("shouldRepaint tracks platePoints", () {
      final a = painterFor();
      expect(painterFor().shouldRepaint(a), isFalse);
      expect(painterFor(platePoints: samplePlates).shouldRepaint(a), isTrue);
    });

    testWidgets("Room3DView forwards platePoints to the painter",
        (tester) async {
      tester.view.physicalSize = const Size(900, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Room3DView(
              outcome: _outcome(),
              luminaire: _panel,
              ceilingM: 3.2,
              strings: _en,
              initialMode: Room3DMode.realistic,
              platePoints: samplePlates,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final paint =
          tester.widget<CustomPaint>(find.byKey(const Key("room3d_canvas")));
      final painter = paint.painter! as Room3DPainter;
      expect(painter.platePoints.length, 2);
    });
  });
}
