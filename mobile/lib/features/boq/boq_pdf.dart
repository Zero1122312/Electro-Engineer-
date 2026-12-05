import "package:material_ui/material_ui.dart";
import "package:flutter/services.dart" show rootBundle;
import "package:intl/intl.dart" hide TextDirection;
import "package:pdf/pdf.dart";
import "package:pdf/widgets.dart" as pw;
import "package:printing/printing.dart";

import "../../core/calc/boq.dart";
import "../../core/calc/calc_result.dart";
import "../../core/l10n/app_strings.dart";
import "../../core/projects/project_models.dart";
import "../calculators/pdf_gate_footer.dart";

/// BOQ + report-pack PDFs (Phase 8). Arabic RTL aware like the other
/// phase reports; numbers stay LTR.
Future<(pw.Font, pw.Font)> _fonts() async {
  final regular =
      await rootBundle.load("assets/fonts/NotoSansArabic-Regular.ttf");
  final bold = await rootBundle.load("assets/fonts/NotoSansArabic-Bold.ttf");
  return (pw.Font.ttf(regular), pw.Font.ttf(bold));
}

List<BoqItem> _itemsOf(CalcResult r) => (r.details["items"] as List? ?? [])
    .map((e) => BoqItem.fromJson(Map<String, dynamic>.from(e as Map)))
    .toList();

String _fmt(double v) => v.toStringAsFixed(2);

List<pw.Widget> _boqTable(
    CalcResult priced, AppStrings s, pw.TextDirection dir,
    pw.Font font, pw.Font fontBold, bool isAr) {
  final items = _itemsOf(priced);
  pw.Widget cell(String text, {bool bold = false, bool ltr = false}) =>
      pw.Text(text,
          textDirection: ltr ? pw.TextDirection.ltr : dir,
          style: pw.TextStyle(
              font: bold ? fontBold : font, fontSize: bold ? 10 : 9));
  final rows = <List<pw.Widget>>[
    [
      cell("#", bold: true, ltr: true),
      cell(s.t("boq_item"), bold: true),
      cell(s.t("boq_qty"), bold: true),
      cell(s.t("boq_rate"), bold: true),
      cell(s.t("boq_total"), bold: true),
    ],
  ];
  for (var i = 0; i < items.length; i++) {
    final it = items[i];
    rows.add([
      cell("${i + 1}", ltr: true),
      cell(isAr ? it.descriptionAr : it.descriptionEn),
      cell("${_fmt(it.qty)} ${it.unit}", ltr: true),
      cell(_fmt(it.rateEgp ?? 0), ltr: true),
      cell(_fmt(it.totalEgp), ltr: true),
    ]);
  }
  final v = priced.values;
  rows.add([
    cell("", ltr: true),
    cell(s.t("boq_subtotal"), bold: true),
    cell("", ltr: true),
    cell("", ltr: true),
    cell(_fmt(v["subtotal_egp"] ?? 0), bold: true, ltr: true),
  ]);
  rows.add([
    cell("", ltr: true),
    cell("${s.t('boq_contingency')} ${v['contingency_pct']}%"),
    cell("", ltr: true),
    cell("", ltr: true),
    cell(_fmt(v["contingency_egp"] ?? 0), ltr: true),
  ]);
  if ((v["vat_pct"] ?? 0) > 0) {
    rows.add([
      cell("", ltr: true),
      cell("${s.t('boq_vat')} ${v['vat_pct']}%"),
      cell("", ltr: true),
      cell("", ltr: true),
      cell(_fmt(v["vat_egp"] ?? 0), ltr: true),
    ]);
  }
  rows.add([
    cell("", ltr: true),
    cell(s.t("boq_grand_total"), bold: true),
    cell("", ltr: true),
    cell("", ltr: true),
    cell(_fmt(v["grand_total_egp"] ?? 0), bold: true, ltr: true),
  ]);
  return [
    pw.Table(
      border: pw.TableBorder.all(width: 0.5),
      columnWidths: const {
        0: pw.FixedColumnWidth(24),
        1: pw.FlexColumnWidth(3),
        2: pw.FlexColumnWidth(1.2),
        3: pw.FlexColumnWidth(1.2),
        4: pw.FlexColumnWidth(1.4),
      },
      children: [
        for (final row in rows)
          pw.TableRow(children: [
            for (final w in row)
              pw.Padding(padding: const pw.EdgeInsets.all(3), child: w),
          ]),
      ],
    ),
    pw.SizedBox(height: 6),
    cell(s.t("boq_rates_note")),
  ];
}

