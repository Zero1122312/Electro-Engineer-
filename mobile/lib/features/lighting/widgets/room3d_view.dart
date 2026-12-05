import "dart:math";

import "package:flutter/material.dart";

import "../../../core/calc/calc_result.dart";
import "../../../core/calc/drawing.dart";
import "../../../core/calc/models3d.dart";
import "../../../core/calc/photometry.dart";
import "../../../core/l10n/app_strings.dart";
import "../../../core/lighting/lighting_design.dart";
import "../../../core/lighting/luminaire_models.dart";
import "../../../core/visuals/visual_style.dart";
import "heatmap.dart" show luxColor;

/// One projected quad of the 3D room view (3D corners in metres).
class Room3DQuad {
  /// (x, y, z) corners in metres, ordered around the quad.
  final List<(double, double, double)> points;
  final Color color;
  final double depth;

  /// Face tag: "" for false-colour cells/bands, "floor", "ceiling" or
  /// "wall:<name>" for realistic-mode faces (Phase 14).
  final String kind;

  const Room3DQuad({
    required this.points,
    required this.color,
    required this.depth,
    this.kind = "",
  });
}

/// Rendering mode of the 3D room view (Phase 14).
enum Room3DMode {
  /// False-colour lux cells/bands on the shared [luxColor] scale.
  falseColour,

  /// Solid materials shaded by face mean illuminance (Lambert-style
  /// approximation, see [shadingFactor3d]) with luminaire glow sprites.
  realistic,
}

/// Section cut height in metres for the section view (Phase 14).
const double room3dSectionHeightM = 1.2;

/// Realistic-mode material base colours (Phase 14): warm-grey floor,
/// warm off-white walls, light-grey ceiling.
const Color room3dFloorBase = Color(0xFFA79B8A);
const Color room3dWallBase = Color(0xFFF3EEE3);
const Color room3dCeilingBase = Color(0xFFD9D9D9);

/// Lambert-style brightness factor for a face mean illuminance:
/// 0 lx -> 0.25, 1000 lx (and above) -> 1.0, linear between.
double shadingFactor3d(double lux) {
  if (!lux.isFinite || lux <= 0) return 0.25;
  return 0.25 + 0.75 * (lux / 1000).clamp(0.0, 1.0).toDouble();
}

/// [base] darkened by [shadingFactor3d] of [lux] (Phase 14).
Color shadedColor3d(Color base, double lux) =>
    Color.lerp(const Color(0xFF0D0D0D), base, shadingFactor3d(lux))!;

/// Mean of a lux grid; 0 for an empty grid.
double meanLux3d(List<List<double>> grid) {
  var sum = 0.0;
  var count = 0;
  for (final row in grid) {
    for (final v in row) {
      if (v.isFinite) {
        sum += v;
        count++;
      }
    }
  }
  return count == 0 ? 0 : sum / count;
}

/// Mean vertical illuminance of a [wallLuxGrid3d] grid; [fallback] when
/// the grid is missing or empty.
double wallMeanLux3d(
  List<List<(double, double, double)>>? grid, {
  double fallback = 0,
}) {
  if (grid == null || grid.isEmpty) return fallback;
  var sum = 0.0;
  var count = 0;
  for (final row in grid) {
    for (final cell in row) {
      if (cell.$3.isFinite) {
        sum += cell.$3;
        count++;
      }
    }
  }
  return count == 0 ? fallback : sum / count;
}

/// Glow sprite radius in px for a luminaire flux, clamped 6..28 px.
double glowRadiusPx3d(double lumens) {
  if (!lumens.isFinite || lumens <= 0) return 6;
  return (lumens / 200).clamp(6.0, 28.0).toDouble();
}

/// Glow tint for a correlated colour temperature: warm amber at
/// 2700 K grading to cool blue-white at 6500 K.
Color cctTint3d(double cctK) {
  if (!cctK.isFinite || cctK <= 0) return const Color(0xFFFFE0B2);
  final t = ((cctK - 2700) / (6500 - 2700)).clamp(0.0, 1.0).toDouble();
  return Color.lerp(const Color(0xFFFFA726), const Color(0xFF90CAF9), t)!;
}

/// Wall height actually drawn: the section view clips walls at
/// [room3dSectionHeightM].
double effectiveWallHeight3d(double wallHeightM, bool section) {
  final h = wallHeightM.isFinite ? max(wallHeightM, 0.0) : 0.0;
  return section ? min(h, room3dSectionHeightM) : h;
}

/// Project a room point to view coordinates (metres, y down on screen)
/// plus a depth key (larger = farther from the camera).
///
/// [azimuthDeg] rotates the camera around the room (0 = camera on the
/// south side looking north); [elevationDeg] is the camera elevation
/// above the horizontal. The room centre is the projection origin.
(double, double, double) projectRoom3d(
  double x,
  double y,
  double z, {
  required double lengthM,
  required double widthM,
  required double ceilingM,
  required double azimuthDeg,
  required double elevationDeg,
}) {
  final a = azimuthDeg * pi / 180;
  final e = elevationDeg * pi / 180;
  final dx = x - lengthM / 2;
  final dy = y - widthM / 2;
  final dz = z - ceilingM / 2;
  // Screen-right axis in plan and view direction (away from camera).
  final sx = dx * cos(a) + dy * sin(a);
  final syPlan = -dx * sin(a) + dy * cos(a);
  final sy = -(dz * cos(e) - syPlan * sin(e));
  final depth = syPlan * cos(e) - dz * sin(e);
  return (sx, sy, depth);
}

/// Walls visible (back walls) for a camera azimuth: the two walls whose
/// outward normal points away from the camera.
List<String> visibleWalls3d(double azimuthDeg) {
  final a = azimuthDeg * pi / 180;
  final vdX = -sin(a);
  final vdY = cos(a);
  final walls = <String>[];
  if (vdY > 0.001) walls.add("north");
  if (vdY < -0.001) walls.add("south");
  if (vdX > 0.001) walls.add("east");
  if (vdX < -0.001) walls.add("west");
  return walls;
}

/// Coarse vertical-illuminance grid for one wall (<= 12 x 6 cells).
/// Returns rows bottom-to-top of (alongM, heightM, lux) samples.
List<List<(double, double, double)>> wallLuxGrid3d({
  required String wall,
  required Luminaire luminaire,
  required List<(double, double)> positions,
  required double lengthM,
  required double widthM,
  required double ceilingM,
  double maintenanceFactor = 0.8,
}) {
  final alongSpan = (wall == "north" || wall == "south") ? lengthM : widthM;
  final nAlong = max(2, min(12, (alongSpan / 0.75).ceil()));
  const nHeight = 6;
  return [
    for (var j = 0; j < nHeight; j++)
      [
        for (var i = 0; i < nAlong; i++)
          (
            (i + 0.5) * alongSpan / nAlong,
            (j + 0.5) * ceilingM / nHeight,
            wallIlluminanceDirect(
              luminaire,
              positions,
              wall: wall,
              alongM: (i + 0.5) * alongSpan / nAlong,
              heightM: (j + 0.5) * ceilingM / nHeight,
              roomLengthM: lengthM,
              roomWidthM: widthM,
              ceilingM: ceilingM,
              maintenanceFactor: maintenanceFactor,
            ),
          )
      ]
  ];
}

/// Downsampled floor-cell boundaries (<= 40 x 40 cells) for the 3D view:
/// returns (xs, ys, values) with values[j][i] at (xs[i], ys[j]).
(List<double>, List<double>, List<List<double>>) downsampleGrid3d(
    LightingOutcome outcome) {
  final nx = outcome.gridX.length;
  final ny = outcome.gridY.length;
  final stepX = max(1, (nx / 40).ceil());
  final stepY = max(1, (ny / 40).ceil());
  final idxX = [for (var i = 0; i < nx; i += stepX) i];
  final idxY = [for (var j = 0; j < ny; j += stepY) j];
  return (
    [for (final i in idxX) outcome.gridX[i]],
    [for (final j in idxY) outcome.gridY[j]],
    [
      for (final j in idxY) [for (final i in idxX) outcome.grid[j][i]]
    ],
  );
}

