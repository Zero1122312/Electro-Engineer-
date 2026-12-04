import "dart:typed_data";

import "package:flutter/material.dart";
import "package:flutter/services.dart" show rootBundle;
import "package:intl/intl.dart" hide TextDirection;
import "package:pdf/pdf.dart";
import "package:pdf/widgets.dart" as pw;
import "package:printing/printing.dart";

import "../../core/calc/calc_result.dart";
import "../../core/calc/photometry.dart";
import "../../core/l10n/app_strings.dart";
import "../../core/lighting/lighting_design.dart";
import "../../core/lighting/luminaire_models.dart";
import "../calculators/pdf_visuals.dart";
import "widgets/heatmap.dart" show isoluxLevels, luxColor;
import "widgets/room3d_view.dart";

/// Lighting report PDF: summary, layout data, lux grid heatmap table,
/// steps, assumptions, warnings and references (Phase 3). Phase 13
/// adds a 3D false-colour page, an isolux overlay and the UGR summary
/// when the luminaire/room heights are supplied.
Future<void> exportLightingPdf(
  BuildContext context,
  LightingOutcome outcome,
  String title,
  AppStrings s, {
  Luminaire? luminaire,
  double? ceilingM,
  double workplaneM = 0.8,
  double maintenanceFactor = 0.8,
  CalcResult? ugrResult,
}) async {
  final bytes = await lightingPdfBytes(
    outcome,
    title,
    s,
    luminaire: luminaire,
    ceilingM: ceilingM,
    workplaneM: workplaneM,
    maintenanceFactor: maintenanceFactor,
    ugrResult: ugrResult,
  );
  await Printing.sharePdf(
    bytes: bytes,
    filename: "electro_engineer_${outcome.result.calculator}.pdf",
  );
}

