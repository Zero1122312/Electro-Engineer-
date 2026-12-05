import "dart:math";
import "dart:typed_data" show Uint8List;

import "package:material_ui/material_ui.dart" show Color;
import "package:flutter/services.dart" show rootBundle;
import "package:pdf/pdf.dart";
import "package:pdf/widgets.dart" as pw;
import "package:printing/printing.dart";

import "../../core/calc/calc_result.dart";
import "../../core/calc/drawing.dart";
import "../../core/calc/models3d.dart";
import "../../core/l10n/app_strings.dart";
import "../calculators/pdf_gate_footer.dart";

/// A4/A3 landscape plan PDF (Phase 9): plan drawing with device
/// symbols and circuit labels, legend, title block and (when given)
/// the validation summary. The plan area is composed from positioned
/// widgets so Arabic text shapes correctly; numbers stay LTR.

const Map<String, PdfColor> _kindPdfColors = {
  "luminaire": PdfColor.fromInt(0xFFF2B705),
  "detector": PdfColor.fromInt(0xFFD64541),
  "sounder": PdfColor.fromInt(0xFFE67E22),
  "socket": PdfColor.fromInt(0xFF2471A3),
  "switch": PdfColor.fromInt(0xFF7D3C98),
  "camera": PdfColor.fromInt(0xFF148F77),
};

Future<(pw.Font, pw.Font)> _fonts() async {
  final regular =
      await rootBundle.load("assets/fonts/NotoSansArabic-Regular.ttf");
  final bold = await rootBundle.load("assets/fonts/NotoSansArabic-Bold.ttf");
  return (pw.Font.ttf(regular), pw.Font.ttf(bold));
}

PdfColor _heatColor(double t) {
  // blue -> green -> yellow -> red
  final tt = t.clamp(0.0, 1.0);
  if (tt < 0.33) {
    final f = tt / 0.33;
    return PdfColor(0.2 + 0.1 * f, 0.4 + 0.4 * f, 0.9 - 0.5 * f);
  }
  if (tt < 0.66) {
    final f = (tt - 0.33) / 0.33;
    return PdfColor(0.3 + 0.65 * f, 0.8 + 0.1 * f, 0.4 - 0.35 * f);
  }
  final f = (tt - 0.66) / 0.34;
  return PdfColor(0.95, 0.9 - 0.55 * f, 0.05);
}