(double, double) gridMinMax3d(List<List<double>> grid) {
  var mn = double.infinity;
  var mx = double.negativeInfinity;
  for (final row in grid) {
    for (final v in row) {
      mn = min(mn, v);
      mx = max(mx, v);
    }
  }
  if (!mn.isFinite) return (0, 1);
  return (mn, mx);
}

double _quadDepth3d(
  List<(double, double, double)> pts, {
  required double lengthM,
  required double widthM,
  required double ceilingM,
  required double azimuthDeg,
  required double elevationDeg,
}) {
  var sum = 0.0;
  for (final (x, y, z) in pts) {
    sum += projectRoom3d(x, y, z,
            lengthM: lengthM,
            widthM: widthM,
            ceilingM: ceilingM,
            azimuthDeg: azimuthDeg,
            elevationDeg: elevationDeg)
        .$3;
  }
  return sum / pts.length;
}

/// Build the depth-sorted quads (far first) of the 3D room: floor
/// false-colour cells at the workplane plus vertical-illuminance bands
/// on the two visible walls. Shared by the in-app painter and the PDF
/// export so both render the same geometry.
///
/// [wallHeightM] (Phase 14) truncates the wall bands at that height;
/// null keeps the full ceiling height (PDF behaviour unchanged).
List<Room3DQuad> buildRoom3DQuads({
  required LightingOutcome outcome,
  required Map<String, List<List<(double, double, double)>>> wallGrids,
  required double ceilingM,
  required double workplaneM,
  required double azimuthDeg,
  required double elevationDeg,
  required double minLux,
  required double maxLux,
  double? wallHeightM,
}) {
  final length = outcome.lengthM;
  final width = outcome.widthM;
  final margin = outcome.wallMarginM;
  final wallH = wallHeightM == null
      ? ceilingM
      : wallHeightM.clamp(0.0, ceilingM).toDouble();
  final quads = <Room3DQuad>[];

  double depthOf(List<(double, double, double)> pts) => _quadDepth3d(
        pts,
        lengthM: length,
        widthM: width,
        ceilingM: ceilingM,
        azimuthDeg: azimuthDeg,
        elevationDeg: elevationDeg,
      );

  // Floor (workplane) cells.
  final (xs, ys, values) = downsampleGrid3d(outcome);
  final nx = xs.length;
  final ny = ys.length;
  double cellLeft(int i) => i == 0 ? margin : (xs[i - 1] + xs[i]) / 2;
  double cellRight(int i) =>
      i == nx - 1 ? length - margin : (xs[i] + xs[i + 1]) / 2;
  double cellBottom(int j) => j == 0 ? margin : (ys[j - 1] + ys[j]) / 2;
  double cellTop(int j) =>
      j == ny - 1 ? width - margin : (ys[j] + ys[j + 1]) / 2;
  for (var j = 0; j < ny; j++) {
    for (var i = 0; i < nx; i++) {
      final x0 = cellLeft(i), x1 = cellRight(i);
      final y0 = cellBottom(j), y1 = cellTop(j);
      final pts = <(double, double, double)>[
        (x0, y0, workplaneM),
        (x1, y0, workplaneM),
        (x1, y1, workplaneM),
        (x0, y1, workplaneM),
      ];
      quads.add(Room3DQuad(
        points: pts,
        color: luxColor(values[j][i], minLux, maxLux),
        depth: depthOf(pts),
      ));
    }
  }

  // Visible wall bands, truncated at the wall height (Phase 14).
  for (final wall in visibleWalls3d(azimuthDeg)) {
    final grid = wallGrids[wall];
    if (grid == null || grid.isEmpty) continue;
    final nH = grid.length;
    final nA = grid.first.length;
    final alongSpan = (wall == "north" || wall == "south") ? length : width;
    for (var j = 0; j < nH; j++) {
      final z0 = j * ceilingM / nH;
      if (z0 >= wallH - 1e-9) break;
      final z1 = min((j + 1) * ceilingM / nH, wallH);
      for (var i = 0; i < nA; i++) {
        final a0 = i * alongSpan / nA;
        final a1 = (i + 1) * alongSpan / nA;
        final lux = grid[j][i].$3;
        final pts = switch (wall) {
          "north" => <(double, double, double)>[
              (a0, width, z0),
              (a1, width, z0),
              (a1, width, z1),
              (a0, width, z1),
            ],
          "south" => <(double, double, double)>[
              (a1, 0, z0),
              (a0, 0, z0),
              (a0, 0, z1),
              (a1, 0, z1),
            ],
          "east" => <(double, double, double)>[
              (length, a1, z0),
              (length, a0, z0),
              (length, a0, z1),
              (length, a1, z1),
            ],
          _ => <(double, double, double)>[
              (0, a0, z0),
              (0, a1, z0),
              (0, a1, z1),
              (0, a0, z1),
            ],
        };
        quads.add(Room3DQuad(
          points: pts,
          color: luxColor(lux, minLux, maxLux),
          depth: depthOf(pts),
        ));
      }
    }
  }

  quads.sort((a, b) => b.depth.compareTo(a.depth));
  return quads;
}

/// Build the depth-sorted realistic-mode faces (far first, Phase 14):
/// one solid floor quad shaded by the outcome grid mean, one solid
/// quad per visible wall shaded by that wall's mean vertical
/// illuminance (truncated at the effective wall height), and a
/// translucent light-grey ceiling plane at [ceilingM] — translucent
/// because the camera orbits above the room, so an opaque ceiling
/// would hide the interior it roofs.
List<Room3DQuad> buildRealisticRoom3DQuads({
  required LightingOutcome outcome,
  required Map<String, List<List<(double, double, double)>>> wallGrids,
  required double ceilingM,
  required double azimuthDeg,
  required double elevationDeg,
  double? wallHeightM,
  bool section = false,
}) {
  final length = outcome.lengthM;
  final width = outcome.widthM;
  final floorMean = meanLux3d(outcome.grid);
  final wallH = effectiveWallHeight3d(wallHeightM ?? ceilingM, section)
      .clamp(0.0, ceilingM)
      .toDouble();
  final quads = <Room3DQuad>[];

  double depthOf(List<(double, double, double)> pts) => _quadDepth3d(
        pts,
        lengthM: length,
        widthM: width,
        ceilingM: ceilingM,
        azimuthDeg: azimuthDeg,
        elevationDeg: elevationDeg,
      );

  void addQuad(List<(double, double, double)> pts, Color color, String kind) {
    quads.add(
        Room3DQuad(points: pts, color: color, depth: depthOf(pts), kind: kind));
  }

  // Floor (z = 0), shaded by the workplane grid mean.
  addQuad(
    [(0, 0, 0), (length, 0, 0), (length, width, 0), (0, width, 0)],
    shadedColor3d(room3dFloorBase, floorMean),
    "floor",
  );

  // Visible walls, each shaded by its own mean vertical illuminance.
  if (wallH > 0) {
    for (final wall in visibleWalls3d(azimuthDeg)) {
      final mean = wallMeanLux3d(wallGrids[wall], fallback: floorMean);
      final pts = switch (wall) {
        "north" => <(double, double, double)>[
            (0, width, 0),
            (length, width, 0),
            (length, width, wallH),
            (0, width, wallH),
          ],
        "south" => <(double, double, double)>[
            (length, 0, 0),
            (0, 0, 0),
            (0, 0, wallH),
            (length, 0, wallH),
          ],
        "east" => <(double, double, double)>[
            (length, width, 0),
            (length, 0, 0),
            (length, 0, wallH),
            (length, width, wallH),
          ],
        _ => <(double, double, double)>[
            (0, 0, 0),
            (0, width, 0),
            (0, width, wallH),
            (0, 0, wallH),
          ],
      };
      addQuad(pts, shadedColor3d(room3dWallBase, mean), "wall:$wall");
    }
  }

  // Ceiling plane (translucent, see doc comment).
  addQuad(
    [
      (0, 0, ceilingM),
      (length, 0, ceilingM),
      (length, width, ceilingM),
      (0, width, ceilingM),
    ],
    room3dCeilingBase.withValues(alpha: 0.22),
    "ceiling",
  );

  quads.sort((a, b) => b.depth.compareTo(a.depth));
  return quads;
}

