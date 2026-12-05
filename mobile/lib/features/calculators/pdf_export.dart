import "package:material_ui/material_ui.dart";
import "package:flutter/services.dart" show rootBundle;
import "package:intl/intl.dart";
import "package:pdf/pdf.dart";
import "package:pdf/widgets.dart" as pw;
import "package:printing/printing.dart";
import "../../core/calc/calc_result.dart";
import "../../core/l10n/app_strings.dart";
import "pdf_gate_footer.dart";
import "pdf_visuals.dart";

/// Builds a PDF report from a [CalcResult] and opens the share/print sheet.
/// Note: the pdf package has limited RTL shaping; Arabic strings use
/// textDirection rtl and numbers stay LTR.
Future<void> exportResultPdf(
  BuildContext context,
  CalcResult result,
  String title,
  AppStrings s,
) async {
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

  final doc = pw.Document();
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      footer: (ctx) => pdfGateFooter(font, fontBold, dir, s),
      build: (ctx) => [
        pw.Text(s.t("pdf_title"),
            textDirection: dir,
            style: pw.TextStyle(font: fontBold, fontSize: 18)),
        pw.SizedBox(height: 4),
        body("$title — ${s.t("pdf_date")}: $dateStr", ltr: true),
        pdfGateStatusLine(font, fontBold, dir, s),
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
        pdfResultVisuals(result, s, font, fontBold, dir),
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