pw.Widget _planDrawing(
  FloorPlan plan,
  AppStrings s,
  pw.Font font,
  pw.Font fontBold,
  pw.TextDirection dir, {
  required double widthPt,
  required double heightPt,
  bool heatmap = false,
  bool showFurniture = true,
}) {
  var minX = double.infinity, minY = double.infinity;
  var maxX = -double.infinity, maxY = -double.infinity;
  for (final room in plan.rooms) {
    for (final pt in room.points) {
      minX = min(minX, pt.$1);
      minY = min(minY, pt.$2);
      maxX = max(maxX, pt.$1);
      maxY = max(maxY, pt.$2);
    }
  }
  // DXF background segments (Phase 13) also bound the drawing.
  final bgSegments = _pdfBackgroundSegments(plan);
  for (final (x1, y1, x2, y2) in bgSegments) {
    minX = min(minX, min(x1, x2));
    minY = min(minY, min(y1, y2));
    maxX = max(maxX, max(x1, x2));
    maxY = max(maxY, max(y1, y2));
  }
  // Phase 14 CAD geometry (walls, dimensions, labels) bounds too.
  for (final w in planWalls(plan)) {
    minX = min(minX, min(w.x1, w.x2));
    minY = min(minY, min(w.y1, w.y2));
    maxX = max(maxX, max(w.x1, w.x2));
    maxY = max(maxY, max(w.y1, w.y2));
  }
  for (final d in plan.dimensions) {
    minX = min(minX, min(d.x1, d.x2));
    minY = min(minY, min(d.y1, d.y2));
    maxX = max(maxX, max(d.x1, d.x2));
    maxY = max(maxY, max(d.y1, d.y2));
  }
  for (final l in plan.labels) {
    minX = min(minX, l.x);
    minY = min(minY, l.y);
    maxX = max(maxX, l.x);
    maxY = max(maxY, l.y);
  }
  if (!minX.isFinite) {
    minX = 0;
    minY = 0;
    maxX = 1;
    maxY = 1;
  }
  const pad = 0.6;
  final spanX = (maxX - minX) + 2 * pad;
  final spanY = (maxY - minY) + 2 * pad;
  final scale = min(widthPt / spanX, heightPt / spanY);
  final drawnW = spanX * scale;
  final drawnH = spanY * scale;
  final offX = (widthPt - drawnW) / 2;
  final offY = (heightPt - drawnH) / 2;
  double px(double x) => offX + (x - minX + pad) * scale;
  double py(double y) => offY + (maxY - y + pad) * scale;

  final children = <pw.Widget>[];
  // DXF background (grey, under rooms and heatmap).
  if (bgSegments.isNotEmpty) {
    children.add(pw.CustomPaint(
      size: PdfPoint(widthPt, heightPt),
      painter: (canvas, size) {
        canvas.setStrokeColor(PdfColors.grey500);
        canvas.setLineWidth(0.6);
        final cap = min(bgSegments.length, 3000);
        for (var i = 0; i < cap; i++) {
          final (x1, y1, x2, y2) = bgSegments[i];
          canvas.drawLine(px(x1), heightPt - py(y1), px(x2), heightPt - py(y2));
          canvas.strokePath();
        }
      },
    ));
  }
  // Heatmap cells under everything else.
  if (heatmap) {
    for (final room in plan.rooms) {
      final outcome = roomLuxGrid(room, plan.devices);
      if (outcome == null) continue;
      final grid = outcome.grid;
      if (grid.isEmpty) continue;
      final flat = grid.expand((r) => r).toList();
      final lo = flat.reduce(min);
      final hi = flat.reduce(max);
      final cellW = room.lengthM / outcome.gridX.length * scale;
      final cellH = room.widthM / outcome.gridY.length * scale;
      for (var j = 0; j < grid.length; j++) {
        for (var i = 0; i < grid[j].length; i++) {
          final t = hi > lo ? (grid[j][i] - lo) / (hi - lo) : 0.5;
          children.add(pw.Positioned(
            left: px(room.x + outcome.gridX[i]) - cellW / 2,
            top: py(room.y + outcome.gridY[j]) - cellH / 2,
            child: pw.Container(
              width: cellW,
              height: cellH,
              color: _heatColor(t),
            ),
          ));
        }
      }
    }
  }
  // Rooms (bounding rect; polygon rooms draw their bbox + vertices note).
  for (final room in plan.rooms) {
    children.add(pw.Positioned(
      left: px(room.x),
      top: py(room.y + room.widthM),
      child: pw.Container(
        width: room.lengthM * scale,
        height: room.widthM * scale,
        decoration: pw.BoxDecoration(
          color: heatmap ? null : const PdfColor.fromInt(0xFFF4F6F8),
          border: pw.Border.all(
              color: const PdfColor.fromInt(0xFF1A1A2E), width: 1.4),
        ),
      ),
    ));
    children.add(pw.Positioned(
      left: px(room.x + room.lengthM / 2) - 60,
      top: py(room.y + room.widthM / 2) - 16,
      child: pw.SizedBox(
        width: 120,
        child: pw.Column(children: [
          pw.Text(room.name,
              textDirection: dir,
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(font: fontBold, fontSize: 10)),
          pw.Text(
              "${room.lengthM.toStringAsFixed(1)} x ${room.widthM.toStringAsFixed(1)} m · ${room.areaM2.toStringAsFixed(1)} m²",
              textDirection: pw.TextDirection.ltr,
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(font: font, fontSize: 7.5)),
        ]),
      ),
    ));
  }
  // Phase 15B2 (plan §5.6): placed-object footprints — light fill,
  // outline, detail lines and a short label (equipment labels
  // carry the BOQ code), drawn after rooms, before devices.
  if (showFurniture && plan.placedObjects.isNotEmpty) {
    final isAr = s.t("app_title").contains("المهندس");
    final polys = <(List<(double, double)>, List<((double, double), (double, double))>)>[];
    for (final obj in plan.placedObjects) {
      if (obj.raw != null) continue;
      try {
        final geo = placedObjectGeometry(obj);
        polys.add((geo.footprint, geo.detailLines));
      } on CalcValidationException {
        continue;
      }
    }
    if (polys.isNotEmpty) {
      children.add(pw.CustomPaint(
        size: PdfPoint(widthPt, heightPt),
        painter: (canvas, size) {
          for (final (footprint, lines) in polys) {
            if (footprint.isEmpty) continue;
            canvas.setFillColor(const PdfColor.fromInt(0xFFE8E2D8));
            canvas.setStrokeColor(const PdfColor.fromInt(0xFF8D6E63));
            canvas.setLineWidth(0.9);
            canvas.moveTo(px(footprint.first.$1), heightPt - py(footprint.first.$2));
            for (final p in footprint.skip(1)) {
              canvas.lineTo(px(p.$1), heightPt - py(p.$2));
            }
            canvas.closePath();
            canvas.fillAndStrokePath();
            canvas.setStrokeColor(const PdfColor.fromInt(0xFF8D6E63));
            canvas.setLineWidth(0.5);
            for (final (a, b) in lines) {
              canvas.drawLine(px(a.$1), heightPt - py(a.$2), px(b.$1),
                  heightPt - py(b.$2));
              canvas.strokePath();
            }
          }
        },
      ));
      for (final obj in plan.placedObjects) {
        if (obj.raw != null) continue;
        final def = model3dDefById(obj.modelId);
        if (def == null) continue;
        final boq = resolvedBoqCode(
            obj.modelId, resolveModelParams(obj.modelId, obj.params));
        final label = obj.label ??
            (isAr ? def.nameAr : def.nameEn) + (boq != null ? " · $boq" : "");
        final lp = placedObjectLabelPoint(obj);
        children.add(pw.Positioned(
          left: px(lp.$1) - 40,
          top: py(lp.$2) - 5,
          child: pw.SizedBox(
            width: 80,
            child: pw.Text(label,
                textDirection: dir,
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(
                    font: font, fontSize: 6.5, color: PdfColors.grey800)),
          ),
        ));
      }
    }
  }
  // Phase 14 CAD geometry: wall double lines, door swings, window
  // triples and dimension lines (vector CustomPaint; value texts are
  // positioned widgets below so Arabic shaping stays correct).
  final layerColors = {
    for (final l in plan.layers) l.id: _pdfLayerColor(l.color)
  };
  PdfColor layerColor(String id, PdfColor fallback) =>
      layerColors[id] ?? fallback;
  children.add(pw.CustomPaint(
    size: PdfPoint(widthPt, heightPt),
    painter: (canvas, size) {
      double cy(double y) => heightPt - py(y);
      void line(double x1, double y1, double x2, double y2) {
        canvas.drawLine(px(x1), cy(y1), px(x2), cy(y2));
        canvas.strokePath();
      }

      // Walls: two face lines offset ±thickness/2.
      canvas.setStrokeColor(
          layerColor("walls", const PdfColor.fromInt(0xFF212121)));
      canvas.setLineWidth(1.1);
      for (final w in planWalls(plan)) {
        final dx = w.x2 - w.x1, dy = w.y2 - w.y1;
        final len = sqrt(dx * dx + dy * dy);
        if (len <= 0) continue;
        final nx = -dy / len * w.thicknessM / 2;
        final ny = dx / len * w.thicknessM / 2;
        line(w.x1 + nx, w.y1 + ny, w.x2 + nx, w.y2 + ny);
        line(w.x1 - nx, w.y1 - ny, w.x2 - nx, w.y2 - ny);
      }
      // Openings on rectangular rooms (edge convention of spec §3).
      for (final room in plan.rooms) {
        if (room.polygon != null) continue;
        for (final op in room.openings) {
          final (ex, ey, ux, uy, ix, iy) = _pdfEdge(room, op.wall);
          final sx = ex + ux * op.offsetM, sy = ey + uy * op.offsetM;
          final tx = sx + ux * op.widthM, ty = sy + uy * op.widthM;
          if (op.kind == "window") {
            canvas.setStrokeColor(
                layerColor("openings", const PdfColor.fromInt(0xFF6D4C00)));
            canvas.setLineWidth(0.8);
            final t = room.wallThicknessM / 2;
            line(sx + ix * t, sy + iy * t, tx + ix * t, ty + iy * t);
            line(sx, sy, tx, ty);
            line(sx - ix * t, sy - iy * t, tx - ix * t, ty - iy * t);
          } else {
            // Door: leaf perpendicular into the room + swing arc.
            final hingeStart = op.hinge != "end";
            final hx = hingeStart ? sx : tx, hy = hingeStart ? sy : ty;
            final leafX = hx + ix * op.widthM, leafY = hy + iy * op.widthM;
            canvas.setStrokeColor(
                layerColor("openings", const PdfColor.fromInt(0xFF6D4C00)));
            canvas.setLineWidth(0.9);
            line(hx, hy, leafX, leafY);
            final a0 = atan2(iy, ix);
            final dirSign = hingeStart ? 1.0 : -1.0;
            final sweep = op.swingDeg * pi / 180 * dirSign *
                ((ux * iy - uy * ix) >= 0 ? 1.0 : -1.0);
            var prevX = leafX, prevY = leafY;
            for (var i = 1; i <= 12; i++) {
              final a = a0 + sweep * i / 12;
              final ax = hx + cos(a) * op.widthM;
              final ay = hy + sin(a) * op.widthM;
              line(prevX, prevY, ax, ay);
              prevX = ax;
              prevY = ay;
            }
          }
        }
      }
      // Dimensions: extension lines, dimension line, 45° ticks.
      canvas.setStrokeColor(
          layerColor("dimensions", const PdfColor.fromInt(0xFF00838F)));
      canvas.setLineWidth(0.7);
      for (final d in plan.dimensions) {
        final (q1x, q1y, q2x, q2y) = _pdfDimPoints(d);
        final ddx = q2x - q1x, ddy = q2y - q1y;
        final dlen = sqrt(ddx * ddx + ddy * ddy);
        if (dlen <= 0) continue;
        final ux = ddx / dlen, uy = ddy / dlen;
        // Extension lines: measured point -> dim point, +0.2 m beyond.
        for (final (mx, my, qx, qy) in [
          (d.x1, d.y1, q1x, q1y),
          (d.x2, d.y2, q2x, q2y)
        ]) {
          final ex = qx - mx, ey = qy - my;
          final el = sqrt(ex * ex + ey * ey);
          final bx = el > 0 ? qx + ex / el * 0.2 : qx;
          final by = el > 0 ? qy + ey / el * 0.2 : qy;
          line(mx, my, bx, by);
        }
        line(q1x, q1y, q2x, q2y);
        for (final (qx, qy) in [(q1x, q1y), (q2x, q2y)]) {
          final txv = (ux - uy) * 0.075, tyv = (ux + uy) * 0.075;
          line(qx - txv, qy - tyv, qx + txv, qy + tyv);
        }
      }
    },
  ));
  // Dimension value texts + labels (positioned widgets).
  for (final d in plan.dimensions) {
    final (q1x, q1y, q2x, q2y) = _pdfDimPoints(d);
    children.add(pw.Positioned(
      left: px((q1x + q2x) / 2) - 20,
      top: py((q1y + q2y) / 2) - 9,
      child: pw.SizedBox(
        width: 40,
        child: pw.Text(dimensionTextOf(d),
            textDirection: pw.TextDirection.ltr,
            textAlign: pw.TextAlign.center,
            style: pw.TextStyle(
                font: fontBold,
                fontSize: 7,
                color: const PdfColor.fromInt(0xFF00838F))),
      ),
    ));
  }
  for (final l in plan.labels) {
    children.add(pw.Positioned(
      left: px(l.x) - 30,
      top: py(l.y) - 6,
      child: pw.Transform.rotate(
        angle: -l.rotationDeg * pi / 180,
        child: pw.SizedBox(
          width: 60,
          child: pw.Text(l.text,
              textDirection: dir,
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(
                  font: font,
                  fontSize: 8,
                  color: const PdfColor.fromInt(0xFF4A148C))),
        ),
      ),
    ));
  }
  // Panels.
  for (final panel in plan.panels) {    children.add(pw.Positioned(
      left: px(panel.x) - 6,
      top: py(panel.y) - 6,
      child: pw.Container(
          width: 12,
          height: 12,
          color: const PdfColor.fromInt(0xFF1A1A2E)),
    ));
    children.add(pw.Positioned(
      left: px(panel.x) + 8,
      top: py(panel.y) - 5,
      child: pw.Text(panel.name,
          textDirection: dir,
          style: pw.TextStyle(font: fontBold, fontSize: 8)),
    ));
  }
  // Devices.
  final circuits = {for (final c in plan.circuits) c.id: c};
  for (final d in plan.devices) {
    final color = _kindPdfColors[d.kind]!;
    children.add(pw.Positioned(
      left: px(d.x) - 6,
      top: py(d.y) - 6,
      child: pw.Container(
        width: 12,
        height: 12,
        decoration: pw.BoxDecoration(
          shape: pw.BoxShape.circle,
          color: PdfColor(color.red, color.green, color.blue, 0.25),
          border: pw.Border.all(color: color, width: 1.1),
        ),
        alignment: pw.Alignment.center,
        child: pw.Text(kindSymbol[d.kind]!,
            textDirection: pw.TextDirection.ltr,
            style: pw.TextStyle(font: fontBold, fontSize: 4.5, color: color)),
      ),
    ));
    final circuitName =
        d.circuitId != null ? circuits[d.circuitId]?.name : null;
    children.add(pw.Positioned(
      left: px(d.x) + 7,
      top: py(d.y) - 4,
      child: pw.Text(
          circuitName == null ? d.id : "${d.id} · $circuitName",
          textDirection: pw.TextDirection.ltr,
          style: pw.TextStyle(font: font, fontSize: 6)),
    ));
  }
  // North arrow + scale bar (CAD sheet furniture).
  final barM = _pdfNiceBarLength(scale);
  children.add(pw.Positioned(
    left: widthPt - 34,
    top: 6,
    child: pw.Column(children: [
      pw.Text("N",
          textDirection: pw.TextDirection.ltr,
          style: pw.TextStyle(font: fontBold, fontSize: 10)),
      pw.CustomPaint(
        size: const PdfPoint(14, 22),
        painter: (canvas, size) {
          canvas.setStrokeColor(PdfColors.black);
          canvas.setFillColor(PdfColors.black);
          canvas.setLineWidth(1);
          canvas.drawLine(7, 0, 7, 18);
          canvas.strokePath();
          canvas.moveTo(3, 14);
          canvas.lineTo(7, 22);
          canvas.lineTo(11, 14);
          canvas.closePath();
          canvas.fillPath();
        },
      ),
    ]),
  ));
  children.add(pw.Positioned(
    left: 10,
    top: heightPt - 26,
    child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.CustomPaint(
            size: PdfPoint(barM * scale, 6),
            painter: (canvas, size) {
              canvas.setFillColor(PdfColors.black);
              canvas.drawRect(0, 0, barM * scale / 2, 4);
              canvas.fillPath();
              canvas.setStrokeColor(PdfColors.black);
              canvas.setLineWidth(0.7);
              canvas.drawRect(barM * scale / 2, 0, barM * scale / 2, 4);
              canvas.strokePath();
            },
          ),
          pw.Text("0  ${barM / 2}  $barM m",
              textDirection: pw.TextDirection.ltr,
              style: pw.TextStyle(font: font, fontSize: 6.5)),
        ]),
  ));
  return pw.SizedBox(
    width: widthPt,
    height: heightPt,
    child: pw.Stack(children: children),
  );
}

