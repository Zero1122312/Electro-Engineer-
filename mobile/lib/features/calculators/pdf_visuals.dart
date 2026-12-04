import "dart:math";
import "dart:ui" show Offset;

import "package:pdf/pdf.dart";
import "package:pdf/widgets.dart" as pw;

import "../../core/calc/calc_result.dart";
import "../../core/l10n/app_strings.dart";
import "../panels/widgets/panel_front_layout.dart";

/// PDF counterparts of the in-app visual language.
///
/// Diagrams are drawn with the pdf package's vector primitives
/// (CustomPaint + positioned text), so reports stay crisp and small.
/// Coordinates in [_Draw] are top-left based for readability; the
/// helper converts to PDF's bottom-left origin.
const double _pdfWidth = 500;

PdfColor _phasePdfColor(String phase) => switch (phase.toUpperCase()) {
      "L1" => PdfColor(0.83, 0.18, 0.18),
      "L2" => PdfColor(0.98, 0.66, 0.15),
      "L3" => PdfColor(0.08, 0.40, 0.75),
      "PE" => PdfColor(0.18, 0.49, 0.20),
      "N" => PdfColor(0.38, 0.49, 0.55),
      _ => PdfColors.grey600,
    };

class _Draw {
  final PdfGraphics c;
  final double w;
  final double h;
  _Draw(this.c, PdfPoint size)
      : w = size.x,
        h = size.y;

  double _y(double top) => h - top;

  void line(double x1, double y1, double x2, double y2, PdfColor color,
      [double width = 1.2]) {
    c.setStrokeColor(color);
    c.setLineWidth(width);
    c.drawLine(x1, _y(y1), x2, _y(y2));
    c.strokePath();
  }

  void dashedLine(double x1, double y1, double x2, double y2, PdfColor color) {
    c.setStrokeColor(color);
    c.setLineWidth(1.2);
    c.setLineDashPattern([6, 4]);
    c.drawLine(x1, _y(y1), x2, _y(y2));
    c.strokePath();
    c.setLineDashPattern();
  }

  void rect(double x, double y, double rw, double rh,
      {PdfColor? fill, PdfColor? stroke, double width = 1}) {
    if (fill != null) {
      c.setFillColor(fill);
      c.drawRect(x, _y(y + rh), rw, rh);
      c.fillPath();
    }
    if (stroke != null) {
      c.setStrokeColor(stroke);
      c.setLineWidth(width);
      c.drawRect(x, _y(y + rh), rw, rh);
      c.strokePath();
    }
  }

  void circle(double cx, double cy, double r,
      {PdfColor? fill, PdfColor? stroke, double width = 1}) {
    if (fill != null) {
      c.setFillColor(fill);
      c.drawEllipse(cx, _y(cy), r, r);
      c.fillPath();
    }
    if (stroke != null) {
      c.setStrokeColor(stroke);
      c.setLineWidth(width);
      c.drawEllipse(cx, _y(cy), r, r);
      c.strokePath();
    }
  }

  void ellipse(double cx, double cy, double rx, double ry,
      {PdfColor? fill, PdfColor? stroke, double width = 1}) {
    if (fill != null) {
      c.setFillColor(fill);
      c.drawEllipse(cx, _y(cy), rx, ry);
      c.fillPath();
    }
    if (stroke != null) {
      c.setStrokeColor(stroke);
      c.setLineWidth(width);
      c.drawEllipse(cx, _y(cy), rx, ry);
      c.strokePath();
    }
  }

  void polyline(List<Offset> points, PdfColor color, [double width = 2]) {
    if (points.length < 2) return;
    c.setStrokeColor(color);
    c.setLineWidth(width);
    c.moveTo(points.first.dx, _y(points.first.dy));
    for (final p in points.skip(1)) {
      c.lineTo(p.dx, _y(p.dy));
    }
    c.strokePath();
  }

  void polygon(List<Offset> points, PdfColor fill, PdfColor stroke) {
    if (points.length < 3) return;
    c.setFillColor(fill);
    c.moveTo(points.first.dx, _y(points.first.dy));
    for (final p in points.skip(1)) {
      c.lineTo(p.dx, _y(p.dy));
    }
    c.closePath();
    c.fillPath();
    c.setStrokeColor(stroke);
    c.setLineWidth(1.6);
    c.moveTo(points.first.dx, _y(points.first.dy));
    for (final p in points.skip(1)) {
      c.lineTo(p.dx, _y(p.dy));
    }
    c.closePath();
    c.strokePath();
  }
}

class _PdfVisuals {
  final CalcResult result;
  final AppStrings s;
  final pw.Font font;
  final pw.Font fontBold;
  final pw.TextDirection dir;

  _PdfVisuals(this.result, this.s, this.font, this.fontBold, this.dir);

  pw.TextStyle _style(double size, {bool bold = false, PdfColor? color}) =>
      pw.TextStyle(
        font: bold ? fontBold : font,
        fontSize: size,
        color: color ?? PdfColors.black,
      );

  pw.Widget _text(String text, double size,
          {bool bold = false, PdfColor? color, bool ltr = true}) =>
      pw.Text(
        text,
        textDirection: ltr ? pw.TextDirection.ltr : dir,
        style: _style(size, bold: bold, color: color),
      );

  double? _v(String key) => result.values[key];
  double _num(String key, [double fallback = 0]) =>
      result.values[key] ?? fallback;

  List<double> _numbersIn(String? text) {
    if (text == null) return const [];
    return RegExp(r"-?\d+(?:\.\d+)?")
        .allMatches(text.replaceAll(",", "."))
        .map((m) => double.parse(m.group(0)!))
        .toList();
  }

  double? _inputNum(String key, {int index = 0}) {
    final nums = _numbersIn(result.inputs[key]);
    return index < nums.length ? nums[index] : null;
  }

  int _phases() {
    final p = _inputNum("Phases") ?? _inputNum("System");
    if (p != null) return p.round().clamp(1, 3);
    return result.inputs["System"]?.contains("1ph") == true ? 1 : 3;
  }

  String _fmt(double v, [int d = 1]) => v.toStringAsFixed(d);

