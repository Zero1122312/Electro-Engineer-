/// Phase 14 CAD canvas: InteractiveViewer scene (60 px/m) with the
/// plan painter (grid, rooms, walls, openings, dimensions, labels,
/// devices, heatmap/isolux, selection handles, snap markers, print
/// frame), synced rulers, north arrow and scale bar.
library;

import "dart:math";

import "package:material_ui/material_ui.dart";

import "../../../core/calc/calc_result.dart";
import "../../../core/calc/drawing.dart";
import "../../../core/calc/models3d.dart";
import "../../../core/calc/photometry.dart" show isoluxSegments;
import "../../../core/l10n/app_strings.dart";
import "../../lighting/widgets/heatmap.dart" show isoluxLevels;
import "../drawing_pdf.dart" show kindMaterialColor;
import "cad_tools.dart";

/// Selection-handle plan positions for a bbox: move (center),
/// rotate (above top-center), scale (bottom-right corner).
({(double, double) move, (double, double) rotate, (double, double) scale})
    cadHandlesFor((double, double, double, double) bbox) {
  final cx = (bbox.$1 + bbox.$3) / 2;
  final cy = (bbox.$2 + bbox.$4) / 2;
  return (
    move: (cx, cy),
    rotate: (cx, bbox.$4 + 0.5),
    scale: (bbox.$3, bbox.$2),
  );
}

/// Absolute zoom limits for the CAD canvas.
const double cadMaxZoom = 8.0;

/// True 2D scale of a canvas transform. Matrix4.getMaxScaleOnAxis()
/// must NOT be used here: it includes the Z axis (scale 1.0 in every
/// 2D transform), so it reports 1.0 for any zoom below 1 — which
/// defeated the zoom-out clamp and let the workspace shrink away
/// to nothing on the phone.
double cadScaleOf(Matrix4 m) {
  final s = m.storage;
  return sqrt(s[0] * s[0] + s[1] * s[1]);
}

/// Smallest zoom allowed for [scene] in [viewport]: 75% of the
/// fit-to-viewport scale, floored at 0.05 and capped at 0.3, so
/// large plans can always be fitted and zoomed out a little beyond.
double cadMinScaleFor(CadScene scene, Size viewport) {
  final (sw, sh) = scene.sceneSize;
  if (sw <= 0 || sh <= 0 || viewport.width <= 0 || viewport.height <= 0) {
    return 0.3;
  }
  final fit = min(viewport.width / sw, viewport.height / sh);
  return (fit * 0.75).clamp(0.05, 0.3);
}

/// Clamp [m]'s translation so the workspace always overlaps the
/// viewport by at least [minVisible] px on each axis — the plan can
/// be panned partly off-screen but never disappears completely.
/// When the scaled workspace is smaller than the overlap window it
/// is centered on that axis instead.
Matrix4 cadClampMatrix(Matrix4 m, CadScene scene, Size viewport,
    {double minVisible = 72}) {
  final (sw, sh) = scene.sceneSize;
  final k = cadScaleOf(m);
  if (k <= 0 ||
      sw <= 0 ||
      sh <= 0 ||
      viewport.width <= 0 ||
      viewport.height <= 0) {
    return m;
  }
  final t = m.getTranslation();
  double clampAxis(double tx, double content, double view) {
    final lo = minVisible - content;
    final hi = view - minVisible;
    if (lo > hi) return (view - content) / 2;
    return tx.clamp(lo, hi);
  }

  final tx = clampAxis(t.x, sw * k, viewport.width);
  final ty = clampAxis(t.y, sh * k, viewport.height);
  if (tx == t.x && ty == t.y) return m;
  return m.clone()..setTranslationRaw(tx, ty, 0);
}

/// Fit the whole scene into [viewport] (zoom-fit button / first show).
void cadZoomFit(
    TransformationController controller, CadScene scene, Size viewport) {
  final (sw, sh) = scene.sceneSize;
  if (sw <= 0 || sh <= 0 || viewport.width <= 0 || viewport.height <= 0) return;
  final scale =
      min(viewport.width / sw, viewport.height / sh).clamp(0.05, cadMaxZoom);
  final tx = (viewport.width - sw * scale) / 2;
  final ty = (viewport.height - sh * scale) / 2;
  final m = Matrix4.identity()
    ..translateByDouble(tx, ty, 0, 1)
    ..scaleByDouble(scale, scale, 1, 1);
  controller.value = cadClampMatrix(m, scene, viewport);
}

class CadCanvas extends StatefulWidget {
  final CadState state;
  final CadScene scene;
  final TransformationController controller;
  final Set<String> selection;
  final CadSnap? snap;
  final List<(double, double)> wallPoints;
  final (double, double)? wallCursor;
  final (double, double)? dimStart;
  final (double, double)? dimCursor;
  final (double, double, double, double)? dragBox;
  final (double, double, double, double)? roomRect;

  /// Phase 15B placement ghost (footprint preview while placing).
  final PlacedObject? modelGhost;

  /// Phase 15B2 ghost tint from collision severity (green/amber/red).
  final Color? modelGhostTint;

  /// Phase 15B2 cable-tray run being placed (committed points).
  final List<(double, double)> trayPoints;
  final (double, double)? trayCursor;

  /// Phase 16 room-trace corners being placed (committed points).
  final List<(double, double)> tracePoints;
  final (double, double)? traceCursor;

  /// Phase 16 scale-calibration points picked so far (0-2).
  final List<(double, double)> calibPoints;
  final bool heatmap;
  final bool isolux;
  final bool printFrame;
  final CalcResult? route;
  final double gridM;
  final AppStrings strings;
  final void Function(Offset planPt) onTapPlan;
  final void Function(Offset planPt) onDragStartPlan;

  /// [viewportDelta] is the focal-point movement in viewport pixels
  /// since the previous update (used for exact 1:1 panning).
  final void Function(Offset planPt, Offset viewportDelta) onDragUpdatePlan;
  final void Function() onDragEndPlan;
  final void Function(Offset planPt)? onHoverPlan;
  final Widget? overlay;

