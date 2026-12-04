import "dart:math";

import "package:flutter/material.dart";

import "../lighting/luminaire_models.dart";
import "visual_style.dart";

Paint _stroke(Color color, double width) => Paint()
  ..color = color
  ..style = PaintingStyle.stroke
  ..strokeWidth = width
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;

Paint _fill(Color color) => Paint()
  ..color = color
  ..style = PaintingStyle.fill;

Color _cctColor(double cctK, VisualPalette palette) {
  if (cctK <= 0) return palette.lightGlow;
  if (cctK < 3300) return const Color(0xFFFFB74D);
  if (cctK < 5000) return const Color(0xFFFFE082);
  return const Color(0xFFB3E5FC);
}

double _beamHalfAngle(String distribution, String type) {
  return switch (distribution) {
    "spot" => 0.20,
    "narrow" => 0.28,
    "highbay" => 0.42,
    "medium" => 0.48,
    "cosine" => 0.58,
    "wide" => 0.72,
    "batwing" => 0.82,
    _ => type == "spot" ? 0.22 : 0.55,
  };
}

/// Distinct side-elevation drawing for each luminaire family.
///
/// Used in the picker, selector field, detail hero and custom-luminaire
/// form preview. The beam width follows the photometric distribution;
/// the glow colour follows CCT.
class LuminaireIllustration extends StatelessWidget {
  final String luminaireType;
  final String mounting;
  final String distribution;
  final double cctK;
  final double size;
  final bool showBeam;
  final String? semanticsLabel;

  const LuminaireIllustration({
    super.key,
    required this.luminaireType,
    this.mounting = "surface",
    this.distribution = "cosine",
    this.cctK = 4000,
    this.size = 56,
    this.showBeam = true,
    this.semanticsLabel,
  });

  factory LuminaireIllustration.fromLuminaire(
    Luminaire luminaire, {
    Key? key,
    double size = 56,
    bool showBeam = true,
    String? semanticsLabel,
  }) {
    return LuminaireIllustration(
      key: key,
      luminaireType: luminaire.luminaireType,
      mounting: luminaire.mounting,
      distribution: luminaire.distribution,
      cctK: luminaire.cctK,
      size: size,
      showBeam: showBeam,
      semanticsLabel: semanticsLabel,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: semanticsLabel,
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _LuminairePainter(
            type: luminaireType,
            mounting: mounting,
            distribution: distribution,
            cctK: cctK,
            showBeam: showBeam,
            palette: VisualPalette.of(context),
          ),
        ),
      ),
    );
  }
}

class _LuminairePainter extends CustomPainter {
  final String type;
  final String mounting;
  final String distribution;
  final double cctK;
  final bool showBeam;
  final VisualPalette palette;
  final VisualTextPainter _text = VisualTextPainter();

  _LuminairePainter({
    required this.type,
    required this.mounting,
    required this.distribution,
    required this.cctK,
    required this.showBeam,
    required this.palette,
  });

  void _beam(Canvas canvas, Offset origin, double length, double halfAngle,
      {double direction = pi / 2}) {
    if (!showBeam) return;
    final glow = _cctColor(cctK, palette);
    final a1 = direction - halfAngle;
    final a2 = direction + halfAngle;
    final p1 = origin + Offset(cos(a1) * length, sin(a1) * length);
    final p2 = origin + Offset(cos(a2) * length, sin(a2) * length);
    final path = Path()
      ..moveTo(origin.dx, origin.dy)
      ..lineTo(p1.dx, p1.dy)
      ..quadraticBezierTo(
        origin.dx + cos(direction) * length * 1.04,
        origin.dy + sin(direction) * length * 1.04,
        p2.dx,
        p2.dy,
      )
      ..close();
    canvas.drawPath(path, _fill(glow.withValues(alpha: 0.22)));
    canvas.drawLine(origin, p1, _stroke(glow.withValues(alpha: 0.45), 1));
    canvas.drawLine(origin, p2, _stroke(glow.withValues(alpha: 0.45), 1));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final u = min(w, h) / 100;
    final ink = _stroke(palette.text, max(1.2, 2.2 * u));
    final thin = _stroke(palette.outline, max(0.8, 1.4 * u));
    final body = _fill(palette.surfaceMuted);
    final glow = _fill(_cctColor(cctK, palette));
    final half = _beamHalfAngle(distribution, type);
    final cx = w / 2;

    switch (type) {
      case "panel":
        canvas.drawLine(Offset(12 * u, 22 * u), Offset(88 * u, 22 * u), thin);
        final rect = RRect.fromRectAndRadius(
          Rect.fromLTWH(18 * u, 24 * u, 64 * u, 10 * u),
          Radius.circular(3 * u),
        );
        canvas.drawRRect(rect, body);
        canvas.drawRRect(rect, ink);
        for (var i = 1; i < 4; i++) {
          canvas.drawLine(Offset((18 + i * 16) * u, 26 * u),
              Offset((18 + i * 16) * u, 32 * u), thin);
        }
        _beam(canvas, Offset(cx, 36 * u), 48 * u, half);
        canvas.drawLine(Offset(28 * u, 88 * u), Offset(72 * u, 88 * u), thin);
      case "downlight":
        canvas.drawLine(Offset(10 * u, 24 * u), Offset(90 * u, 24 * u), thin);
        canvas.drawRect(Rect.fromLTWH(38 * u, 16 * u, 24 * u, 12 * u), body);
        canvas.drawRect(Rect.fromLTWH(38 * u, 16 * u, 24 * u, 12 * u), ink);
        canvas.drawCircle(Offset(cx, 30 * u), 13 * u, glow);
        canvas.drawCircle(Offset(cx, 30 * u), 13 * u, ink);
        canvas.drawCircle(Offset(cx, 30 * u), 5 * u, _fill(palette.surface));
        _beam(canvas, Offset(cx, 38 * u), 46 * u, half);
      case "batten":
        canvas.drawLine(Offset(10 * u, 22 * u), Offset(90 * u, 22 * u), thin);
        final rect = RRect.fromRectAndRadius(
          Rect.fromLTWH(12 * u, 28 * u, 76 * u, 10 * u),
          Radius.circular(5 * u),
        );
        canvas.drawRRect(rect, body);
        canvas.drawRRect(rect, ink);
        canvas.drawLine(Offset(18 * u, 33 * u), Offset(82 * u, 33 * u),
            _stroke(_cctColor(cctK, palette), max(1, 2 * u)));
        _beam(canvas, Offset(cx, 40 * u), 44 * u, max(half, 0.65));
      case "highbay":
        canvas.drawLine(Offset(cx, 6 * u), Offset(cx, 24 * u), ink);
        final dome = Path()
          ..moveTo(28 * u, 42 * u)
          ..quadraticBezierTo(cx, 18 * u, 72 * u, 42 * u)
          ..lineTo(64 * u, 42 * u)
          ..quadraticBezierTo(cx, 30 * u, 36 * u, 42 * u)
          ..close();
        canvas.drawPath(dome, body);
        canvas.drawPath(dome, ink);
        canvas.drawCircle(Offset(cx, 44 * u), 7 * u, glow);
        canvas.drawCircle(Offset(cx, 44 * u), 7 * u, ink);
        _beam(canvas, Offset(cx, 50 * u), 38 * u, half);
      case "street":
        canvas.drawLine(Offset(24 * u, 92 * u), Offset(24 * u, 28 * u), ink);
        canvas.drawLine(Offset(24 * u, 28 * u), Offset(58 * u, 20 * u), ink);
        final head = RRect.fromRectAndRadius(
          Rect.fromLTWH(54 * u, 16 * u, 30 * u, 10 * u),
          Radius.circular(4 * u),
        );
        canvas.drawRRect(head, body);
        canvas.drawRRect(head, ink);
        canvas.drawLine(Offset(60 * u, 26 * u), Offset(80 * u, 26 * u),
            _stroke(_cctColor(cctK, palette), max(1, 2 * u)));
        _beam(canvas, Offset(69 * u, 28 * u), 56 * u, max(half, 0.55));
        canvas.drawLine(Offset(8 * u, 92 * u), Offset(94 * u, 92 * u), thin);
        for (var i = 0; i < 4; i++) {
          canvas.drawLine(Offset((34 + i * 14) * u, 92 * u),
              Offset((42 + i * 14) * u, 92 * u), ink);
        }
      case "flood":
        canvas.drawLine(Offset(20 * u, 82 * u), Offset(34 * u, 58 * u), ink);
        canvas.drawLine(Offset(80 * u, 82 * u), Offset(66 * u, 58 * u), ink);
        canvas.drawLine(Offset(34 * u, 58 * u), Offset(66 * u, 58 * u), ink);
        canvas.save();
        canvas.translate(cx, 42 * u);
        canvas.rotate(-0.18);
        final rect = RRect.fromRectAndRadius(
          Rect.fromLTWH(-26 * u, -14 * u, 52 * u, 28 * u),
          Radius.circular(5 * u),
        );
        canvas.drawRRect(rect, body);
        canvas.drawRRect(rect, ink);
        canvas.drawRect(Rect.fromLTWH(-19 * u, -8 * u, 38 * u, 16 * u), glow);
        for (var i = -1; i <= 1; i++) {
          canvas.drawLine(
              Offset(i * 11 * u, -8 * u), Offset(i * 11 * u, 8 * u), thin);
        }
        canvas.restore();
        _beam(canvas, Offset(cx, 58 * u), 34 * u, max(half, 0.65));
      case "bulkhead":
        canvas.drawLine(Offset(18 * u, 8 * u), Offset(18 * u, 92 * u), thin);
        final oval = Rect.fromLTWH(24 * u, 28 * u, 42 * u, 44 * u);
        canvas.drawOval(oval, glow);
        canvas.drawOval(oval, ink);
        canvas.drawOval(oval.deflate(8 * u), thin);
        _beam(canvas, Offset(66 * u, 50 * u), 28 * u, 0.55, direction: 0);
      case "emergency":
        final rect = RRect.fromRectAndRadius(
          Rect.fromLTWH(18 * u, 24 * u, 64 * u, 34 * u),
          Radius.circular(4 * u),
        );
        canvas.drawRRect(rect, body);
        canvas.drawRRect(rect, ink);
        canvas.drawRect(Rect.fromLTWH(24 * u, 30 * u, 34 * u, 22 * u),
            _fill(palette.success));
        final arrow = Path()
          ..moveTo(32 * u, 41 * u)
          ..lineTo(48 * u, 41 * u)
          ..lineTo(43 * u, 35 * u)
          ..moveTo(48 * u, 41 * u)
          ..lineTo(43 * u, 47 * u);
        canvas.drawPath(arrow, _stroke(Colors.white, max(1.2, 2 * u)));
        canvas.drawCircle(Offset(70 * u, 35 * u), 4 * u, _fill(palette.error));
        canvas.drawCircle(Offset(70 * u, 48 * u), 4 * u, glow);
        _beam(canvas, Offset(cx, 60 * u), 26 * u, 0.6);
      case "spot":
        canvas.drawLine(Offset(18 * u, 20 * u), Offset(82 * u, 20 * u), ink);
        canvas.drawLine(Offset(cx, 20 * u), Offset(cx, 32 * u), ink);
        canvas.save();
        canvas.translate(cx, 44 * u);
        canvas.rotate(0.28);
        final rect = RRect.fromRectAndRadius(
          Rect.fromLTWH(-12 * u, -16 * u, 24 * u, 28 * u),
          Radius.circular(5 * u),
        );
        canvas.drawRRect(rect, body);
        canvas.drawRRect(rect, ink);
        canvas.drawOval(Rect.fromLTWH(-8 * u, 4 * u, 16 * u, 8 * u), glow);
        canvas.restore();
        _beam(canvas, Offset(56 * u, 58 * u), 34 * u, half,
            direction: pi / 2 + 0.28);
      default:
        canvas.drawLine(Offset(cx, 12 * u), Offset(cx, 28 * u), ink);
        canvas.drawCircle(Offset(cx, 46 * u), 17 * u, glow);
        canvas.drawCircle(Offset(cx, 46 * u), 17 * u, ink);
        canvas.drawLine(Offset(42 * u, 66 * u), Offset(58 * u, 66 * u), ink);
        canvas.drawLine(Offset(44 * u, 72 * u), Offset(56 * u, 72 * u), ink);
        _beam(canvas, Offset(cx, 62 * u), 24 * u, half);
    }

    if (mounting == "suspended" && type != "highbay") {
      canvas.drawLine(Offset(cx, 4 * u), Offset(cx, 20 * u), thin);
    }
    if (size.width >= 120) {
      _text.draw(
        canvas,
        type.toUpperCase(),
        Offset(w / 2, h - 7 * u),
        color: palette.mutedText,
        fontSize: max(8, 9 * u),
        align: TextAlign.center,
        maxWidth: w - 8,
      );
    }
  }