  pw.Widget _heading(String key) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 10, bottom: 6),
        child: pw.Text(
          s.t(key),
          textDirection: dir,
          style: _style(13, bold: true),
        ),
      );

  pw.Widget _bars(
    List<(String, double, String, PdfColor)> bars, {
    double? marker,
    String? markerLabel,
  }) {
    if (bars.isEmpty) return pw.SizedBox();
    final maxValue = bars.map((b) => b.$2.abs()).fold<double>(0, max);
    final scale = max(maxValue, marker?.abs() ?? 0);
    final scaleMax = scale <= 0 ? 1.0 : scale;
    const plotW = 300.0;
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        for (final bar in bars)
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 3),
            child: pw.Row(
              children: [
                pw.SizedBox(
                  width: 110,
                  child: _text(bar.$1, 9, bold: true, ltr: false),
                ),
                pw.SizedBox(
                  width: plotW,
                  height: 16,
                  child: pw.Stack(
                    children: [
                      pw.Container(
                          width: plotW, height: 12, color: PdfColors.grey200),
                      pw.Container(
                        width: max(
                            2, plotW * (bar.$2.abs() / scaleMax).clamp(0, 1)),
                        height: 12,
                        color: bar.$4,
                      ),
                      if (marker != null)
                        pw.Positioned(
                          left: plotW * (marker.abs() / scaleMax).clamp(0, 1),
                          top: -2,
                          child: pw.Container(
                              width: 2, height: 16, color: PdfColors.amber700),
                        ),
                    ],
                  ),
                ),
                pw.SizedBox(width: 6),
                _text(bar.$3, 9),
              ],
            ),
          ),
        if (markerLabel != null)
          pw.Padding(
            padding: const pw.EdgeInsets.only(left: 110, top: 2),
            child: _text(markerLabel, 8, color: PdfColors.grey700),
          ),
      ],
    );
  }

  pw.Widget _cableSection(double sizeMm2, {double? peSizeMm2}) {
    final phases = _phases();
    final material = result.inputs["Material"] ?? "Cu";
    final insulation = result.inputs["Insulation"] ?? "PVC";
    final conductor = material.toLowerCase().startsWith("al")
        ? PdfColors.blueGrey300
        : PdfColor(0.72, 0.45, 0.20);
    final cores = phases == 3
        ? <(String, double, double)>[
            ("L1", 92, 48),
            ("L2", 142, 48),
            ("L3", 92, 98),
            ("N", 142, 98),
            ("PE", 117, 73),
          ]
        : <(String, double, double)>[
            ("L1", 98, 58),
            ("N", 136, 58),
            ("PE", 117, 96),
          ];
    return pw.SizedBox(
      width: _pdfWidth,
      height: 170,
      child: pw.Stack(
        children: [
          pw.Positioned(
            left: 42,
            top: 10,
            child: pw.Container(
              width: 150,
              height: 150,
              decoration: pw.BoxDecoration(
                shape: pw.BoxShape.circle,
                color: PdfColors.grey100,
                border: pw.Border.all(color: PdfColors.black, width: 1.4),
              ),
            ),
          ),
          for (final core in cores)
            pw.Positioned(
              left: core.$2,
              top: core.$3,
              child: pw.Container(
                width: 34,
                height: 34,
                decoration: pw.BoxDecoration(
                  shape: pw.BoxShape.circle,
                  color: conductor,
                  border:
                      pw.Border.all(color: _phasePdfColor(core.$1), width: 4),
                ),
                alignment: pw.Alignment.center,
                child: _text(core.$1, 8, bold: true, color: PdfColors.white),
              ),
            ),
          pw.Positioned(
            left: 220,
            top: 42,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                _text("${_fmt(sizeMm2, sizeMm2 % 1 == 0 ? 0 : 1)} mm²", 16,
                    bold: true),
                _text("$material · $insulation", 11, color: PdfColors.grey700),
                _text(phases == 3 ? "3φ + N + PE" : "1φ + N + PE", 11,
                    color: PdfColors.grey700),
                if (peSizeMm2 != null)
                  _text("PE ${_fmt(peSizeMm2, peSizeMm2 % 1 == 0 ? 0 : 1)} mm²",
                      11,
                      color: PdfColors.grey700),
              ],
            ),
          ),
        ],
      ),
    );
  }

  pw.Widget _voltageProfile({
    required double sourceV,
    required double dropV,
    required double lengthM,
    required double? limitPct,
  }) {
    final endV = sourceV - dropV;
    final threshold = limitPct == null ? null : sourceV * (1 - limitPct / 100);
    const height = 170.0;
    const left = 52.0;
    const right = 470.0;
    const top = 22.0;
    const bottom = 132.0;
    final minV = min(endV, threshold ?? endV) - max(2, sourceV * 0.02);
    final maxV = sourceV + max(2, sourceV * 0.02);
    double py(double v) => top + (maxV - v) / (maxV - minV) * (bottom - top);
    return pw.SizedBox(
      width: _pdfWidth,
      height: height,
      child: pw.Stack(
        children: [
          pw.CustomPaint(
            size: const PdfPoint(_pdfWidth, height),
            painter: (canvas, size) {
              final d = _Draw(canvas, size);
              d.line(left, top, left, bottom, PdfColors.grey600);
              d.line(left, bottom, right, bottom, PdfColors.grey600);
              if (threshold != null) {
                d.dashedLine(left, py(threshold), right, py(threshold),
                    PdfColors.red700);
              }
              d.polyline(
                [Offset(left, py(sourceV)), Offset(right, py(endV))],
                PdfColor(0, 0.41, 0.36),
                2.4,
              );
              d.circle(left, py(sourceV), 3.5, fill: PdfColor(0, 0.41, 0.36));
              d.circle(right, py(endV), 3.5, fill: PdfColor(0, 0.41, 0.36));
            },
          ),
          pw.Positioned(
              left: 4,
              top: py(sourceV) - 6,
              child: _text("${_fmt(sourceV, 0)} V", 9)),
          pw.Positioned(
              left: right - 54,
              top: py(endV) - 16,
              child: _text("${_fmt(endV, 1)} V", 9, bold: true)),
          if (limitPct != null)
            pw.Positioned(
              left: right - 70,
              top: py(threshold!) + 4,
              child:
                  _text("-${_fmt(limitPct, 1)}%", 9, color: PdfColors.red700),
            ),
          pw.Positioned(
              left: left,
              top: bottom + 8,
              child: _text("0 m", 9, color: PdfColors.grey700)),
          pw.Positioned(
              left: right - 46,
              top: bottom + 8,
              child:
                  _text("${_fmt(lengthM, 0)} m", 9, color: PdfColors.grey700)),
        ],
      ),
    );
  }

  pw.Widget _lineChart({
    required List<Offset> dataPoints,
    required String xLabel,
    required String yLabel,
    double? thresholdY,
    double height = 170,
  }) {
    if (dataPoints.isEmpty) return pw.SizedBox();
    var minX = dataPoints.map((p) => p.dx).reduce(min);
    var maxX = dataPoints.map((p) => p.dx).reduce(max);
    var minY = dataPoints.map((p) => p.dy).reduce(min);
    var maxY = dataPoints.map((p) => p.dy).reduce(max);
    if (thresholdY != null) {
      minY = min(minY, thresholdY);
      maxY = max(maxY, thresholdY);
    }
    if (maxX <= minX) maxX = minX + 1;
    if (maxY <= minY) maxY = minY + 1;
    const left = 52.0;
    const right = 470.0;
    const top = 18.0;
    final bottom = height - 34;
    double px(double x) => left + (x - minX) / (maxX - minX) * (right - left);
    double py(double y) => top + (maxY - y) / (maxY - minY) * (bottom - top);
    final points = [for (final p in dataPoints) Offset(px(p.dx), py(p.dy))];
    return pw.SizedBox(
      width: _pdfWidth,
      height: height,
      child: pw.Stack(
        children: [
          pw.CustomPaint(
            size: PdfPoint(_pdfWidth, height),
            painter: (canvas, size) {
              final d = _Draw(canvas, size);
              d.line(left, top, left, bottom, PdfColors.grey600);
              d.line(left, bottom, right, bottom, PdfColors.grey600);
              if (thresholdY != null) {
                d.dashedLine(left, py(thresholdY), right, py(thresholdY),
                    PdfColors.red700);
              }
              d.polyline(points, PdfColor(0, 0.41, 0.36), 2.2);
            },
          ),
          pw.Positioned(
              left: 4,
              top: top,
              child: _text(yLabel, 9, color: PdfColors.grey700)),
          pw.Positioned(
              left: right - 70,
              top: bottom + 8,
              child: _text(xLabel, 9, color: PdfColors.grey700)),
          pw.Positioned(
              left: 4,
              top: bottom - 8,
              child: _text(_fmt(minY, 2), 8, color: PdfColors.grey700)),
          pw.Positioned(
              left: 4,
              top: top + 12,
              child: _text(_fmt(maxY, 2), 8, color: PdfColors.grey700)),
        ],
      ),
    );
  }

  List<Offset> _batteryPoints(double totalHours, {double alarmFraction = 0}) {
    final total = max(totalHours, 0.1);
    return [
      for (var i = 0; i <= 24; i++)
        () {
          final f = i / 24;
          double v;
          if (alarmFraction > 0 && f > 1 - alarmFraction) {
            final af = (f - (1 - alarmFraction)) / alarmFraction;
            v = 96 - 13 * pow(af, 1.6).toDouble();
          } else {
            v = 100 - 4 * f - 2 * pow(f, 3).toDouble();
          }
          return Offset(total * f, v);
        }()
    ];
  }

  pw.Widget _faultChart() {
    final ik = _num("ik_ka", _num("ik_3ph_ka"));
    final ip = _num("ip_ka", sqrt(2) * ik);
    final kappa = _num("kappa", 1.4);
    final symPeak = sqrt(2) * ik;
    final points = <Offset>[];
    for (var i = 0; i <= 40; i++) {
      final t = i * 0.003;
      final wave =
          sin(2 * pi * 50 * t - 1.15) + max(0.0, kappa - 1) * exp(-t / 0.045);
      points.add(Offset(t, min(symPeak * wave.abs(), max(ip, symPeak))));
    }
    return _lineChart(dataPoints: points, xLabel: "s", yLabel: "kA");
  }

  pw.Widget _powerTriangle() {
    final p = _inputNum("Load") ?? 0;
    final q1 = _num("q1_kvar");
    final q2 = _num("q2_kvar");
    const height = 190.0;
    final origin = const Offset(70, 142);
    final maxQ = max(max(q1.abs(), q2.abs()), max(p.abs() * 0.2, 1));
    final sx = 330 / max(p.abs(), 1);
    final sy = 105 / maxQ;
    Offset point(double pp, double q) =>
        Offset(origin.dx + pp * sx, origin.dy - q * sy);
    return pw.SizedBox(
      width: _pdfWidth,
      height: height,
      child: pw.Stack(
        children: [
          pw.CustomPaint(
            size: const PdfPoint(_pdfWidth, height),
            painter: (canvas, size) {
              final d = _Draw(canvas, size);
              d.line(origin.dx, origin.dy, 470, origin.dy, PdfColors.grey600);
              d.line(origin.dx, origin.dy, origin.dx, 18, PdfColors.grey600);
              d.polygon(
                [origin, point(p, 0), point(p, q1)],
                PdfColor(0.98, 0.88, 0.88),
                PdfColors.red700,
              );
              d.polygon(
                [origin, point(p, 0), point(p, q2)],
                PdfColor(0.88, 0.95, 0.89),
                PdfColors.green700,
              );
            },
          ),
          pw.Positioned(
              left: point(p, q1).dx + 6,
              top: point(p, q1).dy,
              child: _text("Q1 ${_fmt(q1, 1)}", 9,
                  color: PdfColors.red700, bold: true)),
          pw.Positioned(
              left: point(p, q2).dx + 6,
              top: point(p, q2).dy,
              child: _text("Q2 ${_fmt(q2, 1)}", 9,
                  color: PdfColors.green700, bold: true)),
          pw.Positioned(
              left: 170,
              top: origin.dy + 8,
              child: _text("P ${_fmt(p, 1)} kW", 10, bold: true)),
        ],
      ),
    );
  }

  pw.Widget _earthing() {
    final rodNums = _numbersIn(result.inputs["Rod"]);
    final rodLength = rodNums.isNotEmpty ? rodNums.first : 3.0;
    final rodCount =
        (rodNums.length >= 3 ? rodNums.last : _num("required_rods", 1))
            .round()
            .clamp(1, 8);
    const height = 180.0;
    return pw.SizedBox(
      width: _pdfWidth,
      height: height,
      child: pw.Stack(
        children: [
          pw.CustomPaint(
            size: const PdfPoint(_pdfWidth, height),
            painter: (canvas, size) {
              final d = _Draw(canvas, size);
              d.rect(12, 42, 476, 34, fill: PdfColor(0.91, 0.85, 0.80));
              d.rect(12, 76, 476, 42, fill: PdfColor(0.85, 0.78, 0.72));
              d.rect(12, 118, 476, 44, fill: PdfColor(0.74, 0.63, 0.55));
              d.line(8, 42, 492, 42, PdfColors.black, 1.8);
              for (var i = 0; i < rodCount; i++) {
                final x =
                    rodCount == 1 ? 210.0 : 110 + 280 * i / (rodCount - 1);
                for (var r = 1; r <= 3; r++) {
                  d.ellipse(x, 142, r * 22, r * 10,
                      stroke: PdfColor(0, 0.41, 0.36));
                }
                d.line(x, 34, x, 142, PdfColor(0.72, 0.45, 0.20), 4);
                d.circle(x, 34, 4,
                    fill: PdfColors.amber700, stroke: PdfColors.black);
              }
            },
          ),
          pw.Positioned(
              left: 170,
              top: 6,
              child:
                  _text("Ra ${_fmt(_num("r_rods_ohm"), 2)} Ω", 11, bold: true)),
          pw.Positioned(
              left: 160,
              top: 150,
              child: _text("L = ${_fmt(rodLength, 1)} m × $rodCount", 10,
                  bold: true)),
          pw.Positioned(
              left: 420,
              top: 52,
              child: _text("topsoil", 8, color: PdfColors.grey700)),
          pw.Positioned(
              left: 420,
              top: 92,
              child: _text("clay", 8, color: PdfColors.grey700)),
          pw.Positioned(
              left: 420,
              top: 132,
              child: _text("moist", 8, color: PdfColors.grey700)),
        ],
      ),
    );
  }

  pw.Widget _batteryBlocks(int blocks, int strings, String label) {
    final cols = blocks.clamp(1, 12);
    final rows = strings.clamp(1, 5);
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        for (var r = 0; r < rows; r++)
          pw.Row(
            children: [
              for (var c = 0; c < cols; c++)
                pw.Container(
                  width: 34,
                  height: 24,
                  margin: const pw.EdgeInsets.all(2),
                  decoration: pw.BoxDecoration(
                    color: PdfColors.green50,
                    border: pw.Border.all(color: PdfColors.green700),
                    borderRadius: pw.BorderRadius.circular(3),
                  ),
                  alignment: pw.Alignment.center,
                  child: _text("12V", 8, bold: true),
                ),
            ],
          ),
        pw.SizedBox(height: 4),
        _text(label, 9, color: PdfColors.grey700),
      ],
    );
  }

  (double, double) _roomDims() {
    final d = result.details;
    final length = (d["length_m"] as num?)?.toDouble();
    final width = (d["width_m"] as num?)?.toDouble();
    if (length != null && width != null) return (length, width);
    final nums = _numbersIn(result.inputs["Room"]);
    return nums.length >= 2 ? (nums[0], nums[1]) : (6, 4);
  }

  List<(double, double)> _positions() {
    final raw = result.details["positions"];
    if (raw is List) {
      return [
        for (final p in raw)
          if (p is List && p.length >= 2)
            (((p[0] as num).toDouble()), ((p[1] as num).toDouble()))
      ];
    }
    final (length, width) = _roomDims();
    final rows = max(1, _num("rows", 1).round());
    final cols = max(1, _num("cols", 1).round());
    return [
      for (var r = 0; r < rows; r++)
        for (var c = 0; c < cols; c++)
          ((c + 0.5) * length / cols, (r + 0.5) * width / rows)
    ];
  }

  pw.Widget _roomPlan() {
    final (length, width) = _roomDims();
    return pdfRoomPlan(
      lengthM: length,
      widthM: width,
      positions: _positions(),
      wallMarginM: (result.details["wall_margin_m"] as num?)?.toDouble() ?? 0,
      font: font,
      fontBold: fontBold,
    );
  }

  pw.Widget _sourceBars() {
    return _bars([
      (
        s.t("val_selected_kva"),
        _num("selected_kva"),
        "${_fmt(_num("selected_kva"), 0)} kVA",
        PdfColors.green700
      ),
      (
        s.t("val_loading"),
        _num("loading_pct"),
        "${_fmt(_num("loading_pct"), 1)}%",
        PdfColor(0, 0.41, 0.36)
      ),
    ]);
  }

  pw.Widget build() {
    final children = <pw.Widget>[_heading("vis_diagram")];
    switch (result.calculator) {
      case "cable_sizing":
        children.add(_heading("vis_cable_coordination"));
        if (_v("size_mm2") != null)
          children.add(_cableSection(_num("size_mm2")));
        children.add(_bars([
          ("Ib", _num("ib_a"), "${_fmt(_num("ib_a"), 1)} A", PdfColors.blue700),
          (
            "In",
            _num("in_a"),
            "${_fmt(_num("in_a"), 0)} A",
            PdfColors.amber700
          ),
          (
            "Iz",
            _num("iz_a"),
            "${_fmt(_num("iz_a"), 1)} A",
            PdfColors.green700
          ),
        ], marker: _v("in_a"), markerLabel: "In"));
        children.add(_heading("vis_voltage_profile"));
        children.add(_voltageProfile(
          sourceV: _inputNum("V") ?? 400,
          dropV: _num("vd_v"),
          lengthM: _inputNum("L") ?? 1,
          limitPct: _inputNum("VD limit") ?? _inputNum("Limit"),
        ));
      case "voltage_drop":
        children.add(_heading("vis_voltage_profile"));
        children.add(_voltageProfile(
          sourceV: _inputNum("V") ?? 400,
          dropV: _num("vd_v"),
          lengthM: _inputNum("L") ?? 1,
          limitPct: _inputNum("Limit"),
        ));
        final size = _inputNum("S");
        if (size != null) children.add(_cableSection(size));
      case "load_schedule":
        children.add(_heading("vis_phase_balance"));
        children.add(_bars([
          (
            "L1",
            _num("l1_kva"),
            "${_fmt(_num("l1_kva"), 2)} kVA",
            _phasePdfColor("L1")
          ),
          (
            "L2",
            _num("l2_kva"),
            "${_fmt(_num("l2_kva"), 2)} kVA",
            _phasePdfColor("L2")
          ),
          (
            "L3",
            _num("l3_kva"),
            "${_fmt(_num("l3_kva"), 2)} kVA",
            _phasePdfColor("L3")
          ),
        ],
            marker: (_num("l1_kva") + _num("l2_kva") + _num("l3_kva")) / 3,
            markerLabel: s.t("vis_average")));
      case "lighting":
      case "lighting_point_grid":
      case "lighting_layout":
        children.add(_heading("vis_room_plan"));
        children.add(_roomPlan());
        children.add(_bars([
          (
            "Emin",
            _num("e_min_lux", _num("achieved_lux")),
            "${_fmt(_num("e_min_lux", _num("achieved_lux")), 0)} lx",
            PdfColors.red700
          ),
          (
            "Eavg",
            _num("e_avg_lux", _num("achieved_lux")),
            "${_fmt(_num("e_avg_lux", _num("achieved_lux")), 0)} lx",
            PdfColor(0, 0.41, 0.36)
          ),
          (
            "Emax",
            _num("e_max_lux", _num("achieved_lux")),
            "${_fmt(_num("e_max_lux", _num("achieved_lux")), 0)} lx",
            PdfColors.green700
          ),
        ], marker: _inputNum("E target"), markerLabel: s.t("target_lux")));
      case "emergency_lighting":
        children.add(_heading("vis_battery_discharge"));
        children.add(_lineChart(
          dataPoints: _batteryPoints(_num("duration_h", 1)),
          xLabel: "h",
          yLabel: "%",
          thresholdY: 87,
        ));
      case "fault_level":
      case "panel_design":
        children.add(_heading("vis_fault_decay"));
        children.add(_faultChart());
        if (result.calculator == "panel_design") {
          children.add(_heading("vis_phase_balance"));
          children.add(_bars([
            (
              "L1",
              _num("phase_l1_a"),
              "${_fmt(_num("phase_l1_a"), 1)} A",
              _phasePdfColor("L1")
            ),
            (
              "L2",
              _num("phase_l2_a"),
              "${_fmt(_num("phase_l2_a"), 1)} A",
              _phasePdfColor("L2")
            ),
            (
              "L3",
              _num("phase_l3_a"),
              "${_fmt(_num("phase_l3_a"), 1)} A",
              _phasePdfColor("L3")
            ),
          ]));
        }
      case "transformer_sizing":
      case "generator_sizing":
        children.add(_heading("vis_source_load"));
        children.add(_sourceBars());
        if (result.calculator == "generator_sizing") {
          children.add(_bars([
            (
              s.t("val_running_kva"),
              _num("running_kva"),
              "${_fmt(_num("running_kva"), 1)} kVA",
              PdfColor(0, 0.41, 0.36)
            ),
            (
              s.t("val_starting_kva"),
              _num("starting_kva"),
              "${_fmt(_num("starting_kva"), 1)} kVA",
              PdfColors.amber700
            ),
            (
              s.t("val_peak_kva"),
              _num("peak_kva"),
              "${_fmt(_num("peak_kva"), 1)} kVA",
              PdfColors.red700
            ),
          ], marker: _v("selected_kva"), markerLabel: s.t("val_selected_kva")));
        }
      case "ups_sizing":
        children.add(_heading("vis_source_load"));
        children.add(_sourceBars());
        children.add(_heading("vis_battery_discharge"));
        children.add(_lineChart(
          dataPoints: _batteryPoints((_inputNum("Autonomy") ?? 10) / 60),
          xLabel: "h",
          yLabel: "%",
          thresholdY: 87,
        ));
        children.add(_batteryBlocks(
          _num("blocks_per_string", 1).round(),
          _num("strings", 1).round(),
          "${_fmt(_num("total_blocks"), 0)} × 12 V · ${_fmt(_num("battery_ah"), 1)} Ah",
        ));
      case "pf_correction":
        children.add(_heading("vis_power_triangle"));
        children.add(_powerTriangle());
        children.add(_heading("vis_capacitor_steps"));
        children.add(_bars([
          (
            s.t("vis_before"),
            _num("current_before_a"),
            "${_fmt(_num("current_before_a"), 1)} A",
            PdfColors.red700
          ),
          (
            s.t("vis_after"),
            _num("current_after_a"),
            "${_fmt(_num("current_after_a"), 1)} A",
            PdfColors.green700
          ),
          (
            s.t("val_bank_kvar"),
            _num("bank_kvar"),
            "${_fmt(_num("bank_kvar"), 0)} kvar",
            PdfColor(0, 0.41, 0.36)
          ),
        ]));
      case "earthing":
        children.add(_heading("vis_earthing_diagram"));
        children.add(_earthing());
        children.add(_bars([
          (
            s.t("val_r_rods"),
            _num("r_rods_ohm"),
            "${_fmt(_num("r_rods_ohm"), 2)} Ω",
            PdfColor(0, 0.41, 0.36)
          ),
          if (_inputNum("Target") != null)
            (
              s.t("vis_target"),
              _inputNum("Target")!,
              "${_fmt(_inputNum("Target")!, 1)} Ω",
              PdfColors.green700
            ),
        ], marker: _inputNum("Target"), markerLabel: s.t("vis_target")));
      case "sld_generation":
        children.add(_heading("vis_sld_summary"));
        children.add(_bars([
          (
            s.t("panel_pass"),
            max(0, _num("feeder_count") - _num("failed_feeders")),
            "${_fmt(max(0, _num("feeder_count") - _num("failed_feeders")), 0)}",
            PdfColors.green700
          ),
          (
            s.t("panel_fail"),
            _num("failed_feeders"),
            "${_fmt(_num("failed_feeders"), 0)}",
            PdfColors.red700
          ),
        ]));
      case "detector_layout":
        children.add(_heading("vis_detector_coverage"));
        children.add(_bars([
          (
            s.t("val_area_per_det"),
            _num("area_per_detector_m2"),
            "${_fmt(_num("area_per_detector_m2"), 1)} m²",
            PdfColor(0, 0.41, 0.36)
          ),
          (
            s.t("val_max_area_det"),
            _num("max_area_per_detector_m2"),
            "${_fmt(_num("max_area_per_detector_m2"), 0)} m²",
            PdfColors.green700
          ),
          (
            s.t("val_spacing_x"),
            _num("spacing_x_m"),
            "${_fmt(_num("spacing_x_m"), 1)} m",
            PdfColors.blue700
          ),
          (
            s.t("val_spacing_y"),
            _num("spacing_y_m"),
            "${_fmt(_num("spacing_y_m"), 1)} m",
            PdfColors.red700
          ),
        ], marker: _v("max_spacing_m"), markerLabel: s.t("val_max_spacing")));
      case "fire_loop":
        children.add(_heading("vis_fire_loop"));
        children.add(_bars([
          (
            s.t("val_end_v_normal"),
            _num("end_voltage_normal_v"),
            "${_fmt(_num("end_voltage_normal_v"), 1)} V",
            PdfColors.green700
          ),
          (
            s.t("val_end_v_break"),
            _num("end_voltage_break_v"),
            "${_fmt(_num("end_voltage_break_v"), 1)} V",
            PdfColors.amber700
          ),
          (
            s.t("fe_supply_v"),
            _inputNum("Supply") ?? 24,
            "${_fmt(_inputNum("Supply") ?? 24, 0)} V",
            PdfColor(0, 0.41, 0.36)
          ),
        ]));
      case "fire_battery":
        children.add(_heading("vis_battery_discharge"));
        final standbyNums = _numbersIn(result.inputs["Standby"]);
        final standbyH = standbyNums.isNotEmpty ? standbyNums.first : 24.0;
        final alarmMin = standbyNums.length > 1 ? standbyNums[1] : 30.0;
        children.add(_lineChart(
          dataPoints: _batteryPoints(standbyH + alarmMin / 60,
              alarmFraction: (alarmMin / 60) / (standbyH + alarmMin / 60)),
          xLabel: "h",
          yLabel: "%",
          thresholdY: 87,
        ));
        children.add(_batteryBlocks(
          _num("blocks_per_string", 2).round(),
          _num("strings", 1).round(),
          "${_fmt(_num("selected_ah"), 0)} Ah",
        ));
      case "sounder_coverage":
        children.add(_heading("vis_sounder_coverage"));
        children.add(_bars([
          (
            s.t("val_required_dba"),
            _num("required_dba"),
            "${_fmt(_num("required_dba"), 0)} dB(A)",
            PdfColors.amber700
          ),
          (
            s.t("val_min_spl"),
            _num("min_spl_dba"),
            "${_fmt(_num("min_spl_dba"), 1)} dB(A)",
            PdfColors.green700
          ),
          (
            s.t("val_coverage_radius"),
            _num("coverage_radius_m"),
            "${_fmt(_num("coverage_radius_m"), 1)} m",
            PdfColor(0, 0.41, 0.36)
          ),
        ], marker: _v("required_dba"), markerLabel: s.t("val_required_dba")));
      case "cctv_budget":
        children.add(_heading("vis_cctv_coverage"));
        children.add(_bars([
          (
            "PoE",
            _num("poe_total_w"),
            "${_fmt(_num("poe_total_w"), 1)} W",
            PdfColor(0, 0.41, 0.36)
          ),
          (
            s.t("val_recommended_budget"),
            _num("recommended_budget_w"),
            "${_fmt(_num("recommended_budget_w"), 0)} W",
            PdfColors.green700
          ),
          (
            s.t("val_required_tb"),
            _num("required_storage_tb"),
            "${_fmt(_num("required_storage_tb"), 2)} TB",
            PdfColors.amber700
          ),
        ]));
      case "access_control":
        children.add(_heading("vis_access_diagram"));
        children.add(_bars([
          (
            s.t("val_quiescent_a"),
            _num("quiescent_current_a"),
            "${_fmt(_num("quiescent_current_a"), 2)} A",
            PdfColor(0, 0.41, 0.36)
          ),
          (
            s.t("val_peak_a"),
            _num("peak_current_a"),
            "${_fmt(_num("peak_current_a"), 2)} A",
            PdfColors.red700
          ),
          if (_v("recommended_psu_a") != null)
            (
              s.t("val_recommended_psu"),
              _num("recommended_psu_a"),
              "${_fmt(_num("recommended_psu_a"), 0)} A",
              PdfColors.green700
            ),
        ]));
      case "structured_cabling":
        children.add(_heading("vis_cabling_channel"));
        children.add(_bars([
          (
            s.t("val_channel_length"),
            _num("channel_length_m"),
            "${_fmt(_num("channel_length_m"), 0)} m",
            PdfColor(0, 0.41, 0.36)
          ),
          (
            s.t("val_max_pd_power"),
            _num("max_pd_power_w"),
            "${_fmt(_num("max_pd_power_w"), 1)} W",
            PdfColors.green700
          ),
          if (_v("pse_power_w") != null)
            (
              s.t("val_pse_power"),
              _num("pse_power_w"),
              "${_fmt(_num("pse_power_w"), 1)} W",
              PdfColors.amber700
            ),
        ], marker: 100, markerLabel: "100 m"));
      case "insulation_test":
        children.add(_heading("vis_test_diagram"));
        children.add(_bars([
          (
            s.t("val_min_mohm"),
            _num("min_required_mohm"),
            "${_fmt(_num("min_required_mohm"), 2)} MΩ",
            PdfColors.amber700
          ),
          (
            s.t("val_corrected_mohm"),
            _num("corrected_resistance_mohm"),
            "${_fmt(_num("corrected_resistance_mohm"), 2)} MΩ",
            result.ok ? PdfColors.green700 : PdfColors.red700
          ),
        ], marker: _v("min_required_mohm"), markerLabel: s.t("val_min_mohm")));
      case "loop_impedance_test":
        children.add(_heading("vis_test_diagram"));
        children.add(_bars([
          (
            "Zs",
            _inputNum("Measured Zs") ?? 0,
            "${_fmt(_inputNum("Measured Zs") ?? 0, 3)} Ω",
            result.ok ? PdfColors.green700 : PdfColors.red700
          ),
          (
            s.t("val_zs_80"),
            _num("zs_80pct_limit_ohm"),
            "${_fmt(_num("zs_80pct_limit_ohm"), 3)} Ω",
            PdfColors.amber700
          ),
          (
            s.t("val_zs_max"),
            _num("zs_max_ohm"),
            "${_fmt(_num("zs_max_ohm"), 3)} Ω",
            PdfColor(0, 0.41, 0.36)
          ),
        ], marker: _v("zs_80pct_limit_ohm"), markerLabel: "80%"));
      case "rcd_test":
        children.add(_heading("vis_test_diagram"));
        children.add(_bars([
          if (_v("trip_time_1x_ms") != null)
            (
              s.t("val_trip_1x"),
              _num("trip_time_1x_ms"),
              "${_fmt(_num("trip_time_1x_ms"), 0)} ms",
              PdfColor(0, 0.41, 0.36)
            ),
          (
            s.t("val_limit_1x_max"),
            _num("limit_1x_max_ms"),
            "${_fmt(_num("limit_1x_max_ms"), 0)} ms",
            PdfColors.amber700
          ),
          if (_v("trip_time_5x_ms") != null)
            (
              s.t("val_trip_5x"),
              _num("trip_time_5x_ms"),
              "${_fmt(_num("trip_time_5x_ms"), 0)} ms",
              PdfColors.blue700
            ),
          (
            s.t("val_limit_5x_max"),
            _num("limit_5x_max_ms"),
            "${_fmt(_num("limit_5x_max_ms"), 0)} ms",
            PdfColors.green700
          ),
        ]));
      case "earth_electrode_test":
        children.add(_heading("vis_earthing_diagram"));
        children.add(_bars([
          (
            s.t("val_corrected_ra"),
            _num("corrected_ra_ohm"),
            "${_fmt(_num("corrected_ra_ohm"), 2)} Ω",
            result.ok ? PdfColors.green700 : PdfColors.red700
          ),
          (
            s.t("val_target_ra"),
            _num("target_ra_ohm"),
            "${_fmt(_num("target_ra_ohm"), 1)} Ω",
            PdfColor(0, 0.41, 0.36)
          ),
        ], marker: _v("target_ra_ohm"), markerLabel: s.t("val_target_ra")));
      case "continuity_test":
        children.add(_heading("vis_test_diagram"));
        final conductorNums = _numbersIn(result.inputs["Conductors"]);
        if (conductorNums.isNotEmpty) {
          children.add(_cableSection(conductorNums.first,
              peSizeMm2: conductorNums.length > 1 ? conductorNums[1] : null));
        }
        children.add(_bars([
          (
            "R1",
            _num("r1_ohm"),
            "${_fmt(_num("r1_ohm"), 3)} Ω",
            _phasePdfColor("L1")
          ),
          (
            "R2",
            _num("r2_ohm"),
            "${_fmt(_num("r2_ohm"), 3)} Ω",
            _phasePdfColor("PE")
          ),
          (
            s.t("val_expected_r1r2"),
            _num("expected_r1r2_ohm"),
            "${_fmt(_num("expected_r1r2_ohm"), 3)} Ω",
            PdfColor(0, 0.41, 0.36)
          ),
          if (_v("measured_ohm") != null)
            (
              s.t("val_measured"),
              _num("measured_ohm"),
              "${_fmt(_num("measured_ohm"), 3)} Ω",
              result.ok ? PdfColors.green700 : PdfColors.red700
            ),
        ]));
      case "test_session":
      case "commissioning_checklist":
        children.add(_heading("vis_test_summary"));
        children.add(_bars([
          (
            s.t("val_passed_records"),
            _num("passed_records", _num("visual_items")),
            "${_fmt(_num("passed_records", _num("visual_items")), 0)}",
            PdfColors.green700
          ),
          (
            s.t("val_failed_records"),
            _num("failed_records", _num("test_items")),
            "${_fmt(_num("failed_records", _num("test_items")), 0)}",
            PdfColors.red700
          ),
          (
            s.t("val_total_records"),
            _num("total_records", _num("total_items")),
            "${_fmt(_num("total_records", _num("total_items")), 0)}",
            PdfColor(0, 0.41, 0.36)
          ),
        ]));
      default:
        children.add(_bars([
          for (final e in result.values.entries.take(5))
            (
              e.key.replaceAll("_", " "),
              e.value,
              _fmt(e.value, 2),
              PdfColor(0, 0.41, 0.36)
            ),
        ]));
    }
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: children,
    );
  }
}