  const CadCanvas({
    super.key,
    required this.state,
    required this.scene,
    required this.controller,
    required this.selection,
    required this.snap,
    required this.wallPoints,
    required this.wallCursor,
    required this.dimStart,
    required this.dimCursor,
    required this.dragBox,
    required this.roomRect,
    this.modelGhost,
    this.modelGhostTint,
    this.trayPoints = const [],
    this.trayCursor,
    this.tracePoints = const [],
    this.traceCursor,
    this.calibPoints = const [],
    required this.heatmap,
    required this.isolux,
    required this.printFrame,
    required this.route,
    required this.gridM,
    required this.strings,
    required this.onTapPlan,
    required this.onDragStartPlan,
    required this.onDragUpdatePlan,
    required this.onDragEndPlan,
    this.onHoverPlan,
    this.overlay,
  });

  @override
  State<CadCanvas> createState() => _CadCanvasState();
}

class _CadCanvasState extends State<CadCanvas> {
  // Gesture tracking lives in State (not build locals) so a rebuild
  // mid-gesture cannot reset it — resetting the last focal point /
  // scale mid-pinch made the workspace jump off-screen.
  Offset _lastViewportFocal = Offset.zero;
  double _lastScale = 1.0;
  int _lastPointerCount = 0;
  bool _dragging = false;
  Size _viewport = Size.zero;

  Offset _toPlan(Offset scenePt) {
    final (x, y) = widget.scene.toPlanXY(scenePt.dx, scenePt.dy);
    return Offset(x, y);
  }

  Offset _planAtViewport(Offset viewportPt) =>
      _toPlan(widget.controller.toScene(viewportPt));

  /// Zoom by [scaleDelta] keeping the scene point under [fOld] glued
  /// to [fNew] (both viewport coordinates), with scale clamped to
  /// [cadMinScaleFor]..[cadMaxZoom] and the result pan-clamped so
  /// the workspace can never leave the screen.
  void _applyZoom(Offset fNew, Offset fOld, double scaleDelta) {
    if (scaleDelta <= 0 || !scaleDelta.isFinite) return;
    final current = cadScaleOf(widget.controller.value);
    if (current <= 0) return;
    final minScale = cadMinScaleFor(widget.scene, _viewport);
    final target = (current * scaleDelta).clamp(minScale, cadMaxZoom);
    final kd = target / current;
    final m = Matrix4.identity()
      ..translateByDouble(fNew.dx, fNew.dy, 0, 1)
      ..scaleByDouble(kd, kd, 1, 1)
      ..translateByDouble(-fOld.dx, -fOld.dy, 0, 1);
    widget.controller.value =
        cadClampMatrix(m * widget.controller.value, widget.scene, _viewport);
  }

  void _onInteractionStart(ScaleStartDetails d) {
    _lastViewportFocal = d.localFocalPoint;
    _lastScale = 1.0;
    _lastPointerCount = d.pointerCount;
    _dragging = d.pointerCount == 1;
    if (_dragging) widget.onDragStartPlan(_planAtViewport(d.localFocalPoint));
  }

  void _onInteractionUpdate(ScaleUpdateDetails d) {
    final fNew = d.localFocalPoint;
    final fOld = _lastViewportFocal;
    if (d.pointerCount == 1) {
      // Single-finger drag (object move / box select / pan, decided
      // by the editor). A pointer-count change restarts tracking.
      if (!_dragging) {
        _dragging = true;
        widget.onDragStartPlan(_planAtViewport(fNew));
      }
      _lastViewportFocal = fNew;
      _lastScale = d.scale;
      _lastPointerCount = 1;
      widget.onDragUpdatePlan(_planAtViewport(fNew), fNew - fOld);
      return;
    }
    // Pinch zoom (pointerCount >= 2) or pointer-signal zoom/pan
    // (pointerCount == 0: mouse wheel / trackpad via InteractiveViewer).
    if (_dragging) {
      _dragging = false;
      widget.onDragEndPlan();
    }
    final double scaleDelta;
    if (_lastPointerCount != d.pointerCount) {
      // Recognizer reconfigured (finger added/removed): details.scale
      // restarted, so treat this event as pure focal movement.
      scaleDelta = 1.0;
    } else {
      scaleDelta = _lastScale == 0 ? 1.0 : d.scale / _lastScale;
    }
    _lastScale = d.scale;
    _lastViewportFocal = fNew;
    _lastPointerCount = d.pointerCount;
    _applyZoom(fNew, fOld, scaleDelta);
  }

