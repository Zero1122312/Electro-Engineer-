import "dart:math";

import "package:material_ui/material_ui.dart" show Color;
import "package:flutter/services.dart" show rootBundle;
import "package:pdf/pdf.dart";
import "package:pdf/widgets.dart" as pw;
import "package:printing/printing.dart";

import "../../core/calc/calc_result.dart";
import "../../core/calc/drawing.dart";
import "../../core/l10n/app_strings.dart";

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
  // Panels.
  for (final panel in plan.panels) {
    children.add(pw.Positioned(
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
  return pw.SizedBox(
    width: widthPt,
    height: heightPt,
    child: pw.Stack(children: children),
  );
}

Future<void> sharePlanPdf(
  FloorPlan plan,
  AppStrings s, {
  CalcResult? validation,
  CalcResult? route,
  bool a3 = false,
  bool heatmap = false,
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
              widthPt: contentW, heightPt: drawingH, heatmap: heatmap),
          pw.SizedBox(height: 8),
          legend,
          pw.SizedBox(height: 8),
          titleBlock,
          pw.SizedBox(height: 6),
          pw.Text(
              "${s.t("drawing_scale_note")} · Electro Engineer Drawing Studio · engine $engineVersion",
              textDirection: dir,
              style: pw.TextStyle(font: font, fontSize: 7.5, color: PdfColors.grey700)),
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

  await Printing.sharePdf(
      bytes: await doc.save(), filename: "${plan.name}.pdf");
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