/// Phase 15B realistic-mode quads for placed 3D-library objects
/// (room-local coordinates). Each mesh face is backface-culled
/// against the orbit view direction and shaded Lambert-style: face
/// illuminance = floor grid mean × factor, where the factor is 1.0
/// for top faces (normal z > 0.9) and max(0.25, n·L) otherwise,
/// with L pointing from the face centre toward the ceiling centre.
/// The section cut drops faces entirely above 1.2 m. Furniture is
/// visual only — it never changes the photometric calculation.
List<Room3DQuad> buildModelObjectQuads({
  required List<PlacedObject> placedObjects,
  required double floorMeanLux,
  required double roomLengthM,
  required double roomWidthM,
  required double ceilingM,
  required double azimuthDeg,
  required double elevationDeg,
  bool section = false,
  bool falseColour = false,
}) {
  final a = azimuthDeg * pi / 180;
  final e = elevationDeg * pi / 180;
  final viewDir = (-sin(a), cos(a), -sin(e));
  final lightTarget = (roomLengthM / 2, roomWidthM / 2, ceilingM);
  final quads = <Room3DQuad>[];
  for (final obj in placedObjects) {
    if (obj.raw != null) continue;
    List<ModelMeshFace> faces;
    Map<String, String> materials;
    try {
      faces = placedObjectMesh(obj);
      materials = placedObjectMaterials(obj);
    } on CalcValidationException {
      continue;
    }
    for (final face in faces) {
      if (section &&
          face.verts.every((p) => p.$3 > room3dSectionHeightM)) {
        continue;
      }
      final n = face.normal;
      final dotView = n.$1 * viewDir.$1 + n.$2 * viewDir.$2 + n.$3 * viewDir.$3;
      if (dotView >= 0) continue; // backface
      final c = (
        face.verts.fold<double>(0, (sum, p) => sum + p.$1) / face.verts.length,
        face.verts.fold<double>(0, (sum, p) => sum + p.$2) / face.verts.length,
        face.verts.fold<double>(0, (sum, p) => sum + p.$3) / face.verts.length,
      );
      final lx = lightTarget.$1 - c.$1;
      final ly = lightTarget.$2 - c.$2;
      final lz = lightTarget.$3 - c.$3;
      final llen = sqrt(lx * lx + ly * ly + lz * lz);
      final dotLight =
          llen <= 0 ? 0.0 : (n.$1 * lx + n.$2 * ly + n.$3 * lz) / llen;
      final factor = n.$3 > 0.9 ? 1.0 : max(0.25, dotLight);
      final base = Color(model3dPaletteArgb(
          materials[face.material] ?? "grey_metal"));
      quads.add(Room3DQuad(
        points: face.verts,
        // Phase 15B2 (plan §6.2): false-colour mode renders placed
        // objects as neutral silhouettes so the lux-bearing floor
        // and walls keep the only photometric colours.
        color: falseColour
            ? room3dSilhouetteColor
            : shadedColor3d(base, floorMeanLux * factor),
        depth: _quadDepth3d(
          face.verts,
          lengthM: roomLengthM,
          widthM: roomWidthM,
          ceilingM: ceilingM,
          azimuthDeg: azimuthDeg,
          elevationDeg: elevationDeg,
        ),
        kind: "model:${obj.modelId}",
      ));
    }
  }
  quads.sort((x, y) => y.depth.compareTo(x.depth));
  return quads;
}

/// Phase 15B2 neutral silhouette colour for luminaire bodies and
/// device plates in false-colour mode (plan §6.2): the lux-bearing
/// floor/wall surfaces keep the only photometric colours.
const Color room3dSilhouetteColor = Color(0x8C9E9E9E);

/// Phase 15B2 luminaire housing base colour (realistic mode).
const Color room3dLuminaireBodyBase = Color(0xFFECEFF1);

/// Phase 15B2 socket/switch wall-plate size in metres
/// (width × depth × height, plan §3.4).
const double room3dPlateWidthM = 0.08;
const double room3dPlateDepthM = 0.02;
const double room3dPlateHeightM = 0.08;

/// Ceiling-body dimensions for one luminaire visual type
/// (Phase 15B2, plan §3.4). [widthM]/[depthM] are the plan
/// footprint (diameter for cylinders), [heightM] the body depth
/// below the ceiling.
class LuminaireBodySpec3d {
  final bool cylinder;
  final double widthM;
  final double depthM;
  final double heightM;
  const LuminaireBodySpec3d({
    required this.cylinder,
    required this.widthM,
    required this.depthM,
    required this.heightM,
  });
}

/// Body spec per luminaire illustration type (the `luminaireType`
/// values used by the seed catalog and device illustrations):
/// panel 0.60×0.60×0.05, downlight cylinder r 0.09, batten
/// 1.20×0.15×0.06 (long axis along the room length), highbay and
/// spot cylinders, small boxes for bulkhead/emergency/flood/
/// street. Unknown types fall back to the panel body.
LuminaireBodySpec3d luminaireBodySpec3d(String luminaireType) =>
    switch (luminaireType) {
      "downlight" => const LuminaireBodySpec3d(
          cylinder: true, widthM: 0.18, depthM: 0.18, heightM: 0.10),
      "batten" => const LuminaireBodySpec3d(
          cylinder: false, widthM: 1.20, depthM: 0.15, heightM: 0.06),
      "highbay" => const LuminaireBodySpec3d(
          cylinder: true, widthM: 0.40, depthM: 0.40, heightM: 0.22),
      "spot" => const LuminaireBodySpec3d(
          cylinder: true, widthM: 0.10, depthM: 0.10, heightM: 0.12),
      "bulkhead" => const LuminaireBodySpec3d(
          cylinder: false, widthM: 0.30, depthM: 0.15, heightM: 0.08),
      "emergency" => const LuminaireBodySpec3d(
          cylinder: false, widthM: 0.35, depthM: 0.10, heightM: 0.12),
      "flood" || "street" => const LuminaireBodySpec3d(
          cylinder: false, widthM: 0.40, depthM: 0.20, heightM: 0.08),
      _ => const LuminaireBodySpec3d(
          cylinder: false, widthM: 0.60, depthM: 0.60, heightM: 0.05),
    };

/// One socket/switch wall plate in room-local coordinates
/// (Phase 15B2): plan position, plate-centre mounting height and
/// device kind ("socket" or "switch").
class Room3DPlatePoint {
  final double x;
  final double y;
  final double heightM;
  final String kind;
  const Room3DPlatePoint({
    required this.x,
    required this.y,
    required this.heightM,
    required this.kind,
  });
}

/// Room-local plate points for the socket/switch devices of
/// [room], heights from [deviceMountHeightM] (explicit
/// `mounting_height_m`, else socket 0.30 m / switch 1.20 m).
List<Room3DPlatePoint> room3dPlatePoints(
        List<PlanDevice> devices, PlanRoom room) =>
    [
      for (final d in devices)
        if (d.roomId == room.id && (d.kind == "socket" || d.kind == "switch"))
          Room3DPlatePoint(
            x: d.x - room.x,
            y: d.y - room.y,
            heightM: deviceMountHeightM(d, room),
            kind: d.kind,
          ),
    ];

/// Nearest room wall ("south"/"north"/"west"/"east") to a
/// room-local point; ties resolve south, north, west, east.
String plateWall3d(double x, double y, double lengthM, double widthM) {
  var wall = "south";
  var best = y;
  if (widthM - y < best) {
    wall = "north";
    best = widthM - y;
  }
  if (x < best) {
    wall = "west";
    best = x;
  }
  if (lengthM - x < best) wall = "east";
  return wall;
}

typedef _Face3d = (
  List<(double, double, double)> verts,
  (double, double, double) normal,
  Color base,
  bool emissive,
  String kind,
);