  @override
  bool shouldRepaint(_LuminairePainter old) =>
      old.type != type ||
      old.mounting != mounting ||
      old.distribution != distribution ||
      old.cctK != cctK ||
      old.showBeam != showBeam ||
      old.palette != palette;
}

/// Polar I(theta) chart for a luminaire (downward hemisphere).
class LuminairePolarChart extends StatelessWidget {
  final Luminaire luminaire;
  final double height;
  final String? semanticsLabel;

  const LuminairePolarChart({
    super.key,
    required this.luminaire,
    this.height = 220,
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
            painter: _PolarPainter(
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

class _PolarPainter extends CustomPainter {
  final Luminaire luminaire;
  final VisualPalette palette;
  final VisualTextPainter _text = VisualTextPainter();

  _PolarPainter({required this.luminaire, required this.palette});

  @override
  void paint(Canvas canvas, Size size) {
    final origin = Offset(size.width / 2, 18);
    final radius = min(size.width / 2 - 18, size.height - 42);
    if (radius <= 20) return;
    final grid = _stroke(palette.outline.withValues(alpha: 0.35), 1);
    final axis = _stroke(palette.outline, 1.2);

    for (final f in [0.25, 0.5, 0.75, 1.0]) {
      canvas.drawArc(
        Rect.fromCircle(center: origin, radius: radius * f),
        0,
        pi,
        false,
        grid,
      );
    }
    for (final deg in [0, 30, 60, 90]) {
      final a = deg * pi / 180;
      final right = origin + Offset(sin(a) * radius, cos(a) * radius);
      final left = origin + Offset(-sin(a) * radius, cos(a) * radius);
      canvas.drawLine(origin, right, grid);
      if (deg != 0) canvas.drawLine(origin, left, grid);
      _text.draw(
        canvas,
        "$deg°",
        right + const Offset(4, 2),
        color: palette.mutedText,
        fontSize: 9,
        maxWidth: 40,
      );
    }
    canvas.drawLine(origin, origin + Offset(0, radius), axis);
    canvas.drawLine(
        origin + Offset(-radius, 0), origin + Offset(radius, 0), axis);

    final maxI = luminaire.intensityTable.map((e) => e.$2).fold<double>(0, max);
    if (maxI <= 0) return;
    Offset point(double deg, double sign) {
      final a = deg * pi / 180;
      final r = luminaire.intensityCdPerKlm(deg) / maxI * radius;
      return origin + Offset(sign * sin(a) * r, cos(a) * r);
    }

    final path = Path();
    for (var deg = 90; deg >= 0; deg -= 5) {
      final p = point(deg.toDouble(), -1);
      if (deg == 90) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    for (var deg = 5; deg <= 90; deg += 5) {
      final p = point(deg.toDouble(), 1);
      path.lineTo(p.dx, p.dy);
    }
    path.close();
    canvas.drawPath(path, _fill(palette.primary.withValues(alpha: 0.16)));
    canvas.drawPath(path, _stroke(palette.primary, 2.2));

    _text.draw(
      canvas,
      "I(θ) max ${maxI.toStringAsFixed(0)} cd/klm",
      Offset(size.width / 2, size.height - 10),
      color: palette.mutedText,
      fontSize: 10,
      align: TextAlign.center,
      maxWidth: size.width - 16,
    );
    _text.draw(
      canvas,
      "0°",
      origin + const Offset(0, -8),
      color: palette.mutedText,
      fontSize: 9,
      align: TextAlign.center,
      maxWidth: 40,
    );
  }

  @override
  bool shouldRepaint(_PolarPainter old) =>
      old.luminaire != luminaire || old.palette != palette;
}

/// Top-view room plan with luminaire glyphs at calculated positions.
class RoomPlan extends StatelessWidget {
  final double lengthM;
  final double widthM;
  final List<(double, double)> positions;
  final double wallMarginM;
  final String luminaireType;
  final bool showDimensions;
  final String? semanticsLabel;

  const RoomPlan({
    super.key,
    required this.lengthM,
    required this.widthM,
    required this.positions,
    this.wallMarginM = 0,
    this.luminaireType = "panel",
    this.showDimensions = true,
    this.semanticsLabel,
  });

  @override
  Widget build(BuildContext context) {
    if (lengthM <= 0 || widthM <= 0) return const SizedBox.shrink();
    final aspect = (lengthM / widthM).clamp(0.45, 2.6).toDouble();
    return Semantics(
      label: semanticsLabel,
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: AspectRatio(
          aspectRatio: aspect,
          child: CustomPaint(
            painter: _RoomPlanPainter(
              lengthM: lengthM,
              widthM: widthM,
              positions: positions,
              wallMarginM: wallMarginM,
              luminaireType: luminaireType,
              showDimensions: showDimensions,
              palette: VisualPalette.of(context),
            ),
            size: Size.infinite,
          ),
        ),
      ),
    );
  }
}

class _RoomPlanPainter extends CustomPainter {
  final double lengthM;
  final double widthM;
  final List<(double, double)> positions;
  final double wallMarginM;
  final String luminaireType;
  final bool showDimensions;
  final VisualPalette palette;
  final VisualTextPainter _text = VisualTextPainter();

  _RoomPlanPainter({
    required this.lengthM,
    required this.widthM,
    required this.positions,
    required this.wallMarginM,
    required this.luminaireType,
    required this.showDimensions,
    required this.palette,
  });

  void _glyph(Canvas canvas, Offset c, double s) {
    final ink = _stroke(palette.text, 1.4);
    final fill = _fill(palette.lightGlow.withValues(alpha: 0.85));
    switch (luminaireType) {
      case "batten":
        final r = RRect.fromRectAndRadius(
          Rect.fromCenter(center: c, width: s * 2.4, height: s * 0.65),
          Radius.circular(s * 0.3),
        );
        canvas.drawRRect(r, fill);
        canvas.drawRRect(r, ink);
      case "downlight":
      case "highbay":
      case "spot":
        canvas.drawCircle(c, s * 0.72, fill);
        canvas.drawCircle(c, s * 0.72, ink);
        canvas.drawCircle(c, s * 0.25, _fill(palette.surface));
        if (luminaireType == "highbay") {
          canvas.drawCircle(c, s * 1.05, _stroke(palette.primary, 1));
        }
      case "emergency":
        final r = Rect.fromCenter(center: c, width: s * 1.7, height: s);
        canvas.drawRect(r, _fill(palette.success.withValues(alpha: 0.75)));
        canvas.drawRect(r, ink);
      case "street":
      case "flood":
        final r = RRect.fromRectAndRadius(
          Rect.fromCenter(center: c, width: s * 1.7, height: s * 0.9),
          Radius.circular(s * 0.25),
        );
        canvas.drawRRect(r, fill);
        canvas.drawRRect(r, ink);
        canvas.drawLine(
            c, c + Offset(s * 1.3, s * 0.7), _stroke(palette.primary, 1.2));
      default:
        final r = RRect.fromRectAndRadius(
          Rect.fromCenter(center: c, width: s * 1.8, height: s * 1.15),
          Radius.circular(s * 0.18),
        );
        canvas.drawRRect(r, fill);
        canvas.drawRRect(r, ink);
        canvas.drawLine(c + Offset(-s * 0.9, 0), c + Offset(s * 0.9, 0), ink);
        canvas.drawLine(c + Offset(0, -s * 0.57), c + Offset(0, s * 0.57), ink);
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    const pad = 24.0;
    final roomW = size.width - pad * 2;
    final roomH = size.height - pad * 2;
    if (roomW <= 0 || roomH <= 0) return;
    final scale = min(roomW / lengthM, roomH / widthM);
    final wPx = lengthM * scale;
    final hPx = widthM * scale;
    final ox = (size.width - wPx) / 2;
    final oy = (size.height - hPx) / 2;
    final room = Rect.fromLTWH(ox, oy, wPx, hPx);
    Offset toPx(double x, double y) =>
        Offset(ox + x * scale, oy + hPx - y * scale);

    canvas.drawRect(room, _fill(palette.surface.withValues(alpha: 0.65)));
    if (wallMarginM > 0) {
      final inset = Rect.fromLTRB(
        toPx(wallMarginM, widthM - wallMarginM).dx,
        toPx(wallMarginM, widthM - wallMarginM).dy,
        toPx(lengthM - wallMarginM, wallMarginM).dx,
        toPx(lengthM - wallMarginM, wallMarginM).dy,
      );
      final dash = _stroke(palette.outline.withValues(alpha: 0.55), 1);
      canvas.drawRect(inset, dash);
    }
    canvas.drawRect(room, _stroke(palette.text, 1.7));

    final glyphSize = (min(wPx, hPx) / 18).clamp(4.0, 13.0).toDouble();
    for (final p in positions) {
      _glyph(canvas, toPx(p.$1, p.$2), glyphSize);
    }

    if (showDimensions) {
      _text.draw(
        canvas,
        "${lengthM.toStringAsFixed(1)} m",
        Offset(ox + wPx / 2, oy + hPx + 13),
        color: palette.mutedText,
        fontSize: 10,
        align: TextAlign.center,
        maxWidth: 100,
      );
      canvas.save();
      canvas.translate(ox - 12, oy + hPx / 2);
      canvas.rotate(-pi / 2);
      _text.draw(
        canvas,
        "${widthM.toStringAsFixed(1)} m",
        Offset.zero,
        color: palette.mutedText,
        fontSize: 10,
        align: TextAlign.center,
        maxWidth: 100,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_RoomPlanPainter old) =>
      old.lengthM != lengthM ||
      old.widthM != widthM ||
      old.positions != positions ||
      old.wallMarginM != wallMarginM ||
      old.luminaireType != luminaireType ||
      old.palette != palette;
}

/// Consistent module illustration replacing plain Material icons on
/// dashboard and hub cards.
class ModuleIllustration extends StatelessWidget {
  final String kind;
  final double size;
  final bool active;
  final String? semanticsLabel;

  const ModuleIllustration({
    super.key,
    required this.kind,
    this.size = 46,
    this.active = true,
    this.semanticsLabel,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: semanticsLabel,
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _ModulePainter(
            kind: kind,
            active: active,
            palette: VisualPalette.of(context),
          ),
        ),
      ),
    );
  }
}

class _ModulePainter extends CustomPainter {
  final String kind;
  final bool active;
  final VisualPalette palette;

  _ModulePainter(
      {required this.kind, required this.active, required this.palette});

  @override
  void paint(Canvas canvas, Size size) {
    final u = min(size.width, size.height) / 100;
    final color = active ? palette.primary : palette.outline;
    final ink = _stroke(color, max(1.4, 3 * u));
    final thin = _stroke(color.withValues(alpha: 0.75), max(1, 2 * u));
    final fill = _fill(color.withValues(alpha: active ? 0.16 : 0.08));
    final glow =
        _fill(palette.lightGlow.withValues(alpha: active ? 0.9 : 0.35));
    final cx = size.width / 2;

    void box(double x, double y, double w, double h, {double r = 6}) {
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x * u, y * u, w * u, h * u),
        Radius.circular(r * u),
      );
      canvas.drawRRect(rect, fill);
      canvas.drawRRect(rect, ink);
    }

    void bolt(double x, double y, double s) {
      final path = Path()
        ..moveTo((x + 8 * s) * u, y * u)
        ..lineTo((x - 5 * s) * u, (y + 24 * s) * u)
        ..lineTo((x + 3 * s) * u, (y + 24 * s) * u)
        ..lineTo((x - 7 * s) * u, (y + 48 * s) * u)
        ..lineTo((x + 16 * s) * u, (y + 20 * s) * u)
        ..lineTo((x + 7 * s) * u, (y + 20 * s) * u)
        ..close();
      canvas.drawPath(path, _fill(palette.warning));
      canvas.drawPath(path, thin);
    }

    switch (kind) {
      case "codes":
        box(24, 16, 52, 68, r: 5);
        canvas.drawLine(Offset(36 * u, 16 * u), Offset(36 * u, 84 * u), ink);
        for (var i = 0; i < 4; i++) {
          canvas.drawLine(Offset(44 * u, (32 + i * 11) * u),
              Offset(68 * u, (32 + i * 11) * u), thin);
        }
      case "lighting":
      case "database":
      case "lumen":
        canvas.drawCircle(Offset(cx, 42 * u), 20 * u, glow);
        canvas.drawCircle(Offset(cx, 42 * u), 20 * u, ink);
        canvas.drawLine(Offset(40 * u, 66 * u), Offset(60 * u, 66 * u), ink);
        canvas.drawLine(Offset(43 * u, 74 * u), Offset(57 * u, 74 * u), ink);
        for (final a in [-0.8, -0.4, 0.4, 0.8]) {
          canvas.drawLine(
            Offset(cx + sin(a) * 28 * u, 42 * u - cos(a) * 28 * u),
            Offset(cx + sin(a) * 36 * u, 42 * u - cos(a) * 36 * u),
            thin,
          );
        }
      case "point":
      case "layout":
        box(16, 18, 68, 64, r: 4);
        for (var r = 0; r < 3; r++) {
          for (var c = 0; c < 3; c++) {
            canvas.drawCircle(
                Offset((30 + c * 20) * u, (32 + r * 18) * u), 4 * u, glow);
          }
        }
      case "emergency":
        box(20, 24, 60, 36, r: 4);
        canvas.drawRect(Rect.fromLTWH(27 * u, 31 * u, 30 * u, 22 * u),
            _fill(palette.success));
        canvas.drawLine(Offset(34 * u, 42 * u), Offset(50 * u, 42 * u),
            _stroke(Colors.white, max(1.4, 3 * u)));
        bolt(64, 62, 0.55);
      case "power":
      case "transformer":
        canvas.drawCircle(Offset(38 * u, 50 * u), 20 * u, fill);
        canvas.drawCircle(Offset(38 * u, 50 * u), 20 * u, ink);
        canvas.drawCircle(Offset(62 * u, 50 * u), 20 * u, fill);
        canvas.drawCircle(Offset(62 * u, 50 * u), 20 * u, ink);
        bolt(50, 26, 0.8);
      case "generator":
        box(16, 34, 56, 36, r: 6);
        canvas.drawCircle(Offset(38 * u, 52 * u), 12 * u, glow);
        canvas.drawCircle(Offset(38 * u, 52 * u), 12 * u, ink);
        canvas.drawLine(Offset(76 * u, 42 * u), Offset(86 * u, 42 * u), ink);
        bolt(70, 50, 0.55);
      case "ups":
      case "battery":
        box(22, 30, 52, 42, r: 6);
        canvas.drawRect(Rect.fromLTWH(74 * u, 42 * u, 7 * u, 18 * u), ink);
        canvas.drawRect(Rect.fromLTWH(28 * u, 37 * u, 28 * u, 28 * u),
            _fill(palette.success.withValues(alpha: 0.75)));
        bolt(62, 36, 0.55);
      case "pf":
        canvas.drawLine(Offset(22 * u, 76 * u), Offset(78 * u, 76 * u), ink);
        canvas.drawLine(Offset(78 * u, 76 * u), Offset(78 * u, 30 * u), ink);
        canvas.drawLine(Offset(22 * u, 76 * u), Offset(78 * u, 30 * u), thin);
        canvas.drawArc(Rect.fromLTWH(22 * u, 48 * u, 34 * u, 28 * u), -0.7, 0.7,
            false, ink);
      case "earthing":
      case "earth_test":
        canvas.drawLine(Offset(18 * u, 34 * u), Offset(82 * u, 34 * u), ink);
        canvas.drawLine(Offset(cx, 34 * u), Offset(cx, 72 * u), ink);
        canvas.drawLine(Offset(34 * u, 72 * u), Offset(66 * u, 72 * u), ink);
        canvas.drawLine(Offset(41 * u, 80 * u), Offset(59 * u, 80 * u), ink);
        canvas.drawLine(Offset(46 * u, 88 * u), Offset(54 * u, 88 * u), ink);
        for (var i = 0; i < 3; i++) {
          canvas.drawArc(
            Rect.fromCircle(
                center: Offset(cx, 72 * u), radius: (10 + i * 8) * u),
            0,
            pi,
            false,
            thin,
          );
        }
      case "cable":
      case "cabling":
      case "continuity":
        canvas.drawCircle(Offset(cx, 50 * u), 32 * u, fill);
        canvas.drawCircle(Offset(cx, 50 * u), 32 * u, ink);
        canvas.drawCircle(Offset(cx, 50 * u), 22 * u, thin);
        for (final p in [
          Offset(42 * u, 42 * u),
          Offset(58 * u, 42 * u),
          Offset(50 * u, 58 * u),
        ]) {
          canvas.drawCircle(p, 7 * u, _fill(palette.copper));
          canvas.drawCircle(p, 7 * u, thin);
        }
      case "vd":
        canvas.drawLine(Offset(16 * u, 30 * u), Offset(84 * u, 30 * u), thin);
        final path = Path()
          ..moveTo(16 * u, 34 * u)
          ..lineTo(84 * u, 68 * u);
        canvas.drawPath(path, ink);
        canvas.drawLine(Offset(16 * u, 34 * u), Offset(16 * u, 76 * u), thin);
        canvas.drawLine(Offset(84 * u, 68 * u), Offset(84 * u, 76 * u), thin);
      case "panel":
        box(22, 14, 56, 72, r: 5);
        canvas.drawLine(Offset(28 * u, 30 * u), Offset(72 * u, 30 * u), ink);
        for (var r = 0; r < 3; r++) {
          for (var c = 0; c < 4; c++) {
            final rect = Rect.fromLTWH(
                (29 + c * 11) * u, (38 + r * 14) * u, 8 * u, 10 * u);
            canvas.drawRect(
                rect,
                _fill(palette
                    .phase(["L1", "L2", "L3", "N"][c])
                    .withValues(alpha: 0.75)));
            canvas.drawRect(rect, thin);
          }
        }
      case "tools":
      case "load":
        box(20, 22, 60, 56, r: 6);
        for (var i = 0; i < 4; i++) {
          canvas.drawLine(Offset(30 * u, (36 + i * 10) * u),
              Offset(70 * u, (36 + i * 10) * u), thin);
        }
        bolt(70, 58, 0.6);
      case "ai":
        box(24, 28, 52, 44, r: 10);
        canvas.drawLine(Offset(cx, 28 * u), Offset(cx, 16 * u), ink);
        canvas.drawCircle(Offset(cx, 14 * u), 4 * u, glow);
        canvas.drawCircle(Offset(40 * u, 48 * u), 4 * u, _fill(color));
        canvas.drawCircle(Offset(60 * u, 48 * u), 4 * u, _fill(color));
        canvas.drawLine(Offset(40 * u, 62 * u), Offset(60 * u, 62 * u), ink);
      case "boq":
        box(26, 14, 48, 70, r: 4);
        for (var i = 0; i < 5; i++) {
          canvas.drawLine(Offset(34 * u, (30 + i * 10) * u),
              Offset(66 * u, (30 + i * 10) * u), thin);
        }
        canvas.drawLine(Offset(34 * u, 76 * u), Offset(58 * u, 76 * u), ink);
      case "drawing":
      case "sld":
        canvas.drawLine(Offset(cx, 14 * u), Offset(cx, 34 * u), ink);
        canvas.drawLine(Offset(20 * u, 34 * u), Offset(80 * u, 34 * u), ink);
        for (final x in [28, 50, 72]) {
          canvas.drawLine(Offset(x * u, 34 * u), Offset(x * u, 58 * u), ink);
          box(x - 9, 58, 18, 14, r: 2);
        }
      case "fire":
      case "detector":
        canvas.drawCircle(Offset(cx, 48 * u), 24 * u, fill);
        canvas.drawCircle(Offset(cx, 48 * u), 24 * u, ink);
        canvas.drawCircle(Offset(cx, 48 * u), 10 * u,
            _fill(palette.error.withValues(alpha: 0.75)));
        for (var i = 0; i < 3; i++) {
          canvas.drawArc(
            Rect.fromCircle(
                center: Offset(cx, 48 * u), radius: (30 + i * 7) * u),
            -0.6,
            1.2,
            false,
            thin,
          );
        }
      case "loop":
      case "loop_test":
        canvas.drawCircle(Offset(cx, 50 * u), 30 * u, ink);
        for (var i = 0; i < 6; i++) {
          final a = i * pi / 3;
          canvas.drawCircle(
            Offset(cx + cos(a) * 30 * u, 50 * u + sin(a) * 30 * u),
            4 * u,
            glow,
          );
        }
        box(42, 42, 16, 16, r: 3);
      case "sounder":
        final path = Path()
          ..moveTo(24 * u, 42 * u)
          ..lineTo(42 * u, 42 * u)
          ..lineTo(62 * u, 28 * u)
          ..lineTo(62 * u, 72 * u)
          ..lineTo(42 * u, 58 * u)
          ..lineTo(24 * u, 58 * u)
          ..close();
        canvas.drawPath(path, fill);
        canvas.drawPath(path, ink);
        for (var i = 0; i < 3; i++) {
          canvas.drawArc(
            Rect.fromCircle(
                center: Offset(64 * u, 50 * u), radius: (10 + i * 8) * u),
            -0.7,
            1.4,
            false,
            thin,
          );
        }
      case "cctv":
        box(18, 30, 42, 24, r: 5);
        canvas.drawCircle(Offset(54 * u, 42 * u), 8 * u, glow);
        canvas.drawCircle(Offset(54 * u, 42 * u), 8 * u, ink);
        final cone = Path()
          ..moveTo(62 * u, 42 * u)
          ..lineTo(88 * u, 24 * u)
          ..lineTo(88 * u, 62 * u)
          ..close();
        canvas.drawPath(cone, _fill(color.withValues(alpha: 0.14)));
        canvas.drawPath(cone, thin);
      case "access":
        box(28, 14, 44, 72, r: 4);
        canvas.drawCircle(Offset(64 * u, 50 * u), 4 * u, _fill(color));
        box(74, 38, 12, 24, r: 3);
      case "site":
      case "insulation":
      case "rcd":
      case "records":
      case "checklist":
        box(26, 18, 48, 64, r: 6);
        canvas.drawRect(Rect.fromLTWH(34 * u, 28 * u, 32 * u, 18 * u), glow);
        for (var i = 0; i < 3; i++) {
          canvas.drawLine(Offset(36 * u, (56 + i * 8) * u),
              Offset(64 * u, (56 + i * 8) * u), thin);
        }
        if (kind == "checklist" || kind == "records") {
          final check = Path()
            ..moveTo(38 * u, 66 * u)
            ..lineTo(48 * u, 76 * u)
            ..lineTo(66 * u, 54 * u);
          canvas.drawPath(check, _stroke(palette.success, max(1.6, 3 * u)));
        } else {
          bolt(58, 52, 0.55);
        }
      case "project":
        final path = Path()
          ..moveTo(16 * u, 30 * u)
          ..lineTo(40 * u, 30 * u)
          ..lineTo(48 * u, 40 * u)
          ..lineTo(84 * u, 40 * u)
          ..lineTo(84 * u, 76 * u)
          ..lineTo(16 * u, 76 * u)
          ..close();
        canvas.drawPath(path, fill);
        canvas.drawPath(path, ink);
      default:
        bolt(50, 24, 1.0);
    }
  }

  @override
  bool shouldRepaint(_ModulePainter old) =>
      old.kind != kind || old.active != active || old.palette != palette;
}

/// DIN-rail protective-device glyph (MCB / RCD / MCCB / ACB).
class BreakerGlyph extends StatelessWidget {
  final String family; // mcb | rcd | rcbo | mccb | acb
  final String label;
  final String phase;
  final bool ok;
  final double width;
  final double height;
  final String? semanticsLabel;

  const BreakerGlyph({
    super.key,
    required this.family,
    required this.label,
    this.phase = "L1",
    this.ok = true,
    this.width = 44,
    this.height = 62,
    this.semanticsLabel,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: semanticsLabel,
      child: SizedBox(
        width: width,
        height: height,
        child: CustomPaint(
          painter: _BreakerGlyphPainter(
            family: family,
            label: label,
            phase: phase,
            ok: ok,
            palette: VisualPalette.of(context),
          ),
        ),
      ),
    );
  }
}

class _BreakerGlyphPainter extends CustomPainter {
  final String family;
  final String label;
  final String phase;
  final bool ok;
  final VisualPalette palette;
  final VisualTextPainter _text = VisualTextPainter();

  _BreakerGlyphPainter({
    required this.family,
    required this.label,
    required this.phase,
    required this.ok,
    required this.palette,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final phaseC = palette.phase(phase);
    final border = ok ? palette.text : palette.error;
    final body = RRect.fromRectAndRadius(
      Rect.fromLTWH(2, 2, w - 4, h - 4),
      Radius.circular(min(5, w * 0.12)),
    );
    canvas.drawRRect(body, _fill(palette.surface));
    canvas.drawRRect(body, _stroke(border, ok ? 1.4 : 2.2));
    canvas.drawRect(
        Rect.fromLTWH(2, 2, w - 4, max(4, h * 0.10)), _fill(phaseC));

    final terminal = _stroke(palette.outline, 1.2);
    canvas.drawLine(Offset(w * 0.35, 2), Offset(w * 0.35, h * 0.16), terminal);
    canvas.drawLine(Offset(w * 0.65, 2), Offset(w * 0.65, h * 0.16), terminal);
    canvas.drawLine(
        Offset(w * 0.35, h - 2), Offset(w * 0.35, h * 0.84), terminal);
    canvas.drawLine(
        Offset(w * 0.65, h - 2), Offset(w * 0.65, h * 0.84), terminal);

    if (family == "acb") {
      canvas.drawRect(
        Rect.fromLTWH(w * 0.18, h * 0.24, w * 0.64, h * 0.22),
        _fill(palette.surfaceMuted),
      );
      canvas.drawCircle(Offset(w * 0.35, h * 0.35), 3, _fill(palette.success));
      canvas.drawCircle(Offset(w * 0.65, h * 0.35), 3, _fill(palette.error));
      canvas.drawRect(
        Rect.fromLTWH(w * 0.28, h * 0.55, w * 0.44, h * 0.18),
        _stroke(palette.text, 1.4),
      );
    } else if (family == "mccb") {
      canvas.drawRect(
        Rect.fromLTWH(w * 0.20, h * 0.26, w * 0.60, h * 0.34),
        _fill(palette.surfaceMuted),
      );
      canvas.drawLine(Offset(w * 0.50, h * 0.30), Offset(w * 0.50, h * 0.56),
          _stroke(palette.text, 2));
      canvas.drawCircle(
          Offset(w * 0.72, h * 0.34), 2.5, _fill(palette.warning));
    } else {
      final toggle = RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.38, h * 0.28, w * 0.24, h * 0.30),
        Radius.circular(3),
      );
      canvas.drawRRect(toggle, _fill(palette.surfaceMuted));
      canvas.drawRRect(toggle, _stroke(palette.text, 1.3));
      canvas.drawLine(Offset(w * 0.50, h * 0.34), Offset(w * 0.50, h * 0.50),
          _stroke(palette.text, 2));
      if (family == "rcd" || family == "rcbo") {
        canvas.drawCircle(Offset(w * 0.72, h * 0.36), min(5, w * 0.11),
            _fill(palette.warning));
        canvas.drawCircle(Offset(w * 0.72, h * 0.36), min(5, w * 0.11),
            _stroke(palette.text, 1));
        _text.draw(
          canvas,
          "T",
          Offset(w * 0.72, h * 0.36),
          color: palette.text,
          fontSize: max(6, w * 0.16),
          fontWeight: FontWeight.w700,
          align: TextAlign.center,
          maxWidth: w,
        );
      }
    }

    _text.draw(
      canvas,
      label,
      Offset(w / 2, h * 0.72),
      color: palette.text,
      fontSize: max(7, min(11, w * 0.22)),
      fontWeight: FontWeight.w700,
      align: TextAlign.center,
      maxWidth: w - 4,
    );
    _text.draw(
      canvas,
      family.toUpperCase(),
      Offset(w / 2, h * 0.87),
      color: palette.mutedText,
      fontSize: max(5.5, min(8, w * 0.16)),
      align: TextAlign.center,
      maxWidth: w - 4,
    );
  }

  @override
  bool shouldRepaint(_BreakerGlyphPainter old) =>
      old.family != family ||
      old.label != label ||
      old.phase != phase ||
      old.ok != ok ||
      old.palette != palette;
}

/// Indicative B/C/D MCB time-current curves with magnetic bands.
class BreakerCurveChart extends StatelessWidget {
  final String selectedCurve;
  final double? operatingMultiple;
  final double height;
  final String? semanticsLabel;

  const BreakerCurveChart({
    super.key,
    required this.selectedCurve,
    this.operatingMultiple,
    this.height = 190,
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
            painter: _BreakerCurvePainter(
              selectedCurve: selectedCurve.toUpperCase(),
              operatingMultiple: operatingMultiple,
              palette: VisualPalette.of(context),
            ),
            size: Size.infinite,
          ),
        ),
      ),
    );
  }
}