/// Layer hex color ("#RRGGBB") as a PdfColor; grey on parse failure.
PdfColor _pdfLayerColor(String hex) {
  final h = hex.replaceAll("#", "");
  final v = int.tryParse(h, radix: 16);
  if (v == null || h.length != 6) return PdfColors.grey700;
  return PdfColor.fromInt(0xFF000000 | v);
}

/// Room edge geometry for openings: (startX, startY, unitX, unitY,
/// inwardX, inwardY) per the Phase 14 spec §3 edge convention.
(double, double, double, double, double, double) _pdfEdge(
    PlanRoom room, String wall) {
  switch (wall) {
    case "north":
      return (room.x, room.y + room.widthM, 1, 0, 0, -1);
    case "west":
      return (room.x, room.y, 0, 1, 1, 0);
    case "east":
      return (room.x + room.lengthM, room.y, 0, 1, -1, 0);
    default: // south
      return (room.x, room.y, 1, 0, 0, 1);
  }
}

/// Dimension-line endpoints for a dimension (spec §3 offset geometry).
(double, double, double, double) _pdfDimPoints(PlanDimension d) {
  if (d.kind == "linear") {
    if (d.axis == "y") {
      return (d.x1 + d.offsetM, d.y1, d.x1 + d.offsetM, d.y2);
    }
    return (d.x1, d.y1 + d.offsetM, d.x2, d.y1 + d.offsetM);
  }
  final dx = d.x2 - d.x1, dy = d.y2 - d.y1;
  final len = sqrt(dx * dx + dy * dy);
  if (len <= 0) return (d.x1, d.y1, d.x2, d.y2);
  final nx = -dy / len * d.offsetM, ny = dx / len * d.offsetM;
  return (d.x1 + nx, d.y1 + ny, d.x2 + nx, d.y2 + ny);
}