List<_Face3d> _boxFaces3d({
  required double cx,
  required double cy,
  required double halfW,
  required double halfD,
  required double zBottom,
  required double zTop,
  required Color base,
  required String kind,
  Color? bottomBase,
  bool emissiveBottom = false,
}) {
  final x0 = cx - halfW, x1 = cx + halfW;
  final y0 = cy - halfD, y1 = cy + halfD;
  return [
    (
      [(x0, y0, zBottom), (x1, y0, zBottom), (x1, y1, zBottom), (x0, y1, zBottom)],
      (0.0, 0.0, -1.0),
      bottomBase ?? base,
      emissiveBottom,
      kind,
    ),
    (
      [(x0, y0, zTop), (x1, y0, zTop), (x1, y1, zTop), (x0, y1, zTop)],
      (0.0, 0.0, 1.0),
      base,
      false,
      kind,
    ),
    (
      [(x1, y0, zBottom), (x1, y1, zBottom), (x1, y1, zTop), (x1, y0, zTop)],
      (1.0, 0.0, 0.0),
      base,
      false,
      kind,
    ),
    (
      [(x0, y0, zBottom), (x0, y1, zBottom), (x0, y1, zTop), (x0, y0, zTop)],
      (-1.0, 0.0, 0.0),
      base,
      false,
      kind,
    ),
    (
      [(x0, y1, zBottom), (x1, y1, zBottom), (x1, y1, zTop), (x0, y1, zTop)],
      (0.0, 1.0, 0.0),
      base,
      false,
      kind,
    ),
    (
      [(x0, y0, zBottom), (x1, y0, zBottom), (x1, y0, zTop), (x0, y0, zTop)],
      (0.0, -1.0, 0.0),
      base,
      false,
      kind,
    ),
  ];
}

List<_Face3d> _cylinderFaces3d({
  required double cx,
  required double cy,
  required double radius,
  required double zBottom,
  required double zTop,
  required Color base,
  required String kind,
  Color? bottomBase,
  bool emissiveBottom = false,
  int segments = 8,
}) {
  (double, double) at(int i) {
    final a = i * 2 * pi / segments;
    return (cx + radius * cos(a), cy + radius * sin(a));
  }

  return [
    (
      [for (var i = 0; i < segments; i++) (at(i).$1, at(i).$2, zBottom)],
      (0.0, 0.0, -1.0),
      bottomBase ?? base,
      emissiveBottom,
      kind,
    ),
    (
      [for (var i = 0; i < segments; i++) (at(i).$1, at(i).$2, zTop)],
      (0.0, 0.0, 1.0),
      base,
      false,
      kind,
    ),
    for (var i = 0; i < segments; i++)
      (
        [
          (at(i).$1, at(i).$2, zBottom),
          (at(i + 1).$1, at(i + 1).$2, zBottom),
          (at(i + 1).$1, at(i + 1).$2, zTop),
          (at(i).$1, at(i).$2, zTop),
        ],
        (
          cos((i + 0.5) * 2 * pi / segments),
          sin((i + 0.5) * 2 * pi / segments),
          0.0,
        ),
        base,
        false,
        kind,
      ),
  ];
}

/// Shade generated faces exactly like placed-object meshes
/// (Phase 15B1): backface-culled against the orbit view
/// direction, Lambert factor toward the ceiling centre (1.0 for
/// top faces, else max(0.25, n·L)), section cut drops faces
/// entirely above 1.2 m. Emissive faces (luminaire undersides)
/// keep their base colour; false-colour mode renders every face
/// as a neutral grey silhouette.
List<Room3DQuad> _shadeFaces3d(
  List<_Face3d> faces, {
  required double floorMeanLux,
  required double roomLengthM,
  required double roomWidthM,
  required double ceilingM,
  required double azimuthDeg,
  required double elevationDeg,
  bool section = false,
  bool falseColour = false,
}) {
  final a = azimuthDeg * pi / 180;
  final e = elevationDeg * pi / 180;
  final viewDir = (-sin(a), cos(a), -sin(e));
  final lightTarget = (roomLengthM / 2, roomWidthM / 2, ceilingM);
  final quads = <Room3DQuad>[];
  for (final (verts, n, base, emissive, kind) in faces) {
    if (section && verts.every((p) => p.$3 > room3dSectionHeightM)) {
      continue;
    }
    final dotView = n.$1 * viewDir.$1 + n.$2 * viewDir.$2 + n.$3 * viewDir.$3;
    if (dotView >= 0) continue; // backface
    final Color color;
    if (falseColour) {
      color = room3dSilhouetteColor;
    } else if (emissive) {
      color = base;
    } else {
      final c = (
        verts.fold<double>(0, (sum, p) => sum + p.$1) / verts.length,
        verts.fold<double>(0, (sum, p) => sum + p.$2) / verts.length,
        verts.fold<double>(0, (sum, p) => sum + p.$3) / verts.length,
      );
      final lx = lightTarget.$1 - c.$1;
      final ly = lightTarget.$2 - c.$2;
      final lz = lightTarget.$3 - c.$3;
      final llen = sqrt(lx * lx + ly * ly + lz * lz);
      final dotLight =
          llen <= 0 ? 0.0 : (n.$1 * lx + n.$2 * ly + n.$3 * lz) / llen;
      final factor = n.$3 > 0.9 ? 1.0 : max(0.25, dotLight);
      color = shadedColor3d(base, floorMeanLux * factor);
    }
    quads.add(Room3DQuad(
      points: verts,
      color: color,
      depth: _quadDepth3d(
        verts,
        lengthM: roomLengthM,
        widthM: roomWidthM,
        ceilingM: ceilingM,
        azimuthDeg: azimuthDeg,
        elevationDeg: elevationDeg,
      ),
      kind: kind,
    ));
  }
  quads.sort((x, y) => y.depth.compareTo(x.depth));
  return quads;
}

/// Phase 15B2 luminaire ceiling bodies (plan §3.4): one simple
/// body per luminaire position, top flush with the ceiling
/// (z = ceiling − body depth at the underside), sized by
/// [luminaireBodySpec3d]. The emitting underside is drawn in
/// [glowTint] under the existing glow sprite; the housing is
/// Lambert-shaded like placed-object meshes. In section view
/// the bodies sit above the 1.2 m cut and drop out with the
/// other above-cut faces.
List<Room3DQuad> buildLuminaireBodyQuads3d({
  required String luminaireType,
  required List<(double, double)> positions,
  required double floorMeanLux,
  required Color glowTint,
  required double roomLengthM,
  required double roomWidthM,
  required double ceilingM,
  required double azimuthDeg,
  required double elevationDeg,
  bool section = false,
  bool falseColour = false,
}) {
  final spec = luminaireBodySpec3d(luminaireType);
  final kind = "luminaire-body:$luminaireType";
  final zBottom = ceilingM - spec.heightM;
  final faces = <_Face3d>[
    for (final (x, y) in positions)
      ...(spec.cylinder
          ? _cylinderFaces3d(
              cx: x,
              cy: y,
              radius: spec.widthM / 2,
              zBottom: zBottom,
              zTop: ceilingM,
              base: room3dLuminaireBodyBase,
              bottomBase: glowTint,
              emissiveBottom: true,
              kind: kind,
            )
          : _boxFaces3d(
              cx: x,
              cy: y,
              halfW: spec.widthM / 2,
              halfD: spec.depthM / 2,
              zBottom: zBottom,
              zTop: ceilingM,
              base: room3dLuminaireBodyBase,
              bottomBase: glowTint,
              emissiveBottom: true,
              kind: kind,
            )),
  ];
  return _shadeFaces3d(
    faces,
    floorMeanLux: floorMeanLux,
    roomLengthM: roomLengthM,
    roomWidthM: roomWidthM,
    ceilingM: ceilingM,
    azimuthDeg: azimuthDeg,
    elevationDeg: elevationDeg,
    section: section,
    falseColour: falseColour,
  );
}