/// Priced BOQ PDF for one project.
Future<void> exportBoqPdf(BuildContext context, CalcResult priced,
    Project project, AppStrings s) async {
  final (font, fontBold) = await _fonts();
  final isAr = s.t("app_title").contains("المهندس");
  final dir = isAr ? pw.TextDirection.rtl : pw.TextDirection.ltr;
  final dateStr = DateFormat("yyyy-MM-dd HH:mm").format(DateTime.now());
  final doc = pw.Document();
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      footer: (ctx) => pdfGateFooter(font, fontBold, dir, s),
      build: (ctx) => [
        pw.Text(s.t("boq_takeoff"),
            textDirection: dir,
            style: pw.TextStyle(font: fontBold, fontSize: 16)),
        pw.Text("${project.name} • $dateStr",
            textDirection: dir, style: pw.TextStyle(font: font, fontSize: 11)),
        pdfGateStatusLine(font, fontBold, dir, s),
        pw.SizedBox(height: 10),
        ..._boqTable(priced, s, dir, font, fontBold, isAr),
      ],
    ),
  );
  await Printing.sharePdf(
      bytes: await doc.save(), filename: "boq-${project.id}.pdf");
}

/// Combined report pack: cover, contents, calculation summaries,
/// panel schedules, cable schedule, BOQ and certificate summaries.
Future<void> exportReportPackPdf(
  BuildContext context,
  CalcResult pack,
  Project project,
  CalcResult? priced,
  AppStrings s,
) async {
  final (font, fontBold) = await _fonts();
  final isAr = s.t("app_title").contains("المهندس");
  final dir = isAr ? pw.TextDirection.rtl : pw.TextDirection.ltr;
  final dateStr = DateFormat("yyyy-MM-dd HH:mm").format(DateTime.now());

  pw.Widget heading(String text, [double size = 14]) => pw.Text(text,
      textDirection: dir, style: pw.TextStyle(font: fontBold, fontSize: size));
  pw.Widget body(String text, {bool ltr = false}) => pw.Text(text,
      textDirection: ltr ? pw.TextDirection.ltr : dir,
      style: pw.TextStyle(font: font, fontSize: 11));

  final toc = (pack.details["toc"] as List? ?? [])
      .map((e) => Map<String, dynamic>.from(e as Map))
      .toList();
  final chosen = toc.map((t) => "${t['section']}").toSet();
  final doc = pw.Document();

  // Cover + contents + summary
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      footer: (ctx) => pdfGateFooter(font, fontBold, dir, s),
      build: (ctx) => [
        pw.SizedBox(height: 60),
        heading(s.t("boq_pack_title"), 22),
        pw.SizedBox(height: 8),
        heading(project.name, 18),
        if (project.client.isNotEmpty) body(project.client),
        if (project.site.isNotEmpty) body(project.site),
        body(dateStr, ltr: true),
        pdfGateStatusLine(font, fontBold, dir, s),
        pw.SizedBox(height: 24),
        heading(s.t("boq_contents")),
        for (final sec in toc)
          body("${sec['start_page']}. ${isAr ? sec['title_ar'] : sec['title_en']}"),
        pw.SizedBox(height: 16),
        for (final line in (pack.details["summary_lines"] as List? ?? []))
          body("$line"),
      ],
    ),
  );

  // Calculation summaries
  if (chosen.contains("calculations")) {
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        footer: (ctx) => pdfGateFooter(font, fontBold, dir, s),
        build: (ctx) => [
          heading(isAr ? "نتائج الحسابات" : "Calculation results"),
          pw.SizedBox(height: 8),
          for (final c in project.calculations) ...[
            heading(c.title, 12),
            body("${c.result.calculator} • ${c.result.ok ? 'OK' : 'CHECK'}",
                ltr: true),
            for (final e in c.result.values.entries.take(12))
              body("${e.key}: ${e.value.toStringAsFixed(3)}", ltr: true),
            pw.SizedBox(height: 8),
          ],
        ],
      ),
    );
  }

  // Panel schedules
  if (chosen.contains("panels")) {
    final panels = project.calculations
        .where((c) => c.result.calculator == "panel_design")
        .toList();
    if (panels.isNotEmpty) {
      doc.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          build: (ctx) => [
            heading(isAr ? "جداول اللوحات" : "Panel schedules"),
            pw.SizedBox(height: 8),
            for (final p in panels) ...[
              heading(p.title, 12),
              body(
                  "Incoming ${p.result.values['incoming_in_a']} A • Ik ${p.result.values['ik_ka']?.toStringAsFixed(2)} kA • demand ${p.result.values['demand_kw']?.toStringAsFixed(1)} kW",
                  ltr: true),
              pw.SizedBox(height: 4),
              pw.TableHelper.fromTextArray(
                headers: const ["Circuit", "Ph", "In (A)", "Cable (mm²)", "L (m)", "OK"],
                data: [
                  for (final e in (p.result.details["circuits"] as List? ?? []))
                    [
                      "${(e as Map)['name']}",
                      "${e['phases']}",
                      "${e['breaker_in_a']}",
                      "${e['cable_size_mm2']}",
                      "${e['length_m']}",
                      e["ok"] == true ? "OK" : "CHECK",
                    ],
                ],
                cellStyle: pw.TextStyle(font: font, fontSize: 9),
                headerStyle: pw.TextStyle(font: fontBold, fontSize: 9),
              ),
              pw.SizedBox(height: 10),
            ],
          ],
        ),
      );
    }
  }

  // Cable schedule
  if (chosen.contains("cables")) {
    try {
      final schedule = cableSchedule(
          [for (final c in project.calculations) BoqSource(c.title, c.result)]);
      final cables = (schedule.details["cables"] as List? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      if (cables.isNotEmpty) {
        doc.addPage(
          pw.MultiPage(
            pageFormat: PdfPageFormat.a4,
            build: (ctx) => [
              heading(s.t("boq_cable_schedule")),
              pw.SizedBox(height: 8),
              pw.TableHelper.fromTextArray(
                headers: [
                  "#",
                  s.t("boq_from"),
                  s.t("boq_to"),
                  s.t("boq_cable_type"),
                  "mm²",
                  s.t("boq_length"),
                ],
                data: [
                  for (final c in cables)
                    [
                      "${c['cable_no']}",
                      "${c['from']}",
                      "${c['to']}",
                      "${c['type']}",
                      "${c['size_mm2']}",
                      "${c['length_with_waste_m']}",
                    ],
                ],
                cellStyle: pw.TextStyle(font: font, fontSize: 9),
                headerStyle: pw.TextStyle(font: fontBold, fontSize: 9),
              ),
            ],
          ),
        );
      }
    } on CalcValidationException {
      // No panel results — section stays empty.
    }
  }

  // BOQ
  if (chosen.contains("boq") && priced != null) {
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        footer: (ctx) => pdfGateFooter(font, fontBold, dir, s),
        build: (ctx) => [
          heading(s.t("boq_takeoff")),
          pw.SizedBox(height: 8),
          ..._boqTable(priced, s, dir, font, fontBold, isAr),
        ],
      ),
    );
  }

  // Certificates summary
  if (chosen.contains("certificates")) {
    final sessions = project.calculations
        .where((c) => c.result.calculator == "test_session")
        .toList();
    if (sessions.isNotEmpty) {
      doc.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          build: (ctx) => [
            heading(isAr ? "شهادات الاختبار" : "Test certificates"),
            pw.SizedBox(height: 8),
            for (final sess in sessions) ...[
              heading(sess.title, 12),
              body(
                  "Records ${sess.result.values['total_records']?.toStringAsFixed(0)} • passed ${sess.result.values['passed_records']?.toStringAsFixed(0)} • failed ${sess.result.values['failed_records']?.toStringAsFixed(0)} • ${sess.result.ok ? 'PASS' : 'FAIL'}",
                  ltr: true),
              pw.SizedBox(height: 6),
            ],
          ],
        ),
      );
    }
  }

  await Printing.sharePdf(
      bytes: await doc.save(), filename: "report-pack-${project.id}.pdf");
}
