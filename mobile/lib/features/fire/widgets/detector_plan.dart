import "package:material_ui/material_ui.dart";

import "../../../core/calc/fire_elv.dart";

/// Detector layout plan (Phase 6): room outline with coverage circles
/// (radius = farthest ceiling-point distance) and numbered detector
/// markers. Physical orientation is kept LTR regardless of UI
/// direction, like the Phase 3 heatmap.
class DetectorPlan extends StatelessWidget {
  final DetectorLayoutOutcome outcome;

  const DetectorPlan({super.key, required this.outcome});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final aspect =
        (outcome.lengthM / outcome.widthM).clamp(0.35, 2.8).toDouble();
    return Directionality(
      textDirection: TextDirection.ltr,
      child: AspectRatio(
        aspectRatio: aspect,
        child: CustomPaint(
          painter: _DetectorPlanPainter(
            outcome: outcome,
            wallColor: theme.colorScheme.onSurface,
            circleColor: theme.colorScheme.primary,
            markerColor: theme.colorScheme.primary,
            labelColor: theme.colorScheme.onSurfaceVariant,
          ),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _DetectorPlanPainter extends CustomPainter {
  final DetectorLayoutOutcome outcome;
  final Color wallColor;
  final Color circleColor;
  final Color markerColor;
  final Color labelColor;

  const _DetectorPlanPainter({
    required this.outcome,
    required this.wallColor,
    required this.circleColor,
    required this.markerColor,
    required this.labelColor,
  });

  void _label(Canvas canvas, String text, Offset at, double fontSize,
      {bool center = true}) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(color: labelColor, fontSize: fontSize),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final offset = center
        ? Offset(at.dx - tp.width / 2, at.dy - tp.height / 2)
        : at;
    tp.paint(canvas, offset);
  }

  @override
  void paint(Canvas canvas, Size size) {
    const pad = 26.0; // room for dimension labels
    final roomW = size.width - 2 * pad;
    final roomH = size.height - 2 * pad;
    if (roomW <= 0 || roomH <= 0) return;
    final sx = roomW / outcome.lengthM;
    final sy = roomH / outcome.widthM;
    final scale = sx < sy ? sx : sy;
    final wPx = outcome.lengthM * scale;
    final hPx = outcome.widthM * scale;
    final ox = (size.width - wPx) / 2;
    final oy = (size.height - hPx) / 2;
    final room = Rect.fromLTWH(ox, oy, wPx, hPx);

    Offset toPx(double x, double y) =>
        Offset(ox + x * scale, oy + hPx - y * scale);

    // Coverage circles clipped to the room.
    canvas.save();
    canvas.clipRect(room);
    final fill = Paint()
      ..color = circleColor.withValues(alpha: 0.10)
      ..style = PaintingStyle.fill;
    final stroke = Paint()
      ..color = circleColor.withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final p in outcome.positions) {
      final c = toPx(p.$1, p.$2);
      final r = outcome.coverageRadiusM * scale;
      canvas.drawCircle(c, r, fill);
      canvas.drawCircle(c, r, stroke);
    }
    canvas.restore();

    // Room outline.
    canvas.drawRect(
      room,
      Paint()
        ..color = wallColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );

    // Detector glyphs with index labels: housing ring, sensing chamber
    // and status LED (enriches the Phase 6 plan markers).
    final markerFill = Paint()..color = markerColor;
    final markerRing = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final chamber = Paint()
      ..color = Colors.white.withValues(alpha: 0.9)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (var i = 0; i < outcome.positions.length; i++) {
      final p = outcome.positions[i];
      final c = toPx(p.$1, p.$2);
      canvas.drawCircle(c, 7, markerFill);
      canvas.drawCircle(c, 7, markerRing);
      canvas.drawCircle(c, 3.4, chamber);
      canvas.drawCircle(c + const Offset(3.5, -3.5), 1.5,
          Paint()..color = const Color(0xFFFFCA28));
      _label(canvas, "${i + 1}", Offset(c.dx, c.dy - 14), 9);
    }

    // Dimension labels: length below, width left (rotated).
    _label(
      canvas,
      "${outcome.lengthM.toStringAsFixed(1)} m",
      Offset(ox + wPx / 2, oy + hPx + 13),
      10,
    );
    canvas.save();
    canvas.translate(ox - 12, oy + hPx / 2);
    canvas.rotate(-1.5707963267948966);
    _label(canvas, "${outcome.widthM.toStringAsFixed(1)} m", Offset.zero, 10);
    canvas.restore();

    // Spacing labels along the first row/column when there are 2+.
    final v = outcome.result.values;
    final sxM = v["spacing_x_m"] ?? 0;
    final syM = v["spacing_y_m"] ?? 0;
    final cols = (v["cols"] ?? 1).round();
    final rows = (v["rows"] ?? 1).round();
    if (cols >= 2 && outcome.positions.length >= 2) {
      final a = outcome.positions[0];
      final b = outcome.positions[1];
      if ((a.$2 - b.$2).abs() < 1e-9) {
        final mid = toPx((a.$1 + b.$1) / 2, a.$2);
        _label(canvas, "${sxM.toStringAsFixed(1)} m",
            Offset(mid.dx, mid.dy + 14), 9);
      }
    }
    if (rows >= 2) {
      // First column: positions are row-major, so index cols is the
      // second row's first detector.
      final a = outcome.positions[0];
      final b = outcome.positions[cols];
      final mid = toPx(a.$1, (a.$2 + b.$2) / 2);
      _label(canvas, "${syM.toStringAsFixed(1)} m",
          Offset(mid.dx + 16, mid.dy), 9);
    }
  }

  @override
  bool shouldRepaint(_DetectorPlanPainter old) =>
      old.outcome != outcome ||
      old.wallColor != wallColor ||
      old.circleColor != circleColor;
}
