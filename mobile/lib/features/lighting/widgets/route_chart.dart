import "dart:math";

import "package:flutter/material.dart";

/// Centre-line illuminance profile chart for emergency routes:
/// lux vs distance along the route, with the minimum-lux threshold line
/// and luminaire position markers.
class RouteProfileChart extends StatelessWidget {
  final List<double> xs;
  final List<double> lux;
  final double minLux;
  final double spacingM;
  final double routeLengthM;

  const RouteProfileChart({
    super.key,
    required this.xs,
    required this.lux,
    required this.minLux,
    required this.spacingM,
    required this.routeLengthM,
  });

  @override
  Widget build(BuildContext context) {
    if (xs.isEmpty || lux.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return SizedBox(
      height: 170,
      child: CustomPaint(
        painter: _RoutePainter(
          xs: xs,
          lux: lux,
          minLux: minLux,
          spacingM: spacingM,
          routeLengthM: routeLengthM,
          lineColor: theme.colorScheme.primary,
          thresholdColor: theme.colorScheme.error,
          axisColor: theme.colorScheme.outline,
          textColor: theme.colorScheme.onSurfaceVariant,
        ),
        size: Size.infinite,
      ),
    );
  }
}

class _RoutePainter extends CustomPainter {
  final List<double> xs;
  final List<double> lux;
  final double minLux;
  final double spacingM;
  final double routeLengthM;
  final Color lineColor;
  final Color thresholdColor;
  final Color axisColor;
  final Color textColor;

  _RoutePainter({
    required this.xs,
    required this.lux,
    required this.minLux,
    required this.spacingM,
    required this.routeLengthM,
    required this.lineColor,
    required this.thresholdColor,
    required this.axisColor,
    required this.textColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 36.0;
    const bottomPad = 18.0;
    const topPad = 8.0;
    final plotW = size.width - leftPad - 6;
    final plotH = size.height - bottomPad - topPad;
    if (plotW <= 0 || plotH <= 0) return;

    final maxLux = max(lux.reduce(max), minLux) * 1.1;
    double px(double x) => leftPad + x / routeLengthM * plotW;
    double py(double v) => topPad + plotH - v / maxLux * plotH;

    final axis = Paint()
      ..color = axisColor
      ..strokeWidth = 1;
    canvas.drawLine(
        const Offset(leftPad, topPad), Offset(leftPad, topPad + plotH), axis);
    canvas.drawLine(Offset(leftPad, topPad + plotH),
        Offset(leftPad + plotW, topPad + plotH), axis);

    // Threshold line (dashed).
    final threshold = Paint()
      ..color = thresholdColor
      ..strokeWidth = 1.2;
    var dashX = leftPad;
    while (dashX < leftPad + plotW) {
      canvas.drawLine(Offset(dashX, py(minLux)),
          Offset(min(dashX + 6, leftPad + plotW), py(minLux)), threshold);
      dashX += 10;
    }

    // Emergency-luminaire glyphs along the top of the route.
    final n = max(1, (routeLengthM / spacingM).ceil());
    final marker = Paint()..color = lineColor;
    final markerStroke = Paint()
      ..color = lineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (var i = 0; i < n; i++) {
      final x = (i + 0.5) * spacingM;
      if (x > routeLengthM) break;
      final c = Offset(px(x), topPad + 5);
      final rect = Rect.fromCenter(center: c, width: 10, height: 6);
      canvas.drawRect(rect, Paint()..color = const Color(0xFF2E7D32));
      canvas.drawRect(rect, markerStroke);
      canvas.drawCircle(c + const Offset(0, 6), 1.6, marker);
    }

    // Profile line + soft fill.
    final path = Path();
    for (var i = 0; i < xs.length; i++) {
      final p = Offset(px(xs[i]), py(lux[i]));
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    final fillPath = Path.from(path)
      ..lineTo(px(xs.last), topPad + plotH)
      ..lineTo(px(xs.first), topPad + plotH)
      ..close();
    canvas.drawPath(
        fillPath, Paint()..color = lineColor.withValues(alpha: 0.15));
    canvas.drawPath(
      path,
      Paint()
        ..color = lineColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );

    // Labels: max lux (top-left), threshold value, route length.
    final tp = TextPainter(textDirection: TextDirection.ltr);
    void label(String text, Offset at) {
      tp.text = TextSpan(
          text: text, style: TextStyle(fontSize: 10, color: textColor));
      tp.layout();
      tp.paint(canvas, at);
    }

    label("${maxLux.toStringAsFixed(0)} lx", const Offset(0, topPad));
    label("${minLux.toStringAsFixed(0)} lx",
        Offset(0, py(minLux) - 6));
    label("${routeLengthM.toStringAsFixed(0)} m",
        Offset(leftPad + plotW - 28, topPad + plotH + 4));
    label("0", Offset(leftPad - 4, topPad + plotH + 4));
  }

  @override
  bool shouldRepaint(_RoutePainter old) =>
      old.lux != lux || old.minLux != minLux || old.spacingM != spacingM;
}