  void _onInteractionEnd(ScaleEndDetails d) {
    if (_dragging) {
      _dragging = false;
      widget.onDragEndPlan();
    }
    _lastPointerCount = 0;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (sw, sh) = widget.scene.sceneSize;

    return LayoutBuilder(
      builder: (context, constraints) {
        _viewport = Size(constraints.maxWidth, constraints.maxHeight);
        return Stack(
          children: [
            Positioned.fill(
              child: MouseRegion(
                onHover: (e) =>
                    widget.onHoverPlan?.call(_planAtViewport(e.localPosition)),
                child: InteractiveViewer(
                  transformationController: widget.controller,
                  // Alignment.topLeft + constrained:false make the
                  // controller matrix map scene -> viewport directly.
                  // The default center alignment silently offset every
                  // zoom by center*(1-scale), sliding the workspace
                  // off-screen as the scale grew.
                  alignment: Alignment.topLeft,
                  constrained: false,
                  boundaryMargin: const EdgeInsets.all(double.infinity),
                  panEnabled: false,
                  scaleEnabled: false,
                  minScale: cadMinScaleFor(widget.scene, _viewport),
                  maxScale: cadMaxZoom,
                  onInteractionStart: _onInteractionStart,
                  onInteractionUpdate: _onInteractionUpdate,
                  onInteractionEnd: _onInteractionEnd,
                  child: GestureDetector(
                    key: const Key("cad_canvas_gestures"),
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (d) => widget.onTapPlan(_toPlan(d.localPosition)),
                    child: CustomPaint(
                      key: const Key("cad_canvas_paint"),
                      size: Size(sw, sh),
                      painter: CadPainter(
                        state: widget.state,
                        scene: widget.scene,
                        selection: widget.selection,
                        snap: widget.snap,
                        wallPoints: widget.wallPoints,
                        wallCursor: widget.wallCursor,
                        dimStart: widget.dimStart,
                        dimCursor: widget.dimCursor,
                        dragBox: widget.dragBox,
                        roomRect: widget.roomRect,
                        modelGhost: widget.modelGhost,
                        modelGhostTint: widget.modelGhostTint,
                        trayPoints: widget.trayPoints,
                        trayCursor: widget.trayCursor,
                        tracePoints: widget.tracePoints,
                        traceCursor: widget.traceCursor,
                        calibPoints: widget.calibPoints,
                        arabicLabels: widget.strings
                            .t("app_title")
                            .contains("المهندس"),
                        heatmap: widget.heatmap,
                        isolux: widget.isolux,
                        printFrame: widget.printFrame,
                        route: widget.route,
                        gridM: widget.gridM,
                        textColor: theme.colorScheme.onSurface,
                        gridColor: theme.dividerColor,
                        accentColor: theme.colorScheme.primary,
                        roomFill: theme.colorScheme.surfaceContainerLow,
                        isDark: theme.brightness == Brightness.dark,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            // Rulers (synced to the transform).
            Positioned(
              top: 0,
              left: 22,
              right: 0,
              height: 22,
              child: AnimatedBuilder(
                animation: widget.controller,
                builder: (context, child) => CustomPaint(
                  painter: _RulerPainter(
                    controller: widget.controller,
                    scene: widget.scene,
                    horizontal: true,
                    color: theme.colorScheme.onSurface,
                    background: theme.colorScheme.surfaceContainerHighest,
                  ),
                ),
              ),
            ),
            Positioned(
              top: 22,
              left: 0,
              bottom: 0,
              width: 22,
              child: AnimatedBuilder(
                animation: widget.controller,
                builder: (context, child) => CustomPaint(
                  painter: _RulerPainter(
                    controller: widget.controller,
                    scene: widget.scene,
                    horizontal: false,
                    color: theme.colorScheme.onSurface,
                    background: theme.colorScheme.surfaceContainerHighest,
                  ),
                ),
              ),
            ),
            // North arrow.
            Positioned(
              top: 30,
              right: 10,
              child: _NorthArrow(
                label: widget.strings.t("cad_north"),
                color: theme.colorScheme.onSurface,
              ),
            ),
            // Scale bar.
            Positioned(
              bottom: 8,
              right: 10,
              child: AnimatedBuilder(
                animation: widget.controller,
                builder: (context, child) => _ScaleBar(
                  pxPerM: CadScene.scale * cadScaleOf(widget.controller.value),
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ),
            if (widget.overlay != null)
              Positioned(
                bottom: 10,
                left: 30,
                right: 90,
                child:
                    Align(alignment: Alignment.center, child: widget.overlay!),
              ),
          ],
        );
      },
    );
  }
}

class _NorthArrow extends StatelessWidget {
  final String label;
  final Color color;
  const _NorthArrow({required this.label, required this.color});
  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        CustomPaint(
          size: const Size(18, 24),
          painter: _NorthPainter(color),
        ),
        Text(label, style: TextStyle(fontSize: 10, color: color)),
      ],
    );
  }
}

class _NorthPainter extends CustomPainter {
  final Color color;
  const _NorthPainter(this.color);
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(size.width / 2, 0)
      ..lineTo(size.width, size.height)
      ..lineTo(size.width / 2, size.height * 0.7)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_NorthPainter old) => old.color != color;
}

class _ScaleBar extends StatelessWidget {
  final double pxPerM;
  final Color color;
  const _ScaleBar({required this.pxPerM, required this.color});
  @override
  Widget build(BuildContext context) {
    var barM = 1.0;
    for (final candidate in [0.5, 1.0, 2.0, 5.0, 10.0, 20.0]) {
      barM = candidate;
      if (candidate * pxPerM >= 60) break;
    }
    final w = barM * pxPerM;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text("${barM == barM.roundToDouble() ? barM.toInt() : barM} m",
            style: TextStyle(fontSize: 10, color: color),
            textDirection: TextDirection.ltr),
        Container(
          width: w,
          height: 5,
          decoration: BoxDecoration(
            border: Border.all(color: color, width: 1),
            color: color.withValues(alpha: 0.35),
          ),
        ),
      ],
    );
  }
}

class _RulerPainter extends CustomPainter {
  final TransformationController controller;
  final CadScene scene;
  final bool horizontal;
  final Color color;
  final Color background;
  const _RulerPainter({
    required this.controller,
    required this.scene,
    required this.horizontal,
    required this.color,
    required this.background,
  });

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = background);
    final m = controller.value;
    final scale = cadScaleOf(m);
    final tx = m.getTranslation().x;
    final ty = m.getTranslation().y;
    final pxPerM = CadScene.scale * scale;
    // Label step: keep labels at least ~30 px apart.
    var step = 1.0;
    while (step * pxPerM < 30) {
      step *= 2;
    }
    final tick = Paint()
      ..color = color.withValues(alpha: 0.6)
      ..strokeWidth = 1;
    if (horizontal) {
      final startM = (scene.bounds.$1).floorToDouble();
      final endM = (scene.bounds.$3).ceilToDouble();
      for (var v = startM; v <= endM; v += 0.5) {
        final sceneX = CadScene.origin + (v - scene.bounds.$1) * CadScene.scale;
        final vx = sceneX * scale + tx;
        if (vx < -20 || vx > size.width + 20) continue;
        final isLabel = (v / step) == (v / step).roundToDouble();
        canvas.drawLine(
            Offset(vx, size.height), Offset(vx, isLabel ? 8 : 15), tick);
        if (isLabel) {
          _text(canvas, "${v.toInt()}", Offset(vx, 5), 8);
        }
      }
    } else {
      final startM = (scene.bounds.$2).floorToDouble();
      final endM = (scene.bounds.$4).ceilToDouble();
      for (var v = startM; v <= endM; v += 0.5) {
        final sceneY = CadScene.origin + (scene.bounds.$4 - v) * CadScene.scale;
        final vy = sceneY * scale + ty;
        if (vy < -20 || vy > size.height + 20) continue;
        final isLabel = (v / step) == (v / step).roundToDouble();
        canvas.drawLine(
            Offset(size.width, vy), Offset(isLabel ? 8 : 15, vy), tick);
        if (isLabel) {
          _text(canvas, "${v.toInt()}", Offset(6, vy), 8);
        }
      }
    }
  }

