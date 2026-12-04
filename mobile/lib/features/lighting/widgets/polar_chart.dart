import "dart:math";

import "package:flutter/material.dart";

import "../../../core/lighting/luminaire_models.dart";
import "../../../core/visuals/visual_style.dart";

/// Full polar intensity curve from manufacturer photometry (Phase 13):
/// C0 plane (phi = 0) over gamma 0..180 deg, so upward flux is visible
/// above the origin. Falls back to the luminaire table for seed
/// luminaires through [Luminaire.intensityCdPhi].
class PhotometryPolarChart extends StatelessWidget {
  final Luminaire luminaire;
  final double height;
  final String? semanticsLabel;

  const PhotometryPolarChart({
    super.key,
    required this.luminaire,
    this.height = 230,
    this.semanticsLabel,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: semanticsLabel,
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          height: height,
          child: CustomPaint(
            painter: _PhotometryPolarPainter(
              luminaire: luminaire,
              palette: VisualPalette.of(context),
            ),
            size: Size.infinite,
          ),
        ),
      ),
    );
  }
}

class _PhotometryPolarPainter extends CustomPainter {
  final Luminaire luminaire;
  final VisualPalette palette;
  final VisualTextPainter _text = VisualTextPainter();

  _PhotometryPolarPainter({required this.luminaire, required this.palette});

  @override
  void paint(Canvas canvas, Size size) {
    final origin = Offset(size.width / 2, size.height / 2 - 8);
    final radius = min(size.width / 2 - 22, size.height / 2 - 22);
    if (radius <= 20) return;
    final grid = Paint()
      ..color = palette.outline.withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final axis = Paint()
      ..color = palette.outline
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;

    for (final f in [0.25, 0.5, 0.75, 1.0]) {
      canvas.drawCircle(origin, radius * f, grid);
    }
    for (final deg in [0, 30, 60, 90, 120, 150, 180]) {
      final a = deg * pi / 180;
      final right = origin + Offset(sin(a) * radius, cos(a) * radius);
      final left = origin + Offset(-sin(a) * radius, cos(a) * radius);
      canvas.drawLine(origin, right, grid);
      if (deg != 0 && deg != 180) canvas.drawLine(origin, left, grid);
      _text.draw(
        canvas,
        "$deg°",
        right + const Offset(4, 2),
        color: palette.mutedText,
        fontSize: 9,
        maxWidth: 40,
      );
    }
    canvas.drawLine(
        origin + Offset(0, -radius), origin + Offset(0, radius), axis);
    canvas.drawLine(
        origin + Offset(-radius, 0), origin + Offset(radius, 0), axis);

    var maxI = 0.0;
    final values = <double>[];
    for (var deg = 0; deg <= 180; deg += 5) {
      final v = luminaire.intensityCdPhi(deg.toDouble(), 0);
      values.add(v);
      maxI = max(maxI, v);
    }
    if (maxI <= 0) return;
    Offset point(int deg, double sign) {
      final a = deg * pi / 180;
      final r = values[deg ~/ 5] / maxI * radius;
      return origin + Offset(sign * sin(a) * r, cos(a) * r);
    }

    final path = Path();
    for (var deg = 180; deg >= 0; deg -= 5) {
      final p = point(deg, -1);
      if (deg == 180) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    for (var deg = 5; deg <= 180; deg += 5) {
      final p = point(deg, 1);
      path.lineTo(p.dx, p.dy);
    }
    path.close();
    canvas.drawPath(
        path, Paint()..color = palette.primary.withValues(alpha: 0.16));
    canvas.drawPath(
      path,
      Paint()
        ..color = palette.primary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2,
    );

    _text.draw(
      canvas,
      "I(γ) C0 max ${maxI.toStringAsFixed(0)} cd",
      Offset(size.width / 2, size.height - 10),
      color: palette.mutedText,
      fontSize: 10,
      align: TextAlign.center,
      maxWidth: size.width - 16,
    );
    _text.draw(
      canvas,
      "0°",
      origin + Offset(0, radius + 10),
      color: palette.mutedText,
      fontSize: 9,
      align: TextAlign.center,
      maxWidth: 40,
    );
    _text.draw(
      canvas,
      "180°",
      origin + Offset(0, -radius - 10),
      color: palette.mutedText,
      fontSize: 9,
      align: TextAlign.center,
      maxWidth: 40,
    );
  }

  @override
  bool shouldRepaint(_PhotometryPolarPainter old) =>
      old.luminaire != luminaire || old.palette != palette;
}

/// I(theta) line points (C0 plane) for the shared line chart.
List<Offset> photometryIntensityPoints(Luminaire luminaire) => [
      for (var deg = 0; deg <= 180; deg += 5)
        Offset(deg.toDouble(), luminaire.intensityCdPhi(deg.toDouble(), 0))
    ];
