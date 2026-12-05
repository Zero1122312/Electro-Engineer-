/// Phase 16 lighting report PDF: room inputs, luminaire datasheet,
/// layout drawing, lux-grid heatmap, EN 12464-1 compliance table,
/// advisor verdict + computed fixes, LENI/LPD. Follows the
/// drawing_pdf/lighting_pdf patterns (NotoSansArabic fonts, RTL
/// shaping, release-gate footer).
library;

import "dart:math";
import "dart:typed_data" show Uint8List;

import "package:flutter/services.dart" show rootBundle;
import "package:intl/intl.dart" hide TextDirection;
import "package:pdf/pdf.dart";
import "package:pdf/widgets.dart" as pw;
import "package:printing/printing.dart";

import "../../../core/calc/calc_result.dart";
import "../../../core/calc/drawing.dart";
import "../../../core/l10n/app_strings.dart";
import "../../../core/lighting/lighting_design.dart";
import "../../../core/lighting/luminaire_models.dart";
import "../../../core/lighting/luminaire_repository.dart";
import "../../../core/lighting/luminaire_seed.dart";
import "../../calculators/pdf_gate_footer.dart";
import "advisor_panel.dart" show advisorFindingsOf, advisorSuggestionsOf, advisorVerdictOf;
import "luminaire_catalog.dart" show luminairePhotometryStatusKey;

Future<(pw.Font, pw.Font)> _fonts() async {
  final regular =
      await rootBundle.load("assets/fonts/NotoSansArabic-Regular.ttf");
  final bold = await rootBundle.load("assets/fonts/NotoSansArabic-Bold.ttf");
  return (pw.Font.ttf(regular), pw.Font.ttf(bold));
}