/// Phase 15B2 socket/switch wall plates (plan §3.4): a
/// 0.08×0.02×0.08 m plate box per point at its mounting height,
/// plus a small inset quad suggesting the socket face / switch
/// rocker. Simplification: the plate is snapped flush to the
/// nearest room wall (back face on the wall plane, along-wall
/// coordinate kept from the device point and clamped inside the
/// room), because 2D device points are not guaranteed to sit
/// exactly on a wall. The 2D symbols are unchanged.
List<Room3DQuad> buildDevicePlateQuads3d({
  required List<Room3DPlatePoint> plates,
  required double floorMeanLux,
  required double roomLengthM,
  required double roomWidthM,
  required double ceilingM,
  required double azimuthDeg,
  required double elevationDeg,
  bool section = false,
  bool falseColour = false,
}) {
  const halfW = room3dPlateWidthM / 2;
  const halfD = room3dPlateDepthM / 2;
  const halfH = room3dPlateHeightM / 2;
  final faces = <_Face3d>[];
  for (final p in plates) {
    final kind = "plate:${p.kind}";
    final wall = plateWall3d(p.x, p.y, roomLengthM, roomWidthM);
    final zc = p.heightM
        .clamp(halfH, max(halfH, ceilingM - halfH))
        .toDouble();
    final zBottom = zc - halfH;
    final zTop = zc + halfH;
    const insetHalfW = 0.018;
    final insetHalfH = p.kind == "switch" ? 0.028 : 0.018;
    final insetBase =
        p.kind == "switch" ? const Color(0xFFCFD8DC) : const Color(0xFF9E9E9E);
    const plateBase = Color(0xFFF5F5F2);
    switch (wall) {
      case "north":
        final cx = p.x.clamp(halfW, max(halfW, roomLengthM - halfW)).toDouble();
        final cy = roomWidthM - halfD;
        faces.addAll(_boxFaces3d(
            cx: cx, cy: cy, halfW: halfW, halfD: halfD,
            zBottom: zBottom, zTop: zTop, base: plateBase, kind: kind));
        final fy = roomWidthM - room3dPlateDepthM - 0.0015;
        faces.add((
          [
            (cx - insetHalfW, fy, zc - insetHalfH),
            (cx + insetHalfW, fy, zc - insetHalfH),
            (cx + insetHalfW, fy, zc + insetHalfH),
            (cx - insetHalfW, fy, zc + insetHalfH),
          ],
          (0.0, -1.0, 0.0),
          insetBase,
          false,
          kind,
        ));
      case "west":
        final cy = p.y.clamp(halfW, max(halfW, roomWidthM - halfW)).toDouble();
        faces.addAll(_boxFaces3d(
            cx: halfD, cy: cy, halfW: halfD, halfD: halfW,
            zBottom: zBottom, zTop: zTop, base: plateBase, kind: kind));
        const fx = room3dPlateDepthM + 0.0015;
        faces.add((
          [
            (fx, cy - insetHalfW, zc - insetHalfH),
            (fx, cy + insetHalfW, zc - insetHalfH),
            (fx, cy + insetHalfW, zc + insetHalfH),
            (fx, cy - insetHalfW, zc + insetHalfH),
          ],
          (1.0, 0.0, 0.0),
          insetBase,
          false,
          kind,
        ));
      case "east":
        final cy = p.y.clamp(halfW, max(halfW, roomWidthM - halfW)).toDouble();
        faces.addAll(_boxFaces3d(
            cx: roomLengthM - halfD, cy: cy, halfW: halfD, halfD: halfW,
            zBottom: zBottom, zTop: zTop, base: plateBase, kind: kind));
        final fx = roomLengthM - room3dPlateDepthM - 0.0015;
        faces.add((
          [
            (fx, cy - insetHalfW, zc - insetHalfH),
            (fx, cy + insetHalfW, zc - insetHalfH),
            (fx, cy + insetHalfW, zc + insetHalfH),
            (fx, cy - insetHalfW, zc + insetHalfH),
          ],
          (-1.0, 0.0, 0.0),
          insetBase,
          false,
          kind,
        ));
      default: // south
        final cx = p.x.clamp(halfW, max(halfW, roomLengthM - halfW)).toDouble();
        faces.addAll(_boxFaces3d(
            cx: cx, cy: halfD, halfW: halfW, halfD: halfD,
            zBottom: zBottom, zTop: zTop, base: plateBase, kind: kind));
        const fy = room3dPlateDepthM + 0.0015;
        faces.add((
          [
            (cx - insetHalfW, fy, zc - insetHalfH),
            (cx + insetHalfW, fy, zc - insetHalfH),
            (cx + insetHalfW, fy, zc + insetHalfH),
            (cx - insetHalfW, fy, zc + insetHalfH),
          ],
          (0.0, 1.0, 0.0),
          insetBase,
          false,
          kind,
        ));
    }
  }
  return _shadeFaces3d(
    faces,
    floorMeanLux: floorMeanLux,
    roomLengthM: roomLengthM,
    roomWidthM: roomWidthM,
    ceilingM: ceilingM,
    azimuthDeg: azimuthDeg,
    elevationDeg: elevationDeg,
    section: section,
    falseColour: falseColour,
  );
}

/// Interactive 3D room view: false-colour (Phase 13) and realistic
/// shaded mode with orbit controls (Phase 14).
///
/// Drag orbits azimuth/elevation (elevation clamped 5..85 deg), pinch
/// zooms, two-finger drag pans. Viewpoint buttons jump to Top / Front
/// / Corner. The wall-height slider truncates the walls in both
/// modes; the section toggle clips them at 1.2 m with a section edge
/// line. The floor grid is capped at 40x40 cells; the two back walls
/// use coarse vertical-illuminance data from [wallIlluminanceDirect];
/// luminaires sit at the ceiling (markers in false-colour mode, glow
/// sprites in realistic mode).
class Room3DView extends StatefulWidget {
  final LightingOutcome outcome;
  final Luminaire luminaire;
  final double ceilingM;
  final double workplaneM;
  final double maintenanceFactor;
  final AppStrings strings;
  final double initialAzimuth;
  final double initialElevation;
  final double height;

  /// Mode shown first; the toggle switches it at runtime (Phase 14).
  final Room3DMode initialMode;

  /// Show the mode toggle, viewpoint buttons, wall-height slider and
  /// section switch (Phase 14). Gestures and reset stay available
  /// either way.
  final bool showControls;

  /// Phase 15B placed 3D-library objects in room-local coordinates
  /// (rendered in realistic mode; false-colour is unchanged).
  final List<PlacedObject> placedObjects;

  /// Phase 15B2 socket/switch wall plates in room-local
  /// coordinates (shaded in realistic mode, neutral grey
  /// silhouettes in false-colour mode).
  final List<Room3DPlatePoint> platePoints;

  /// Phase 15B2: initial state of the false-colour furniture
  /// silhouette toggle (plan §6.2; default ON).
  final bool showFurniture;

  const Room3DView({
    super.key,
    required this.outcome,
    required this.luminaire,
    required this.ceilingM,
    required this.strings,
    this.workplaneM = 0.8,
    this.maintenanceFactor = 0.8,
    this.initialAzimuth = 35,
    this.initialElevation = 35,
    this.height = 340,
    this.initialMode = Room3DMode.falseColour,
    this.showControls = true,
    this.placedObjects = const [],
    this.platePoints = const [],
    this.showFurniture = true,
  });

  @override
  State<Room3DView> createState() => _Room3DViewState();
}

class _Room3DViewState extends State<Room3DView> {
  late double _azimuth;
  late double _elevation;
  late Room3DMode _mode;
  late double _wallHeight;
  bool _section = false;
  late bool _showFurniture;
  Offset _pan = Offset.zero;
  double _zoom = 1;
  double _baseZoom = 1;
  Map<String, List<List<(double, double, double)>>> _wallGrids = const {};
  String _wallKey = "";

  @override
  void initState() {
    super.initState();
    _azimuth = widget.initialAzimuth;
    _elevation = widget.initialElevation.clamp(5, 85).toDouble();
    _mode = widget.initialMode;
    _showFurniture = widget.showFurniture;
    _wallHeight = widget.ceilingM;
    _refreshWalls();
  }

  @override
  void didUpdateWidget(Room3DView old) {
    super.didUpdateWidget(old);
    if (old.ceilingM != widget.ceilingM) {
      _wallHeight = _wallHeight
          .clamp(min(0.4, widget.ceilingM), widget.ceilingM)
          .toDouble();
    }
    _refreshWalls();
  }

  void _refreshWalls() {
    final o = widget.outcome;
    final key =
        "${identityHashCode(o)}|${widget.luminaire.id}|${widget.ceilingM}|${widget.maintenanceFactor}";
    if (key == _wallKey) return;
    _wallKey = key;
    _wallGrids = {
      for (final wall in const ["north", "south", "east", "west"])
        wall: wallLuxGrid3d(
          wall: wall,
          luminaire: widget.luminaire,
          positions: o.positions,
          lengthM: o.lengthM,
          widthM: o.widthM,
          ceilingM: widget.ceilingM,
          maintenanceFactor: widget.maintenanceFactor,
        )
    };
  }

