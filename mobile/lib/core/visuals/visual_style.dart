import "dart:math";

import "package:flutter/material.dart";

/// Shared visual language for Electro Engineer drawings.
///
/// The app is engineering-first: diagrams keep physical orientation in
/// LTR (left = source / start of run, right = load / end of run) even
/// when the surrounding UI is Arabic RTL. Text labels inside painters
/// are kept to symbols and numbers; localized captions and legends are
/// rendered as normal Flutter text around the canvas.
class VisualPalette {
  final Color primary;
  final Color secondary;
  final Color tertiary;
  final Color surface;
  final Color surfaceMuted;
  final Color outline;
  final Color text;
  final Color mutedText;
  final Color error;
  final Color success;
  final Color warning;
  final Brightness brightness;

  const VisualPalette({
    required this.primary,
    required this.secondary,
    required this.tertiary,
    required this.surface,
    required this.surfaceMuted,
    required this.outline,
    required this.text,
    required this.mutedText,
    required this.error,
    required this.success,
    required this.warning,
    required this.brightness,
  });

  factory VisualPalette.of(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    return VisualPalette(
      primary: scheme.primary,
      secondary: scheme.secondary,
      tertiary: scheme.tertiary,
      surface: scheme.surface,
      surfaceMuted: scheme.surfaceContainerHighest,
      outline: scheme.outline,
      text: scheme.onSurface,
      mutedText: scheme.onSurfaceVariant,
      error: scheme.error,
      success: dark ? const Color(0xFF66BB6A) : const Color(0xFF2E7D32),
      warning: dark ? const Color(0xFFFFCA28) : const Color(0xFFF9A825),
      brightness: scheme.brightness,
    );
  }

  Color phase(String phase) => phaseColor(phase, brightness: brightness);

  Color get copper => brightness == Brightness.dark
      ? const Color(0xFFFFB74D)
      : const Color(0xFFB87333);

  Color get aluminium => brightness == Brightness.dark
      ? const Color(0xFFB0BEC5)
      : const Color(0xFF78909C);

  Color get insulation => brightness == Brightness.dark
      ? const Color(0xFF37474F)
      : const Color(0xFF455A64);

  Color get lightGlow => brightness == Brightness.dark
      ? const Color(0xFFFFF59D)
      : const Color(0xFFFFD54F);
}

/// Fixed phase colours used consistently in panel fronts, SLDs, cable
/// sections and phase-balance charts.
Color phaseColor(String phase, {Brightness brightness = Brightness.light}) {
  final dark = brightness == Brightness.dark;
  return switch (phase.toUpperCase()) {
    "L1" => dark ? const Color(0xFFEF5350) : const Color(0xFFD32F2F),
    "L2" => dark ? const Color(0xFFFFCA28) : const Color(0xFFF9A825),
    "L3" => dark ? const Color(0xFF42A5F5) : const Color(0xFF1565C0),
    "N" => dark ? const Color(0xFF90A4AE) : const Color(0xFF607D8B),
    "PE" || "E" => dark ? const Color(0xFF66BB6A) : const Color(0xFF2E7D32),
    _ => dark ? const Color(0xFFB0BEC5) : const Color(0xFF78909C),
  };
}

class VisualLegendItem {
  final String label;
  final Color color;
  const VisualLegendItem(this.label, this.color);
}

/// Framed diagram container with title, optional caption and legend.
///
/// The frame owns accessibility semantics for the drawing as a whole;
/// individual painters stay visual-only and avoid duplicating the full
/// result table for screen readers.
class VisualFrame extends StatelessWidget {
  final String title;
  final Widget child;
  final String? caption;
  final List<VisualLegendItem> legend;
  final String? semanticsLabel;
  final EdgeInsetsGeometry padding;