pw.Widget pdfResultVisuals(
  CalcResult result,
  AppStrings s,
  pw.Font font,
  pw.Font fontBold,
  pw.TextDirection dir,
) {
  return _PdfVisuals(result, s, font, fontBold, dir).build();
}

/// Top-view room plan for lighting PDFs.
pw.Widget pdfRoomPlan({
  required double lengthM,
  required double widthM,
  required List<(double, double)> positions,
  double wallMarginM = 0,
  required pw.Font font,
  required pw.Font fontBold,
}) {
  if (lengthM <= 0 || widthM <= 0) return pw.SizedBox();
  final height = (500 * widthM / lengthM).clamp(150, 330).toDouble();
  const pad = 26.0;
  final roomW = _pdfWidth - pad * 2;
  final roomH = height - pad * 2;
  final scale = min(roomW / lengthM, roomH / widthM);
  final wPx = lengthM * scale;
  final hPx = widthM * scale;
  final ox = (_pdfWidth - wPx) / 2;
  final oy = (height - hPx) / 2;
  pw.TextStyle style(double size, {bool bold = false}) => pw.TextStyle(
        font: bold ? fontBold : font,
        fontSize: size,
        color: PdfColors.grey800,
      );
  return pw.SizedBox(
    width: _pdfWidth,
    height: height,
    child: pw.Stack(
      children: [
        pw.Positioned(
          left: ox,
          top: oy,
          child: pw.Container(
            width: wPx,
            height: hPx,
            decoration: pw.BoxDecoration(
              color: PdfColors.grey50,
              border: pw.Border.all(color: PdfColors.black, width: 1.4),
            ),
          ),
        ),
        if (wallMarginM > 0)
          pw.Positioned(
            left: ox + wallMarginM * scale,
            top: oy + wallMarginM * scale,
            child: pw.Container(
              width: max(0, wPx - 2 * wallMarginM * scale),
              height: max(0, hPx - 2 * wallMarginM * scale),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey500, width: 0.8),
              ),
            ),
          ),
        for (final p in positions)
          pw.Positioned(
            left: ox + p.$1 * scale - 7,
            top: oy + hPx - p.$2 * scale - 7,
            child: pw.Container(
              width: 14,
              height: 14,
              decoration: pw.BoxDecoration(
                shape: pw.BoxShape.circle,
                color: PdfColors.amber200,
                border: pw.Border.all(color: PdfColors.black, width: 1),
              ),
              alignment: pw.Alignment.center,
              child: pw.Text("•", style: style(10, bold: true)),
            ),
          ),
        pw.Positioned(
          left: ox + wPx / 2 - 30,
          top: oy + hPx + 6,
          child: pw.Text("${lengthM.toStringAsFixed(1)} m",
              textDirection: pw.TextDirection.ltr, style: style(9)),
        ),
        pw.Positioned(
          left: max(0, ox - 24),
          top: oy + hPx / 2 - 6,
          child: pw.Text("${widthM.toStringAsFixed(1)} m",
              textDirection: pw.TextDirection.ltr, style: style(9)),
        ),
      ],
    ),
  );
}

