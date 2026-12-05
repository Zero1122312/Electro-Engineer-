import "package:material_ui/material_ui.dart";
import "package:flutter/services.dart" show rootBundle;
import "package:intl/intl.dart" hide TextDirection;
import "package:pdf/pdf.dart";
import "package:pdf/widgets.dart" as pw;
import "package:printing/printing.dart";

import "../../core/calc/calc_result.dart";
import "../../core/calc/panel_design.dart";
import "../../core/l10n/app_strings.dart";
import "../calculators/pdf_gate_footer.dart";
import "../../core/panels/panel_models.dart";
import "../calculators/pdf_visuals.dart";
import "widgets/panel_front_layout.dart";

/// Panel schedule PDF (Phase 4): panel summary, circuit schedule table
/// with protection-check outcomes, balance data, steps, assumptions,
/// warnings and references — Arabic RTL aware like the lighting report.
Future<void> exportPanelPdf(
  BuildContext context,
  SavedPanel panel,
  PanelOutcome outcome,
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
  final v = result.values;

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
  String yn(bool ok) => ok ? "✓" : "✗";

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
        body(
            "${panel.config.name} — ${s.t("panel_schedule_title")} — ${s.t("pdf_date")}: $dateStr",
            ltr: true),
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
          data: [
            ["Ik (kA)", v["ik_ka"]?.toStringAsFixed(2) ?? "-"],
            [
              "Demand (kW / kVA)",
              "${v["demand_kw"]?.toStringAsFixed(2)} / ${v["demand_kva"]?.toStringAsFixed(2)}"
            ],
            [
              "L1/L2/L3 (A)",
              "${v["phase_l1_a"]?.toStringAsFixed(1)} / ${v["phase_l2_a"]?.toStringAsFixed(1)} / ${v["phase_l3_a"]?.toStringAsFixed(1)}"
            ],
            [
              "Imbalance (%)",
              v["imbalance_percent"]?.toStringAsFixed(2) ?? "-"
            ],
            ["Incoming (A)", v["incoming_in_a"]?.toStringAsFixed(0) ?? "-"],
            ["Busbar (A)", v["busbar_suggested_a"]?.toStringAsFixed(0) ?? "-"],
            ["Neutral (A)", v["neutral_current_a"]?.toStringAsFixed(1) ?? "-"],
            [
              "Modules / rows",
              "${v["modules_with_spare"]?.toStringAsFixed(0)} / ${v["enclosure_rows"]?.toStringAsFixed(0)}"
            ],
          ],
          cellStyle: pw.TextStyle(font: font, fontSize: 10),
          headerStyle: pw.TextStyle(font: fontBold, fontSize: 10),
        ),
        pw.SizedBox(height: 12),
        pdfPanelFront(
          PanelFrontLayout.fromOutcome(panel, outcome),
          s,
          font,
          fontBold,
          dir,
        ),
        pw.SizedBox(height: 12),
        heading(s.t("panel_schedule_title")),
        pw.TableHelper.fromTextArray(
          headers: [
            s.t("panel_col_circuit"),
            s.t("panel_col_phase"),
            "Ib (A)",
            s.t("panel_col_breaker"),
            s.t("panel_col_cable"),
            "ΔV%",
            "If/Ia (A)",
            s.t("panel_col_checks"),
          ],
          data: outcome.circuits
              .map((c) => [
                    c.name,
                    c.assignedPhase,
                    c.ibA.toStringAsFixed(1),
                    "${c.breakerCurve}${c.breakerInA?.toStringAsFixed(0) ?? "-"}",
                    "${c.cableSizeMm2 ?? "-"} mm²",
                    c.vdPct?.toStringAsFixed(2) ?? "-",
                    "${c.faultCurrentEndA?.toStringAsFixed(0) ?? "-"}/${c.iaA?.toStringAsFixed(0) ?? "-"}",
                    "${s.t("panel_check_coordination")} ${yn(c.coordinationOk)} • "
                        "${s.t("panel_check_icu")} ${yn(c.icuOk)} • "
                        "${s.t("panel_check_disconnection")} ${yn(c.disconnectionOk)} • "
                        "${s.t("panel_check_vd")} ${yn(c.vdOk)}",
                  ])
              .toList(),
          cellStyle: pw.TextStyle(font: font, fontSize: 8),
          headerStyle: pw.TextStyle(font: fontBold, fontSize: 8),
        ),
        if (outcome.balanceChanges.isNotEmpty) ...[
          pw.SizedBox(height: 12),
          heading(s.t("panel_balance_suggestion")),
          ...outcome.balanceChanges.entries
              .map((e) => body("${e.key} → ${e.value}", ltr: true)),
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

  await Printing.sharePdf(
    bytes: await doc.save(),
    filename: "electro_engineer_panel_${panel.config.name}.pdf",
  );
}
