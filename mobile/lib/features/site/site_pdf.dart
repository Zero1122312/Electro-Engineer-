import "package:material_ui/material_ui.dart";
import "package:flutter/services.dart" show rootBundle;
import "package:intl/intl.dart" hide TextDirection;
import "package:pdf/pdf.dart";
import "package:pdf/widgets.dart" as pw;
import "package:printing/printing.dart";

import "../../core/calc/calc_result.dart";
import "../../core/calc/site_testing.dart";
import "../../core/l10n/app_strings.dart";

/// Test certificate PDF (Phase 7): session summary (counts, pass
/// rate, verdict), a records table (type, circuit, panel, verdict,
/// tester, date), worked steps, assumptions, warnings and clause
/// references. Arabic RTL aware like the other Phase reports.
Future<void> exportTestCertificatePdf(
  BuildContext context,
  CalcResult summary,
  List<TestRecord> records,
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

  final v = summary.values;
  final doc = pw.Document();
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      build: (ctx) => [
        heading(s.t("site_certificate")),
        body(dateStr, ltr: true),
        pw.SizedBox(height: 8),
        body(
            "${s.t('val_total_records')}: ${v['total_records']?.toStringAsFixed(0) ?? '-'} • "
            "${s.t('val_passed_records')}: ${v['passed_records']?.toStringAsFixed(0) ?? '-'} • "
            "${s.t('val_failed_records')}: ${v['failed_records']?.toStringAsFixed(0) ?? '-'} • "
            "${s.t('val_pass_rate')}: ${v['pass_rate_pct']?.toStringAsFixed(1) ?? '-'}%"),
        body(summary.ok ? s.t("st_pass") : s.t("st_fail")),
        pw.SizedBox(height: 12),
        pw.TableHelper.fromTextArray(
          headers: [
            s.t("st_record_test_type"),
            s.t("st_circuit_ref"),
            s.t("st_panel_name"),
            s.t("st_record_verdict"),
            s.t("st_tester"),
            s.t("st_instrument"),
          ],
          data: records
              .map((r) => [
                    r.testType,
                    r.circuitRef,
                    r.panelName,
                    r.passed ? s.t("st_pass") : s.t("st_fail"),
                    r.tester,
                    r.instrument,
                  ])
              .toList(),
          headerStyle: pw.TextStyle(font: fontBold, fontSize: 10),
          cellStyle: pw.TextStyle(font: font, fontSize: 10),
          cellAlignment: pw.Alignment.center,
        ),
        pw.SizedBox(height: 12),
        heading(s.t("results")),
        ...summary.steps.map((step) => body(step, ltr: true)),
        pw.SizedBox(height: 8),
        ...summary.assumptions.map((a) => body(a, ltr: true)),
        pw.SizedBox(height: 8),
        ...summary.warningKeys
            .map((w) => body(warningTextsEn[w] ?? w, ltr: true)),
        pw.SizedBox(height: 8),
        ...summary.references.map((r) => body(r, ltr: true)),
        pw.SizedBox(height: 8),
        ...summary.clauseRefs
            .map((c) => body("${c.refLabel} — ${c.topic}", ltr: true)),
        pw.SizedBox(height: 8),
        body("Engine $engineVersion", ltr: true),
      ],
    ),
  );

  await Printing.sharePdf(
    bytes: await doc.save(),
    filename: "test-certificate.pdf",
  );
}
