import "dart:math";

import "package:flutter/material.dart";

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

  const Room3DQuad({
    required this.points,
    required this.color,
    required this.depth,
  });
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
      for (final j in idxY)
        [for (final i in idxX) outcome.grid[j][i]]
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

/// Build the depth-sorted quads (far first) of the 3D room: floor
/// false-colour cells at the workplane plus vertical-illuminance bands
/// on the two visible walls. Shared by the in-app painter and the PDF
/// export so both render the same geometry.
List<Room3DQuad> buildRoom3DQuads({
  required LightingOutcome outcome,
  required Map<String, List<List<(double, double, double)>>> wallGrids,
  required double ceilingM,
  required double workplaneM,
  required double azimuthDeg,
  required double elevationDeg,
  required double minLux,
  required double maxLux,
}) {
  final length = outcome.lengthM;
  final width = outcome.widthM;
  final margin = outcome.wallMarginM;
  final quads = <Room3DQuad>[];

  double depthOf(List<(double, double, double)> pts) {
    var sum = 0.0;
    for (final (x, y, z) in pts) {
      sum += projectRoom3d(x, y, z,
              lengthM: length,
              widthM: width,
              ceilingM: ceilingM,
              azimuthDeg: azimuthDeg,
              elevationDeg: elevationDeg)
          .$3;
    }
    return sum / pts.length;
  }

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

  // Visible wall bands.
  for (final wall in visibleWalls3d(azimuthDeg)) {
    final grid = wallGrids[wall];
    if (grid == null || grid.isEmpty) continue;
    final nH = grid.length;
    final nA = grid.first.length;
    final alongSpan =
        (wall == "north" || wall == "south") ? length : width;
    for (var j = 0; j < nH; j++) {
      final z0 = j * ceilingM / nH;
      final z1 = (j + 1) * ceilingM / nH;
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

/// Interactive isometric 3D false-colour room view (Phase 13).
///
/// Drag rotates azimuth/elevation (elevation clamped 15..75 deg),
/// pinch/scroll zooms. The floor grid is capped at 40x40 cells; the
/// two back walls show coarse vertical-illuminance bands from
/// [wallIlluminanceDirect]; luminaires are marked at the ceiling.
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
  });

  @override
  State<Room3DView> createState() => _Room3DViewState();
}

class _Room3DViewState extends State<Room3DView> {
  late double _azimuth;
  late double _elevation;
  double _zoom = 1;
  double _baseZoom = 1;
  Map<String, List<List<(double, double, double)>>> _wallGrids = const {};
  String _wallKey = "";

  @override
  void initState() {
    super.initState();
    _azimuth = widget.initialAzimuth;
    _elevation = widget.initialElevation.clamp(15, 75).toDouble();
    _refreshWalls();
  }