PdfColor _heatColor(double t) {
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

/// Build the A4 lighting report PDF bytes for one room + luminaire
/// + advisor result (split from the share call so tests can verify
/// the document).
Future<Uint8List> buildLightingReportPdf({
  required PlanRoom room,
  required Luminaire luminaire,
  required CalcResult advisor,
  required AppStrings strings,
  List<Luminaire> alternatives = const [],
}) async {
  final s = strings;
  final (font, fontBold) = await _fonts();
  final dateStr = DateFormat("yyyy-MM-dd HH:mm").format(DateTime.now());
  final isRtl = s.t("app_title").contains("المهندس");
  final dir = isRtl ? pw.TextDirection.rtl : pw.TextDirection.ltr;
  final v = advisor.values;
  double val(String key) => v[key] ?? 0;
  final mf = double.tryParse(advisor.inputs["MF"] ?? "") ?? 0.8;
  final reflectances = advisor.inputs["Reflectances"] ?? "70/50/20";

  SpaceType? space;
  for (final sp in spaceTypes) {
    if (sp.id == room.useType) space = sp;
  }
  final spaceLabel = space == null
      ? room.useType
      : (isRtl ? space.nameAr : space.nameEn);
  final lumName = isRtl ? luminaire.nameAr : luminaire.nameEn;
  final verdict = advisorVerdictOf(advisor);
  // The bundled Arabic font subset lacks check/warning glyphs.
  String pdfSafe(String text) => text.replaceAll(RegExp(r"[✓✗⚠•]"), "").trim();
  final verdictLabel = pdfSafe(s.t("advisor_verdict_$verdict") ==
          "advisor_verdict_$verdict"
      ? verdict.toUpperCase()
      : s.t("advisor_verdict_$verdict"));

  // The bundled NotoSansArabic subset has no Latin glyphs, so Latin
  // text (brand names, units) falls back to Helvetica; Arabic text
  // needs explicit RTL direction in every cell (TableHelper does
  // not set it, which reverses Arabic words).
  final latin = pw.Font.helvetica();
  final latinBold = pw.Font.helveticaBold();
  pw.TextStyle styleOf(pw.Font f, double size) =>
      pw.TextStyle(font: f, fontFallback: [latin, latinBold], fontSize: size);
  pw.Widget heading(String text) => pw.Text(
        text,
        textDirection: dir,
        style: styleOf(fontBold, 13),
      );
  pw.Widget body(String text, {bool ltr = false}) => pw.Text(
        text,
        textDirection: ltr ? pw.TextDirection.ltr : dir,
        style: styleOf(font, 10.5),
      );
  pw.Widget cell(String text, {bool bold = false, double size = 10}) =>
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: pw.Text(
          text,
          // Pure-Latin values (brand, URL, units) must stay LTR or
          // the bidi algorithm reverses them inside RTL cells.
          textDirection: RegExp(r"[\u0600-\u06FF]").hasMatch(text)
              ? dir
              : pw.TextDirection.ltr,
          style: styleOf(bold ? fontBold : font, size),
        ),
      );
  pw.Widget dataTable(List<String> headers, List<List<String>> rows,
          {double size = 10}) =>
      pw.Table(
        border: pw.TableBorder.all(color: PdfColors.grey600, width: 0.5),
        children: [
          pw.TableRow(
            decoration: const pw.BoxDecoration(color: PdfColors.grey200),
            children: [for (final h in headers) cell(h, bold: true, size: size)],
          ),
          for (final row in rows)
            pw.TableRow(children: [for (final c in row) cell(c, size: size)]),
        ],
      );
  pw.Widget kvTable(List<List<String>> rows) => dataTable(const ["", ""], rows);

  // Lux grid from the advisor's evaluated positions (bbox space).
  final positions = <(double, double)>[
    for (final p in (advisor.details["positions"] as List? ?? const []))
      (((p as List)[0] as num).toDouble(), (p[1] as num).toDouble())
  ];
  LightingOutcome? outcome;
  if (positions.isNotEmpty) {
    try {
      outcome = calculatePointGrid(
        lengthM: room.lengthM,
        widthM: room.widthM,
        ceilingM: room.ceilingHeightM,
        workplaneM: room.workingPlaneHeightM,
        luminaire: luminaire,
        positions: positions,
        maintenanceFactor: mf,
        reflectanceSet: reflectances,
        targetLux: room.targetLux,
        u0Target: room.u0Target,
      );
    } on CalcValidationException {
      outcome = null;
    }
  }

  final doc = pw.Document();
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      footer: (ctx) => pdfGateFooter(font, fontBold, dir, s),
      build: (ctx) => [
        pw.Text(s.t("report_title"),
            textDirection: dir,
            style: pw.TextStyle(font: fontBold, fontFallback: [pw.Font.helveticaBold()], fontSize: 18)),
        pw.SizedBox(height: 4),
        body("${room.name} - $lumName - ${s.t("report_generated")}: $dateStr",
            ltr: true),
        pdfGateStatusLine(font, fontBold, dir, s),
        pw.Divider(),
        heading(s.t("report_room_inputs")),
        kvTable([
          [s.t("report_room_name"), room.name],
          [
            s.t("report_dimensions"),
            "${room.lengthM.toStringAsFixed(2)} × ${room.widthM.toStringAsFixed(2)}"
          ],
          [s.t("report_area"), val("area_m2").toStringAsFixed(2)],
          [s.t("report_room_index"), val("room_index_k").toStringAsFixed(3)],
          [s.t("report_ceiling"), room.ceilingHeightM.toStringAsFixed(2)],
          [
            s.t("report_workplane"),
            room.workingPlaneHeightM.toStringAsFixed(2)
          ],
          [s.t("report_space_type"), spaceLabel],
          [s.t("report_reflectances"), reflectances],
          [s.t("report_mf"), mf.toStringAsFixed(2)],
        ]),
        pw.SizedBox(height: 12),
        heading(s.t("report_luminaire")),
        kvTable([
          [s.t("cad_catalog_brand"), luminaire.brand],
          [
            s.t("cad_catalog_lumens"),
            "${luminaire.lumens.toStringAsFixed(0)} lm"
          ],
          [
            s.t("cad_catalog_power"),
            "${luminaire.watts.toStringAsFixed(0)} W"
          ],
          [
            s.t("cad_catalog_efficacy"),
            "${luminaire.efficacyLmPerW.toStringAsFixed(0)} lm/W"
          ],
          [
            s.t("cad_catalog_cct"),
            luminaire.cctOptionsK.isEmpty
                ? "${luminaire.cctK.toStringAsFixed(0)} K"
                : luminaire.cctOptionsK
                    .map((c) => "${c.toStringAsFixed(0)} K")
                    .join(" · ")
          ],
          [s.t("cad_catalog_cri"), luminaire.cri.toStringAsFixed(0)],
          if (luminaire.beamAngleDeg > 0)
            [
              s.t("cad_catalog_beam"),
              "${luminaire.beamAngleDeg.toStringAsFixed(0)}°"
            ],
          if (luminaire.ipRating.isNotEmpty)
            [s.t("cad_catalog_ip"), luminaire.ipRating],
          if (luminaire.lengthMm > 0 || luminaire.widthMm > 0)
            [
              s.t("cad_catalog_dimensions"),
              "${luminaire.lengthMm.toStringAsFixed(0)} × ${luminaire.widthMm.toStringAsFixed(0)} × ${luminaire.heightMm.toStringAsFixed(0)}"
            ],
          [s.t("cad_catalog_mounting"), luminaire.mounting],
          [s.t("cad_catalog_shr"), luminaire.shrMax.toStringAsFixed(2)],
          if (luminaire.ugrRating > 0)
            [
              s.t("cad_catalog_ugr_rating"),
              luminaire.ugrRating.toStringAsFixed(0)
            ],
          [
            s.t("report_photometry_status"),
            s.t(luminairePhotometryStatusKey(luminaire))
          ],
          if (luminaire.sourceUrl.isNotEmpty)
            [s.t("report_source"), luminaire.sourceUrl],
        ]),
        pw.SizedBox(height: 12),
        heading(s.t("report_layout")),
        pw.SizedBox(height: 4),
        _layoutDrawing(room, positions, font, fontBold, dir),
        pw.SizedBox(height: 12),
        if (outcome != null) ...[
          heading(s.t("report_heatmap")),
          body(s.t("report_heatmap_note")),
          pw.SizedBox(height: 4),
          _heatmapTable(outcome, font),
          pw.SizedBox(height: 12),
        ],
        heading(s.t("report_compliance")),
        dataTable(
          [
            s.t("report_check"),
            s.t("report_value"),
            s.t("report_requirement"),
            s.t("report_status"),
          ],
          [
            [
              "Eavg (lx)",
              val("e_avg_lux").toStringAsFixed(0),
              ">= ${val("target_lux").toStringAsFixed(0)}",
              val("pass_eavg") == 1 ? s.t("report_pass") : s.t("report_fail"),
            ],
            [
              "U0",
              val("u0").toStringAsFixed(2),
              ">= ${val("u0_required").toStringAsFixed(2)}",
              val("pass_u0") == 1 ? s.t("report_pass") : s.t("report_fail"),
            ],
            [
              "UGR",
              val("ugr") > 0 ? val("ugr").toStringAsFixed(1) : "-",
              val("ugr_limit") > 0
                  ? "<= ${val("ugr_limit").toStringAsFixed(0)}"
                  : "-",
              val("pass_ugr") == 1 ? s.t("report_pass") : s.t("report_fail"),
            ],
            [
              "Ra",
              val("ra_luminaire").toStringAsFixed(0),
              val("ra_required") > 0
                  ? ">= ${val("ra_required").toStringAsFixed(0)}"
                  : "-",
              val("pass_ra") == 1 ? s.t("report_pass") : s.t("report_fail"),
            ],
          ],
        ),
        pw.SizedBox(height: 12),
        heading(s.t("report_advisor")),
        body("${s.t("report_verdict")}: $verdictLabel"),
        for (final f in advisorFindingsOf(advisor))
          body(
              "- ${pdfSafe(s.t("advisor_finding_$f") == "advisor_finding_$f" ? f : s.t("advisor_finding_$f"))}"),
        if (advisorSuggestionsOf(advisor).isNotEmpty) ...[
          pw.SizedBox(height: 6),
          body(s.t("report_suggestions")),
          dataTable(
            [
              s.t("report_check"),
              s.t("report_luminaire"),
              "C×R=N",
              "Eavg",
              "U0",
              "UGR",
              "W",
            ],
            [
              for (final suggestion in advisorSuggestionsOf(advisor))
                () {
                  final sugLum = findLuminaire(
                      [...alternatives, luminaire],
                      "${suggestion["luminaire_id"]}");
                  final kind = "${suggestion["kind"]}";
                  final ugr = suggestion["ugr"] as num?;
                  return [
                    s.t("advisor_suggestion_kind_$kind") ==
                            "advisor_suggestion_kind_$kind"
                        ? kind
                        : s.t("advisor_suggestion_kind_$kind"),
                    sugLum == null
                        ? "${suggestion["luminaire_id"]}"
                        : (isRtl ? sugLum.nameAr : sugLum.nameEn),
                    "${(suggestion["cols"] as num?)?.round()}×${(suggestion["rows"] as num?)?.round()}=${(suggestion["count"] as num?)?.round()}",
                    "${(suggestion["e_avg_lux"] as num?)?.toStringAsFixed(0)}",
                    "${(suggestion["u0"] as num?)?.toStringAsFixed(2)}",
                    ugr == null ? "-" : ugr.toStringAsFixed(1),
                    "${(suggestion["total_power_w"] as num?)?.toStringAsFixed(0)}",
                  ];
                }()
            ],
            size: 9,
          ),
        ],
        pw.SizedBox(height: 12),
        heading(s.t("report_energy")),
        kvTable([
          [s.t("report_total_power"), val("total_power_w").toStringAsFixed(0)],
          [s.t("report_lpd"), val("lpd_w_per_m2").toStringAsFixed(2)],
          [s.t("report_leni"), val("leni_kwh_m2_year").toStringAsFixed(2)],
        ]),
        pw.SizedBox(height: 12),
        heading(s.t("results")),
        kvTable([
          for (final e in advisor.values.entries)
            [e.key, e.value.toStringAsFixed(3)]
        ]),
        pw.SizedBox(height: 8),
        for (final step in advisor.steps) body("• $step", ltr: true),
        for (final w in advisor.warningKeys) body("⚠ ${s.t(w)}"),
        for (final r in advisor.references) body("• $r", ltr: true),
      ],
    ),
  );
  return doc.save();
}

