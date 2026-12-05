/// Release-gate status for generated PDFs (Phase 15C).
///
/// Every generated report carries the gate state from
/// [releaseGate]: a footer on each page plus a status line under the
/// title. While blocking sign-off rows are open the document is
/// marked preliminary and never presents an approved issuance state.
library;

import "package:pdf/widgets.dart" as pw;

import "../../core/calc/verification.dart";
import "../../core/l10n/app_strings.dart";

/// Page footer widget for pw.MultiPage `footer:` — gate status on
/// every page of the report.
pw.Widget pdfGateFooter(
  pw.Font font,
  pw.Font fontBold,
  pw.TextDirection dir,
  AppStrings s,
) {
  final gate = releaseGate();
  final label = gate.gateOpen ? s.t("gate_open") : s.t("gate_preliminary");
  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    children: [
      pw.Divider(thickness: 0.5),
      pw.Text(
        label,
        textDirection: dir,
        style: pw.TextStyle(
          font: gate.gateOpen ? font : fontBold,
          fontFallback: [pw.Font.helvetica(), pw.Font.helveticaBold()],
          fontSize: 8,
        ),
      ),
    ],
  );
}

/// Status line placed under a report title (same gate state as the
/// footer, with the open blocking-row count while closed).
pw.Widget pdfGateStatusLine(
  pw.Font font,
  pw.Font fontBold,
  pw.TextDirection dir,
  AppStrings s,
) {
  final gate = releaseGate();
  final label = gate.gateOpen ? s.t("gate_open") : s.t("gate_preliminary");
  final suffix = gate.gateOpen ? "" : " (${gate.blockingOpen})";
  return pw.Text(
    "$label$suffix",
    textDirection: dir,
    style: pw.TextStyle(
      font: fontBold,
      fontFallback: [pw.Font.helveticaBold()],
      fontSize: 10,
    ),
  );
}
