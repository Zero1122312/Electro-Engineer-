/// Release gate (Phase 15C, WS3) — Dart mirror proof.
///
/// With the live registry the gate is closed (10 blocking rows open)
/// and reports carry the preliminary status; a test-only fixture with
/// the blocking rows signed opens the same gate code. Real sign-off
/// statuses are never changed.
library;

import "package:flutter_test/flutter_test.dart";

import "package:electro_engineer/core/calc/boq.dart";
import "package:electro_engineer/core/calc/calc_result.dart";
import "package:electro_engineer/core/calc/verification.dart";
import "package:electro_engineer/core/calc/verification_data.dart";

VerificationRow _signedCopy(VerificationRow r) => VerificationRow(
      row: r.row,
      module: r.module,
      priority: r.priority,
      section: r.section,
      titleEn: r.titleEn,
      titleAr: r.titleAr,
      checkEn: r.checkEn,
      where: r.where,
      signed: r.priority == "blocking" ? true : r.signed,
      signedDate: r.signedDate,
      reviewBy: r.reviewBy,
    );

void main() {
  test("gate closed with live registry (10 blocking open)", () {
    final gate = releaseGate();
    expect(gate.gateOpen, isFalse);
    expect(gate.blockingOpen, 10);
    expect(gate.issuanceState, "preliminary");
    expect(gate.statusEn, "Preliminary - blocking verification items open");
    expect(gate.statusAr, "نسخة تجريبية - بنود اعتماد مانعة مفتوحة");
  });

  test("gate opens when blocking rows signed (fixture only)", () {
    final fixture = verificationRowsData.map(_signedCopy).toList();
    final gate = releaseGate(fixture);
    expect(gate.gateOpen, isTrue);
    expect(gate.blockingOpen, 0);
    expect(gate.issuanceState, "issued");
    // Live registry untouched.
    expect(releaseGate().blockingOpen, 10);
  });

  test("report pack carries preliminary status while gate closed", () {
    final source = BoqSource(
      "C1",
      CalcResult(
        calculator: "size_cable",
        inputs: const {},
        values: const {},
        steps: const [],
        assumptions: const [],
        warningKeys: const [],
        references: const [],
        ok: true,
      ),
    );
    final pack = reportPack(projectName: "Gate proof", sources: [source]);
    expect(pack.details["issuance_state"], "preliminary");
    expect(pack.warningKeys, contains("warn_release_gate_closed"));
    final lines = (pack.details["summary_lines"] as List).cast<String>();
    expect(
        lines.any((l) =>
            l.contains("Preliminary - blocking verification items open")),
        isTrue);
    expect(lines.any((l) => l.contains("نسخة تجريبية")), isTrue);
  });

  test("BOQ CSV carries the issuance status row", () {
    final priced = CalcResult(
      calculator: "boq_pricing",
      inputs: const {},
      values: const {
        "subtotal_egp": 0,
        "contingency_pct": 10,
        "contingency_egp": 0,
        "vat_pct": 0,
        "grand_total_egp": 0,
      },
      steps: const [],
      assumptions: const [],
      warningKeys: const [],
      references: const [],
      ok: true,
      details: const {"items": []},
    );
    final csv = boqToCsv(priced);
    expect(csv.startsWith("issuance_status,"), isTrue);
    expect(csv, contains("Preliminary - blocking verification items open"));
    expect(csv, contains("نسخة تجريبية - بنود اعتماد مانعة مفتوحة"));
  });
}