/// Room outline (rect or traced polygon) with luminaire positions,
/// drawn in bbox space.
pw.Widget _layoutDrawing(PlanRoom room, List<(double, double)> positions,
    pw.Font font, pw.Font fontBold, pw.TextDirection dir) {
  const widthPt = 460.0;
  const heightPt = 300.0;
  final length = room.lengthM <= 0 ? 1.0 : room.lengthM;
  final width = room.widthM <= 0 ? 1.0 : room.widthM;
  const pad = 0.4;
  final scale = min(widthPt / (length + 2 * pad), heightPt / (width + 2 * pad));
  final drawnW = (length + 2 * pad) * scale;
  final drawnH = (width + 2 * pad) * scale;
  final offX = (widthPt - drawnW) / 2;
  final offY = (heightPt - drawnH) / 2;
  double px(double x) => offX + (x + pad) * scale;
  double py(double y) => offY + (width - y + pad) * scale;

  final outline = room.polygon == null
      ? [(0.0, 0.0), (length, 0.0), (length, width), (0.0, width)]
      : [for (final p in room.polygon!) (p.$1 - room.x, p.$2 - room.y)];

  return pw.SizedBox(
    width: widthPt,
    height: heightPt,
    child: pw.Stack(
      children: [
        pw.CustomPaint(
          size: const PdfPoint(widthPt, heightPt),
          painter: (canvas, size) {
            canvas
              ..setStrokeColor(PdfColors.blueGrey800)
              ..setLineWidth(1.6);
            canvas.moveTo(px(outline.first.$1), py(outline.first.$2));
            for (final p in outline.skip(1)) {
              canvas.lineTo(px(p.$1), py(p.$2));
            }
            canvas.closePath();
            canvas.strokePath();
            canvas
              ..setFillColor(const PdfColor.fromInt(0xFFF2B705))
              ..setStrokeColor(PdfColors.blueGrey800)
              ..setLineWidth(0.8);
            for (final (x, y) in positions) {
              canvas.drawEllipse(px(x), py(y), 7, 7);
              canvas.fillAndStrokePath();
            }
          },
        ),
        for (var i = 0; i < positions.length; i++)
          pw.Positioned(
            left: px(positions[i].$1) - 8,
            top: py(positions[i].$2) - 6,
            child: pw.Text(
              "L${i + 1}",
              textDirection: pw.TextDirection.ltr,
              style: pw.TextStyle(font: fontBold, fontFallback: [pw.Font.helveticaBold()], fontSize: 7),
            ),
          ),
        pw.Positioned(
          left: px(length / 2) - 60,
          top: py(width / 2) - 8,
          child: pw.Text(
            room.name,
            textDirection: dir,
            style: pw.TextStyle(font: fontBold, fontFallback: [pw.Font.helveticaBold()], fontSize: 11),
          ),
        ),
        pw.Positioned(
          left: px(length / 2) - 60,
          top: py(0) + 4,
          child: pw.Text(
            "${length.toStringAsFixed(1)} × ${width.toStringAsFixed(1)} m",
            textDirection: pw.TextDirection.ltr,
            style: pw.TextStyle(font: font, fontFallback: [pw.Font.helvetica()], fontSize: 9),
          ),
        ),
      ],
    ),
  );
}

