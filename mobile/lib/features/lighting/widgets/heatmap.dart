import "dart:math";

import "package:flutter/material.dart";

import "../../../core/lighting/lighting_design.dart";

/// Colour scale for lux values: deep blue -> cyan -> green -> yellow -> red.
Color luxColor(double value, double min, double max) {
  if (max <= min) return const Color(0xFF2E7D32);
  final t = ((value - min) / (max - min)).clamp(0.0, 1.0);
  const stops = [
    Color(0xFF0D2A6B),
    Color(0xFF1565C0),
    Color(0xFF00ACC1),
    Color(0xFF43A047),
    Color(0xFFFDD835),
    Color(0xFFFB8C00),
    Color(0xFFC62828),
  ];
  final scaled = t * (stops.length - 1);
  final i = scaled.floor().clamp(0, stops.length - 2);
  final frac = scaled - i;
  return Color.lerp(stops[i], stops[i + 1], frac)!;
}

/// Lux grid heatmap with luminaire markers and a min/max legend.
///
/// The plan is drawn in physical orientation (x along length, y along
/// width, origin bottom-left) regardless of UI text direction.
class LuxHeatmap extends StatelessWidget {
  final LightingOutcome outcome;
  final bool showValues;

  const LuxHeatmap({
    super.key,
    required this.outcome,
    this.showValues = true,
  });

  @override
  Widget build(BuildContext context) {
    final grid = outcome.grid;
    if (grid.isEmpty || grid.first.isEmpty) return const SizedBox.shrink();
    var mn = grid.first.first;
    var mx = grid.first.first;
    for (final row in grid) {
      for (final v in row) {
        mn = min(mn, v);
        mx = max(mx, v);
      }
    }
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AspectRatio(
          aspectRatio: outcome.lengthM > 0 && outcome.widthM > 0
              ? outcome.lengthM / outcome.widthM
              : 1.5,
          child: CustomPaint(
            painter: _HeatmapPainter(
              outcome: outcome,
              minLux: mn,
              maxLux: mx,
              showValues: showValues &&
                  outcome.gridX.length <= 16 &&
                  outcome.gridY.length <= 16,
              borderColor: theme.colorScheme.outline,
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
      ],
    );
  }
}

class _HeatmapPainter extends CustomPainter {
  final LightingOutcome outcome;
  final double minLux;
  final double maxLux;
  final bool showValues;
  final Color borderColor;

  _HeatmapPainter({
    required this.outcome,
    required this.minLux,
    required this.maxLux,
    required this.showValues,
    required this.borderColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final grid = outcome.grid;
    final ny = grid.length;
    final nx = grid.first.length;
    final length = outcome.lengthM;
    final width = outcome.widthM;
    if (length <= 0 || width <= 0) return;

    double px(double x) => x / length * size.width;
    double py(double y) => size.height - y / width * size.height;

    // Room outline.
    final border = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawRect(Offset.zero & size, border);

    // Calculation-area inset (wall margin) guide.
    final margin = outcome.wallMarginM;
    if (margin > 0) {
      final guide = Paint()
        ..color = borderColor.withValues(alpha: 0.5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1;
      canvas.drawRect(
        Rect.fromLTRB(px(margin), py(width - margin), px(length - margin),
            py(margin)),
        guide,
      );
    }

    // Cells: each grid point owns the cell between neighbour midpoints.
    final xs = outcome.gridX;
    final ys = outcome.gridY;
    double cellLeft(int i) =>
        i == 0 ? margin : (xs[i - 1] + xs[i]) / 2;
    double cellRight(int i) =>
        i == nx - 1 ? length - margin : (xs[i] + xs[i + 1]) / 2;
    double cellBottom(int j) =>
        j == 0 ? margin : (ys[j - 1] + ys[j]) / 2;
    double cellTop(int j) =>
        j == ny - 1 ? width - margin : (ys[j] + ys[j + 1]) / 2;

    final fill = Paint()..style = PaintingStyle.fill;
    for (var j = 0; j < ny; j++) {
      for (var i = 0; i < nx; i++) {
        fill.color = luxColor(grid[j][i], minLux, maxLux);
        canvas.drawRect(
          Rect.fromLTRB(
            px(cellLeft(i)),
            py(cellTop(j)),
            px(cellRight(i)),
            py(cellBottom(j)),
          ),
          fill,
        );
      }
    }

    // Cell values.
    if (showValues) {
      final textPainter = TextPainter(textDirection: TextDirection.ltr);
      for (var j = 0; j < ny; j++) {
        for (var i = 0; i < nx; i++) {
          final cellW = px(cellRight(i)) - px(cellLeft(i));
          final cellH = py(cellBottom(j)) - py(cellTop(j));
          if (cellW < 24 || cellH < 14) continue;
          textPainter.text = TextSpan(
            text: grid[j][i].toStringAsFixed(0),
            style: TextStyle(
              fontSize: min(11.0, cellH * 0.45),
              color: Colors.white,
              fontWeight: FontWeight.bold,
              shadows: const [Shadow(blurRadius: 2, color: Colors.black54)],
            ),
          );
          textPainter.layout();
          textPainter.paint(
            canvas,
            Offset(
              px(xs[i]) - textPainter.width / 2,
              py(ys[j]) - textPainter.height / 2,
            ),
          );
        }
      }
    }

    // Luminaire markers: type-specific top-view glyphs (enriches the
    // Phase 3 heatmap instead of plain dots).
    final markerFill = Paint()..color = Colors.white;
    final markerStroke = Paint()
      ..color = Colors.black87
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final lumId = "${outcome.result.details["luminaire_id"] ?? ""}";
    for (final (x, y) in outcome.positions) {
      final center = Offset(px(x), py(y));
      if (lumId.contains("batten")) {
        final rect = RRect.fromRectAndRadius(
          Rect.fromCenter(center: center, width: 13, height: 4.5),
          const Radius.circular(2),
        );
        canvas.drawRRect(rect, markerFill);
        canvas.drawRRect(rect, markerStroke);
      } else if (lumId.contains("panel")) {
        final rect = RRect.fromRectAndRadius(
          Rect.fromCenter(center: center, width: 10, height: 7),
          const Radius.circular(1.5),
        );
        canvas.drawRRect(rect, markerFill);
        canvas.drawRRect(rect, markerStroke);
        canvas.drawLine(center + const Offset(-5, 0), center + const Offset(5, 0), markerStroke);
        canvas.drawLine(center + const Offset(0, -3.5), center + const Offset(0, 3.5), markerStroke);
      } else if (lumId.contains("emergency")) {
        final rect = Rect.fromCenter(center: center, width: 10, height: 6);
        canvas.drawRect(rect, Paint()..color = const Color(0xFF2E7D32));
        canvas.drawRect(rect, markerStroke);
      } else {
        canvas.drawCircle(center, 5, markerFill);
        canvas.drawCircle(center, 5, markerStroke);
        canvas.drawCircle(center, 1.8, Paint()..color = Colors.black87);
        if (lumId.contains("highbay")) {
          canvas.drawCircle(center, 7.5, markerStroke);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_HeatmapPainter old) =>
      old.outcome != outcome ||
      old.minLux != minLux ||
      old.maxLux != maxLux ||
      old.showValues != showValues;
}