/// Build the lighting report PDF bytes (split from the share call so
/// tests can verify the document, including the Phase 13 pages).
Future<Uint8List> lightingPdfBytes(
  LightingOutcome outcome,
  String title,
  AppStrings s, {
  Luminaire? luminaire,
  double? ceilingM,
  double workplaneM = 0.8,
  double maintenanceFactor = 0.8,
  CalcResult? ugrResult,
}) async {
  final result = outcome.result;
  final fontData =
      await rootBundle.load("assets/fonts/NotoSansArabic-Regular.ttf");
  final fontBoldData =
      await rootBundle.load("assets/fonts/NotoSansArabic-Bold.ttf");
  final font = pw.Font.ttf(fontData);
  final fontBold = pw.Font.ttf(fontBoldData);
  final dateStr = DateFormat("yyyy-MM-dd HH:mm").format(DateTime.now());
  final isRtl = s.t("app_title").contains("المهندس");
  final dir = isRtl ? pw.TextDirection.rtl : pw.TextDirection.ltr;

  pw.Widget heading(String text) => pw.Text(
        text,
        textDirection: dir,
        style: pw.TextStyle(font: fontBold, fontSize: 14),
      );
  pw.Widget body(String text, {bool ltr = false}) => pw.Text(
        text,
        textDirection: ltr ? pw.TextDirection.ltr : dir,
        style: pw.TextStyle(font: font, fontSize: 11),
      );

  final grid = outcome.grid;
  var mn = double.infinity;
  var mx = double.negativeInfinity;
  for (final row in grid) {
    for (final v in row) {
      if (v < mn) mn = v;
      if (v > mx) mx = v;
    }
  }
  // Cap the printed grid at 24x24 by sampling (full grid stays in-app).
  final stepX = (outcome.gridX.length / 24).ceil().clamp(1, 10);
  final stepY = (outcome.gridY.length / 24).ceil().clamp(1, 10);
  final printRows = <List<double>>[
    for (var j = grid.length - 1; j >= 0; j -= stepY)
      [for (var i = 0; i < grid[j].length; i += stepX) grid[j][i]]
  ];

  PdfColor pdfColor(Color c) => PdfColor(c.r, c.g, c.b);

  final doc = pw.Document();
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      build: (ctx) => [
        pw.Text(s.t("pdf_title"),
            textDirection: dir,
            style: pw.TextStyle(font: fontBold, fontSize: 18)),
        pw.SizedBox(height: 4),
        body("$title — ${s.t("pdf_date")}: $dateStr", ltr: true),
        pw.Divider(),
        heading(s.t("inputs")),
        pw.TableHelper.fromTextArray(
          headers: ["", ""],
          data: result.inputs.entries.map((e) => [e.key, e.value]).toList(),
          cellStyle: pw.TextStyle(font: font, fontSize: 10),
          headerStyle: pw.TextStyle(font: fontBold, fontSize: 10),
        ),
        pw.SizedBox(height: 12),
        heading(s.t("results")),
        pw.TableHelper.fromTextArray(
          headers: ["", ""],
          data: result.values.entries
              .map((e) => [e.key, e.value.toStringAsFixed(3)])
              .toList(),
          cellStyle: pw.TextStyle(font: font, fontSize: 10),
          headerStyle: pw.TextStyle(font: fontBold, fontSize: 10),
        ),
        pw.SizedBox(height: 12),
        heading(s.t("vis_room_plan")),
        pdfRoomPlan(
          lengthM: outcome.lengthM,
          widthM: outcome.widthM,
          positions: outcome.positions,
          wallMarginM: outcome.wallMarginM,
          font: font,
          fontBold: fontBold,
        ),
        pw.SizedBox(height: 12),
        heading(s.t("heatmap_title")),
        body(
          "Room ${outcome.lengthM.toStringAsFixed(1)} x ${outcome.widthM.toStringAsFixed(1)} m, "
          "wall margin ${outcome.wallMarginM.toStringAsFixed(1)} m, "
          "${outcome.positions.length} luminaires. "
          "Emin ${mn.toStringAsFixed(0)} lx, Emax ${mx.toStringAsFixed(0)} lx.",
          ltr: true,
        ),
        pw.SizedBox(height: 6),
        pw.Table(
          border: pw.TableBorder.all(color: PdfColors.white, width: 0.5),
          children: [
            for (final row in printRows)
              pw.TableRow(
                children: [
                  for (final v in row)
                    pw.Container(
                      color: pdfColor(luxColor(v, mn, mx)),
                      padding: const pw.EdgeInsets.all(2),
                      child: pw.Text(
                        v.toStringAsFixed(0),
                        textAlign: pw.TextAlign.center,
                        style: pw.TextStyle(
                            font: font, fontSize: 7, color: PdfColors.white),
                      ),
                    ),
                ],
              ),
          ],
        ),
        pw.SizedBox(height: 12),
        heading(s.t("vis_room3d")),
        body(
          "Isometric false-colour view (azimuth 35°, elevation 35°). "
          "Colours on the workplane; back walls show vertical illuminance.",
          ltr: true,
        ),
        pw.SizedBox(height: 6),
        _pdfRoom3d(
          outcome: outcome,
          luminaire: luminaire,
          ceilingM: ceilingM ?? 3.0,
          workplaneM: workplaneM,
          maintenanceFactor: maintenanceFactor,
          minLux: mn,
          maxLux: mx,
          font: font,
          fontBold: fontBold,
        ),
        pw.SizedBox(height: 12),
        heading(s.t("vis_isolux")),
        body(
          "Isolux contours at ${isoluxLevels(mn, mx).map((v) => v.toStringAsFixed(0)).join(", ")} lx "
          "over the workplane grid.",
          ltr: true,
        ),
        pw.SizedBox(height: 6),
        _pdfIsolux(
          outcome: outcome,
          minLux: mn,
          maxLux: mx,
          font: font,
          fontBold: fontBold,
        ),
        if (ugrResult != null) ...[
          pw.SizedBox(height: 12),
          heading(s.t("ugr_title")),
          pw.TableHelper.fromTextArray(
            headers: ["", ""],
            data: [
              if (ugrResult.values["ugr_max"] != null)
                ["UGRmax", ugrResult.values["ugr_max"]!.toStringAsFixed(1)],
              if (ugrResult.values["ugr_limit"] != null)
                ["UGR limit", ugrResult.values["ugr_limit"]!.toStringAsFixed(0)],
              if (ugrResult.values["background_luminance_cd_m2"] != null)
                [
                  "Lb (cd/m2)",
                  ugrResult.values["background_luminance_cd_m2"]!
                      .toStringAsFixed(1)
                ],
              [
                "Status",
                ugrResult.ok ? s.t("ugr_pass") : s.t("ugr_fail"),
              ],
            ],
            cellStyle: pw.TextStyle(font: font, fontSize: 10),
            headerStyle: pw.TextStyle(font: fontBold, fontSize: 10),
          ),
          for (final w in ugrResult.warningKeys) body("• ${s.t(w)}"),
        ],
        pw.SizedBox(height: 12),
        heading(s.t("steps")),
        ...result.steps.map((st) => body(st, ltr: true)),
        pw.SizedBox(height: 12),
        heading(s.t("assumptions")),
        ...result.assumptions.map((a) => body("• $a")),
        pw.SizedBox(height: 12),
        heading(s.t("warnings")),
        if (result.warningKeys.isEmpty)
          body(s.t("no_warnings"))
        else
          ...result.warningKeys.map((w) => body("• ${s.t(w)}")),
        pw.SizedBox(height: 12),
        heading(s.t("references")),
        ...result.references.map((r) => body("• $r")),
        if (result.clauseRefs.isNotEmpty) ...[
          pw.SizedBox(height: 12),
          heading(s.t("clause_refs")),
          ...result.clauseRefs.map((c) => body("• ${c.refLabel}", ltr: true)),
        ],
        pw.SizedBox(height: 24),
        pw.Divider(),
        pw.Text(s.t("pdf_disclaimer"),
            textDirection: dir, style: pw.TextStyle(font: font, fontSize: 9)),
        body("Electro Engineer — engine v$engineVersion", ltr: true),
      ],
    ),
  );

  return doc.save();
}