  const VisualFrame({
    super.key,
    required this.title,
    required this.child,
    this.caption,
    this.legend = const [],
    this.semanticsLabel,
    this.padding = const EdgeInsets.all(12),
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = VisualPalette.of(context);
    final content = DecoratedBox(
      decoration: BoxDecoration(
        color: palette.surfaceMuted.withValues(alpha: 0.42),
        border: Border.all(color: palette.outline.withValues(alpha: 0.55)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 4,
                  height: 18,
                  decoration: BoxDecoration(
                    color: palette.primary,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            RepaintBoundary(child: child),
            if (legend.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 10,
                runSpacing: 6,
                children: [
                  for (final item in legend)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: item.color,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text(item.label, style: theme.textTheme.bodySmall),
                      ],
                    ),
                ],
              ),
            ],
            if (caption != null && caption!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                caption!,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: palette.mutedText),
              ),
            ],
          ],
        ),
      ),
    );
    return Semantics(
      container: true,
      label: semanticsLabel ?? title,
      child: content,
    );
  }
}

/// Small reusable text painter for canvas labels.
///
/// Painters keep one instance and reuse it for every label in a paint
/// pass instead of allocating a [TextPainter] per label.
class VisualTextPainter {
  final TextPainter _painter = TextPainter(textDirection: TextDirection.ltr);

  Size draw(
    Canvas canvas,
    String text,
    Offset anchor, {
    required Color color,
    double fontSize = 10,
    FontWeight fontWeight = FontWeight.normal,
    TextAlign align = TextAlign.left,
    double maxWidth = 220,
    int maxLines = 1,
  }) {
    if (text.isEmpty) return Size.zero;
    _painter
      ..text = TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          fontWeight: fontWeight,
          height: 1.05,
          fontFamily: "Roboto",
          fontFamilyFallback: const ["NotoSansArabic", "sans-serif"],
        ),
      )
      ..textAlign = align
      ..maxLines = maxLines
      ..ellipsis = maxLines == 1 ? "…" : null;
    _painter.layout(maxWidth: maxWidth);
    final dx = switch (align) {
      TextAlign.center => anchor.dx - _painter.width / 2,
      TextAlign.right || TextAlign.end => anchor.dx - _painter.width,
      _ => anchor.dx,
    };
    final dy = anchor.dy - _painter.height / 2;
    _painter.paint(canvas, Offset(dx, dy));
    return Size(_painter.width, _painter.height);
  }
}

class BarDatum {
  final String label;
  final double value;
  final String display;
  final Color color;
  final bool emphasized;

  const BarDatum({
    required this.label,
    required this.value,
    required this.display,
    required this.color,
    this.emphasized = false,
  });
}

/// Horizontal comparison bars used for Ib/In/Iz, phase balance, source
/// loading, storage/PoE budgets and test margins.
class HorizontalBarChart extends StatelessWidget {
  final List<BarDatum> bars;
  final double? maxValue;
  final double? markerValue;
  final String? markerLabel;
  final double barHeight;
  final double labelWidth;
  final String? semanticsLabel;

  const HorizontalBarChart({
    super.key,
    required this.bars,
    this.maxValue,
    this.markerValue,
    this.markerLabel,
    this.barHeight = 17,
    this.labelWidth = 74,
    this.semanticsLabel,
  });

  @override
  Widget build(BuildContext context) {
    if (bars.isEmpty) return const SizedBox.shrink();
    final palette = VisualPalette.of(context);
    final computedMax =
        maxValue ?? bars.map((b) => b.value.abs()).fold<double>(0, max);
    final marker = markerValue?.abs() ?? 0;
    final scaleMax = max(computedMax, marker);
    final height = bars.length * (barHeight + 9) + 18;
    return Semantics(
      label: semanticsLabel,
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          height: height,
          child: CustomPaint(
            painter: _HorizontalBarPainter(
              bars: bars,
              scaleMax: scaleMax <= 0 ? 1 : scaleMax,
              markerValue: markerValue,
              markerLabel: markerLabel,
              barHeight: barHeight,
              labelWidth: labelWidth,
              palette: palette,
            ),
            size: Size.infinite,
          ),
        ),
      ),
    );
  }
}

class _HorizontalBarPainter extends CustomPainter {
  final List<BarDatum> bars;
  final double scaleMax;
  final double? markerValue;
  final String? markerLabel;
  final double barHeight;
  final double labelWidth;
  final VisualPalette palette;
  final VisualTextPainter _text = VisualTextPainter();

