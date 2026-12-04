import "dart:math";

import "package:material_ui/material_ui.dart";
import "package:flutter/services.dart" show rootBundle;
import "package:intl/intl.dart" hide TextDirection;
import "package:pdf/pdf.dart";
import "package:pdf/widgets.dart" as pw;
import "package:printing/printing.dart";

import "../../core/calc/power_design.dart";
import "../../core/l10n/app_strings.dart";

/// SLD PDF sheet (Phase 5): A4 landscape single-line diagram drawn from
/// the structured SldOutcome (same layout numbers as the app painter
/// and the Python SVG), plus a feeder schedule table. Arabic RTL aware
/// like the panel/lighting reports.
Future<void> exportSldPdf(
  BuildContext context,
  SldOutcome sld,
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

  const pageW = 841.89; // A4 landscape pt
  const margin = 28.0;
  final scale = (pageW - 2 * margin) / sld.widthPx;
  final diagramH = sldHeight * scale;
  final cx = sld.centerX;

  pw.Widget txt(String t, double size,
          {bool bold = false, PdfColor color = PdfColors.black}) =>
      pw.Text(t,
          textDirection: pw.TextDirection.ltr,
          style: pw.TextStyle(
              font: bold ? fontBold : font, fontSize: size, color: color));

  pw.Widget hline(double x1, double y, double x2, PdfColor color,
          {double w = 1.2}) =>
      pw.Positioned(
        left: x1 * scale,
        top: y * scale,
        child: pw.Container(width: (x2 - x1) * scale, height: w, color: color),
      );

  pw.Widget vline(double x, double y1, double y2, PdfColor color,
          {double w = 1.2}) =>
      pw.Positioned(
        left: x * scale,
        top: y1 * scale,
        child: pw.Container(width: w, height: (y2 - y1) * scale, color: color),
      );

  pw.Widget box(double x, double y, double w, double h, PdfColor border,
          {PdfColor? fill}) =>
      pw.Positioned(
        left: x * scale,
        top: y * scale,
        child: pw.Container(
          width: w * scale,
          height: h * scale,
          decoration: pw.BoxDecoration(
            color: fill,
            border: pw.Border.all(color: border, width: 1.2),
          ),
        ),
      );

  pw.Widget breaker(double centerX, double centerY, PdfColor color) {
    const w = 30.0;
    final diag = sqrt(w * w + sldBreakerH * sldBreakerH);
    final angle = atan2(sldBreakerH, w);
    return pw.Stack(children: [
      box(centerX - w / 2, centerY - sldBreakerH / 2, w, sldBreakerH, color,
          fill: PdfColors.white),
      // DIN-device details (visual upgrade): terminals + toggle,
      // matching the in-app SLD breaker symbol.
      box(centerX - 3, centerY - sldBreakerH / 2 - 4, 6, 4, color,
          fill: PdfColors.white),
      box(centerX - 3, centerY + sldBreakerH / 2, 6, 4, color,
          fill: PdfColors.white),
      box(centerX - 4.5, centerY - 7, 9, 14, color, fill: PdfColors.white),
      pw.Positioned(
        left: centerX * scale - diag * scale / 2,
        top: centerY * scale - 0.6,
        child: pw.Transform.rotate(
          angle: -angle,
          child: pw.Container(width: diag * scale, height: 1.2, color: color),
        ),
      ),
    ]);
  }

  pw.Widget centeredText(
          String t, double x, double y, double size, PdfColor color,
          {bool bold = false}) =>
      pw.Positioned(
        left: x * scale - 75 * scale,
        top: y * scale - size * 0.6,
        child: pw.SizedBox(
          width: 150 * scale,
          child: pw.Text(t,
              textAlign: pw.TextAlign.center,
              textDirection: pw.TextDirection.ltr,
              style: pw.TextStyle(
                  font: bold ? fontBold : font,
                  fontSize: size * scale + 2,
                  color: color)),
        ),
      );

  final diagram = pw.Stack(children: [
    centeredText(
        "${sld.panelName} — Single-Line Diagram", cx, 12, 15, PdfColors.black,
        bold: true),
    box(cx - 110, sldSourceY, 220, sldSourceH, PdfColors.black,
        fill: PdfColor.fromHex("E8F0FE")),
    centeredText(sld.sourceLabel, cx, sldSourceY + 22, 13, PdfColors.black,
        bold: true),
    centeredText(sld.sourceDetail, cx, sldSourceY + 40, 11, PdfColors.black),
    vline(cx, sldSourceY + sldSourceH, sldBusbarY, PdfColors.black),
    breaker(cx, sldIncomerCy, PdfColors.black),
    pw.Positioned(
      left: (cx + 24) * scale,
      top: sldIncomerCy * scale - 6,
      child: txt(
          sld.incomingInA != null
              ? "${sld.incomingCurve}${sld.incomingInA!.toStringAsFixed(0)} A (main)"
              : "Incomer",
          9),
    ),
    hline(sldMargin, sldBusbarY, sld.widthPx - sldMargin, PdfColors.black,
        w: 2.5),
    pw.Positioned(
      left: sldMargin * scale,
      top: (sldBusbarY - 16) * scale,
      child: txt(
          "${sld.busbarA != null ? "Busbar ${sld.busbarA!.toStringAsFixed(0)} A" : "Busbar"} · ${sld.voltageV.toStringAsFixed(0)} V · ${sld.earthing}${sld.ikKa != null ? " · Ik ${sld.ikKa!.toStringAsFixed(1)} kA" : ""}",
          9),
    ),
    for (final f in sld.feeders) ...[
      vline(f.x, sldBusbarY, sldLoadY,
          f.ok == false ? PdfColors.red800 : PdfColors.black),
      breaker(f.x, sldBreakerY + sldBreakerH / 2,
          f.ok == false ? PdfColors.red800 : PdfColors.black),
      box(f.x - 55, sldLoadY, 110, sldLoadH,
          f.ok == false ? PdfColors.red800 : PdfColors.black,
          fill: PdfColor.fromHex("F4F6F8")),
      centeredText(f.name, f.x, sldLoadY + sldLoadH / 2, 12,
          f.ok == false ? PdfColors.red800 : PdfColors.black,
          bold: true),
      centeredText(
          "${f.phaseLabel} · ${f.breakerLabel}",
          f.x,
          sldLoadY + sldLoadH + 14,
          11,
          f.ok == false ? PdfColors.red800 : PdfColors.black),
      centeredText(f.cableLabel, f.x, sldLoadY + sldLoadH + 32, 11,
          f.ok == false ? PdfColors.red800 : PdfColors.black),
      centeredText(
          [f.loadLabel, f.rcdLabel].where((t) => t.isNotEmpty).join(" · "),
          f.x,
          sldLoadY + sldLoadH + 50,
          11,
          f.ok == false ? PdfColors.red800 : PdfColors.black),
    ],
    box(sldMargin, sldHeight - 64, sld.widthPx - 2 * sldMargin, 48,
        PdfColors.black,
        fill: PdfColor.fromHex("F4F6F8")),
    pw.Positioned(
      left: (sldMargin + 10) * scale,
      top: (sldHeight - 48) * scale,
      child: txt(
          "${sld.panelName} · ${sld.voltageV.toStringAsFixed(0)} V · ${sld.phases}φ · ${sld.earthing} · ${sld.feeders.length} feeders",
          9),
    ),
    pw.Positioned(
      left: (sldMargin + 10) * scale,
      top: (sldHeight - 30) * scale,
      child: txt(
          "Electro Engineer — preliminary SLD, verify before construction", 8),
    ),
  ]);

  final doc = pw.Document();
  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.all(margin),
      build: (ctx) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(s.t("pdf_title"),
              textDirection: dir,
              style: pw.TextStyle(font: fontBold, fontSize: 16)),
          pw.Text(
              "${sld.panelName} — ${s.t("power_sld")} — ${s.t("pdf_date")}: $dateStr",
              textDirection: pw.TextDirection.ltr,
              style: pw.TextStyle(font: font, fontSize: 10)),
          pw.Divider(),
          pw.SizedBox(
            width: pageW - 2 * margin,
            height: diagramH,
            child: diagram,
          ),
          pw.SizedBox(height: 10),
          pw.TableHelper.fromTextArray(
            headers: [
              s.t("panel_col_circuit"),
              s.t("panel_col_phase"),
              s.t("panel_col_breaker"),
              s.t("panel_col_cable"),
              s.t("panel_col_load"),
              s.t("panel_col_checks"),
            ],
            data: sld.feeders
                .map((f) => [
                      f.name,
                      f.phaseLabel,
                      f.breakerLabel,
                      f.cableLabel,
                      f.loadLabel,
                      f.ok == null
                          ? "-"
                          : (f.ok! ? s.t("panel_pass") : s.t("panel_fail")),
                    ])
                .toList(),
            cellStyle: pw.TextStyle(font: font, fontSize: 8),
            headerStyle: pw.TextStyle(font: fontBold, fontSize: 8),
          ),
          pw.SizedBox(height: 8),
          pw.Text(
              "Engine $engineVersionNote · Preliminary — verify device/cable data against manufacturer tables and the panel schedule before construction.",
              textDirection: pw.TextDirection.ltr,
              style: pw.TextStyle(font: font, fontSize: 8)),
        ],
      ),
    ),
  );
  await Printing.layoutPdf(
    onLayout: (_) async => doc.save(),
    name: "sld_${sld.panelName}.pdf",
  );
}

const String engineVersionNote = "1.11.0";