  @override
  void didUpdateWidget(Room3DView old) {
    super.didUpdateWidget(old);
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
        _elevation = widget.initialElevation.clamp(15, 75).toDouble();
        _zoom = 1;
      });

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final theme = Theme.of(context);
    final palette = VisualPalette.of(context);
    final (mn, mx) = gridMinMax3d(widget.outcome.grid);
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
        RepaintBoundary(
          child: GestureDetector(
            onScaleStart: (_) => _baseZoom = _zoom,
            onScaleUpdate: (details) {
              setState(() {
                _azimuth = (_azimuth + details.focalPointDelta.dx * 0.45) % 360;
                _elevation =
                    (_elevation - details.focalPointDelta.dy * 0.35)
                        .clamp(15, 75)
                        .toDouble();
                if (details.scale != 1.0) {
                  _zoom = (_baseZoom * details.scale).clamp(0.5, 3.0).toDouble();
                }
              });
            },
            child: Semantics(
              label: s.t("room3d_title"),
              child: SizedBox(
                height: widget.height,
                child: CustomPaint(
                  painter: _Room3DPainter(
                    outcome: widget.outcome,
                    wallGrids: _wallGrids,
                    ceilingM: widget.ceilingM,
                    workplaneM: widget.workplaneM,
                    azimuth: _azimuth,
                    elevation: _elevation,
                    zoom: _zoom,
                    minLux: mn,
                    maxLux: mx,
                    palette: palette,
                  ),
                  size: Size.infinite,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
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
      ],
    );
  }
}

class _Room3DPainter extends CustomPainter {
  final LightingOutcome outcome;
  final Map<String, List<List<(double, double, double)>>> wallGrids;
  final double ceilingM;
  final double workplaneM;
  final double azimuth;
  final double elevation;
  final double zoom;
  final double minLux;
  final double maxLux;
  final VisualPalette palette;
  final VisualTextPainter _text = VisualTextPainter();

  _Room3DPainter({
    required this.outcome,
    required this.wallGrids,
    required this.ceilingM,
    required this.workplaneM,
    required this.azimuth,
    required this.elevation,
    required this.zoom,
    required this.minLux,
    required this.maxLux,
    required this.palette,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final length = outcome.lengthM;
    final width = outcome.widthM;
    if (length <= 0 || width <= 0 || ceilingM <= 0) return;

    (double, double, double) proj(double x, double y, double z) =>
        projectRoom3d(x, y, z,
            lengthM: length,
            widthM: width,
            ceilingM: ceilingM,
            azimuthDeg: azimuth,
            elevationDeg: elevation);

    // Fit: project the 8 room corners.
    var minX = double.infinity, maxX = double.negativeInfinity;
    var minY = double.infinity, maxY = double.negativeInfinity;
    for (final x in [0.0, length]) {
      for (final y in [0.0, width]) {
        for (final z in [0.0, ceilingM]) {
          final (sx, sy, _) = proj(x, y, z);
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
    final cx = size.width / 2 - (minX + maxX) / 2 * scale;
    final cy = size.height / 2 - (minY + maxY) / 2 * scale;
    Offset at(double x, double y, double z) {
      final (sx, sy, _) = proj(x, y, z);
      return Offset(cx + sx * scale, cy + sy * scale);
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
    );
    final markerDepths = <(double, Offset, Offset)>[
      for (final (x, y) in outcome.positions)
        (proj(x, y, ceilingM).$3, at(x, y, ceilingM), at(x, y, workplaneM))
    ]..sort((a, b) => b.$1.compareTo(a.$1));

    final fill = Paint()..style = PaintingStyle.fill;
    final edge = Paint()
      ..color = palette.outline.withValues(alpha: 0.25)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.5;
    var mi = 0;
    void drawMarker((double, Offset, Offset) m) {
      canvas.drawLine(
        m.$2,
        m.$3,
        Paint()
          ..color = palette.outline.withValues(alpha: 0.35)
          ..strokeWidth = 1,
      );
      canvas.drawCircle(m.$2, 6, Paint()..color = Colors.white);
      canvas.drawCircle(
        m.$2,
        6,
        Paint()
          ..color = Colors.black87
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4,
      );
      canvas.drawCircle(m.$2, 2.2, Paint()..color = palette.lightGlow);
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
      canvas.drawLine(at(a.$1, a.$2, ceilingM), at(b.$1, b.$2, ceilingM), frame);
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
        (proj(x1, y1, z).$3 + proj(x2, y2, z).$3) / 2;
    final southD = edgeDepth(0, 0, length, 0, 0);
    final northD = edgeDepth(0, width, length, width, 0);
    final westD = edgeDepth(0, 0, 0, width, 0);
    final eastD = edgeDepth(length, 0, length, width, 0);
    final lenMid = southD <= northD
        ? at(length / 2, 0, 0)
        : at(length / 2, width, 0);
    final widMid = westD <= eastD
        ? at(0, width / 2, 0)
        : at(length, width / 2, 0);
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
      final d = proj(x, y, 0).$3;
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

  @override
  bool shouldRepaint(_Room3DPainter old) =>
      old.outcome != outcome ||
      old.wallGrids != wallGrids ||
      old.ceilingM != ceilingM ||
      old.workplaneM != workplaneM ||
      old.azimuth != azimuth ||
      old.elevation != elevation ||
      old.zoom != zoom ||
      old.minLux != minLux ||
      old.maxLux != maxLux ||
      old.palette != palette;
}