  _HorizontalBarPainter({
    required this.bars,
    required this.scaleMax,
    required this.markerValue,
    required this.markerLabel,
    required this.barHeight,
    required this.labelWidth,
    required this.palette,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const valueWidth = 76.0;
    final plotLeft = min(labelWidth, size.width * 0.34);
    final plotRight = max(plotLeft + 24, size.width - valueWidth);
    final plotW = plotRight - plotLeft;
    final track = Paint()..color = palette.surfaceMuted;
    final grid = Paint()
      ..color = palette.outline.withValues(alpha: 0.28)
      ..strokeWidth = 1;

    for (var i = 0; i <= 4; i++) {
      final x = plotLeft + plotW * i / 4;
      canvas.drawLine(Offset(x, 4), Offset(x, size.height - 12), grid);
    }

    for (var i = 0; i < bars.length; i++) {
      final bar = bars[i];
      final y = 6 + i * (barHeight + 9);
      final centerY = y + barHeight / 2;
      _text.draw(
        canvas,
        bar.label,
        Offset(plotLeft - 6, centerY),
        color: palette.text,
        fontSize: 10.5,
        fontWeight: bar.emphasized ? FontWeight.w700 : FontWeight.w600,
        align: TextAlign.right,
        maxWidth: plotLeft - 8,
      );
      final trackRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(plotLeft, y, plotW, barHeight),
        const Radius.circular(4),
      );
      canvas.drawRRect(trackRect, track);
      final fraction = (bar.value.abs() / scaleMax).clamp(0.0, 1.0).toDouble();
      if (fraction > 0) {
        final fillRect = RRect.fromRectAndRadius(
          Rect.fromLTWH(plotLeft, y, max(3, plotW * fraction), barHeight),
          const Radius.circular(4),
        );
        canvas.drawRRect(fillRect, Paint()..color = bar.color);
      }
      _text.draw(
        canvas,
        bar.display,
        Offset(plotRight + 6, centerY),
        color: palette.text,
        fontSize: 10.5,
        fontWeight: bar.emphasized ? FontWeight.w700 : FontWeight.normal,
        maxWidth: valueWidth - 4,
      );
    }

    if (markerValue != null) {
      final x =
          plotLeft + plotW * (markerValue!.abs() / scaleMax).clamp(0.0, 1.0);
      final markerPaint = Paint()
        ..color = palette.warning
        ..strokeWidth = 2;
      canvas.drawLine(Offset(x, 2), Offset(x, size.height - 10), markerPaint);
      if (markerLabel != null && markerLabel!.isNotEmpty) {
        _text.draw(
          canvas,
          markerLabel!,
          Offset(x, size.height - 5),
          color: palette.mutedText,
          fontSize: 9,
          align: TextAlign.center,
          maxWidth: 120,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_HorizontalBarPainter old) =>
      old.bars != bars ||
      old.scaleMax != scaleMax ||
      old.markerValue != markerValue ||
      old.palette != palette;
}

class LineSeries {
  final List<Offset> points; // data coordinates: x horizontal, y vertical
  final Color color;
  final String label;
  final bool fill;
  final double strokeWidth;

  const LineSeries({
    required this.points,
    required this.color,
    this.label = "",
    this.fill = false,
    this.strokeWidth = 2,
  });
}

/// Compact line chart for voltage profiles, fault decay, battery
/// discharge and similar engineering curves.
class EngineeringLineChart extends StatelessWidget {
  final List<LineSeries> series;
  final String xLabel;
  final String yLabel;
  final double? thresholdY;
  final String? thresholdLabel;
  final double? minX;
  final double? maxX;
  final double? minY;
  final double? maxY;
  final List<double> markerXs;
  final double height;
  final String? semanticsLabel;

  const EngineeringLineChart({
    super.key,
    required this.series,
    this.xLabel = "",
    this.yLabel = "",
    this.thresholdY,
    this.thresholdLabel,
    this.minX,
    this.maxX,
    this.minY,
    this.maxY,
    this.markerXs = const [],
    this.height = 170,
    this.semanticsLabel,
  });

  @override
  Widget build(BuildContext context) {
    final usable = series.where((s) => s.points.isNotEmpty).toList();
    if (usable.isEmpty) return const SizedBox.shrink();
    var loX = minX ?? double.infinity;
    var hiX = maxX ?? double.negativeInfinity;
    var loY = minY ?? double.infinity;
    var hiY = maxY ?? double.negativeInfinity;
    for (final s in usable) {
      for (final p in s.points) {
        if (minX == null) loX = min(loX, p.dx);
        if (maxX == null) hiX = max(hiX, p.dx);
        if (minY == null) loY = min(loY, p.dy);
        if (maxY == null) hiY = max(hiY, p.dy);
      }
    }
    if (thresholdY != null) {
      loY = min(loY, thresholdY!);
      hiY = max(hiY, thresholdY!);
    }
    if (!loX.isFinite || !hiX.isFinite || hiX <= loX) {
      loX = 0;
      hiX = 1;
    }
    if (!loY.isFinite || !hiY.isFinite || hiY <= loY) {
      loY = min(0, loY.isFinite ? loY : 0);
      hiY = loY + 1;
    }
    final padY = (hiY - loY) * 0.08;
    if (minY == null) loY -= padY;
    if (maxY == null) hiY += padY;
    return Semantics(
      label: semanticsLabel,
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          height: height,
          child: CustomPaint(
            painter: _LineChartPainter(
              series: usable,
              xLabel: xLabel,
              yLabel: yLabel,
              thresholdY: thresholdY,
              thresholdLabel: thresholdLabel,
              minX: loX,
              maxX: hiX,
              minY: loY,
              maxY: hiY,
              markerXs: markerXs,
              palette: VisualPalette.of(context),
            ),
            size: Size.infinite,
          ),
        ),
      ),
    );
  }
}

class _LineChartPainter extends CustomPainter {
  final List<LineSeries> series;
  final String xLabel;
  final String yLabel;
  final double? thresholdY;
  final String? thresholdLabel;
  final double minX;
  final double maxX;
  final double minY;
  final double maxY;
  final List<double> markerXs;
  final VisualPalette palette;
  final VisualTextPainter _text = VisualTextPainter();