class _BreakerCurvePainter extends CustomPainter {
  final String selectedCurve;
  final double? operatingMultiple;
  final VisualPalette palette;
  final VisualTextPainter _text = VisualTextPainter();

  _BreakerCurvePainter({
    required this.selectedCurve,
    required this.operatingMultiple,
    required this.palette,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const left = 42.0;
    const right = 12.0;
    const top = 14.0;
    const bottom = 30.0;
    final plotW = size.width - left - right;
    final plotH = size.height - top - bottom;
    if (plotW <= 0 || plotH <= 0) return;
    double px(double multiple) => left + (log(multiple) / log(20)) * plotW;
    double py(double seconds) {
      final logT = log(seconds) / ln10; // -2..2
      return top + plotH - (logT + 2) / 4 * plotH;
    }

    final grid = _stroke(palette.outline.withValues(alpha: 0.25), 1);
    final axis = _stroke(palette.outline, 1.2);
    for (final m in [1, 2, 3, 5, 10, 20]) {
      canvas.drawLine(Offset(px(m.toDouble()), top),
          Offset(px(m.toDouble()), top + plotH), grid);
      _text.draw(
        canvas,
        "${m}x",
        Offset(px(m.toDouble()), top + plotH + 11),
        color: palette.mutedText,
        fontSize: 9,
        align: TextAlign.center,
        maxWidth: 36,
      );
    }
    for (final t in <double>[0.01, 0.1, 1, 10, 100]) {
      canvas.drawLine(Offset(left, py(t)), Offset(left + plotW, py(t)), grid);
      _text.draw(
        canvas,
        t < 1 ? t.toStringAsFixed(2) : t.toStringAsFixed(0),
        Offset(left - 5, py(t)),
        color: palette.mutedText,
        fontSize: 9,
        align: TextAlign.right,
        maxWidth: 36,
      );
    }
    canvas.drawLine(Offset(left, top), Offset(left, top + plotH), axis);
    canvas.drawLine(
        Offset(left, top + plotH), Offset(left + plotW, top + plotH), axis);

    final bands = <String, (double, double, Color)>{
      "B": (3, 5, palette.phase("L3")),
      "C": (5, 10, palette.phase("L1")),
      "D": (10, 20, palette.phase("L2")),
    };
    for (final entry in bands.entries) {
      final selected = entry.key == selectedCurve;
      final (lo, hi, color) = entry.value;
      canvas.drawRect(
        Rect.fromLTRB(px(lo), top, px(hi), top + plotH),
        _fill(color.withValues(alpha: selected ? 0.16 : 0.06)),
      );
      final path = Path();
      for (var i = 0; i <= 28; i++) {
        final m = exp(log(1.05) + (log(lo) - log(1.05)) * i / 28);
        final t = (18 / pow(m, 2.1)).clamp(0.02, 100).toDouble();
        final p = Offset(px(m), py(t));
        if (i == 0) {
          path.moveTo(p.dx, p.dy);
        } else {
          path.lineTo(p.dx, p.dy);
        }
      }
      path
        ..lineTo(px(lo), py(0.01))
        ..lineTo(px(20), py(0.01));
      canvas.drawPath(
        path,
        _stroke(
            color.withValues(alpha: selected ? 1 : 0.45), selected ? 2.6 : 1.5),
      );
      _text.draw(
        canvas,
        entry.key,
        Offset(px(hi), py(0.04) - 8),
        color: color,
        fontSize: selected ? 13 : 11,
        fontWeight: FontWeight.w800,
        align: TextAlign.center,
        maxWidth: 30,
      );
    }

    if (operatingMultiple != null && operatingMultiple! > 0) {
      final m = operatingMultiple!.clamp(1.0, 20.0).toDouble();
      canvas.drawLine(
        Offset(px(m), top),
        Offset(px(m), top + plotH),
        _stroke(palette.error, 1.6),
      );
      _text.draw(
        canvas,
        "If/In ${m.toStringAsFixed(1)}",
        Offset(px(m), top + 8),
        color: palette.error,
        fontSize: 9.5,
        fontWeight: FontWeight.w700,
        align: TextAlign.center,
        maxWidth: 90,
      );
    }

    _text.draw(
      canvas,
      "I / In",
      Offset(left + plotW / 2, size.height - 6),
      color: palette.mutedText,
      fontSize: 10,
      align: TextAlign.center,
      maxWidth: 100,
    );
    _text.draw(
      canvas,
      "t (s)",
      const Offset(4, top + 4),
      color: palette.mutedText,
      fontSize: 10,
      maxWidth: 50,
    );
  }

  @override
  bool shouldRepaint(_BreakerCurvePainter old) =>
      old.selectedCurve != selectedCurve ||
      old.operatingMultiple != operatingMultiple ||
      old.palette != palette;
}

/// Cable cross-section with phase/neutral/PE cores.
class CableCrossSection extends StatelessWidget {
  final double sizeMm2;
  final int phases;
  final String material;
  final String insulation;
  final double? peSizeMm2;
  final double height;
  final String? semanticsLabel;

