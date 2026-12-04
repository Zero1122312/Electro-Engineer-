import "package:material_ui/material_ui.dart";
import "package:flutter/services.dart" show rootBundle;
import "package:intl/intl.dart" hide TextDirection;
import "package:pdf/pdf.dart";
import "package:pdf/widgets.dart" as pw;
import "package:printing/printing.dart";

import "../../core/l10n/app_strings.dart";
import "../../core/projects/project_models.dart";
import "pm_helpers.dart";

/// Phase 11 progress-report PDF: summary, milestone timeline, task
/// table, site-progress bars, document register and open issues.
/// Arabic RTL aware like the other phase reports; numbers stay LTR.
Future<void> exportProgressReportPdf(
    BuildContext context, Project project, AppStrings s) async {
  final regular =
      await rootBundle.load("assets/fonts/NotoSansArabic-Regular.ttf");
  final bold = await rootBundle.load("assets/fonts/NotoSansArabic-Bold.ttf");
  final font = pw.Font.ttf(regular);
  final fontBold = pw.Font.ttf(bold);
  final isAr = s.t("app_title").contains("المهندس");
  final dir = isAr ? pw.TextDirection.rtl : pw.TextDirection.ltr;
  final dateStr = DateFormat("yyyy-MM-dd HH:mm").format(DateTime.now());
  final report = pmReportOf(project);
  final d = report.details;

  pw.Widget heading(String text, [double size = 14]) => pw.Text(text,
      textDirection: dir, style: pw.TextStyle(font: fontBold, fontSize: size));
  pw.Widget body(String text, {bool ltr = false, bool bold = false}) =>
      pw.Text(text,
          textDirection: ltr ? pw.TextDirection.ltr : dir,
          style: pw.TextStyle(font: bold ? fontBold : font, fontSize: 10));

  List<Map<String, dynamic>> maps(String key) =>
      (d[key] as List? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();

  pw.Widget table(List<List<String>> rows, {List<bool> ltrCols = const []}) {
    return pw.Table(
      border: pw.TableBorder.all(width: 0.5),
      children: [
        for (var r = 0; r < rows.length; r++)
          pw.TableRow(children: [
            for (var c = 0; c < rows[r].length; c++)
              pw.Padding(
                padding: const pw.EdgeInsets.all(3),
                child: body(rows[r][c],
                    bold: r == 0,
                    ltr: c < ltrCols.length && ltrCols[c]),
              ),
          ]),
      ],
    );
  }

  pw.Widget bar(String label, double pct) {
    final clamped = pct.clamp(0, 100) / 100;
    return pw.Row(children: [
      pw.SizedBox(width: 110, child: body(label)),
      pw.Expanded(
        child: pw.Stack(children: [
          pw.Container(height: 10, color: PdfColors.grey300),
          pw.Container(
              height: 10,
              width: 300 * clamped,
              color: PdfColors.teal600),
        ]),
      ),
      pw.SizedBox(width: 8),
      body("${pct.toStringAsFixed(0)}%", ltr: true),
    ]);
  }

  final milestones = maps("milestones");
  final tasks = maps("tasks");
  final siteSeries = maps("site_series");
  final documents = maps("documents");
  final issues = maps("issues");
  final systems = Map<String, dynamic>.from(d["system_progress"] as Map? ?? {});
  final summaryLines =
      (d[isAr ? "summary_lines_ar" : "summary_lines_en"] as List? ?? [])
          .map((e) => "$e")
          .toList();

  final doc = pw.Document();
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    build: (ctx) => [
      heading(s.t("pm_report_export"), 20),
      pw.SizedBox(height: 6),
      heading(project.name, 16),
      if (project.client.isNotEmpty) body(project.client),
      if (project.site.isNotEmpty) body(project.site),
      body(dateStr, ltr: true),
      pw.SizedBox(height: 14),
      heading(s.t("pm_overall_progress")),
      pw.SizedBox(height: 6),
      bar(s.t("pm_overall_progress"),
          report.values["overall_progress_pct"] ?? 0),
      if ((report.values["task_progress_pct"] ?? -1) >= 0)
        bar(s.t("pm_task_progress"), report.values["task_progress_pct"]!),
      if ((report.values["site_progress_pct"] ?? -1) >= 0)
        bar(s.t("pm_site_progress"), report.values["site_progress_pct"]!),
      for (final system in ["lighting", "power", "fire", "earthing"])
        if (systems[system] != null)
          bar(s.t("pm_sys_$system"), (systems[system] as num).toDouble()),
      pw.SizedBox(height: 10),
      for (final line in summaryLines) body(line),
      pw.SizedBox(height: 16),
      heading(s.t("pm_milestones")),
      pw.SizedBox(height: 6),
      table([
        [s.t("pm_milestone_date"), s.t("pm_milestone_name"),
         s.t("pm_percent_complete"), s.t("pm_task_status")],
        for (final m in milestones)
          [
            "${m["date"]}",
            "${isAr && "${m["name_ar"]}".isNotEmpty ? m["name_ar"] : m["name_en"]}",
            "${(m["percent_complete"] as num).toStringAsFixed(0)}%",
            "${m["status"]}",
          ],
      ], ltrCols: const [true, false, true, true]),
      pw.SizedBox(height: 16),
      heading(s.t("pm_tasks")),
      pw.SizedBox(height: 6),
      table([
        [s.t("pm_task_title"), s.t("pm_task_status"), s.t("pm_due_date")],
        for (final t in tasks)
          [
            "${isAr && "${t["title_ar"]}".isNotEmpty ? t["title_ar"] : t["title_en"]}",
            s.t("pm_status_${t["status"]}"),
            "${t["due_date"]}",
          ],
      ], ltrCols: const [false, false, true]),
    ],
  ));
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    build: (ctx) => [
      heading(s.t("pm_site_log")),
      pw.SizedBox(height: 6),
      table([
        [s.t("pm_site_date"), s.t("pm_sys_lighting"), s.t("pm_sys_power"),
         s.t("pm_sys_fire"), s.t("pm_sys_earthing")],
        for (final e in siteSeries)
          [
            "${e["date"]}",
            for (final sys in ["lighting", "power", "fire", "earthing"])
              e["${sys}_pct"] == null
                  ? "—"
                  : "${(e["${sys}_pct"] as num).toStringAsFixed(0)}%",
          ],
      ], ltrCols: const [true, true, true, true, true]),
      pw.SizedBox(height: 16),
      heading(s.t("pm_register")),
      pw.SizedBox(height: 6),
      table([
        ["#", s.t("pm_task_title"), s.t("pm_doc_version"), s.t("pm_doc_current")],
        for (var i = 0; i < documents.length; i++)
          [
            "${i + 1}",
            "${documents[i]["title"]} (${s.t("pm_kind_${documents[i]["kind"]}")})",
            "v${documents[i]["version"]}",
            documents[i]["current"] == true ? "✓" : "",
          ],
      ], ltrCols: const [true, false, true, true]),
      pw.SizedBox(height: 16),
      heading(s.t("pm_open_issues")),
      pw.SizedBox(height: 6),
      if (issues.isEmpty)
        body(s.t("pm_no_issues"))
      else
        for (final issue in issues)
          body("• ${s.t("pm_issue_${issue["kind"]}")}: ${issue["ref"]}"),
      pw.SizedBox(height: 16),
      body(s.t("warn_pm_guidance")),
    ],
  ));
  await Printing.sharePdf(
      bytes: await doc.save(), filename: "progress-${project.id}.pdf");
}