/// Lux heatmap table with per-cell values (grid sampled to at most
/// 16×12 cells for print; full grid stays in-app).
pw.Widget _heatmapTable(LightingOutcome outcome, pw.Font font) {
  final grid = outcome.grid;
  if (grid.isEmpty || grid.first.isEmpty) return pw.SizedBox.shrink();
  var mn = double.infinity, mx = double.negativeInfinity;
  for (final row in grid) {
    for (final v in row) {
      mn = min(mn, v);
      mx = max(mx, v);
    }
  }
  final stepX = (outcome.gridX.length / 16).ceil().clamp(1, 10);
  final stepY = (outcome.gridY.length / 12).ceil().clamp(1, 10);
  final rows = <List<double>>[
    for (var j = grid.length - 1; j >= 0; j -= stepY)
      [for (var i = 0; i < grid[j].length; i += stepX) grid[j][i]]
  ];
  return pw.Table(
    border: pw.TableBorder.all(color: PdfColors.white, width: 0.6),
    children: [
      for (final row in rows)
        pw.TableRow(
          children: [
            for (final value in row)
              pw.Container(
                color: _heatColor(mx > mn ? (value - mn) / (mx - mn) : 0.5),
                padding:
                    const pw.EdgeInsets.symmetric(horizontal: 2, vertical: 3),
                child: pw.Text(
                  value.toStringAsFixed(0),
                  textDirection: pw.TextDirection.ltr,
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(font: font, fontFallback: [pw.Font.helvetica()], fontSize: 7.5),
                ),
              )
          ],
        )
    ],
  );
}

/// Generate the report and hand it to the platform share/print
/// flow (same Printing path as the plan PDF).
Future<void> shareLightingReportPdf({
  required PlanRoom room,
  required Luminaire luminaire,
  required CalcResult advisor,
  required AppStrings strings,
  List<Luminaire> alternatives = const [],
}) async {
  final bytes = await buildLightingReportPdf(
    room: room,
    luminaire: luminaire,
    advisor: advisor,
    strings: strings,
    alternatives: alternatives,
  );
  await Printing.sharePdf(
      bytes: bytes, filename: "lighting_report_${room.id}.pdf");
}