PdfColor _toPdfColor(Color c) => PdfColor(c.r, c.g, c.b);

pw.Widget _pdfLuxLegend(double mn, double mx, pw.Font font) {
  return pw.Row(
    children: [
      pw.Text("${mn.toStringAsFixed(0)} lx",
          textDirection: pw.TextDirection.ltr,
          style: pw.TextStyle(font: font, fontSize: 8)),
      pw.SizedBox(width: 4),
      pw.Expanded(
        child: pw.Row(
          children: [
            for (var i = 0; i < 20; i++)
              pw.Expanded(
                child: pw.Container(
                  height: 8,
                  color: _toPdfColor(
                      luxColor(mn + (mx - mn) * (i + 0.5) / 20, mn, mx)),
                ),
              ),
          ],
        ),
      ),
      pw.SizedBox(width: 4),
      pw.Text("${mx.toStringAsFixed(0)} lx",
          textDirection: pw.TextDirection.ltr,
          style: pw.TextStyle(font: font, fontSize: 8)),
    ],
  );
}

/// Simplified isometric 3D view for the PDF: floor cells as coloured
/// quads, visible wall bands, ceiling luminaire markers and legend.
/// Reuses the in-app geometry ([buildRoom3DQuads]) at a fixed angle.
pw.Widget _pdfRoom3d({
  required LightingOutcome outcome,
  required Luminaire? luminaire,
  required double ceilingM,
  required double workplaneM,
  required double maintenanceFactor,
  required double minLux,
  required double maxLux,
  required pw.Font font,
  required pw.Font fontBold,
}) {
  const azimuth = 35.0;
  const elevation = 35.0;
  const widthPt = 500.0;
  const heightPt = 300.0;
  final length = outcome.lengthM;
  final width = outcome.widthM;

  final wallGrids = <String, List<List<(double, double, double)>>>{};
  if (luminaire != null) {
    for (final wall in const ["north", "south", "east", "west"]) {
      wallGrids[wall] = wallLuxGrid3d(
        wall: wall,
        luminaire: luminaire,
        positions: outcome.positions,
        lengthM: length,
        widthM: width,
        ceilingM: ceilingM,
        maintenanceFactor: maintenanceFactor,
      );
    }
  }
  final quads = buildRoom3DQuads(
    outcome: outcome,
    wallGrids: wallGrids,
    ceilingM: ceilingM,
    workplaneM: workplaneM,
    azimuthDeg: azimuth,
    elevationDeg: elevation,
    minLux: minLux,
    maxLux: maxLux,
  );

  (double, double) project(double x, double y, double z) {
    final p = projectRoom3d(x, y, z,
        lengthM: length,
        widthM: width,
        ceilingM: ceilingM,
        azimuthDeg: azimuth,
        elevationDeg: elevation);
    return (p.$1, p.$2);
  }

  var minX = double.infinity, maxX = double.negativeInfinity;
  var minY = double.infinity, maxY = double.negativeInfinity;
  for (final x in [0.0, length]) {
    for (final y in [0.0, width]) {
      for (final z in [0.0, ceilingM]) {
        final (sx, sy) = project(x, y, z);
        if (sx < minX) minX = sx;
        if (sx > maxX) maxX = sx;
        if (sy < minY) minY = sy;
        if (sy > maxY) maxY = sy;
      }
    }
  }
  final spanX = maxX - minX == 0 ? 1.0 : maxX - minX;
  final spanY = maxY - minY == 0 ? 1.0 : maxY - minY;
  final scale = (widthPt / spanX < heightPt / spanY
          ? widthPt / spanX
          : heightPt / spanY) *
      0.92;
  final ox = widthPt / 2 - (minX + maxX) / 2 * scale;
  final oy = heightPt / 2 - (minY + maxY) / 2 * scale;
  (double, double) at(double x, double y, double z) {
    final (sx, sy) = project(x, y, z);
    return (ox + sx * scale, oy + sy * scale);
  }

  pw.Widget dimLabel(double x, double y, String text) => pw.Positioned(
        left: x - 30,
        top: y - 6,
        child: pw.SizedBox(
          width: 60,
          child: pw.Text(
            text,
            textDirection: pw.TextDirection.ltr,
            textAlign: pw.TextAlign.center,
            style: pw.TextStyle(font: fontBold, fontSize: 9),
          ),
        ),
      );
  final lenMid = at(length / 2, 0, 0);
  final widMid = at(0, width / 2, 0);
  final hMid = at(0, 0, ceilingM / 2);

  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    children: [
      pw.SizedBox(
        width: widthPt,
        height: heightPt,
        child: pw.Stack(
          children: [
            pw.CustomPaint(
              size: const PdfPoint(widthPt, heightPt),
              painter: (canvas, size) {
            double cy(double top) => heightPt - top;
            void quad(List<(double, double, double)> pts, PdfColor fill) {
              canvas.setFillColor(fill);
              for (var i = 0; i < pts.length; i++) {
                final (px, py) = at(pts[i].$1, pts[i].$2, pts[i].$3);
                if (i == 0) {
                  canvas.moveTo(px, cy(py));
                } else {
                  canvas.lineTo(px, cy(py));
                }
              }
              canvas.closePath();
              canvas.fillPath();
            }

            void line3d(double x1, double y1, double z1, double x2, double y2,
                double z2, PdfColor color, double w) {
              final a = at(x1, y1, z1);
              final b = at(x2, y2, z2);
              canvas.setStrokeColor(color);
              canvas.setLineWidth(w);
              canvas.drawLine(a.$1, cy(a.$2), b.$1, cy(b.$2));
              canvas.strokePath();
            }

            quad(
              [(0, 0, 0), (length, 0, 0), (length, width, 0), (0, width, 0)],
              PdfColors.grey200,
            );
            for (final q in quads) {
              quad(q.points, _toPdfColor(q.color));
            }
            const frame = PdfColors.grey800;
            for (final (x, y) in [
              (0.0, 0.0),
              (length, 0.0),
              (length, width),
              (0.0, width),
            ]) {
              line3d(x, y, 0, x, y, ceilingM, frame, 1);
            }
            line3d(0, 0, ceilingM, length, 0, ceilingM, frame, 1);
            line3d(length, 0, ceilingM, length, width, ceilingM, frame, 1);
            line3d(length, width, ceilingM, 0, width, ceilingM, frame, 1);
            line3d(0, width, ceilingM, 0, 0, ceilingM, frame, 1);
            for (final (x, y) in outcome.positions) {
              final (px, py) = at(x, y, ceilingM);
              canvas.setFillColor(PdfColors.white);
              canvas.setStrokeColor(PdfColors.black);
              canvas.setLineWidth(1);
              canvas.drawEllipse(px, cy(py), 4, 4);
              canvas.fillPath();
              canvas.drawEllipse(px, cy(py), 4, 4);
              canvas.strokePath();
            }
              },
            ),
            dimLabel(lenMid.$1, lenMid.$2 + 14, "${length.toStringAsFixed(1)} m"),
            dimLabel(widMid.$1 - 10, widMid.$2, "${width.toStringAsFixed(1)} m"),
            dimLabel(hMid.$1 - 14, hMid.$2, "${ceilingM.toStringAsFixed(1)} m"),
          ],
        ),
      ),
      pw.SizedBox(height: 6),
      _pdfLuxLegend(minLux, maxLux, font),
    ],
  );
}