  const CableCrossSection({
    super.key,
    required this.sizeMm2,
    required this.phases,
    this.material = "Cu",
    this.insulation = "PVC",
    this.peSizeMm2,
    this.height = 170,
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
            painter: _CablePainter(
              sizeMm2: sizeMm2,
              phases: phases,
              material: material,
              insulation: insulation,
              peSizeMm2: peSizeMm2,
              palette: VisualPalette.of(context),
            ),
            size: Size.infinite,
          ),
        ),
      ),
    );
  }
}

class _CablePainter extends CustomPainter {
  final double sizeMm2;
  final int phases;
  final String material;
  final String insulation;
  final double? peSizeMm2;
  final VisualPalette palette;
  final VisualTextPainter _text = VisualTextPainter();

  _CablePainter({
    required this.sizeMm2,
    required this.phases,
    required this.material,
    required this.insulation,
    required this.peSizeMm2,
    required this.palette,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.42, size.height / 2);
    final outerR = min(size.width * 0.34, size.height * 0.42);
    if (outerR <= 18) return;
    final conductor = material.toLowerCase().startsWith("al")
        ? palette.aluminium
        : palette.copper;
    final insulationColor = insulation.toUpperCase().contains("XLPE")
        ? palette.insulation
        : palette.outline.withValues(alpha: 0.55);

    canvas.drawCircle(
        center, outerR, _fill(palette.insulation.withValues(alpha: 0.20)));
    canvas.drawCircle(center, outerR, _stroke(palette.text, 1.8));
    canvas.drawCircle(center, outerR * 0.86, _stroke(insulationColor, 1.2));

    final coreScale =
        (sqrt(max(sizeMm2, 0.5)) / 8).clamp(0.45, 1.25).toDouble();
    final coreR = outerR * 0.20 * coreScale;
    final cores = phases == 3
        ? <(String, Offset)>[
            ("L1", center + Offset(-outerR * 0.34, -outerR * 0.28)),
            ("L2", center + Offset(outerR * 0.34, -outerR * 0.28)),
            ("L3", center + Offset(-outerR * 0.34, outerR * 0.30)),
            ("N", center + Offset(outerR * 0.34, outerR * 0.30)),
            ("PE", center),
          ]
        : <(String, Offset)>[
            ("L1", center + Offset(-outerR * 0.30, -outerR * 0.18)),
            ("N", center + Offset(outerR * 0.30, -outerR * 0.18)),
            ("PE", center + Offset(0, outerR * 0.32)),
          ];

    for (final (label, c) in cores) {
      final isPe = label == "PE";
      final r = isPe && peSizeMm2 != null
          ? coreR *
              (sqrt(peSizeMm2!) / sqrt(max(sizeMm2, 0.5))).clamp(0.45, 1.0)
          : coreR;
      canvas.drawCircle(
          c, r * 1.35, _fill(palette.phase(label).withValues(alpha: 0.85)));
      canvas.drawCircle(c, r * 1.35, _stroke(palette.text, 1));
      canvas.drawCircle(c, r, _fill(conductor));
      canvas.drawCircle(c, r, _stroke(palette.text, 0.8));
      _text.draw(
        canvas,
        label,
        c + Offset(0, r * 1.65),
        color: palette.text,
        fontSize: 9,
        fontWeight: FontWeight.w700,
        align: TextAlign.center,
        maxWidth: 40,
      );
    }

    final labelX = center.dx + outerR + 18;
    _text.draw(
      canvas,
      "${sizeMm2.toStringAsFixed(sizeMm2 % 1 == 0 ? 0 : 1)} mm²",
      Offset(labelX, center.dy - 24),
      color: palette.text,
      fontSize: 14,
      fontWeight: FontWeight.w800,
      maxWidth: size.width - labelX - 4,
    );
    _text.draw(
      canvas,
      "$material · $insulation",
      Offset(labelX, center.dy - 4),
      color: palette.mutedText,
      fontSize: 11,
      maxWidth: size.width - labelX - 4,
    );
    _text.draw(
      canvas,
      phases == 3 ? "3φ + N + PE" : "1φ + N + PE",
      Offset(labelX, center.dy + 16),
      color: palette.mutedText,
      fontSize: 11,
      maxWidth: size.width - labelX - 4,
    );
    if (peSizeMm2 != null) {
      _text.draw(
        canvas,
        "PE ${peSizeMm2!.toStringAsFixed(peSizeMm2! % 1 == 0 ? 0 : 1)} mm²",
        Offset(labelX, center.dy + 36),
        color: palette.mutedText,
        fontSize: 11,
        maxWidth: size.width - labelX - 4,
      );
    }
  }