  void _reset() => setState(() {
        _azimuth = widget.initialAzimuth;
        _elevation = widget.initialElevation.clamp(5, 85).toDouble();
        _zoom = 1;
        _pan = Offset.zero;
      });

  void _viewpoint(double azimuth, double elevation) => setState(() {
        _azimuth = azimuth;
        _elevation = elevation.clamp(5, 85).toDouble();
      });

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final theme = Theme.of(context);
    final palette = VisualPalette.of(context);
    final (mn, mx) = gridMinMax3d(widget.outcome.grid);
    final sliderMax = max(widget.ceilingM, 0.41);
    final sliderValue = _wallHeight.clamp(0.4, sliderMax).toDouble();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                "${s.t("room3d_hint")} · ${_azimuth.round()}° / ${_elevation.round()}°",
                style: theme.textTheme.bodySmall,
              ),
            ),
            IconButton(
              icon: const Icon(Icons.center_focus_strong, size: 20),
              tooltip: s.t("room3d_reset"),
              onPressed: _reset,
            ),
          ],
        ),
        // Slider/Switch need a Material ancestor; host screens may be
        // built with material_ui, whose Material does not satisfy
        // flutter/material lookups, so provide one here.
        if (widget.showControls)
          Material(
            type: MaterialType.transparency,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SegmentedButton<Room3DMode>(
                  key: const Key("room3d_mode_toggle"),
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(
                      value: Room3DMode.falseColour,
                      label: Text(
                        s.t("view3d_false_colour"),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    ButtonSegment(
                      value: Room3DMode.realistic,
                      label: Text(
                        s.t("view3d_realistic"),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                  selected: {_mode},
                  onSelectionChanged: (sel) =>
                      setState(() => _mode = sel.first),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    OutlinedButton(
                      key: const Key("room3d_view_top"),
                      onPressed: () => _viewpoint(0, 85),
                      child: Text(s.t("view3d_top")),
                    ),
                    OutlinedButton(
                      key: const Key("room3d_view_front"),
                      onPressed: () => _viewpoint(0, 8),
                      child: Text(s.t("view3d_front")),
                    ),
                    OutlinedButton(
                      key: const Key("room3d_view_corner"),
                      onPressed: () => _viewpoint(45, 35),
                      child: Text(s.t("view3d_corner")),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Text(s.t("view3d_wall_height"),
                        style: theme.textTheme.bodySmall),
                    Expanded(
                      child: Slider(
                        key: const Key("room3d_wall_slider"),
                        min: 0.4,
                        max: sliderMax,
                        value: sliderValue,
                        onChanged: (v) => setState(() => _wallHeight = v),
                      ),
                    ),
                    SizedBox(
                      width: 52,
                      child: Text(
                        "${_wallHeight.toStringAsFixed(1)} m",
                        style: theme.textTheme.bodySmall,
                        textAlign: TextAlign.end,
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Expanded(
                      child: Text(s.t("view3d_section"),
                          style: theme.textTheme.bodySmall),
                    ),
                    Switch(
                      key: const Key("room3d_section_switch"),
                      value: _section,
                      onChanged: (v) => setState(() => _section = v),
                    ),
                  ],
                ),
              ],
            ),
          ),
        RepaintBoundary(
          child: GestureDetector(
            onScaleStart: (_) => _baseZoom = _zoom,
            onScaleUpdate: (details) {
              setState(() {
                if (details.pointerCount >= 2) {
                  // Two fingers: pan the focal point, pinch zooms.
                  _pan += details.focalPointDelta;
                  if (details.scale != 1.0) {
                    _zoom =
                        (_baseZoom * details.scale).clamp(0.5, 3.0).toDouble();
                  }
                } else {
                  _azimuth =
                      (_azimuth + details.focalPointDelta.dx * 0.45) % 360;
                  _elevation = (_elevation - details.focalPointDelta.dy * 0.35)
                      .clamp(5, 85)
                      .toDouble();
                }
              });
            },
            child: Semantics(
              label: s.t("room3d_title"),
              child: SizedBox(
                height: widget.height,
                child: CustomPaint(
                  key: const Key("room3d_canvas"),
                  painter: Room3DPainter(
                    outcome: widget.outcome,
                    luminaire: widget.luminaire,
                    wallGrids: _wallGrids,
                    ceilingM: widget.ceilingM,
                    workplaneM: widget.workplaneM,
                    azimuth: _azimuth,
                    elevation: _elevation,
                    zoom: _zoom,
                    minLux: mn,
                    maxLux: mx,
                    palette: palette,
                    mode: _mode,
                    wallHeightM: _wallHeight,
                    section: _section,
                    pan: _pan,
                    placedObjects: widget.placedObjects,
                    platePoints: widget.platePoints,
                    showFurniture: _showFurniture,
                  ),
                  size: Size.infinite,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        if (_mode == Room3DMode.falseColour) ...[
          Row(
            children: [
              Text("${mn.toStringAsFixed(0)} lx",
                  style: theme.textTheme.bodySmall),
              const SizedBox(width: 6),
              Expanded(
                child: Container(
                  height: 10,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(5),
                    gradient: LinearGradient(
                      colors: [
                        for (var i = 0; i <= 10; i++)
                          luxColor(mn + (mx - mn) * i / 10, mn, mx)
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text("${mx.toStringAsFixed(0)} lx",
                  style: theme.textTheme.bodySmall),
            ],
          ),
          const SizedBox(height: 4),
          Text(s.t("room3d_walls_note"), style: theme.textTheme.bodySmall),
          Text(s.t("room3d_workplane_note"), style: theme.textTheme.bodySmall),
          if (widget.placedObjects.isNotEmpty)
            Material(
              type: MaterialType.transparency,
              child: Row(
                children: [
                  Switch(
                    key: const Key("room3d_show_furniture"),
                    value: _showFurniture,
                    onChanged: (v) => setState(() => _showFurniture = v),
                  ),
                  Expanded(
                    child: Text(s.t("view3d_show_furniture"),
                        style: theme.textTheme.bodySmall),
                  ),
                ],
              ),
            ),
        ] else ...[
          Row(
            children: [
              Text("0 lx", style: theme.textTheme.bodySmall),
              const SizedBox(width: 6),
              Expanded(
                child: Container(
                  height: 10,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(5),
                    gradient: LinearGradient(
                      colors: [
                        shadedColor3d(room3dFloorBase, 0),
                        shadedColor3d(room3dFloorBase, 1000),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text("1000 lx", style: theme.textTheme.bodySmall),
            ],
          ),
          const SizedBox(height: 4),
          Text(s.t("view3d_orbit_hint"), style: theme.textTheme.bodySmall),
        ],
        if (widget.placedObjects.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            s.t("app_title").contains("المهندس")
                ? model3dCaveatAr
                : model3dCaveatEn,
            key: const Key("room3d_model_caveat"),
            style: theme.textTheme.bodySmall,
          ),
        ],
      ],
    );
  }
}

/// Painter for [Room3DView]: false-colour cells/bands or realistic
/// shaded faces with glow sprites (Phase 14). Public so tests can
/// assert the parameters that reach the canvas.
class Room3DPainter extends CustomPainter {
  final LightingOutcome outcome;
  final Luminaire luminaire;
  final Map<String, List<List<(double, double, double)>>> wallGrids;
  final double ceilingM;
  final double workplaneM;
  final double azimuth;
  final double elevation;
  final double zoom;
  final double minLux;
  final double maxLux;
  final VisualPalette palette;
  final Room3DMode mode;

  /// Wall truncation height in metres; null = full ceiling height.
  final double? wallHeightM;
  final bool section;

  /// Two-finger pan offset applied to the projection origin.
  final Offset pan;

  /// Phase 15B placed 3D-library objects (room-local), realistic mode.
  final List<PlacedObject> placedObjects;

  /// Phase 15B2 socket/switch wall plates (room-local).
  final List<Room3DPlatePoint> platePoints;

  /// Phase 15B2: show placed-object silhouettes in false-colour
  /// mode (plan §6.2 toggle; realistic mode always shows them).
  final bool showFurniture;
  final VisualTextPainter _text = VisualTextPainter();

  Room3DPainter({
    required this.outcome,
    required this.luminaire,
    required this.wallGrids,
    required this.ceilingM,
    required this.workplaneM,
    required this.azimuth,
    required this.elevation,
    required this.zoom,
    required this.minLux,
    required this.maxLux,
    required this.palette,
    this.mode = Room3DMode.falseColour,
    this.wallHeightM,
    this.section = false,
    this.pan = Offset.zero,
    this.placedObjects = const [],
    this.platePoints = const [],
    this.showFurniture = true,
  });

  /// Wall height after the section clip, clamped to the ceiling.
  double get effectiveWallHeightM =>
      effectiveWallHeight3d(wallHeightM ?? ceilingM, section)
          .clamp(0.0, ceilingM)
          .toDouble();

  (double, double, double) _proj(double x, double y, double z) =>
      projectRoom3d(x, y, z,
          lengthM: outcome.lengthM,
          widthM: outcome.widthM,
          ceilingM: ceilingM,
          azimuthDeg: azimuth,
          elevationDeg: elevation);

  /// Fit transform for [size]: px-per-metre scale and the screen
  /// origin of the projected room centre, pan included.
  (double, Offset) fitFor(Size size) {
    final length = outcome.lengthM;
    final width = outcome.widthM;
    var minX = double.infinity, maxX = double.negativeInfinity;
    var minY = double.infinity, maxY = double.negativeInfinity;
    for (final x in [0.0, length]) {
      for (final y in [0.0, width]) {
        for (final z in [0.0, ceilingM]) {
          final (sx, sy, _) = _proj(x, y, z);
          minX = min(minX, sx);
          maxX = max(maxX, sx);
          minY = min(minY, sy);
          maxY = max(maxY, sy);
        }
      }
    }
    final spanX = max(maxX - minX, 0.01);
    final spanY = max(maxY - minY, 0.01);
    final scale = min(size.width / spanX, size.height / spanY) * 0.9 * zoom;
    final cx = size.width / 2 - (minX + maxX) / 2 * scale + pan.dx;
    final cy = size.height / 2 - (minY + maxY) / 2 * scale + pan.dy;
    return (scale, Offset(cx, cy));
  }

  /// Screen position of a room point under [fitFor] (test hook).
  Offset projectPoint(Size size, double x, double y, double z) {
    final (scale, origin) = fitFor(size);
    final (sx, sy, _) = _proj(x, y, z);
    return Offset(origin.dx + sx * scale, origin.dy + sy * scale);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final length = outcome.lengthM;
    final width = outcome.widthM;
    if (length <= 0 || width <= 0 || ceilingM <= 0) return;

    final (scale, origin) = fitFor(size);
    Offset at(double x, double y, double z) {
      final (sx, sy, _) = _proj(x, y, z);
      return Offset(origin.dx + sx * scale, origin.dy + sy * scale);
    }

    Path pathOf(List<(double, double, double)> pts) {
      final path = Path();
      for (var i = 0; i < pts.length; i++) {
        final o = at(pts[i].$1, pts[i].$2, pts[i].$3);
        if (i == 0) {
          path.moveTo(o.dx, o.dy);
        } else {
          path.lineTo(o.dx, o.dy);
        }
      }
      path.close();
      return path;
    }

    final fill = Paint()..style = PaintingStyle.fill;
    final edge = Paint()
      ..color = palette.outline.withValues(alpha: 0.25)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.5;

    if (mode == Room3DMode.falseColour) {
      _paintFalseColour(canvas, at, pathOf, fill, edge);
    } else {
      _paintRealistic(canvas, at, pathOf, fill, edge);
    }

    // Section edge line along the cut (both modes, Phase 14).
    if (section) {
      final h = effectiveWallHeightM;
      final cut = Paint()
        ..color = palette.primary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2;
      for (final wall in visibleWalls3d(azimuth)) {
        final (a, b) = switch (wall) {
          "north" => (at(0, width, h), at(length, width, h)),
          "south" => (at(0, 0, h), at(length, 0, h)),
          "east" => (at(length, 0, h), at(length, width, h)),
          _ => (at(0, 0, h), at(0, width, h)),
        };
        canvas.drawLine(a, b, cut);
        canvas.drawCircle(a, 2, fill..color = palette.primary);
        canvas.drawCircle(b, 2, fill);
      }
    }

    // Room edges: verticals + ceiling outline + floor outline.
    final frame = Paint()
      ..color = palette.text.withValues(alpha: 0.75)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3;
    final corners = <(double, double)>[
      (0, 0),
      (length, 0),
      (length, width),
      (0, width),
    ];
    for (final (x, y) in corners) {
      canvas.drawLine(at(x, y, 0), at(x, y, ceilingM), frame);
    }
    for (var i = 0; i < 4; i++) {
      final a = corners[i];
      final b = corners[(i + 1) % 4];
      canvas.drawLine(
          at(a.$1, a.$2, ceilingM), at(b.$1, b.$2, ceilingM), frame);
      canvas.drawLine(at(a.$1, a.$2, 0), at(b.$1, b.$2, 0), frame);
    }

    // Dimension labels on the nearest edges.
    final centre = at(length / 2, width / 2, ceilingM / 2);
    Offset outward(Offset p, double dist) {
      final d = p - centre;
      final len = d.distance == 0 ? 1.0 : d.distance;
      return p + d / len * dist;
    }

    double edgeDepth(double x1, double y1, double x2, double y2, double z) =>
        (_proj(x1, y1, z).$3 + _proj(x2, y2, z).$3) / 2;
    final southD = edgeDepth(0, 0, length, 0, 0);
    final northD = edgeDepth(0, width, length, width, 0);
    final westD = edgeDepth(0, 0, 0, width, 0);
    final eastD = edgeDepth(length, 0, length, width, 0);
    final lenMid =
        southD <= northD ? at(length / 2, 0, 0) : at(length / 2, width, 0);
    final widMid =
        westD <= eastD ? at(0, width / 2, 0) : at(length, width / 2, 0);
    _text.draw(
      canvas,
      "${length.toStringAsFixed(1)} m",
      outward(lenMid, 16),
      color: palette.text,
      fontSize: 11,
      fontWeight: FontWeight.w700,
      align: TextAlign.center,
    );
    _text.draw(
      canvas,
      "${width.toStringAsFixed(1)} m",
      outward(widMid, 16),
      color: palette.text,
      fontSize: 11,
      fontWeight: FontWeight.w700,
      align: TextAlign.center,
    );
    // Height label on the nearest vertical corner.
    var bestCorner = corners.first;
    var bestDepth = double.infinity;
    for (final (x, y) in corners) {
      final d = _proj(x, y, 0).$3;
      if (d < bestDepth) {
        bestDepth = d;
        bestCorner = (x, y);
      }
    }
    _text.draw(
      canvas,
      "${ceilingM.toStringAsFixed(1)} m",
      outward(at(bestCorner.$1, bestCorner.$2, ceilingM / 2), 18),
      color: palette.text,
      fontSize: 11,
      fontWeight: FontWeight.w700,
      align: TextAlign.center,
    );
  }

  /// Phase 13 false-colour rendering (unchanged at default settings).
  void _paintFalseColour(
    Canvas canvas,
    Offset Function(double, double, double) at,
    Path Function(List<(double, double, double)>) pathOf,
    Paint fill,
    Paint edge,
  ) {
    final length = outcome.lengthM;
    final width = outcome.widthM;

    // Floor base (z=0) under the workplane cells.
    final basePath = pathOf([
      (0, 0, 0),
      (length, 0, 0),
      (length, width, 0),
      (0, width, 0),
    ]);
    canvas.drawPath(
        basePath, Paint()..color = palette.surfaceMuted.withValues(alpha: 0.5));

    // False-colour quads + luminaire markers, far first.
    final quads = buildRoom3DQuads(
      outcome: outcome,
      wallGrids: wallGrids,
      ceilingM: ceilingM,
      workplaneM: workplaneM,
      azimuthDeg: azimuth,
      elevationDeg: elevation,
      minLux: minLux,
      maxLux: maxLux,
      wallHeightM: effectiveWallHeightM,
    );
    // Phase 15B2: luminaire bodies + device plates as neutral
    // grey silhouettes (plan §6.2), merged into the depth sort.
    quads.addAll(buildLuminaireBodyQuads3d(
      luminaireType: luminaire.luminaireType,
      positions: outcome.positions,
      floorMeanLux: meanLux3d(outcome.grid),
      glowTint: cctTint3d(luminaire.cctK),
      roomLengthM: length,
      roomWidthM: width,
      ceilingM: ceilingM,
      azimuthDeg: azimuth,
      elevationDeg: elevation,
      section: section,
      falseColour: true,
    ));
    if (platePoints.isNotEmpty) {
      quads.addAll(buildDevicePlateQuads3d(
        plates: platePoints,
        floorMeanLux: meanLux3d(outcome.grid),
        roomLengthM: length,
        roomWidthM: width,
        ceilingM: ceilingM,
        azimuthDeg: azimuth,
        elevationDeg: elevation,
        section: section,
        falseColour: true,
      ));
    }
    // Phase 15B2 (plan §6.2): placed objects as neutral grey
    // silhouettes in false-colour mode, behind the toggle so a
    // clean photometric read stays one tap away.
    if (showFurniture && placedObjects.isNotEmpty) {
      quads.addAll(buildModelObjectQuads(
        placedObjects: placedObjects,
        floorMeanLux: meanLux3d(outcome.grid),
        roomLengthM: length,
        roomWidthM: width,
        ceilingM: ceilingM,
        azimuthDeg: azimuth,
        elevationDeg: elevation,
        section: section,
        falseColour: true,
      ));
    }
    quads.sort((a, b) => b.depth.compareTo(a.depth));
    final markerDepths = <(double, Offset, Offset)>[
      for (final (x, y) in outcome.positions)
        (_proj(x, y, ceilingM).$3, at(x, y, ceilingM), at(x, y, workplaneM))
    ]..sort((a, b) => b.$1.compareTo(a.$1));

    final dropLine = Paint()
      ..color = palette.outline.withValues(alpha: 0.35)
      ..strokeWidth = 1;
    final markerFill = Paint()..color = Colors.white;
    final markerStroke = Paint()
      ..color = Colors.black87
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final markerDot = Paint()..color = palette.lightGlow;
    var mi = 0;
    void drawMarker((double, Offset, Offset) m) {
      canvas.drawLine(m.$2, m.$3, dropLine);
      canvas.drawCircle(m.$2, 6, markerFill);
      canvas.drawCircle(m.$2, 6, markerStroke);
      canvas.drawCircle(m.$2, 2.2, markerDot);
    }

    for (final quad in quads) {
      while (mi < markerDepths.length && markerDepths[mi].$1 >= quad.depth) {
        drawMarker(markerDepths[mi]);
        mi++;
      }
      final path = pathOf(quad.points);
      fill.color = quad.color;
      canvas.drawPath(path, fill);
      canvas.drawPath(path, edge);
    }
    while (mi < markerDepths.length) {
      drawMarker(markerDepths[mi]);
      mi++;
    }
  }

  /// Phase 14 realistic rendering: shaded solid faces, faint workplane
  /// grid, luminaire glow sprites. Paint objects are created once per
  /// paint pass and reused across faces/sprites.
  void _paintRealistic(
    Canvas canvas,
    Offset Function(double, double, double) at,
    Path Function(List<(double, double, double)>) pathOf,
    Paint fill,
    Paint edge,
  ) {
    final length = outcome.lengthM;
    final width = outcome.widthM;

    final quads = buildRealisticRoom3DQuads(
      outcome: outcome,
      wallGrids: wallGrids,
      ceilingM: ceilingM,
      azimuthDeg: azimuth,
      elevationDeg: elevation,
      wallHeightM: wallHeightM,
      section: section,
    );
    if (placedObjects.isNotEmpty) {
      quads.addAll(buildModelObjectQuads(
        placedObjects: placedObjects,
        floorMeanLux: meanLux3d(outcome.grid),
        roomLengthM: length,
        roomWidthM: width,
        ceilingM: ceilingM,
        azimuthDeg: azimuth,
        elevationDeg: elevation,
        section: section,
      ));
    }
    // Phase 15B2: luminaire ceiling bodies under the glow
    // sprites + socket/switch wall plates, merged into the same
    // depth sort as the room and model faces.
    quads.addAll(buildLuminaireBodyQuads3d(
      luminaireType: luminaire.luminaireType,
      positions: outcome.positions,
      floorMeanLux: meanLux3d(outcome.grid),
      glowTint: cctTint3d(luminaire.cctK),
      roomLengthM: length,
      roomWidthM: width,
      ceilingM: ceilingM,
      azimuthDeg: azimuth,
      elevationDeg: elevation,
      section: section,
    ));
    if (platePoints.isNotEmpty) {
      quads.addAll(buildDevicePlateQuads3d(
        plates: platePoints,
        floorMeanLux: meanLux3d(outcome.grid),
        roomLengthM: length,
        roomWidthM: width,
        ceilingM: ceilingM,
        azimuthDeg: azimuth,
        elevationDeg: elevation,
        section: section,
      ));
    }
    quads.sort((a, b) => b.depth.compareTo(a.depth));
    for (final quad in quads) {
      final path = pathOf(quad.points);
      fill.color = quad.color;
      canvas.drawPath(path, fill);
      if (quad.kind != "ceiling") canvas.drawPath(path, edge);
    }

    // Subtle workplane grid lines at the workplane height.
    final (xs, ys, _) = downsampleGrid3d(outcome);
    final gridPaint = Paint()
      ..color = palette.outline.withValues(alpha: 0.18)
      ..strokeWidth = 0.7;
    for (final x in xs) {
      canvas.drawLine(
          at(x, 0, workplaneM), at(x, width, workplaneM), gridPaint);
    }
    for (final y in ys) {
      canvas.drawLine(
          at(0, y, workplaneM), at(length, y, workplaneM), gridPaint);
    }
    final wpEdge = Paint()
      ..color = palette.outline.withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawPath(
      pathOf([
        (0, 0, workplaneM),
        (length, 0, workplaneM),
        (length, width, workplaneM),
        (0, width, workplaneM),
      ]),
      wpEdge,
    );

    // Luminaire glow sprites at the ceiling, far first.
    final tint = cctTint3d(luminaire.cctK);
    final radius = glowRadiusPx3d(luminaire.lumens);
    final glowPaint = Paint()..style = PaintingStyle.fill;
    final bodyFill = Paint()..color = Colors.white;
    final bodyStroke = Paint()
      ..color = Colors.black87
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final bodyDot = Paint()..color = tint;
    final dropLine = Paint()
      ..color = palette.outline.withValues(alpha: 0.2)
      ..strokeWidth = 1;
    final sprites = <(double, Offset, Offset)>[
      for (final (x, y) in outcome.positions)
        (_proj(x, y, ceilingM).$3, at(x, y, ceilingM), at(x, y, workplaneM))
    ]..sort((a, b) => b.$1.compareTo(a.$1));
    for (final sprite in sprites) {
      final center = sprite.$2;
      canvas.drawLine(center, sprite.$3, dropLine);
      glowPaint.shader = RadialGradient(
        colors: [tint.withValues(alpha: 0.85), tint.withValues(alpha: 0)],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, glowPaint);
      canvas.drawCircle(center, 3.2, bodyFill);
      canvas.drawCircle(center, 3.2, bodyStroke);
      canvas.drawCircle(center, 1.4, bodyDot);
    }
  }

  @override
  bool shouldRepaint(Room3DPainter old) =>
      old.outcome != outcome ||
      old.luminaire != luminaire ||
      old.wallGrids != wallGrids ||
      old.ceilingM != ceilingM ||
      old.workplaneM != workplaneM ||
      old.azimuth != azimuth ||
      old.elevation != elevation ||
      old.zoom != zoom ||
      old.minLux != minLux ||
      old.maxLux != maxLux ||
      old.palette != palette ||
      old.mode != mode ||
      old.wallHeightM != wallHeightM ||
      old.section != section ||
      old.showFurniture != showFurniture ||
      old.pan != pan ||
      old.placedObjects != placedObjects ||
      old.platePoints != platePoints;
}
