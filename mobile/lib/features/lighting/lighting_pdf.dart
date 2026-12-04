import "package:flutter/material.dart";
import "package:flutter/services.dart" show rootBundle;
import "package:intl/intl.dart" hide TextDirection;
import "package:pdf/pdf.dart";
import "package:pdf/widgets.dart" as pw;
import "package:printing/printing.dart";

import "../../core/calc/calc_result.dart";
import "../../core/l10n/app_strings.dart";
import "../../core/lighting/lighting_design.dart";
import "../calculators/pdf_visuals.dart";
import "widgets/heatmap.dart" show luxColor;

/// Lighting report PDF: summary, layout data, lux grid heatmap table,
/// steps, assumptions, warnings and references (Phase 3).
Future<void> exportLightingPdf(
  BuildContext context,
  LightingOutcome outcome,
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