  @override
  bool shouldRepaint(_CablePainter old) =>
      old.sizeMm2 != sizeMm2 ||
      old.phases != phases ||
      old.material != material ||
      old.insulation != insulation ||
      old.peSizeMm2 != peSizeMm2 ||
      old.palette != palette;
}

/// Transformer / generator / UPS glyph with a load bar.
class SourceLoadDiagram extends StatelessWidget {
  final String kind; // transformer | generator | ups
  final double loadFraction;
  final String loadLabel;
  final String ratingLabel;
  final double height;
  final String? semanticsLabel;

  const SourceLoadDiagram({
    super.key,
    required this.kind,
    required this.loadFraction,
    required this.loadLabel,
    required this.ratingLabel,
    this.height = 150,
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
            painter: _SourcePainter(
              kind: kind,
              loadFraction: loadFraction,
              loadLabel: loadLabel,
              ratingLabel: ratingLabel,
              palette: VisualPalette.of(context),
            ),
            size: Size.infinite,
          ),
        ),
      ),
    );
  }
}

class _SourcePainter extends CustomPainter {
  final String kind;
  final double loadFraction;
  final String loadLabel;
  final String ratingLabel;
  final VisualPalette palette;
  final VisualTextPainter _text = VisualTextPainter();

  _SourcePainter({
    required this.kind,
    required this.loadFraction,
    required this.loadLabel,
    required this.ratingLabel,
    required this.palette,
  });

  void _bolt(Canvas canvas, Offset c, double s) {
    final path = Path()
      ..moveTo(c.dx + 5 * s, c.dy - 18 * s)
      ..lineTo(c.dx - 8 * s, c.dy + 3 * s)
      ..lineTo(c.dx, c.dy + 3 * s)
      ..lineTo(c.dx - 5 * s, c.dy + 18 * s)
      ..lineTo(c.dx + 10 * s, c.dy - 2 * s)
      ..lineTo(c.dx + 2 * s, c.dy - 2 * s)
      ..close();
    canvas.drawPath(path, _fill(palette.warning));
    canvas.drawPath(path, _stroke(palette.text, 1));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final glyphCenter = Offset(size.width * 0.25, size.height * 0.46);
    final ink = _stroke(palette.text, 1.8);
    final fill = _fill(palette.surfaceMuted);
    if (kind == "transformer") {
      canvas.drawCircle(glyphCenter + const Offset(-18, 0), 30, fill);
      canvas.drawCircle(glyphCenter + const Offset(-18, 0), 30, ink);
      canvas.drawCircle(glyphCenter + const Offset(18, 0), 30, fill);
      canvas.drawCircle(glyphCenter + const Offset(18, 0), 30, ink);
      _bolt(canvas, glyphCenter, 1);
    } else if (kind == "generator") {
      final rect = RRect.fromRectAndRadius(
        Rect.fromCenter(center: glyphCenter, width: 92, height: 58),
        const Radius.circular(8),
      );
      canvas.drawRRect(rect, fill);
      canvas.drawRRect(rect, ink);
      canvas.drawCircle(
          glyphCenter + const Offset(-18, 0), 18, _fill(palette.lightGlow));
      canvas.drawCircle(glyphCenter + const Offset(-18, 0), 18, ink);
      _bolt(canvas, glyphCenter + const Offset(22, 0), 0.8);
    } else {
      final rect = RRect.fromRectAndRadius(
        Rect.fromCenter(center: glyphCenter, width: 88, height: 62),
        const Radius.circular(8),
      );
      canvas.drawRRect(rect, fill);
      canvas.drawRRect(rect, ink);
      canvas.drawRect(
        Rect.fromCenter(
            center: glyphCenter + const Offset(-16, 0), width: 34, height: 36),
        _fill(palette.success.withValues(alpha: 0.75)),
      );
      _bolt(canvas, glyphCenter + const Offset(22, 0), 0.85);
    }

    final barLeft = size.width * 0.48;
    final barRight = size.width - 14;
    final barY = size.height * 0.42;
    _text.draw(
      canvas,
      ratingLabel,
      Offset(barLeft, barY - 24),
      color: palette.text,
      fontSize: 12,
      fontWeight: FontWeight.w700,
      maxWidth: barRight - barLeft,
    );
    final track = RRect.fromRectAndRadius(
      Rect.fromLTWH(barLeft, barY, barRight - barLeft, 18),
      const Radius.circular(5),
    );
    canvas.drawRRect(track, _fill(palette.surfaceMuted));
    final f =
        loadFraction.isFinite ? loadFraction.clamp(0.0, 1.0).toDouble() : 0.0;
    final color = loadFraction > 1
        ? palette.error
        : loadFraction > 0.9
            ? palette.warning
            : palette.primary;
    if (f > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(barLeft, barY, max(4, (barRight - barLeft) * f), 18),
          const Radius.circular(5),
        ),
        _fill(color),
      );
    }
    _text.draw(
      canvas,
      loadLabel,
      Offset(barLeft, barY + 34),
      color: palette.mutedText,
      fontSize: 11,
      maxWidth: barRight - barLeft,
    );
    canvas.drawLine(
      Offset(glyphCenter.dx + 52, glyphCenter.dy),
      Offset(barLeft - 10, glyphCenter.dy),
      _stroke(palette.primary, 2),
    );
    canvas.drawLine(
      Offset(barLeft - 18, glyphCenter.dy - 5),
      Offset(barLeft - 10, glyphCenter.dy),
      _stroke(palette.primary, 2),
    );
    canvas.drawLine(
      Offset(barLeft - 18, glyphCenter.dy + 5),
      Offset(barLeft - 10, glyphCenter.dy),
      _stroke(palette.primary, 2),
    );
  }

  @override
  bool shouldRepaint(_SourcePainter old) =>
      old.kind != kind ||
      old.loadFraction != loadFraction ||
      old.loadLabel != loadLabel ||
      old.ratingLabel != ratingLabel ||
      old.palette != palette;
}

