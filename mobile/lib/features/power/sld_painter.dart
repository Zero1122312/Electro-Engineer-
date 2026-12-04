import "package:material_ui/material_ui.dart";

import "../../core/calc/power_design.dart";

/// SLD renderer (Phase 5): draws the structured single-line diagram
/// with a CustomPainter using the same deterministic layout numbers as
/// the Python SVG renderer (calculation_engine/power.py). Feeders that
/// failed Phase 4 checks are drawn in red.
class SldPainter extends CustomPainter {
  final SldOutcome sld;
  final Color lineColor;
  final Color failColor;
  final Color fillColor;
  final Color sourceFill;
  const SldPainter({
    required this.sld,
    required this.lineColor,
    required this.failColor,
    required this.fillColor,
    required this.sourceFill,
  });

  void _text(Canvas canvas, String text, Offset center, double size,
      Color color,
      {bool bold = false, TextAlign align = TextAlign.center}) {
    if (text.isEmpty) return;
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: size,
          color: color,
          fontWeight: bold ? FontWeight.bold : FontWeight.normal,
        ),
      ),
      textDirection: TextDirection.ltr,
      textAlign: align,
      maxLines: 1,
    )..layout(maxWidth: 220);
    final dx = switch (align) {
      TextAlign.center => center.dx - tp.width / 2,
      TextAlign.left => center.dx,
      _ => center.dx - tp.width,
    };
    tp.paint(canvas, Offset(dx, center.dy - tp.height / 2));
  }

  void _breaker(Canvas canvas, Offset center, Color color, double w) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final rect = Rect.fromCenter(center: center, width: 30, height: sldBreakerH);
    canvas.drawRect(rect, Paint()..color = fillColor);
    canvas.drawRect(rect, paint);
    // DIN-device details: terminals, toggle and contact diagonal.
    canvas.drawLine(Offset(center.dx - 6, rect.top), Offset(center.dx - 6, rect.top + 6), paint);
    canvas.drawLine(Offset(center.dx + 6, rect.top), Offset(center.dx + 6, rect.top + 6), paint);
    canvas.drawLine(Offset(center.dx - 6, rect.bottom), Offset(center.dx - 6, rect.bottom - 6), paint);
    canvas.drawLine(Offset(center.dx + 6, rect.bottom), Offset(center.dx + 6, rect.bottom - 6), paint);
    final toggle = Rect.fromCenter(center: center, width: 9, height: 14);
    canvas.drawRect(toggle, Paint()..color = fillColor);
    canvas.drawRect(toggle, paint);
    canvas.drawLine(rect.bottomLeft + const Offset(3, -3), rect.topRight + const Offset(-3, 3), paint);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / sld.widthPx;
    canvas.scale(scale, scale);
    final line = Paint()
      ..color = lineColor
      ..strokeWidth = 2;
    final cx = sld.centerX;

    _text(canvas, "${sld.panelName} — Single-Line Diagram",
        Offset(cx, 10), 15, lineColor,
        bold: true);
    // Source box.
    final srcRect = Rect.fromLTWH(cx - 110, sldSourceY, 220, sldSourceH);
    canvas.drawRect(srcRect, Paint()..color = sourceFill);
    canvas.drawRect(
        srcRect,
        Paint()
          ..color = lineColor
          ..style = PaintingStyle.stroke);
    _text(canvas, sld.sourceLabel, Offset(cx, sldSourceY + 22), 13,
        lineColor,
        bold: true);
    _text(canvas, sld.sourceDetail, Offset(cx, sldSourceY + 40), 11,
        lineColor);
    // Source -> busbar spine with incomer.
    canvas.drawLine(Offset(cx, sldSourceY + sldSourceH),
        Offset(cx, sldBusbarY), line);
    _breaker(canvas, Offset(cx, sldIncomerCy), lineColor, 30);
    final incLabel = sld.incomingInA != null
        ? "${sld.incomingCurve}${sld.incomingInA!.toStringAsFixed(0)} A (main)"
        : "Incomer";
    _text(canvas, incLabel, Offset(cx + 24, sldIncomerCy), 12, lineColor,
        align: TextAlign.left);
    // Busbar.
    canvas.drawLine(Offset(sldMargin, sldBusbarY),
        Offset(sld.widthPx - sldMargin, sldBusbarY),
        Paint()
          ..color = lineColor
          ..strokeWidth = 4);
    final busLabel = StringBuffer(
        sld.busbarA != null ? "Busbar ${sld.busbarA!.toStringAsFixed(0)} A" : "Busbar");
    busLabel.write(" · ${sld.voltageV.toStringAsFixed(0)} V · ${sld.earthing}");
    if (sld.ikKa != null) busLabel.write(" · Ik ${sld.ikKa!.toStringAsFixed(1)} kA");
    _text(canvas, busLabel.toString(), Offset(sldMargin, sldBusbarY - 14), 12,
        lineColor,
        align: TextAlign.left);
    // Feeders.
    for (final f in sld.feeders) {
      final color = f.ok == false ? failColor : lineColor;
      final p = Paint()
        ..color = color
        ..strokeWidth = 2;
      canvas.drawLine(Offset(f.x, sldBusbarY), Offset(f.x, sldLoadY), p);
      _breaker(canvas, Offset(f.x, sldBreakerY + sldBreakerH / 2), color, 30);
      final loadRect = Rect.fromLTWH(f.x - 55, sldLoadY, 110, sldLoadH);
      canvas.drawRect(loadRect, Paint()..color = fillColor);
      canvas.drawRect(
          loadRect,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke);
      _text(canvas, f.name, Offset(f.x, sldLoadY + sldLoadH / 2), 12, color,
          bold: true);
      _text(canvas, "${f.phaseLabel} · ${f.breakerLabel}",
          Offset(f.x, sldLoadY + sldLoadH + 14), 11, color);
      _text(canvas, f.cableLabel, Offset(f.x, sldLoadY + sldLoadH + 32), 11,
          color);
      final loadLine = [f.loadLabel, f.rcdLabel]
          .where((t) => t.isNotEmpty)
          .join(" · ");
      _text(canvas, loadLine, Offset(f.x, sldLoadY + sldLoadH + 50), 11,
          color);
    }
    // Title block.
    final tbY = sldHeight - 64;
    final tbRect =
        Rect.fromLTWH(sldMargin, tbY, sld.widthPx - 2 * sldMargin, 48);
    canvas.drawRect(tbRect, Paint()..color = fillColor);
    canvas.drawRect(
        tbRect,
        Paint()
          ..color = lineColor
          ..style = PaintingStyle.stroke);
    _text(
        canvas,
        "${sld.panelName} · ${sld.voltageV.toStringAsFixed(0)} V · ${sld.phases}φ · ${sld.earthing} · ${sld.feeders.length} feeders",
        Offset(sldMargin + 10, tbY + 16),
        12,
        lineColor,
        align: TextAlign.left);
    _text(canvas, "Electro Engineer — preliminary SLD, verify before construction",
        Offset(sldMargin + 10, tbY + 34), 11, lineColor,
        align: TextAlign.left);
  }

  @override
  bool shouldRepaint(SldPainter oldDelegate) =>
      oldDelegate.sld != sld || oldDelegate.lineColor != lineColor;
}

/// Scrollable/zoomable SLD view sized to the diagram's aspect ratio.
class SldView extends StatelessWidget {
  final SldOutcome sld;
  const SldView({super.key, required this.sld});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: InteractiveViewer(
          minScale: 0.4,
          maxScale: 4,
          child: AspectRatio(
            aspectRatio: sld.widthPx / sldHeight,
            child: CustomPaint(
              painter: SldPainter(
                sld: sld,
                lineColor: theme.colorScheme.onSurface,
                failColor: theme.colorScheme.error,
                fillColor: theme.colorScheme.surfaceContainerHighest,
                sourceFill: theme.colorScheme.primaryContainer,
              ),
              size: Size(sld.widthPx, sldHeight),
            ),
          ),
        ),
      ),
    );
  }
}