  void _text(Canvas canvas, String text, Offset center, double size) {
    final painter = TextPainter(
      text:
          TextSpan(
              text: text,
              style: TextStyle(
                  color: color,
                  fontSize: size,
                  fontFamily: "Roboto",
                  fontFamilyFallback: const ["NotoSansArabic", "sans-serif"])),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas,
        Offset(center.dx - painter.width / 2, center.dy - painter.height / 2));
  }

  @override
  bool shouldRepaint(_RulerPainter old) =>
      old.controller.value != controller.value || old.scene != scene;
}

// ---------------------------------------------------------------------------
// Plan painter
// ---------------------------------------------------------------------------

class CadPainter extends CustomPainter {
  final CadState state;
  final CadScene scene;
  final Set<String> selection;
  final CadSnap? snap;
  final List<(double, double)> wallPoints;
  final (double, double)? wallCursor;
  final (double, double)? dimStart;
  final (double, double)? dimCursor;
  final (double, double, double, double)? dragBox;
  final (double, double, double, double)? roomRect;

  /// Phase 15B placement ghost (footprint preview while placing).
  final PlacedObject? modelGhost;

  /// Phase 15B2 ghost tint from collision severity.
  final Color? modelGhostTint;

  /// Phase 15B2 cable-tray run being placed.
  final List<(double, double)> trayPoints;
  final (double, double)? trayCursor;

  /// Phase 16 room-trace corners being placed.
  final List<(double, double)> tracePoints;
  final (double, double)? traceCursor;

  /// Phase 16 scale-calibration points picked so far (0-2).
  final List<(double, double)> calibPoints;

  /// Draw placed-model labels in Arabic (UI locale).
  final bool arabicLabels;
  final bool heatmap;
  final bool isolux;
  final bool printFrame;
  final CalcResult? route;
  final double gridM;
  final Color textColor;
  final Color gridColor;
  final Color accentColor;
  final Color roomFill;
  final bool isDark;

  const CadPainter({
    required this.state,
    required this.scene,
    required this.selection,
    required this.snap,
    required this.wallPoints,
    required this.wallCursor,
    required this.dimStart,
    required this.dimCursor,
    required this.dragBox,
    required this.roomRect,
    this.modelGhost,
    this.modelGhostTint,
    this.trayPoints = const [],
    this.trayCursor,
    this.tracePoints = const [],
    this.traceCursor,
    this.calibPoints = const [],
    this.arabicLabels = false,
    required this.heatmap,
    required this.isolux,
    required this.printFrame,
    required this.route,
    required this.gridM,
    required this.textColor,
    required this.gridColor,
    required this.accentColor,
    required this.roomFill,
    required this.isDark,
  });

  Offset _s(double x, double y) {
    final (sx, sy) = scene.toSceneXY(x, y);
    return Offset(sx, sy);
  }

  Color _layerColor(String layerId) {
    final c = Color(cadColorValue(state.layerById(layerId).color));
    return isDark ? Color.lerp(c, Colors.white, 0.45)! : c;
  }

  @override
  void paint(Canvas canvas, Size size) {
    _paintGrid(canvas);
    _paintBackground(canvas);
    if (heatmap) _paintHeatmap(canvas);
    _paintRooms(canvas);
    _paintWalls(canvas);
    _paintPlacedObjects(canvas);
    _paintRoute(canvas);
    _paintDimensions(canvas);
    _paintLabels(canvas);
    _paintPanels(canvas);
    _paintDevices(canvas);
    _paintPreviews(canvas);
    _paintSelection(canvas);
    _paintSnapMarker(canvas);
    if (printFrame) _paintPrintFrame(canvas);
  }

  void _paintGrid(Canvas canvas) {
    final b = scene.bounds;
    final minor = Paint()
      ..color = gridColor.withValues(alpha: 0.30)
      ..strokeWidth = 0.6;
    final major = Paint()
      ..color = gridColor.withValues(alpha: 0.55)
      ..strokeWidth = 1.0;
    final step = gridM > 0 ? gridM : 0.25;
    for (var gx = (b.$1 / step).ceilToDouble() * step; gx <= b.$3; gx += step) {
      final isMajor = (gx - gx.roundToDouble()).abs() < 1e-9;
      canvas.drawLine(_s(gx, b.$2), _s(gx, b.$4), isMajor ? major : minor);
    }
    for (var gy = (b.$2 / step).ceilToDouble() * step; gy <= b.$4; gy += step) {
      final isMajor = (gy - gy.roundToDouble()).abs() < 1e-9;
      canvas.drawLine(_s(b.$1, gy), _s(b.$3, gy), isMajor ? major : minor);
    }
  }

  void _paintBackground(Canvas canvas) {
    if (!state.isVisible("background")) return;
    final bg = state.plan.background;
    if (bg == null) return;
    final paint = Paint()
      ..color = _layerColor("background").withValues(alpha: 0.8)
      ..strokeWidth = 1.1;
    for (final s in bg.segments) {
      canvas.drawLine(_s(s.x1, s.y1), _s(s.x2, s.y2), paint);
    }
  }

  void _paintHeatmap(Canvas canvas) {
    for (final room in state.plan.rooms) {
      final outcome = roomLuxGrid(room, state.plan.devices);
      if (outcome == null || outcome.grid.isEmpty) continue;
      final flat = outcome.grid.expand((r) => r).toList();
      final lo = flat.reduce(min);
      final hi = flat.reduce(max);
      final cellW = room.lengthM / outcome.gridX.length * CadScene.scale;
      final cellH = room.widthM / outcome.gridY.length * CadScene.scale;
      for (var j = 0; j < outcome.grid.length; j++) {
        for (var i = 0; i < outcome.grid[j].length; i++) {
          final t = hi > lo ? (outcome.grid[j][i] - lo) / (hi - lo) : 0.5;
          final c = _s(room.x + outcome.gridX[i], room.y + outcome.gridY[j]);
          canvas.drawRect(
            Rect.fromCenter(center: c, width: cellW, height: cellH),
            Paint()..color = _heat(t).withValues(alpha: 0.55),
          );
        }
      }
      if (isolux) {
        final contours = isoluxSegments(
            outcome.grid, outcome.gridX, outcome.gridY, isoluxLevels(lo, hi));
        final under = Paint()
          ..color = Colors.black.withValues(alpha: 0.35)
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round;
        final line = Paint()
          ..color = Colors.white
          ..strokeWidth = 1.4
          ..strokeCap = StrokeCap.round;
        for (final contour in contours) {
          (double, double, double, double)? longest;
          var longestLen = -1.0;
          for (final seg in contour.segments) {
            final a = _s(room.x + seg.$1, room.y + seg.$2);
            final b = _s(room.x + seg.$3, room.y + seg.$4);
            canvas.drawLine(a, b, under);
            canvas.drawLine(a, b, line);
            final len = (b - a).distance;
            if (len > longestLen) {
              longestLen = len;
              longest = seg;
            }
          }
          if (longest != null) {
            _drawText(
              canvas,
              contour.level.toStringAsFixed(0),
              _s(room.x + (longest.$1 + longest.$3) / 2,
                  room.y + (longest.$2 + longest.$4) / 2),
              size: 10,
              color: Colors.white,
              bold: true,
            );
          }
        }
      }
    }
  }