/// Capacitor-bank step blocks.
class CapacitorBankVisual extends StatelessWidget {
  final int steps;
  final double stepKvar;
  final double bankKvar;
  final double height;
  final String? semanticsLabel;

  const CapacitorBankVisual({
    super.key,
    required this.steps,
    required this.stepKvar,
    required this.bankKvar,
    this.height = 130,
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
            painter: _CapacitorPainter(
              steps: steps,
              stepKvar: stepKvar,
              bankKvar: bankKvar,
              palette: VisualPalette.of(context),
            ),
            size: Size.infinite,
          ),
        ),
      ),
    );
  }
}

class _CapacitorPainter extends CustomPainter {
  final int steps;
  final double stepKvar;
  final double bankKvar;
  final VisualPalette palette;
  final VisualTextPainter _text = VisualTextPainter();

  _CapacitorPainter({
    required this.steps,
    required this.stepKvar,
    required this.bankKvar,
    required this.palette,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final n = steps.clamp(1, 12);
    const left = 18.0;
    final top = size.height * 0.22;
    final blockH = size.height * 0.48;
    final gap = 6.0;
    final blockW = (size.width - left * 2 - gap * (n - 1)) / n;
    canvas.drawLine(Offset(left, top - 12), Offset(size.width - left, top - 12),
        _stroke(palette.text, 2));
    for (var i = 0; i < n; i++) {
      final x = left + i * (blockW + gap);
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, top, blockW, blockH),
        const Radius.circular(5),
      );
      canvas.drawRRect(rect, _fill(palette.primary.withValues(alpha: 0.18)));
      canvas.drawRRect(rect, _stroke(palette.primary, 1.6));
      canvas.drawLine(Offset(x + blockW / 2, top - 12),
          Offset(x + blockW / 2, top), _stroke(palette.text, 1.2));
      final cx = x + blockW / 2;
      final cy = top + blockH * 0.38;
      canvas.drawLine(Offset(cx - blockW * 0.22, cy),
          Offset(cx + blockW * 0.22, cy), _stroke(palette.text, 2));
      canvas.drawLine(Offset(cx - blockW * 0.22, cy + 8),
          Offset(cx + blockW * 0.22, cy + 8), _stroke(palette.text, 2));
      _text.draw(
        canvas,
        "${stepKvar.toStringAsFixed(stepKvar % 1 == 0 ? 0 : 1)}",
        Offset(cx, top + blockH * 0.72),
        color: palette.text,
        fontSize: min(11, blockW * 0.32),
        fontWeight: FontWeight.w700,
        align: TextAlign.center,
        maxWidth: blockW,
      );
    }
    _text.draw(
      canvas,
      "$steps × ${stepKvar.toStringAsFixed(stepKvar % 1 == 0 ? 0 : 1)} kvar = ${bankKvar.toStringAsFixed(bankKvar % 1 == 0 ? 0 : 1)} kvar",
      Offset(size.width / 2, size.height - 12),
      color: palette.mutedText,
      fontSize: 11,
      align: TextAlign.center,
      maxWidth: size.width - 20,
    );
  }

  @override
  bool shouldRepaint(_CapacitorPainter old) =>
      old.steps != steps ||
      old.stepKvar != stepKvar ||
      old.bankKvar != bankKvar ||
      old.palette != palette;
}

/// Earthing rods in layered soil with resistance rings.
class EarthingDiagram extends StatelessWidget {
  final int rodCount;
  final double rodLengthM;
  final double? actualOhm;
  final double? targetOhm;
  final double height;
  final String? semanticsLabel;

  const EarthingDiagram({
    super.key,
    required this.rodCount,
    required this.rodLengthM,
    this.actualOhm,
    this.targetOhm,
    this.height = 190,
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
            painter: _EarthingPainter(
              rodCount: rodCount,
              rodLengthM: rodLengthM,
              actualOhm: actualOhm,
              targetOhm: targetOhm,
              palette: VisualPalette.of(context),
            ),
            size: Size.infinite,
          ),
        ),
      ),
    );
  }
}

class _EarthingPainter extends CustomPainter {
  final int rodCount;
  final double rodLengthM;
  final double? actualOhm;
  final double? targetOhm;
  final VisualPalette palette;
  final VisualTextPainter _text = VisualTextPainter();

  _EarthingPainter({
    required this.rodCount,
    required this.rodLengthM,
    required this.actualOhm,
    required this.targetOhm,
    required this.palette,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final groundY = size.height * 0.22;
    final bottom = size.height - 18;
    final layers = <(double, Color, String)>[
      (0.28, const Color(0xFF8D6E63), "topsoil"),
      (0.62, const Color(0xFFA1887F), "clay / loam"),
      (1.0, const Color(0xFF6D4C41), "moist layer"),
    ];
    var y0 = groundY;
    for (final (endF, color, label) in layers) {
      final y1 = groundY + (bottom - groundY) * endF;
      canvas.drawRect(
        Rect.fromLTRB(12, y0, size.width - 12, y1),
        _fill(color.withValues(
            alpha: palette.brightness == Brightness.dark ? 0.35 : 0.22)),
      );
      _text.draw(
        canvas,
        label,
        Offset(size.width - 16, (y0 + y1) / 2),
        color: palette.mutedText,
        fontSize: 9,
        align: TextAlign.right,
        maxWidth: 90,
      );
      y0 = y1;
    }
    canvas.drawLine(Offset(8, groundY), Offset(size.width - 8, groundY),
        _stroke(palette.text, 2));
    for (var x = 16.0; x < size.width - 12; x += 18) {
      canvas.drawLine(Offset(x, groundY), Offset(x - 6, groundY + 7),
          _stroke(palette.text, 1));
    }

    final n = rodCount.clamp(1, 8);
    final rodTop = groundY - 8;
    final rodBottom = groundY + (bottom - groundY) * 0.78;
    final xs = <double>[];
    for (var i = 0; i < n; i++) {
      final x =
          n == 1 ? size.width * 0.42 : size.width * (0.22 + 0.56 * i / (n - 1));
      xs.add(x);
      for (var r = 1; r <= 3; r++) {
        canvas.drawArc(
          Rect.fromCenter(
            center: Offset(x, rodBottom),
            width: r * 34,
            height: r * 20,
          ),
          pi,
          pi,
          false,
          _stroke(palette.primary.withValues(alpha: 0.35), 1),
        );
      }
      canvas.drawLine(
          Offset(x, rodTop), Offset(x, rodBottom), _stroke(palette.copper, 4));
      canvas.drawLine(
          Offset(x, rodTop), Offset(x, rodBottom), _stroke(palette.text, 1));
      canvas.drawCircle(Offset(x, rodTop), 4, _fill(palette.warning));
      canvas.drawCircle(Offset(x, rodTop), 4, _stroke(palette.text, 1));
    }
    if (xs.length > 1) {
      canvas.drawLine(Offset(xs.first, rodTop - 8), Offset(xs.last, rodTop - 8),
          _stroke(palette.phase("PE"), 2.5));
    }
    _text.draw(
      canvas,
      "L = ${rodLengthM.toStringAsFixed(1)} m × $rodCount",
      Offset(xs.first, rodBottom + 14),
      color: palette.text,
      fontSize: 10,
      fontWeight: FontWeight.w700,
      align: TextAlign.center,
      maxWidth: 150,
    );
    if (actualOhm != null) {
      _text.draw(
        canvas,
        "Ra ${actualOhm!.toStringAsFixed(2)} Ω${targetOhm != null ? " / target ${targetOhm!.toStringAsFixed(1)} Ω" : ""}",
        Offset(size.width / 2, 12),
        color: targetOhm != null && actualOhm! > targetOhm!
            ? palette.error
            : palette.success,
        fontSize: 11,
        fontWeight: FontWeight.w700,
        align: TextAlign.center,
        maxWidth: size.width - 20,
      );
    }
  }

  @override
  bool shouldRepaint(_EarthingPainter old) =>
      old.rodCount != rodCount ||
      old.rodLengthM != rodLengthM ||
      old.actualOhm != actualOhm ||
      old.targetOhm != targetOhm ||
      old.palette != palette;
}

/// Battery block/string diagram.
class BatteryBlocksVisual extends StatelessWidget {
  final int blocksPerString;
  final int strings;
  final String label;
  final double height;
  final String? semanticsLabel;

  const BatteryBlocksVisual({
    super.key,
    required this.blocksPerString,
    required this.strings,
    required this.label,
    this.height = 130,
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
            painter: _BatteryBlocksPainter(
              blocksPerString: blocksPerString,
              strings: strings,
              label: label,
              palette: VisualPalette.of(context),
            ),
            size: Size.infinite,
          ),
        ),
      ),
    );
  }
}

class _BatteryBlocksPainter extends CustomPainter {
  final int blocksPerString;
  final int strings;
  final String label;
  final VisualPalette palette;
  final VisualTextPainter _text = VisualTextPainter();

  _BatteryBlocksPainter({
    required this.blocksPerString,
    required this.strings,
    required this.label,
    required this.palette,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cols = blocksPerString.clamp(1, 12);
    final rows = strings.clamp(1, 5);
    const left = 16.0;
    const top = 14.0;
    final bottom = size.height - 28;
    final gap = 5.0;
    final bw = (size.width - left * 2 - gap * (cols - 1)) / cols;
    final bh = (bottom - top - gap * (rows - 1)) / rows;
    for (var r = 0; r < rows; r++) {
      final y = top + r * (bh + gap);
      canvas.drawLine(
          Offset(left, y + bh / 2),
          Offset(size.width - left, y + bh / 2),
          _stroke(palette.outline.withValues(alpha: 0.5), 1));
      for (var c = 0; c < cols; c++) {
        final x = left + c * (bw + gap);
        final rect = RRect.fromRectAndRadius(
          Rect.fromLTWH(x, y, bw, bh),
          const Radius.circular(4),
        );
        canvas.drawRRect(rect, _fill(palette.success.withValues(alpha: 0.18)));
        canvas.drawRRect(rect, _stroke(palette.success, 1.4));
        canvas.drawRect(
          Rect.fromLTWH(x + bw * 0.35, y - 3, bw * 0.30, 4),
          _fill(palette.text),
        );
        _text.draw(
          canvas,
          "12V",
          Offset(x + bw / 2, y + bh / 2),
          color: palette.text,
          fontSize: min(10, bw * 0.34),
          fontWeight: FontWeight.w700,
          align: TextAlign.center,
          maxWidth: bw,
        );
      }
    }
    _text.draw(
      canvas,
      label,
      Offset(size.width / 2, size.height - 10),
      color: palette.mutedText,
      fontSize: 11,
      align: TextAlign.center,
      maxWidth: size.width - 16,
    );
  }

  @override
  bool shouldRepaint(_BatteryBlocksPainter old) =>
      old.blocksPerString != blocksPerString ||
      old.strings != strings ||
      old.label != label ||
      old.palette != palette;
}

/// Fire loop ring with panel, devices and isolators.
class FireLoopVisual extends StatelessWidget {
  final int devices;
  final int isolators;
  final double endVoltageBreakV;
  final double supplyVoltageV;
  final double height;
  final String? semanticsLabel;