/// Panel front elevation for the panel-schedule PDF.
pw.Widget pdfPanelFront(
  PanelFrontLayout layout,
  AppStrings s,
  pw.Font font,
  pw.Font fontBold,
  pw.TextDirection dir,
) {
  pw.TextStyle style(double size, {bool bold = false, PdfColor? color}) =>
      pw.TextStyle(
          font: bold ? fontBold : font,
          fontSize: size,
          color: color ?? PdfColors.black);
  final moduleW = _pdfWidth / layout.modulesPerRow;
  const rowH = 48.0;
  const deviceH = 34.0;

  pw.Widget device(PanelFrontDevice d) {
    final width = d.modules * moduleW - 2;
    if (d.isSpare) {
      return pw.Container(
        width: width,
        height: deviceH,
        decoration: pw.BoxDecoration(
          color: PdfColors.grey100,
          border: pw.Border.all(color: PdfColors.grey500, width: 0.7),
        ),
        alignment: pw.Alignment.center,
        child: pw.Text(s.t("vis_spare_way"),
            textDirection: dir, style: style(5.5, color: PdfColors.grey700)),
      );
    }
    return pw.Container(
      width: width,
      height: deviceH,
      decoration: pw.BoxDecoration(
        color: PdfColors.white,
        border: pw.Border.all(
            color: d.ok ? PdfColors.black : PdfColors.red700,
            width: d.ok ? 0.8 : 1.4),
      ),
      child: pw.Column(
        children: [
          if (d.phases == 3)
            pw.Row(
              children: [
                pw.Expanded(
                    child:
                        pw.Container(height: 4, color: _phasePdfColor("L1"))),
                pw.Expanded(
                    child:
                        pw.Container(height: 4, color: _phasePdfColor("L2"))),
                pw.Expanded(
                    child:
                        pw.Container(height: 4, color: _phasePdfColor("L3"))),
              ],
            )
          else
            pw.Container(height: 4, color: _phasePdfColor(d.phase)),
          pw.SizedBox(height: 3),
          pw.Text(d.label,
              textDirection: pw.TextDirection.ltr,
              style: style(width < 34 ? 5.5 : 7, bold: true)),
          pw.Text(d.family.toUpperCase(),
              textDirection: pw.TextDirection.ltr,
              style: style(5, color: PdfColors.grey700)),
        ],
      ),
    );
  }

  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Text(s.t("vis_panel_front"),
          textDirection: dir, style: style(13, bold: true)),
      pw.SizedBox(height: 6),
      pw.Container(
        width: _pdfWidth,
        decoration: pw.BoxDecoration(
          border: pw.Border.all(color: PdfColors.black, width: 1.4),
          color: PdfColors.white,
        ),
        padding: const pw.EdgeInsets.all(8),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(layout.panelName,
                    textDirection: pw.TextDirection.ltr,
                    style: style(11, bold: true)),
                pw.Text(
                  [
                    if (layout.ikKa != null)
                      "Ik ${layout.ikKa!.toStringAsFixed(1)} kA",
                    if (layout.busbarA != null)
                      "${layout.busbarA!.toStringAsFixed(0)} A",
                  ].join(" · "),
                  textDirection: pw.TextDirection.ltr,
                  style: style(9, color: PdfColors.grey700),
                ),
              ],
            ),
            pw.SizedBox(height: 6),
            pw.Center(child: device(layout.incoming.placed(-1, 0))),
            pw.Text(s.t("vis_incomer"),
                textDirection: dir, style: style(8, color: PdfColors.grey700)),
            pw.SizedBox(height: 5),
            pw.Row(
              children: [
                for (final phase in ["L1", "L2", "L3", "N", "PE"]) ...[
                  pw.Expanded(
                      child: pw.Container(
                          height: 6, color: _phasePdfColor(phase))),
                  if (phase != "PE") pw.SizedBox(width: 3),
                ],
              ],
            ),
            pw.SizedBox(height: 7),
            for (final row in layout.rows)
              pw.SizedBox(
                height: rowH,
                child: pw.Stack(
                  children: [
                    pw.Positioned(
                      left: 0,
                      top: 8,
                      child: pw.Container(
                          width: _pdfWidth - 16,
                          height: 1.2,
                          color: PdfColors.grey400),
                    ),
                    pw.Positioned(
                      left: 0,
                      top: 28,
                      child: pw.Container(
                          width: _pdfWidth - 16,
                          height: 1.2,
                          color: PdfColors.grey400),
                    ),
                    for (final d in row)
                      pw.Positioned(
                        left: d.slotStart * moduleW + 1,
                        top: 0,
                        child: pw.Column(
                          children: [
                            device(d),
                            if (d.modules * moduleW >= 54 && !d.isSpare)
                              pw.SizedBox(
                                width: d.modules * moduleW - 2,
                                child: pw.Text(
                                  d.name,
                                  textDirection: pw.TextDirection.ltr,
                                  maxLines: 1,
                                  style: style(5.5, color: PdfColors.grey700),
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
      pw.SizedBox(height: 4),
      pw.Text(s.t("vis_panel_front_caption"),
          textDirection: dir, style: style(8.5, color: PdfColors.grey700)),
    ],
  );
}