/// 2D plan with isolux contours over the heatmap cells for the PDF.
pw.Widget _pdfIsolux({
  required LightingOutcome outcome,
  required double minLux,
  required double maxLux,
  required pw.Font font,
  required pw.Font fontBold,
}) {
  const widthPt = 500.0;
  final length = outcome.lengthM;
  final width = outcome.widthM;
  if (length <= 0 || width <= 0) return pw.SizedBox();
  final heightPt = (widthPt * width / length).clamp(160.0, 340.0).toDouble();
  const pad = 24.0;
  final scaleX = (widthPt - pad * 2) / length;
  final scaleY = (heightPt - pad * 2) / width;
  final scale = scaleX < scaleY ? scaleX : scaleY;
  final wPx = length * scale;
  final hPx = width * scale;
  final ox = (widthPt - wPx) / 2;
  final oy = (heightPt - hPx) / 2;
  double px(double x) => ox + x * scale;
  double py(double y) => oy + hPx - y * scale;

  final levels = isoluxLevels(minLux, maxLux);
  final contours = isoluxSegments(
      outcome.grid, outcome.gridX, outcome.gridY, levels);

  final labels = <pw.Widget>[];
  for (final contour in contours) {
    (double, double, double, double)? longest;
    var longestLen = -1.0;
    for (final seg in contour.segments) {
      final dx = px(seg.$3) - px(seg.$1);
      final dy = py(seg.$4) - py(seg.$2);
      final len = dx * dx + dy * dy;
      if (len > longestLen) {
        longestLen = len;
        longest = seg;
      }
    }
    if (longest != null) {
      labels.add(pw.Positioned(
        left: px((longest.$1 + longest.$3) / 2) - 12,
        top: py((longest.$2 + longest.$4) / 2) - 6,
        child: pw.Container(
          width: 24,
          alignment: pw.Alignment.center,
          child: pw.Text(
            contour.level.toStringAsFixed(0),
            textDirection: pw.TextDirection.ltr,
            style: pw.TextStyle(
                font: fontBold, fontSize: 8, color: PdfColors.white),
          ),
        ),
      ));
    }
  }

  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    children: [
      pw.SizedBox(
        width: widthPt,
        height: heightPt,
        child: pw.Stack(
          children: [
            pw.CustomPaint(
              size: PdfPoint(widthPt, heightPt),
              painter: (canvas, size) {
                double cy(double top) => heightPt - top;
                // Heatmap cells.
                final xs = outcome.gridX;
                final ys = outcome.gridY;
                final margin = outcome.wallMarginM;
                final nx = xs.length;
                final ny = ys.length;
                double cellL(int i) => i == 0 ? margin : (xs[i - 1] + xs[i]) / 2;
                double cellR(int i) =>
                    i == nx - 1 ? length - margin : (xs[i] + xs[i + 1]) / 2;
                double cellB(int j) => j == 0 ? margin : (ys[j - 1] + ys[j]) / 2;
                double cellT(int j) =>
                    j == ny - 1 ? width - margin : (ys[j] + ys[j + 1]) / 2;
                for (var j = 0; j < ny; j++) {
                  for (var i = 0; i < nx; i++) {
                    canvas.setFillColor(_toPdfColor(
                        luxColor(outcome.grid[j][i], minLux, maxLux)));
                    canvas.drawRect(
                      px(cellL(i)),
                      cy(py(cellB(j))),
                      px(cellR(i)) - px(cellL(i)),
                      py(cellB(j)) - py(cellT(j)),
                    );
                    canvas.fillPath();
                  }
                }
                // Isolux lines.
                canvas.setStrokeColor(PdfColors.white);
                canvas.setLineWidth(1.1);
                for (final contour in contours) {
                  for (final seg in contour.segments) {
                    canvas.drawLine(
                        px(seg.$1), cy(py(seg.$2)), px(seg.$3), cy(py(seg.$4)));
                    canvas.strokePath();
                  }
                }
                // Room border + luminaires.
                canvas.setStrokeColor(PdfColors.black);
                canvas.setLineWidth(1.2);
                canvas.drawRect(px(0), cy(py(0)), wPx, hPx);
                canvas.strokePath();
                for (final (x, y) in outcome.positions) {
                  canvas.setFillColor(PdfColors.white);
                  canvas.setStrokeColor(PdfColors.black);
                  canvas.setLineWidth(0.8);
                  canvas.drawEllipse(px(x), cy(py(y)), 3.5, 3.5);
                  canvas.fillPath();
                  canvas.drawEllipse(px(x), cy(py(y)), 3.5, 3.5);
                  canvas.strokePath();
                }
              },
            ),
            ...labels,
          ],
        ),
      ),
      pw.SizedBox(height: 6),
      _pdfLuxLegend(minLux, maxLux, font),
    ],
  );
}