  const FireLoopVisual({
    super.key,
    required this.devices,
    required this.isolators,
    required this.endVoltageBreakV,
    required this.supplyVoltageV,
    this.height = 190,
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
            painter: _FireLoopPainter(
              devices: devices,
              isolators: isolators,
              endVoltageBreakV: endVoltageBreakV,
              supplyVoltageV: supplyVoltageV,
              palette: VisualPalette.of(context),
            ),
            size: Size.infinite,
          ),
        ),
      ),
    );
  }
}

class _FireLoopPainter extends CustomPainter {
  final int devices;
  final int isolators;
  final double endVoltageBreakV;
  final double supplyVoltageV;
  final VisualPalette palette;
  final VisualTextPainter _text = VisualTextPainter();

  _FireLoopPainter({
    required this.devices,
    required this.isolators,
    required this.endVoltageBreakV,
    required this.supplyVoltageV,
    required this.palette,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.52, size.height * 0.52);
    final rx = min(size.width * 0.34, 150.0);
    final ry = min(size.height * 0.34, 62.0);
    canvas.drawOval(
      Rect.fromCenter(center: center, width: rx * 2, height: ry * 2),
      _stroke(palette.primary, 2.4),
    );
    final panel = RRect.fromRectAndRadius(
      Rect.fromLTWH(10, center.dy - 28, 58, 56),
      const Radius.circular(6),
    );
    canvas.drawRRect(panel, _fill(palette.surfaceMuted));
    canvas.drawRRect(panel, _stroke(palette.text, 1.6));
    _text.draw(
      canvas,
      "FACP",
      Offset(39, center.dy - 8),
      color: palette.text,
      fontSize: 11,
      fontWeight: FontWeight.w800,
      align: TextAlign.center,
      maxWidth: 54,
    );
    _text.draw(
      canvas,
      "${supplyVoltageV.toStringAsFixed(0)} V",
      Offset(39, center.dy + 10),
      color: palette.mutedText,
      fontSize: 10,
      align: TextAlign.center,
      maxWidth: 54,
    );

    final shownDevices = devices.clamp(1, 18);
    for (var i = 0; i < shownDevices; i++) {
      final a = -pi / 2 + i * 2 * pi / shownDevices;
      final p = Offset(center.dx + cos(a) * rx, center.dy + sin(a) * ry);
      final isIsolator =
          isolators > 0 && i % max(1, shownDevices ~/ max(1, isolators)) == 0;
      if (isIsolator) {
        canvas.drawRect(Rect.fromCenter(center: p, width: 13, height: 13),
            _fill(palette.warning));
        canvas.drawRect(Rect.fromCenter(center: p, width: 13, height: 13),
            _stroke(palette.text, 1.2));
      } else {
        canvas.drawCircle(p, 6, _fill(palette.error.withValues(alpha: 0.85)));
        canvas.drawCircle(p, 6, _stroke(Colors.white, 1.2));
      }
    }
    _text.draw(
      canvas,
      "$devices devices · $isolators isolators",
      Offset(center.dx, center.dy - 8),
      color: palette.text,
      fontSize: 11,
      fontWeight: FontWeight.w700,
      align: TextAlign.center,
      maxWidth: rx * 1.7,
    );
    _text.draw(
      canvas,
      "End (break) ${endVoltageBreakV.toStringAsFixed(1)} V",
      Offset(center.dx, center.dy + 12),
      color: palette.mutedText,
      fontSize: 10.5,
      align: TextAlign.center,
      maxWidth: rx * 1.7,
    );
  }

  @override
  bool shouldRepaint(_FireLoopPainter old) =>
      old.devices != devices ||
      old.isolators != isolators ||
      old.endVoltageBreakV != endVoltageBreakV ||
      old.supplyVoltageV != supplyVoltageV ||
      old.palette != palette;
}

/// Sounder coverage: device, sound waves and coverage circle.
class SounderCoverageVisual extends StatelessWidget {
  final double radiusM;
  final double spacingM;
  final int count;
  final double height;
  final String? semanticsLabel;

  const SounderCoverageVisual({
    super.key,
    required this.radiusM,
    required this.spacingM,
    required this.count,
    this.height = 190,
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
            painter: _SounderPainter(
              radiusM: radiusM,
              spacingM: spacingM,
              count: count,
              palette: VisualPalette.of(context),
            ),
            size: Size.infinite,
          ),
        ),
      ),
    );
  }
}

class _SounderPainter extends CustomPainter {
  final double radiusM;
  final double spacingM;
  final int count;
  final VisualPalette palette;
  final VisualTextPainter _text = VisualTextPainter();

  _SounderPainter({
    required this.radiusM,
    required this.spacingM,
    required this.count,
    required this.palette,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final room = Rect.fromLTWH(16, 14, size.width - 32, size.height - 44);
    canvas.drawRect(room, _fill(palette.surface.withValues(alpha: 0.55)));
    canvas.drawRect(room, _stroke(palette.text, 1.6));
    final cols = max(1, sqrt(max(count, 1)).ceil());
    final rows = max(1, (max(count, 1) / cols).ceil());
    var drawn = 0;
    for (var r = 0; r < rows && drawn < count; r++) {
      for (var c = 0; c < cols && drawn < count; c++) {
        final center = Offset(
          room.left + room.width * (c + 0.5) / cols,
          room.top + room.height * (r + 0.5) / rows,
        );
        final radius = min(room.width / cols, room.height / rows) * 0.52;
        canvas.drawCircle(
            center, radius, _fill(palette.primary.withValues(alpha: 0.10)));
        canvas.drawCircle(
            center, radius, _stroke(palette.primary.withValues(alpha: 0.4), 1));
        final horn = Path()
          ..moveTo(center.dx - 10, center.dy - 5)
          ..lineTo(center.dx - 2, center.dy - 5)
          ..lineTo(center.dx + 8, center.dy - 12)
          ..lineTo(center.dx + 8, center.dy + 12)
          ..lineTo(center.dx - 2, center.dy + 5)
          ..lineTo(center.dx - 10, center.dy + 5)
          ..close();
        canvas.drawPath(horn, _fill(palette.error.withValues(alpha: 0.85)));
        canvas.drawPath(horn, _stroke(palette.text, 1.2));
        for (var i = 0; i < 3; i++) {
          canvas.drawArc(
            Rect.fromCircle(
                center: center + const Offset(8, 0), radius: 10 + i * 7),
            -0.7,
            1.4,
            false,
            _stroke(palette.error.withValues(alpha: 0.65), 1.4),
          );
        }
        drawn++;
      }
    }
    _text.draw(
      canvas,
      "r ${radiusM.toStringAsFixed(1)} m · spacing ${spacingM.toStringAsFixed(1)} m · ×$count",
      Offset(size.width / 2, size.height - 12),
      color: palette.mutedText,
      fontSize: 11,
      align: TextAlign.center,
      maxWidth: size.width - 16,
    );
  }

  @override
  bool shouldRepaint(_SounderPainter old) =>
      old.radiusM != radiusM ||
      old.spacingM != spacingM ||
      old.count != count ||
      old.palette != palette;
}

/// CCTV camera FOV cones.
class CctvVisual extends StatelessWidget {
  final int cameras;
  final double height;
  final String? semanticsLabel;

  const CctvVisual({
    super.key,
    required this.cameras,
    this.height = 180,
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
            painter: _CctvPainter(
              cameras: cameras,
              palette: VisualPalette.of(context),
            ),
            size: Size.infinite,
          ),
        ),
      ),
    );
  }
}

class _CctvPainter extends CustomPainter {
  final int cameras;
  final VisualPalette palette;
  final VisualTextPainter _text = VisualTextPainter();

  _CctvPainter({required this.cameras, required this.palette});

  void _camera(Canvas canvas, Offset mount, double angle, double length) {
    final dir = Offset(cos(angle), sin(angle));
    final side = Offset(-dir.dy, dir.dx);
    final cone = Path()
      ..moveTo(mount.dx, mount.dy)
      ..lineTo(mount.dx + dir.dx * length + side.dx * length * 0.34,
          mount.dy + dir.dy * length + side.dy * length * 0.34)
      ..lineTo(mount.dx + dir.dx * length - side.dx * length * 0.34,
          mount.dy + dir.dy * length - side.dy * length * 0.34)
      ..close();
    canvas.drawPath(cone, _fill(palette.primary.withValues(alpha: 0.13)));
    canvas.drawPath(
        cone, _stroke(palette.primary.withValues(alpha: 0.45), 1.2));
    canvas.save();
    canvas.translate(mount.dx, mount.dy);
    canvas.rotate(angle);
    final body = RRect.fromRectAndRadius(
      const Rect.fromLTWH(-8, -8, 34, 16),
      const Radius.circular(4),
    );
    canvas.drawRRect(body, _fill(palette.surfaceMuted));
    canvas.drawRRect(body, _stroke(palette.text, 1.5));
    canvas.drawCircle(const Offset(24, 0), 6, _fill(palette.lightGlow));
    canvas.drawCircle(const Offset(24, 0), 6, _stroke(palette.text, 1.2));
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final room = Rect.fromLTWH(14, 14, size.width - 28, size.height - 42);
    canvas.drawRect(room, _fill(palette.surface.withValues(alpha: 0.55)));
    canvas.drawRect(room, _stroke(palette.text, 1.6));
    final length = min(room.width, room.height) * 0.72;
    _camera(canvas, room.topLeft + const Offset(18, 18), pi / 4, length);
    if (cameras >= 2) {
      _camera(
          canvas, room.topRight + const Offset(-18, 18), 3 * pi / 4, length);
    }
    if (cameras >= 3) {
      _camera(canvas, room.bottomLeft + const Offset(18, -18), -pi / 4, length);
    }
    if (cameras >= 4) {
      _camera(canvas, room.bottomRight + const Offset(-18, -18), -3 * pi / 4,
          length);
    }
    _text.draw(
      canvas,
      "×$cameras cameras",
      Offset(size.width / 2, size.height - 12),
      color: palette.mutedText,
      fontSize: 11,
      fontWeight: FontWeight.w700,
      align: TextAlign.center,
      maxWidth: size.width - 16,
    );
  }

  @override
  bool shouldRepaint(_CctvPainter old) =>
      old.cameras != cameras || old.palette != palette;
}

/// Access-control door with reader, lock and controller.
class AccessControlVisual extends StatelessWidget {
  final int doors;
  final int readers;
  final int locks;
  final double height;
  final String? semanticsLabel;

  const AccessControlVisual({
    super.key,
    required this.doors,
    required this.readers,
    required this.locks,
    this.height = 180,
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
            painter: _AccessPainter(
              doors: doors,
              readers: readers,
              locks: locks,
              palette: VisualPalette.of(context),
            ),
            size: Size.infinite,
          ),
        ),
      ),
    );
  }
}

