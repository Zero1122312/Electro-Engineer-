import "package:material_ui/material_ui.dart";
import "package:flutter/services.dart" show rootBundle;
import "package:intl/intl.dart" hide TextDirection;
import "package:pdf/pdf.dart";
import "package:pdf/widgets.dart" as pw;
import "package:printing/printing.dart";

import "../../core/calc/calc_result.dart";
import "../../core/calc/fire_elv.dart";
import "../../core/l10n/app_strings.dart";

/// Detector plan PDF sheet (Phase 6): A4 plan drawing (room outline,
/// coverage circles, numbered detectors), detector schedule table,
/// results, steps, assumptions, warnings and references. Arabic RTL
/// aware like the lighting/panel reports.
Future<void> exportDetectorPdf(
  BuildContext context,
  DetectorLayoutOutcome outcome,
  String title,
  AppStrings s,
) async {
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

  // Plan geometry: fit the room into a 500 pt-wide drawing.
  const planW = 500.0;
  final sx = planW / outcome.lengthM;
  final planH = (outcome.widthM * sx).clamp(80.0, 520.0).toDouble();
  final sy = planH / outcome.widthM;
  final v = result.values;
  final sxM = v["spacing_x_m"] ?? 0;
  final syM = v["spacing_y_m"] ?? 0;

  final plan = pw.CustomPaint(
    size: PdfPoint(planW, planH),
    painter: (canvas, size) {
      // PDF canvas origin is bottom-left; positions are metres from
      // the room's bottom-left corner, so map directly.
      double px(double x) => x * sx;
      double py(double y) => y * sy;

      // Coverage circles clipped to the room outline.
      canvas.saveContext();
      canvas.drawRect(0, 0, planW, planH);
      canvas.clipPath();
      canvas.setFillColor(PdfColors.blue50);
      canvas.setStrokeColor(PdfColors.blue200);
      canvas.setLineWidth(0.7);
      final rx = outcome.coverageRadiusM * sx;
      final ry = outcome.coverageRadiusM * sy;
      for (final p in outcome.positions) {
        canvas.drawEllipse(px(p.$1), py(p.$2), rx, ry);
        canvas.fillPath();
        canvas.drawEllipse(px(p.$1), py(p.$2), rx, ry);
        canvas.strokePath();
      }
      canvas.restoreContext();

      // Room outline.
      canvas.setStrokeColor(PdfColors.black);
      canvas.setLineWidth(1.4);
      canvas.drawRect(0, 0, planW, planH);
      canvas.strokePath();

      // Detector glyphs (visual upgrade): housing ring, sensing
      // chamber and status LED, matching the in-app detector plan.
      for (final p in outcome.positions) {
        final cx = px(p.$1);
        final cy = py(p.$2);
        // Housing ring.
        canvas.setFillColor(PdfColors.white);
        canvas.setStrokeColor(PdfColors.blue700);
        canvas.setLineWidth(1.1);
        canvas.drawEllipse(cx, cy, 7, 7);
        canvas.fillPath();
        canvas.drawEllipse(cx, cy, 7, 7);
        canvas.strokePath();
        // Sensing chamber.
        canvas.setFillColor(PdfColors.blue700);
        canvas.drawEllipse(cx, cy, 3.2, 3.2);
        canvas.fillPath();
        // Status LED.
        canvas.setFillColor(PdfColors.red700);
        canvas.drawEllipse(cx + 4.6, cy + 4.6, 1.3, 1.3);
        canvas.fillPath();
      }
    },
  );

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
        heading(s.t("plan_title")),
        body(
          "Room ${outcome.lengthM.toStringAsFixed(1)} x ${outcome.widthM.toStringAsFixed(1)} m, "
          "${outcome.positions.length} detector(s), spacing "
          "${sxM.toStringAsFixed(2)} x ${syM.toStringAsFixed(2)} m, "
          "coverage radius ${outcome.coverageRadiusM.toStringAsFixed(2)} m. "
          "Coordinates from the bottom-left corner.",
          ltr: true,
        ),
        pw.SizedBox(height: 6),
        pw.Center(child: plan),
        pw.SizedBox(height: 12),
        heading(s.t("fire_detector")),
        pw.TableHelper.fromTextArray(
          headers: ["#", "X (m)", "Y (m)"],
          data: [
            for (var i = 0; i < outcome.positions.length; i++)
              [
                "${i + 1}",
                outcome.positions[i].$1.toStringAsFixed(2),
                outcome.positions[i].$2.toStringAsFixed(2),
              ]
          ],
          cellStyle: pw.TextStyle(font: font, fontSize: 10),
          headerStyle: pw.TextStyle(font: fontBold, fontSize: 10),
        ),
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

  await Printing.sharePdf(
    bytes: await doc.save(),
    filename: "electro_engineer_${result.calculator}.pdf",
  );
}