  _LineChartPainter({
    required this.series,
    required this.xLabel,
    required this.yLabel,
    required this.thresholdY,
    required this.thresholdLabel,
    required this.minX,
    required this.maxX,
    required this.minY,
    required this.maxY,
    required this.markerXs,
    required this.palette,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const left = 44.0;
    const right = 12.0;
    const top = 12.0;
    const bottom = 28.0;
    final plotW = size.width - left - right;
    final plotH = size.height - top - bottom;
    if (plotW <= 0 || plotH <= 0) return;
    double px(double x) => left + (x - minX) / (maxX - minX) * plotW;
    double py(double y) => top + plotH - (y - minY) / (maxY - minY) * plotH;

    final grid = Paint()
      ..color = palette.outline.withValues(alpha: 0.25)
      ..strokeWidth = 1;
    final axis = Paint()
      ..color = palette.outline
      ..strokeWidth = 1.2;
    for (var i = 0; i <= 4; i++) {
      final y = top + plotH * i / 4;
      canvas.drawLine(Offset(left, y), Offset(left + plotW, y), grid);
      final x = left + plotW * i / 4;
      canvas.drawLine(Offset(x, top), Offset(x, top + plotH), grid);
    }
    canvas.drawLine(Offset(left, top), Offset(left, top + plotH), axis);
    canvas.drawLine(
        Offset(left, top + plotH), Offset(left + plotW, top + plotH), axis);

    if (thresholdY != null) {
      final y = py(thresholdY!);
      final dash = Paint()
        ..color = palette.error
        ..strokeWidth = 1.4;
      var x = left;
      while (x < left + plotW) {
        canvas.drawLine(
            Offset(x, y), Offset(min(x + 7, left + plotW), y), dash);
        x += 11;
      }
      if (thresholdLabel != null && thresholdLabel!.isNotEmpty) {
        _text.draw(
          canvas,
          thresholdLabel!,
          Offset(left + plotW - 4, y - 8),
          color: palette.error,
          fontSize: 9.5,
          align: TextAlign.right,
          maxWidth: 150,
        );
      }
    }

    for (final x in markerXs) {
      if (x < minX || x > maxX) continue;
      canvas.drawCircle(
        Offset(px(x), top + 5),
        3,
        Paint()..color = palette.primary,
      );
    }

    for (final s in series) {
      final path = Path();
      for (var i = 0; i < s.points.length; i++) {
        final p = Offset(px(s.points[i].dx), py(s.points[i].dy));
        if (i == 0) {
          path.moveTo(p.dx, p.dy);
        } else {
          path.lineTo(p.dx, p.dy);
        }
      }
      if (s.fill && s.points.length > 1) {
        final fill = Path.from(path)
          ..lineTo(px(s.points.last.dx), top + plotH)
          ..lineTo(px(s.points.first.dx), top + plotH)
          ..close();
        canvas.drawPath(fill, Paint()..color = s.color.withValues(alpha: 0.14));
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = s.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = s.strokeWidth
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round,
      );
      for (final point in s.points) {
        canvas.drawCircle(
          Offset(px(point.dx), py(point.dy)),
          2.2,
          Paint()..color = s.color,
        );
      }
    }

    _text.draw(
      canvas,
      _fmt(maxY),
      const Offset(left - 5, top + 4),
      color: palette.mutedText,
      fontSize: 9.5,
      align: TextAlign.right,
      maxWidth: 38,
    );
    _text.draw(
      canvas,
      _fmt(minY),
      Offset(left - 5, top + plotH - 4),
      color: palette.mutedText,
      fontSize: 9.5,
      align: TextAlign.right,
      maxWidth: 38,
    );
    _text.draw(
      canvas,
      _fmt(minX),
      Offset(left, top + plotH + 12),
      color: palette.mutedText,
      fontSize: 9.5,
      align: TextAlign.center,
      maxWidth: 70,
    );
    _text.draw(
      canvas,
      _fmt(maxX),
      Offset(left + plotW, top + plotH + 12),
      color: palette.mutedText,
      fontSize: 9.5,
      align: TextAlign.center,
      maxWidth: 70,
    );
    if (yLabel.isNotEmpty) {
      _text.draw(
        canvas,
        yLabel,
        const Offset(4, top + 4),
        color: palette.mutedText,
        fontSize: 9.5,
        maxWidth: 80,
      );
    }
    if (xLabel.isNotEmpty) {
      _text.draw(
        canvas,
        xLabel,
        Offset(left + plotW / 2, size.height - 6),
        color: palette.mutedText,
        fontSize: 9.5,
        align: TextAlign.center,
        maxWidth: 180,
      );
    }
  }

  String _fmt(double v) {
    if (v.abs() >= 1000) return v.toStringAsFixed(0);
    if (v.abs() >= 100) return v.toStringAsFixed(1);
    if (v.abs() >= 10) return v.toStringAsFixed(2);
    return v.toStringAsFixed(3);
  }

  @override
  bool shouldRepaint(_LineChartPainter old) =>
      old.series != series ||
      old.minX != minX ||
      old.maxX != maxX ||
      old.minY != minY ||
      old.maxY != maxY ||
      old.thresholdY != thresholdY ||
      old.palette != palette;
}

/// Compact load/usage bar with a percentage label.
class VisualLoadBar extends StatelessWidget {
  final String label;
  final double fraction;
  final String display;
  final Color? color;

  const VisualLoadBar({
    super.key,
    required this.label,
    required this.fraction,
    required this.display,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final palette = VisualPalette.of(context);
    final f = fraction.isFinite ? fraction.clamp(0.0, 1.25).toDouble() : 0.0;
    final barColor = color ??
        (f > 1
            ? palette.error
            : f > 0.9
                ? palette.warning
                : palette.primary);
    return Row(
      children: [
        SizedBox(
          width: 86,
          child: Text(label, style: Theme.of(context).textTheme.bodySmall),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: LinearProgressIndicator(
              value: f.clamp(0.0, 1.0).toDouble(),
              minHeight: 10,
              color: barColor,
              backgroundColor: palette.surfaceMuted,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(display, textDirection: TextDirection.ltr),
      ],
    );
  }
}