/// Nice scale-bar length (m) whose drawn width lands near 70 pt.
double _pdfNiceBarLength(double scalePtPerM) {
  for (final m in [10.0, 5.0, 2.0, 1.0, 0.5]) {
    if (m * scalePtPerM <= 90) return m;
  }
  return 0.5;
}

Future<void> sharePlanPdf(
  FloorPlan plan,
  AppStrings s, {
  CalcResult? validation,
  CalcResult? route,
  bool a3 = false,
  bool heatmap = false,
  bool showFurniture = true,
}) async {
  final bytes = await buildPlanPdfBytes(plan, s,
      validation: validation,
      route: route,
      a3: a3,
      heatmap: heatmap,
      showFurniture: showFurniture);
  await Printing.sharePdf(bytes: bytes, filename: "${plan.name}.pdf");
}

/// Build the plan PDF bytes (split out of [sharePlanPdf] so tests can
/// assert a valid document without the printing platform channel).
Future<Uint8List> buildPlanPdfBytes(
  FloorPlan plan,
  AppStrings s, {
  CalcResult? validation,
  CalcResult? route,
  bool a3 = false,
  bool heatmap = false,
  bool showFurniture = true,
}) async {
  final (font, fontBold) = await _fonts();
  final isAr = s.t("app_title").contains("المهندس");
  final dir = isAr ? pw.TextDirection.rtl : pw.TextDirection.ltr;
  final doc = pw.Document();
  final format = (a3 ? PdfPageFormat.a3 : PdfPageFormat.a4).landscape;
  final contentW = format.width - 72;
  final drawingH = format.height - 210;

  pw.Widget cell(String text, {bool bold = false, bool ltr = false}) =>
      pw.Text(text,
          textDirection: ltr ? pw.TextDirection.ltr : dir,
          style: pw.TextStyle(
              font: bold ? fontBold : font, fontSize: bold ? 9.5 : 8.5));

  final legend = pw.Row(children: [
    cell(s.t("drawing_legend"), bold: true),
    pw.SizedBox(width: 10),
    for (final kind in deviceKinds) ...[
      pw.Container(
        width: 9,
        height: 9,
        decoration: pw.BoxDecoration(
          shape: pw.BoxShape.circle,
          color: PdfColor(
              _kindPdfColors[kind]!.red,
              _kindPdfColors[kind]!.green,
              _kindPdfColors[kind]!.blue,
              0.25),
          border: pw.Border.all(color: _kindPdfColors[kind]!),
        ),
      ),
      pw.SizedBox(width: 3),
      cell(s.t("drawing_kind_$kind")),
      pw.SizedBox(width: 10),
    ],
  ]);

  final titleBlock = pw.Table(
    border: pw.TableBorder.all(color: PdfColors.grey600, width: 0.6),
    columnWidths: const {
      0: pw.FlexColumnWidth(1.2),
      1: pw.FlexColumnWidth(2),
      2: pw.FlexColumnWidth(1.2),
      3: pw.FlexColumnWidth(2),
    },
    children: [
      pw.TableRow(children: [
        cell(s.t("drawing_plan_name"), bold: true),
        cell(plan.name),
        cell(s.t("val_room_count"), bold: true),
        cell("${plan.rooms.length}", ltr: true),
      ]),
      pw.TableRow(children: [
        cell(s.t("drawing_panels"), bold: true),
        cell(plan.panels.map((p) => p.name).join(", ")),
        cell(s.t("drawing_circuits"), bold: true),
        cell("${plan.circuits.length}", ltr: true),
      ]),
      pw.TableRow(children: [
        cell(s.t("val_device_count"), bold: true),
        cell("${plan.devices.length}", ltr: true),
        cell(s.t("drawing_routed_total"), bold: true),
        cell(
            route == null
                ? "—"
                : "${route.values["total_length_m"]!.toStringAsFixed(2)} m",
            ltr: true),
      ]),
      pw.TableRow(children: [
        cell(s.t("cad_layer_walls"), bold: true),
        cell("${planWalls(plan).length}", ltr: true),
        cell(s.t("cad_layer_dimensions"), bold: true),
        cell("${plan.dimensions.length}", ltr: true),
      ]),
      if (validation != null)
        pw.TableRow(children: [
          cell(s.t("drawing_errors"), bold: true),
          cell("${validation.values["error_count"]!.round()}", ltr: true),
          cell(s.t("drawing_warnings"), bold: true),
          cell("${validation.values["warning_count"]!.round()}", ltr: true),
        ]),
    ],
  );

  doc.addPage(
    pw.Page(
      pageFormat: format,
      margin: const pw.EdgeInsets.all(36),
      build: (ctx) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Text(plan.name,
              textDirection: dir,
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(font: fontBold, fontSize: 16)),
          pw.SizedBox(height: 6),
          _planDrawing(plan, s, font, fontBold, dir,
              widthPt: contentW,
              heightPt: drawingH,
              heatmap: heatmap,
              showFurniture: showFurniture),
          pw.SizedBox(height: 8),
          legend,
          pw.SizedBox(height: 8),
          titleBlock,
          pw.SizedBox(height: 6),
          pdfGateStatusLine(font, fontBold, dir, s),
          pw.Text(
              "${s.t("drawing_scale_note")} · Electro Engineer Drawing Studio · engine $engineVersion",
              textDirection: dir,
              style: pw.TextStyle(font: font, fontSize: 7.5, color: PdfColors.grey700)),
          if (plan.placedObjects.isNotEmpty)
            pw.Text(
                isAr
                    ? "الأثاث والمعدات للعرض والتخطيط فقط — لا تحجب الضوء في الحساب"
                    : "Furniture and equipment are for layout only — they do not obstruct light in the calculation",
                textDirection: dir,
                style: pw.TextStyle(
                    font: font, fontSize: 7.5, color: PdfColors.grey700)),
        ],
      ),
    ),
  );

  if (validation != null) {
    final issues = (validation.details["issues"] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        build: (ctx) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Text(s.t("drawing_issues"),
                textDirection: dir,
                style: pw.TextStyle(font: fontBold, fontSize: 14)),
            pw.SizedBox(height: 8),
            if (issues.isEmpty)
              cell(s.t("drawing_no_issues"))
            else
              pw.Table(
                border: pw.TableBorder.all(color: PdfColors.grey600, width: 0.6),
                columnWidths: const {
                  0: pw.FlexColumnWidth(1),
                  1: pw.FlexColumnWidth(1.4),
                  2: pw.FlexColumnWidth(5),
                },
                children: [
                  for (final i in issues)
                    pw.TableRow(children: [
                      cell("${i["severity"]}", bold: true, ltr: true),
                      cell("${i["code"]}", ltr: true),
                      cell("${i["message"]}"),
                    ]),
                ],
              ),
          ],
        ),
      ),
    );
  }

  return doc.save();
}

/// DXF background segments from the plan map ([[x1,y1,x2,y2,layer], ...]).
List<(double, double, double, double)> _pdfBackgroundSegments(FloorPlan plan) {
  final bg = plan.toJson()["background"];
  if (bg is! Map) return const [];
  final raw = bg["segments"];
  if (raw is! List) return const [];
  return [
    for (final e in raw)
      if (e is List && e.length >= 4)
        (
          (e[0] as num).toDouble(),
          (e[1] as num).toDouble(),
          (e[2] as num).toDouble(),
          (e[3] as num).toDouble(),
        )
  ];
}

/// Material colour for a device kind (editor palette / painter).
Color kindMaterialColor(String kind) {
  switch (kind) {
    case "luminaire":
      return const Color(0xFFF2B705);
    case "detector":
      return const Color(0xFFD64541);
    case "sounder":
      return const Color(0xFFE67E22);
    case "socket":
      return const Color(0xFF2471A3);
    case "switch":
      return const Color(0xFF7D3C98);
    case "camera":
      return const Color(0xFF148F77);
    default:
      return const Color(0xFF666666);
  }
}