  void _paintRooms(Canvas canvas) {
    if (!state.isVisible("walls")) return;
    final stroke = Paint()
      ..color = _layerColor("walls")
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (final room in state.plan.rooms) {
      final path = Path();
      final pts = room.points;
      final first = _s(pts.first.$1, pts.first.$2);
      path.moveTo(first.dx, first.dy);
      for (final pt in pts.skip(1)) {
        final o = _s(pt.$1, pt.$2);
        path.lineTo(o.dx, o.dy);
      }
      path.close();
      if (!heatmap) canvas.drawPath(path, Paint()..color = roomFill);
      canvas.drawPath(path, stroke);
      _drawText(canvas, room.name,
          _s(room.x + room.lengthM / 2, room.y + room.widthM / 2),
          bold: true, size: 15);
      _drawText(
          canvas,
          "${room.lengthM.toStringAsFixed(1)} x ${room.widthM.toStringAsFixed(1)} m",
          _s(room.x + room.lengthM / 2, room.y + room.widthM / 2 - 0.45),
          size: 11);
      _paintOpenings(canvas, room);
    }
  }

  void _paintOpenings(Canvas canvas, PlanRoom room) {
    if (!state.isVisible("openings") || room.polygon != null) return;
    final paint = Paint()
      ..color = _layerColor("openings")
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    final t = state.wallThicknessOf(room);
    for (var i = 0; i < room.openings.length; i++) {
      final o = room.openings[i];
      final (start, end, inward) = openingSpan(room, o);
      if (o.kind == "window") {
        // Triple lines across the wall thickness.
        final dx = end.$1 - start.$1;
        final dy = end.$2 - start.$2;
        final len = sqrt(dx * dx + dy * dy);
        if (len <= 0) continue;
        final nx = -dy / len;
        final ny = dx / len;
        for (final off in [-t / 2, 0.0, t / 2]) {
          canvas.drawLine(
            _s(start.$1 + nx * off, start.$2 + ny * off),
            _s(end.$1 + nx * off, end.$2 + ny * off),
            paint,
          );
        }
      } else {
        // Door: leaf line from the hinge into the room + swing arc.
        final extra = state.openingExtraOf(room.id, i);
        final hinge = extra.hinge == "end" ? end : start;
        final leafEnd = (
          hinge.$1 + inward.$1 * o.widthM,
          hinge.$2 + inward.$2 * o.widthM,
        );
        canvas.drawLine(
            _s(hinge.$1, hinge.$2), _s(leafEnd.$1, leafEnd.$2), paint);
        final hingeScene = _s(hinge.$1, hinge.$2);
        final r = o.widthM * CadScene.scale;
        final leafAngle =
            atan2(-(leafEnd.$2 - hinge.$2), leafEnd.$1 - hinge.$1);
        final closedPoint = extra.hinge == "end" ? start : end;
        final closedAngle =
            atan2(-(closedPoint.$2 - hinge.$2), closedPoint.$1 - hinge.$1);
        var sweep = closedAngle - leafAngle;
        while (sweep > pi) {
          sweep -= 2 * pi;
        }
        while (sweep < -pi) {
          sweep += 2 * pi;
        }
        final swingRad = extra.swingDeg * pi / 180;
        if (sweep.abs() > swingRad) sweep = swingRad * sweep.sign;
        canvas.drawArc(
          Rect.fromCircle(center: hingeScene, radius: r),
          leafAngle,
          sweep,
          false,
          paint,
        );
      }
    }
  }

  void _paintWalls(Canvas canvas) {
    for (final w in state.walls) {
      if (!state.isVisible(w.layer)) continue;
      final paint = Paint()
        ..color = _layerColor(w.layer)
        ..strokeWidth = 1.8;
      final dx = w.x2 - w.x1;
      final dy = w.y2 - w.y1;
      final len = sqrt(dx * dx + dy * dy);
      if (len <= 0) continue;
      final nx = -dy / len * w.thicknessM / 2;
      final ny = dx / len * w.thicknessM / 2;
      canvas.drawLine(
          _s(w.x1 + nx, w.y1 + ny), _s(w.x2 + nx, w.y2 + ny), paint);
      canvas.drawLine(
          _s(w.x1 - nx, w.y1 - ny), _s(w.x2 - nx, w.y2 - ny), paint);
      canvas.drawLine(
          _s(w.x1 + nx, w.y1 + ny), _s(w.x1 - nx, w.y1 - ny), paint);
      canvas.drawLine(
          _s(w.x2 + nx, w.y2 + ny), _s(w.x2 - nx, w.y2 - ny), paint);
    }
  }