class _AccessPainter extends CustomPainter {
  final int doors;
  final int readers;
  final int locks;
  final VisualPalette palette;
  final VisualTextPainter _text = VisualTextPainter();

  _AccessPainter({
    required this.doors,
    required this.readers,
    required this.locks,
    required this.palette,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final door = Rect.fromLTWH(
        size.width * 0.30, 16, size.width * 0.30, size.height - 52);
    canvas.drawRect(door, _fill(palette.surfaceMuted));
    canvas.drawRect(door, _stroke(palette.text, 1.8));
    canvas.drawLine(
        door.topLeft, door.bottomRight, _stroke(palette.outline, 1));
    canvas.drawCircle(
        door.centerRight + const Offset(-12, 0), 5, _fill(palette.text));
    final lock =
        Rect.fromLTWH(door.left + 8, door.top + 12, door.width - 16, 14);
    canvas.drawRect(lock, _fill(palette.warning));
    canvas.drawRect(lock, _stroke(palette.text, 1.2));
    _text.draw(
      canvas,
      "LOCK",
      lock.center,
      color: palette.text,
      fontSize: 9,
      fontWeight: FontWeight.w800,
      align: TextAlign.center,
      maxWidth: lock.width,
    );

    final reader = RRect.fromRectAndRadius(
      Rect.fromLTWH(size.width * 0.66, size.height * 0.34, 34, 52),
      const Radius.circular(5),
    );
    canvas.drawRRect(reader, _fill(palette.primary.withValues(alpha: 0.18)));
    canvas.drawRRect(reader, _stroke(palette.primary, 1.6));
    canvas.drawCircle(
        reader.center + const Offset(0, -10), 8, _fill(palette.lightGlow));
    canvas.drawCircle(
        reader.center + const Offset(0, -10), 8, _stroke(palette.text, 1.2));
    _text.draw(
      canvas,
      "RFID",
      reader.center + const Offset(0, 14),
      color: palette.text,
      fontSize: 9,
      fontWeight: FontWeight.w700,
      align: TextAlign.center,
      maxWidth: 32,
    );

    final controller = RRect.fromRectAndRadius(
      Rect.fromLTWH(14, size.height * 0.36, 62, 42),
      const Radius.circular(6),
    );
    canvas.drawRRect(controller, _fill(palette.surfaceMuted));
    canvas.drawRRect(controller, _stroke(palette.text, 1.5));
    _text.draw(
      canvas,
      "CTRL",
      controller.center,
      color: palette.text,
      fontSize: 10,
      fontWeight: FontWeight.w800,
      align: TextAlign.center,
      maxWidth: 58,
    );
    canvas.drawLine(Offset(controller.right, controller.center.dy),
        Offset(door.left, door.center.dy), _stroke(palette.primary, 1.6));
    canvas.drawLine(Offset(door.right, door.center.dy),
        Offset(reader.left, reader.center.dy), _stroke(palette.primary, 1.6));
    _text.draw(
      canvas,
      "$doors doors · $readers readers · $locks locks",
      Offset(size.width / 2, size.height - 12),
      color: palette.mutedText,
      fontSize: 11,
      align: TextAlign.center,
      maxWidth: size.width - 16,
    );
  }

  @override
  bool shouldRepaint(_AccessPainter old) =>
      old.doors != doors ||
      old.readers != readers ||
      old.locks != locks ||
      old.palette != palette;
}

/// Structured-cabling channel: PSE -> horizontal cable -> PD.
class StructuredCablingVisual extends StatelessWidget {
  final double channelLengthM;
  final double? pdVoltageV;
  final double? pdPowerW;
  final double height;
  final String? semanticsLabel;

  const StructuredCablingVisual({
    super.key,
    required this.channelLengthM,
    this.pdVoltageV,
    this.pdPowerW,
    this.height = 150,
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
            painter: _CablingPainter(
              channelLengthM: channelLengthM,
              pdVoltageV: pdVoltageV,
              pdPowerW: pdPowerW,
              palette: VisualPalette.of(context),
            ),
            size: Size.infinite,
          ),
        ),
      ),
    );
  }
}

class _CablingPainter extends CustomPainter {
  final double channelLengthM;
  final double? pdVoltageV;
  final double? pdPowerW;
  final VisualPalette palette;
  final VisualTextPainter _text = VisualTextPainter();

  _CablingPainter({
    required this.channelLengthM,
    required this.pdVoltageV,
    required this.pdPowerW,
    required this.palette,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height * 0.48;
    final pse = RRect.fromRectAndRadius(
      Rect.fromLTWH(12, y - 28, 64, 56),
      const Radius.circular(6),
    );
    canvas.drawRRect(pse, _fill(palette.surfaceMuted));
    canvas.drawRRect(pse, _stroke(palette.text, 1.6));
    _text.draw(
      canvas,
      "PSE",
      pse.center + const Offset(0, -8),
      color: palette.text,
      fontSize: 12,
      fontWeight: FontWeight.w800,
      align: TextAlign.center,
      maxWidth: 58,
    );
    _text.draw(
      canvas,
      "switch",
      pse.center + const Offset(0, 10),
      color: palette.mutedText,
      fontSize: 9,
      align: TextAlign.center,
      maxWidth: 58,
    );

    final pd = RRect.fromRectAndRadius(
      Rect.fromLTWH(size.width - 76, y - 28, 64, 56),
      const Radius.circular(6),
    );
    canvas.drawRRect(pd, _fill(palette.primary.withValues(alpha: 0.16)));
    canvas.drawRRect(pd, _stroke(palette.primary, 1.6));
    _text.draw(
      canvas,
      "PD",
      pd.center + const Offset(0, -8),
      color: palette.text,
      fontSize: 12,
      fontWeight: FontWeight.w800,
      align: TextAlign.center,
      maxWidth: 58,
    );
    _text.draw(
      canvas,
      pdVoltageV == null ? "device" : "${pdVoltageV!.toStringAsFixed(1)} V",
      pd.center + const Offset(0, 10),
      color: palette.mutedText,
      fontSize: 9,
      align: TextAlign.center,
      maxWidth: 58,
    );

    final x1 = pse.right;
    final x2 = pd.left;
    for (var i = 0; i < 4; i++) {
      final yy = y - 12 + i * 8;
      canvas.drawLine(Offset(x1, yy), Offset(x2, yy),
          _stroke(palette.phase(["L1", "L2", "L3", "N"][i]), 1.6));
    }
    _text.draw(
      canvas,
      "channel ${channelLengthM.toStringAsFixed(0)} m / 100 m",
      Offset((x1 + x2) / 2, y - 30),
      color: channelLengthM > 100 ? palette.error : palette.text,
      fontSize: 11,
      fontWeight: FontWeight.w700,
      align: TextAlign.center,
      maxWidth: x2 - x1,
    );
    if (pdPowerW != null) {
      _text.draw(
        canvas,
        "PD ${pdPowerW!.toStringAsFixed(1)} W",
        Offset((x1 + x2) / 2, y + 32),
        color: palette.mutedText,
        fontSize: 10.5,
        align: TextAlign.center,
        maxWidth: x2 - x1,
      );
    }
  }

  @override
  bool shouldRepaint(_CablingPainter old) =>
      old.channelLengthM != channelLengthM ||
      old.pdVoltageV != pdVoltageV ||
      old.pdPowerW != pdPowerW ||
      old.palette != palette;
}

/// Test-instrument illustration for site-testing results.
class TestInstrumentVisual extends StatelessWidget {
  final String kind; // insulation | loop | rcd | earth | continuity
  final bool passed;
  final double height;
  final String? semanticsLabel;

  const TestInstrumentVisual({
    super.key,
    required this.kind,
    required this.passed,
    this.height = 150,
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
            painter: _TestInstrumentPainter(
              kind: kind,
              passed: passed,
              palette: VisualPalette.of(context),
            ),
            size: Size.infinite,
          ),
        ),
      ),
    );
  }
}

class _TestInstrumentPainter extends CustomPainter {
  final String kind;
  final bool passed;
  final VisualPalette palette;
  final VisualTextPainter _text = VisualTextPainter();

  _TestInstrumentPainter({
    required this.kind,
    required this.passed,
    required this.palette,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final meter = RRect.fromRectAndRadius(
      Rect.fromLTWH(size.width * 0.36, 14, size.width * 0.28, size.height - 42),
      const Radius.circular(10),
    );
    canvas.drawRRect(meter, _fill(palette.surfaceMuted));
    canvas.drawRRect(meter, _stroke(palette.text, 1.7));
    final screen =
        Rect.fromLTWH(meter.left + 10, meter.top + 12, meter.width - 20, 34);
    canvas.drawRect(screen, _fill(palette.lightGlow.withValues(alpha: 0.75)));
    canvas.drawRect(screen, _stroke(palette.text, 1.2));
    _text.draw(
      canvas,
      passed ? "PASS" : "CHECK",
      screen.center,
      color: passed ? palette.success : palette.error,
      fontSize: 13,
      fontWeight: FontWeight.w800,
      align: TextAlign.center,
      maxWidth: screen.width,
    );
    canvas.drawCircle(
      Offset(meter.center.dx, meter.top + 78),
      16,
      _stroke(palette.text, 1.5),
    );
    canvas.drawLine(
      Offset(meter.center.dx, meter.top + 78),
      Offset(meter.center.dx + 10, meter.top + 68),
      _stroke(palette.primary, 2),
    );

    final leftProbe = Offset(size.width * 0.16, size.height * 0.72);
    final rightProbe = Offset(size.width * 0.84, size.height * 0.72);
    canvas.drawLine(Offset(meter.left + 12, meter.bottom - 10), leftProbe,
        _stroke(palette.phase("L1"), 2));
    canvas.drawLine(Offset(meter.right - 12, meter.bottom - 10), rightProbe,
        _stroke(palette.phase("L3"), 2));
    canvas.drawCircle(leftProbe, 5, _fill(palette.phase("L1")));
    canvas.drawCircle(rightProbe, 5, _fill(palette.phase("L3")));

    if (kind == "earth") {
      canvas.drawLine(
          Offset(rightProbe.dx, rightProbe.dy),
          Offset(rightProbe.dx, rightProbe.dy + 18),
          _stroke(palette.copper, 3));
      canvas.drawLine(
          Offset(rightProbe.dx - 14, rightProbe.dy + 18),
          Offset(rightProbe.dx + 14, rightProbe.dy + 18),
          _stroke(palette.text, 1.4));
    } else if (kind == "rcd") {
      final rcd = Rect.fromLTWH(leftProbe.dx - 16, leftProbe.dy - 34, 32, 28);
      canvas.drawRect(rcd, _fill(palette.surface));
      canvas.drawRect(rcd, _stroke(palette.text, 1.4));
      _text.draw(
        canvas,
        "RCD",
        rcd.center,
        color: palette.text,
        fontSize: 9,
        fontWeight: FontWeight.w800,
        align: TextAlign.center,
        maxWidth: 30,
      );
    } else if (kind == "loop" || kind == "continuity") {
      canvas.drawArc(
        Rect.fromCenter(
          center: Offset(size.width / 2, size.height * 0.76),
          width: size.width * 0.58,
          height: 34,
        ),
        0,
        pi,
        false,
        _stroke(palette.primary.withValues(alpha: 0.55), 1.6),
      );
    }
  }

  @override
  bool shouldRepaint(_TestInstrumentPainter old) =>
      old.kind != kind || old.passed != passed || old.palette != palette;
}