  void _paintRoute(Canvas canvas) {
    if (route == null || !state.isVisible("circuits")) return;
    final circuits = (route!.details["circuits"] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final palette = [
      Colors.blue,
      Colors.red,
      Colors.green,
      Colors.purple,
      Colors.orange,
      Colors.teal,
    ];
    for (var ci = 0; ci < circuits.length; ci++) {
      final paint = Paint()
        ..color = palette[ci % palette.length].withValues(alpha: 0.8)
        ..strokeWidth = 2.2;
      for (final seg in (circuits[ci]["segments"] as List? ?? [])) {
        final m = Map<String, dynamic>.from(seg as Map);
        final a = _s(
            (m["from_x"] as num).toDouble(), (m["from_y"] as num).toDouble());
        final b =
            _s((m["to_x"] as num).toDouble(), (m["to_y"] as num).toDouble());
        final elbow = Offset(b.dx, a.dy);
        canvas.drawLine(a, elbow, paint);
        canvas.drawLine(elbow, b, paint);
      }
    }
  }

  void _paintDimensions(Canvas canvas) {
    for (final d in state.dimensions) {
      if (!state.isVisible(d.layer)) continue;
      final color = _layerColor(d.layer);
      final paint = Paint()
        ..color = color
        ..strokeWidth = 1.4;
      final (a, b) = cadDimLinePoints(d);
      final p1 = (d.x1, d.y1);
      final p2 = (d.x2, d.y2);
      // Extension lines: measured point -> dim point extended 0.2 beyond.
      (double, double) extend((double, double) from, (double, double) to) {
        final dx = to.$1 - from.$1;
        final dy = to.$2 - from.$2;
        final len = sqrt(dx * dx + dy * dy);
        if (len <= 0) return to;
        return (to.$1 + dx / len * 0.2, to.$2 + dy / len * 0.2);
      }

      final e1 = extend(p1, a);
      final e2 = extend(p2, b);
      canvas.drawLine(_s(p1.$1, p1.$2), _s(e1.$1, e1.$2), paint);
      canvas.drawLine(_s(p2.$1, p2.$2), _s(e2.$1, e2.$2), paint);
      canvas.drawLine(_s(a.$1, a.$2), _s(b.$1, b.$2), paint);
      // Ticks: 0.15 m at 45° to the dim line, centered on dim points.
      final dx = b.$1 - a.$1;
      final dy = b.$2 - a.$2;
      final len = sqrt(dx * dx + dy * dy);
      if (len > 0) {
        final ux = dx / len;
        final uy = dy / len;
        final tx = (ux - uy) * 0.15 / sqrt2;
        final ty = (ux + uy) * 0.15 / sqrt2;
        for (final p in [a, b]) {
          canvas.drawLine(
              _s(p.$1 - tx, p.$2 - ty), _s(p.$1 + tx, p.$2 + ty), paint);
        }
      }
      final value = cadDimensionValue(d);
      final mid = ((a.$1 + b.$1) / 2, (a.$2 + b.$2) / 2);
      _drawText(canvas, value.text, _s(mid.$1, mid.$2) + const Offset(0, -10),
          size: 11, color: color, bold: true);
    }
  }

  void _paintLabels(Canvas canvas) {
    for (final l in state.labels) {
      if (!state.isVisible(l.layer)) continue;
      final c = _s(l.x, l.y);
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(-l.rotationDeg * pi / 180);
      _drawText(canvas, l.text, Offset.zero,
          size: 13, color: _layerColor(l.layer), bold: true);
      canvas.restore();
    }
  }

  /// Phase 15B placed 3D-library objects: footprint filled with the
  /// body material colour at 35% alpha, solid outline in the layer
  /// colour, CAD detail lines inside, short label at the centre.
  /// Unknown (raw) objects draw a dashed bbox placeholder.
  void _paintPlacedObjects(Canvas canvas) {
    for (final obj in state.plan.placedObjects) {
      if (!state.isVisible(placedObjectLayerId(obj))) continue;
      _paintPlacedObject(canvas, obj, ghost: false);
    }
  }

  void _paintPlacedObject(Canvas canvas, PlacedObject obj,
      {required bool ghost}) {
    final layerColor = _layerColor(placedObjectLayerId(obj));
    if (obj.raw != null) {
      final bbox = objectBBox(state, selObject(obj.id));
      if (bbox == null) return;
      final rect = Rect.fromPoints(_s(bbox.$1, bbox.$4), _s(bbox.$3, bbox.$2));
      final dash = Paint()
        ..color = layerColor.withValues(alpha: ghost ? 0.6 : 0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4;
      _drawDashedRect(canvas, rect, dash);
      return;
    }
    ModelGeometry geo;
    try {
      geo = placedObjectGeometry(obj);
    } on CalcValidationException {
      return;
    }
    final path = Path();
    for (var i = 0; i < geo.footprint.length; i++) {
      final o = _s(geo.footprint[i].$1, geo.footprint[i].$2);
      if (i == 0) {
        path.moveTo(o.dx, o.dy);
      } else {
        path.lineTo(o.dx, o.dy);
      }
    }
    path.close();
    final materials = placedObjectMaterials(obj);
    final body = Color(model3dPaletteArgb(materials["body"] ?? "grey_metal"));
    final ghostColor = modelGhostTint ?? accentColor;
    canvas.drawPath(
        path,
        Paint()
          ..color = body.withValues(alpha: ghost ? 0.22 : 0.35)
          ..style = PaintingStyle.fill);
    canvas.drawPath(
        path,
        Paint()
          ..color = ghost ? ghostColor : layerColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = ghost ? 2.0 : 1.6);
    final detailPaint = Paint()
      ..color = (ghost ? ghostColor : layerColor)
          .withValues(alpha: ghost ? 0.7 : 0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    for (final (a, b) in geo.detailLines) {
      canvas.drawLine(_s(a.$1, a.$2), _s(b.$1, b.$2), detailPaint);
    }
    if (!ghost) {
      final def = model3dDefById(obj.modelId);
      final label = obj.label ??
          (arabicLabels ? def?.nameAr : def?.nameEn) ??
          obj.modelId;
      final lp = footprintCentroid(geo.footprint);
      _drawText(canvas, label, _s(lp.$1, lp.$2), size: 9, bold: true);
    }
  }

  void _drawDashedLine(Canvas canvas, Offset a, Offset b, Paint paint) {
    const dashLen = 7.0;
    const gapLen = 5.0;
    final total = (b - a).distance;
    if (total <= 0) return;
    final dir = (b - a) / total;
    var t = 0.0;
    while (t < total) {
      final end = min(t + dashLen, total);
      canvas.drawLine(a + dir * t, a + dir * end, paint);
      t = end + gapLen;
    }
  }

  void _drawDashedRect(Canvas canvas, Rect rect, Paint paint) {
    const dashLen = 6.0;
    const gapLen = 4.0;
    void line(Offset a, Offset b) {
      final total = (b - a).distance;
      if (total <= 0) return;
      final dir = (b - a) / total;
      var t = 0.0;
      while (t < total) {
        final end = min(t + dashLen, total);
        canvas.drawLine(a + dir * t, a + dir * end, paint);
        t = end + gapLen;
      }
    }

    line(rect.topLeft, rect.topRight);
    line(rect.topRight, rect.bottomRight);
    line(rect.bottomRight, rect.bottomLeft);
    line(rect.bottomLeft, rect.topLeft);
  }

  void _paintPanels(Canvas canvas) {
    if (!state.isVisible("power")) return;
    for (final panel in state.plan.panels) {
      final c = _s(panel.x, panel.y);
      final xf = state.xformOfPanel(panel.id);
      final half = 11.0 * xf.scale;
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(-xf.rotationDeg * pi / 180);
      canvas.drawRect(
        Rect.fromCenter(center: Offset.zero, width: half * 2, height: half * 2),
        Paint()..color = _layerColor("power"),
      );
      canvas.restore();
      _drawText(canvas, panel.name, c + const Offset(16, -6),
          bold: true, size: 13, alignLeft: true);
    }
  }

  void _paintDevices(Canvas canvas) {
    final circuits = {for (final c in state.plan.circuits) c.id: c};
    for (final d in state.plan.devices) {
      if (!state.isVisible(effectiveLayerOfDeviceKind(d.kind))) continue;
      final c = _s(d.x, d.y);
      final color = kindMaterialColor(d.kind);
      final xf = state.xformOfDevice(d.id);
      final r = 11.0 * xf.scale;
      canvas.drawCircle(c, r, Paint()..color = color.withValues(alpha: 0.25));
      canvas.drawCircle(
          c,
          r,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = selection.contains(selDevice(d.id)) ? 3.2 : 1.8);
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(-xf.rotationDeg * pi / 180);
      _drawText(canvas, kindSymbol[d.kind] ?? "?", const Offset(0, -1),
          size: 9, color: color, bold: true);
      canvas.restore();
      final circuitName =
          d.circuitId != null ? circuits[d.circuitId]?.name : null;
      _drawText(canvas, circuitName == null ? d.id : "${d.id} · $circuitName",
          c + const Offset(14, -5),
          size: 10, alignLeft: true);
    }
  }

  void _paintPreviews(Canvas canvas) {
    final paint = Paint()
      ..color = accentColor
      ..strokeWidth = 1.8
      ..style = PaintingStyle.stroke;
    // Wall-in-progress polyline.
    if (wallPoints.isNotEmpty) {
      final pts = [...wallPoints, if (wallCursor != null) wallCursor!];
      for (var i = 0; i + 1 < pts.length; i++) {
        canvas.drawLine(
            _s(pts[i].$1, pts[i].$2), _s(pts[i + 1].$1, pts[i + 1].$2), paint);
      }
      for (final p in wallPoints) {
        canvas.drawCircle(_s(p.$1, p.$2), 4, Paint()..color = accentColor);
      }
    }
    // Dimension preview.
    if (dimStart != null && dimCursor != null) {
      canvas.drawLine(_s(dimStart!.$1, dimStart!.$2),
          _s(dimCursor!.$1, dimCursor!.$2), paint);
      canvas.drawCircle(
          _s(dimStart!.$1, dimStart!.$2), 4, Paint()..color = accentColor);
    }
    // Room drag rectangle.
    if (roomRect != null) {
      final r = roomRect!;
      canvas.drawRect(
        Rect.fromPoints(_s(r.$1, r.$4), _s(r.$3, r.$2)),
        paint,
      );
    }
    // Phase 15B2 cable-tray run polyline.
    if (trayPoints.isNotEmpty) {
      final trayPaint = Paint()
        ..color = modelGhostTint ?? accentColor
        ..strokeWidth = 1.8
        ..style = PaintingStyle.stroke;
      final pts = [...trayPoints, if (trayCursor != null) trayCursor!];
      for (var i = 0; i + 1 < pts.length; i++) {
        canvas.drawLine(
            _s(pts[i].$1, pts[i].$2), _s(pts[i + 1].$1, pts[i + 1].$2),
            trayPaint);
      }
      for (final p in trayPoints) {
        canvas.drawCircle(
            _s(p.$1, p.$2), 4, Paint()..color = modelGhostTint ?? accentColor);
      }
    }
    // Phase 16 room-trace polyline + closing edge (dashed) + fill.
    if (tracePoints.isNotEmpty) {
      final pts = [...tracePoints, if (traceCursor != null) traceCursor!];
      if (pts.length >= 3) {
        final path = Path();
        final first = _s(pts.first.$1, pts.first.$2);
        path.moveTo(first.dx, first.dy);
        for (final p in pts.skip(1)) {
          final o = _s(p.$1, p.$2);
          path.lineTo(o.dx, o.dy);
        }
        path.close();
        canvas.drawPath(
            path, Paint()..color = accentColor.withValues(alpha: 0.12));
      }
      for (var i = 0; i + 1 < pts.length; i++) {
        canvas.drawLine(
            _s(pts[i].$1, pts[i].$2), _s(pts[i + 1].$1, pts[i + 1].$2), paint);
      }
      if (pts.length >= 3) {
        _drawDashedLine(canvas, _s(pts.last.$1, pts.last.$2),
            _s(pts.first.$1, pts.first.$2), paint);
      }
      for (final p in tracePoints) {
        canvas.drawCircle(_s(p.$1, p.$2), 4.5, Paint()..color = accentColor);
        canvas.drawCircle(
            _s(p.$1, p.$2),
            4.5,
            Paint()
              ..color = Colors.white
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.4);
      }
    }
    // Phase 16 scale-calibration points.
    if (calibPoints.isNotEmpty) {
      final calibPaint = Paint()
        ..color = const Color(0xFFC62828)
        ..strokeWidth = 1.8
        ..style = PaintingStyle.stroke;
      if (calibPoints.length == 2) {
        canvas.drawLine(_s(calibPoints[0].$1, calibPoints[0].$2),
            _s(calibPoints[1].$1, calibPoints[1].$2), calibPaint);
      }
      for (final p in calibPoints) {
        final c = _s(p.$1, p.$2);
        canvas.drawCircle(c, 7, calibPaint);
        canvas.drawLine(
            c + const Offset(-9, 0), c + const Offset(9, 0), calibPaint);
        canvas.drawLine(
            c + const Offset(0, -9), c + const Offset(0, 9), calibPaint);
      }
    }
    // Phase 15B placement ghost.
    if (modelGhost != null) {
      _paintPlacedObject(canvas, modelGhost!, ghost: true);
    }
    // Drag-box multi-select.
    if (dragBox != null) {
      final r = dragBox!;
      final rect = Rect.fromPoints(_s(r.$1, r.$4), _s(r.$3, r.$2));
      canvas.drawRect(
          rect, Paint()..color = accentColor.withValues(alpha: 0.12));
      canvas.drawRect(rect, paint);
    }
  }

  void _paintSelection(Canvas canvas) {
    final boxPaint = Paint()
      ..color = accentColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    for (final key in selection) {
      final bbox = objectBBox(state, key);
      if (bbox == null) continue;
      final rect = Rect.fromPoints(_s(bbox.$1, bbox.$4), _s(bbox.$3, bbox.$2))
          .inflate(4);
      canvas.drawRect(rect, boxPaint);
    }
    if (selection.length == 1) {
      final key = selection.first;
      final bbox = objectBBox(state, key);
      if (bbox == null) return;
      final handles = cadHandlesFor(bbox);
      final (kind, _) = parseSel(key);
      // Move handle (center).
      final moveC = _s(handles.move.$1, handles.move.$2);
      canvas.drawCircle(moveC, 6, Paint()..color = accentColor);
      canvas.drawCircle(
          moveC,
          6,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5);
      // Rotate handle + stem.
      final rotC = _s(handles.rotate.$1, handles.rotate.$2);
      final topC = _s(handles.move.$1, bbox.$4);
      canvas.drawLine(topC, rotC, boxPaint);
      canvas.drawCircle(rotC, 6, Paint()..color = Colors.white);
      canvas.drawCircle(rotC, 6, boxPaint);
      // Scale handle (labels have no scale field — geometry kinds only).
      if (kind != "label") {
        final sc = _s(handles.scale.$1, handles.scale.$2);
        canvas.drawRect(Rect.fromCenter(center: sc, width: 11, height: 11),
            Paint()..color = Colors.white);
        canvas.drawRect(
            Rect.fromCenter(center: sc, width: 11, height: 11), boxPaint);
      }
    }
  }

  void _paintSnapMarker(Canvas canvas) {
    final s = snap;
    if (s == null || !s.snapped) return;
    final c = _s(s.x, s.y);
    final paint = Paint()
      ..color = accentColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    switch (s.snapType) {
      case "endpoint":
        canvas.drawRect(
            Rect.fromCenter(center: c, width: 13, height: 13), paint);
      case "midpoint":
        final path = Path()
          ..moveTo(c.dx, c.dy - 8)
          ..lineTo(c.dx + 8, c.dy + 6)
          ..lineTo(c.dx - 8, c.dy + 6)
          ..close();
        canvas.drawPath(path, paint);
      case "center":
        canvas.drawCircle(c, 7, paint);
      default: // grid cross
        canvas.drawLine(c + const Offset(-7, 0), c + const Offset(7, 0), paint);
        canvas.drawLine(c + const Offset(0, -7), c + const Offset(0, 7), paint);
    }
  }

  void _paintPrintFrame(Canvas canvas) {
    // A4 landscape (297 x 210 mm, ratio 1.414) fitted to plan bounds
    // (content bounds without the 2 m scene margin).
    final b = scene.bounds;
    final contentW = (b.$3 - b.$1) - 4;
    final contentH = (b.$4 - b.$2) - 4;
    if (contentW <= 0 || contentH <= 0) return;
    const ratio = 297 / 210;
    double fw, fh;
    if (contentW / contentH > ratio) {
      fw = contentW;
      fh = fw / ratio;
    } else {
      fh = contentH;
      fw = fh * ratio;
    }
    final cx = (b.$1 + b.$3) / 2;
    final cy = (b.$2 + b.$4) / 2;
    final rect = Rect.fromPoints(
        _s(cx - fw / 2, cy + fh / 2), _s(cx + fw / 2, cy - fh / 2));
    final paint = Paint()
      ..color = accentColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawRect(rect, paint);
    _drawText(canvas, "A4", rect.topLeft + const Offset(14, 10),
        size: 11, color: accentColor, bold: true);
  }

  Color _heat(double t) {
    final tt = t.clamp(0.0, 1.0);
    if (tt < 0.33) return Color.lerp(Colors.blue, Colors.green, tt / 0.33)!;
    if (tt < 0.66)
      return Color.lerp(Colors.green, Colors.yellow, (tt - 0.33) / 0.33)!;
    return Color.lerp(Colors.yellow, Colors.red, (tt - 0.66) / 0.34)!;
  }

  void _drawText(Canvas canvas, String text, Offset center,
      {bool bold = false,
      double size = 12,
      Color? color,
      bool alignLeft = false}) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color ?? textColor,
          fontSize: size,
          fontWeight: bold ? FontWeight.bold : FontWeight.normal,
          fontFamily: "Roboto",
          fontFamilyFallback: const ["NotoSansArabic", "sans-serif"],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final offset = alignLeft
        ? center
        : Offset(center.dx - painter.width / 2, center.dy - painter.height / 2);
    painter.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(CadPainter old) =>
      old.state != state ||
      old.scene != scene ||
      old.selection != selection ||
      old.snap != snap ||
      old.wallPoints != wallPoints ||
      old.wallCursor != wallCursor ||
      old.dimStart != dimStart ||
      old.dimCursor != dimCursor ||
      old.dragBox != dragBox ||
      old.roomRect != roomRect ||
      old.modelGhost != modelGhost ||
      old.modelGhostTint != modelGhostTint ||
      old.trayPoints != trayPoints ||
      old.trayCursor != trayCursor ||
      old.tracePoints != tracePoints ||
      old.traceCursor != traceCursor ||
      old.calibPoints != calibPoints ||
      old.arabicLabels != arabicLabels ||
      old.heatmap != heatmap ||
      old.isolux != isolux ||
      old.printFrame != printFrame ||
      old.route != route ||
      old.gridM != gridM ||
      old.textColor != textColor ||
      old.isDark != isDark;
}
