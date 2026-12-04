import "package:electro_engineer/core/calc/boq.dart";
import "package:electro_engineer/core/calc/calc_result.dart";
import "package:flutter_test/flutter_test.dart";

/// Phase 8 parity: cases AP-AR from
/// calculation_engine/reference_vectors.json (hand-computed there,
/// mirrored here) plus behaviour checks.
///
/// Hand arithmetic: CAB-2.5-3C (20+30)x1.1=55 m; CAB-6-5C 15x1.1=16.5 m;
/// BRK-1P-C-16 rate 350+9x16=494; BRK-3P-C-32 (350+288)x2.1=1339.8;
/// CAB-6-5C rate 150x1.55=232.5 -> 3836.25; subtotal 64914.05;
/// contingency 5% = 3245.70; VAT 14% = 9542.37; total 77702.12 EGP.
CalcResult _result(String calculator, Map<String, double> values,
        {Map<String, dynamic> details = const {}, bool ok = true}) =>
    CalcResult(
      calculator: calculator,
      inputs: const {},
      values: values,
      steps: const [],
      assumptions: const [],
      warningKeys: const [],
      references: const [],
      ok: ok,
      details: details,
    );

List<BoqSource> _sources() => [
      BoqSource(
          "DB-1 panel",
          _result("panel_design", {
            "enclosure_rows": 2,
            "incoming_in_a": 100,
            "incoming_icu_ka": 36,
          }, details: {
            "incoming_device_type": "MCCB",
            "circuits": [
              {
                "name": "C1 lights", "phases": 1, "breaker_in_a": 16,
                "breaker_curve": "C", "rcd_ma": 30, "cable_size_mm2": 2.5,
                "pe_size_mm2": 2.5, "length_m": 20,
              },
              {
                "name": "C2 sockets", "phases": 1, "breaker_in_a": 16,
                "breaker_curve": "C", "rcd_ma": 30, "cable_size_mm2": 2.5,
                "pe_size_mm2": 2.5, "length_m": 30,
              },
              {
                "name": "C3 AC", "phases": 3, "breaker_in_a": 32,
                "breaker_curve": "C", "rcd_ma": null, "cable_size_mm2": 6,
                "pe_size_mm2": 6, "length_m": 15,
              },
            ],
          })),
      BoqSource("Office lighting",
          _result("lighting", {"n_installed": 12})),
      BoqSource("Office detectors",
          _result("detector_layout", {"n_detectors": 8},
              details: {"detector_type": "smoke"})),
    ];

void main() {
  group("reference vectors AP-AR", () {
    test("AP takeoff quantities", () {
      final r = quantityTakeoff(_sources(), wastePct: 10);
      expect(r.ok, isTrue);
      expect(r.values["item_count"], 9);
      final items = (r.details["items"] as List)
          .map((e) => BoqItem.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      final byCode = {for (final it in items) it.code: it};
      expect(byCode["CAB-2.5-3C"]!.qty, 55);
      expect(byCode["CAB-6-5C"]!.qty, 16.5);
      expect(byCode["BRK-1P-C-16"]!.qty, 2);
      expect(byCode["RCD-30"]!.qty, 2);
      expect(byCode["LUM-GEN"]!.qty, 12);
      expect(byCode["DET-SMOKE"]!.qty, 8);
    });

    test("AQ pricing totals", () {
      final t = quantityTakeoff(_sources(), wastePct: 10);
      final items = (t.details["items"] as List)
          .map((e) => BoqItem.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      final p = priceBoq(items, contingencyPct: 5, vatPct: 14);
      expect(p.values["subtotal_egp"], closeTo(64914.05, 0.01));
      expect(p.values["contingency_egp"], closeTo(3245.70, 0.01));
      expect(p.values["vat_egp"], closeTo(9542.37, 0.01));
      expect(p.values["grand_total_egp"], closeTo(77702.12, 0.01));
    });

    test("AR cable schedule", () {
      final cs = cableSchedule(_sources(), wastePct: 10);
      expect(cs.values["cable_count"], 3);
      expect(cs.values["total_length_with_waste_m"], closeTo(71.5, 1e-9));
    });
  });

  group("behaviour", () {
    test("seed rate patterns", () {
      expect(seedRateFor("BRK-1P-C-16")!.$4, 494);
      expect(seedRateFor("BRK-3P-C-32")!.$4, 1339.8);
      expect(seedRateFor("CAB-6-5C")!.$4, 232.5);
      expect(seedRateFor("NOPE-1"), isNull);
    });

    test("user rate override and missing rate", () {
      final p = priceBoq(
        [
          BoqItem(code: "CAM", descriptionEn: "", descriptionAr: "",
              unit: "no", qty: 4, section: "elv"),
          BoqItem(code: "CUSTOM-X", descriptionEn: "", descriptionAr: "",
              unit: "no", qty: 1, section: "elv"),
        ],
        rates: {"CAM": 5000},
        contingencyPct: 0,
        vatPct: 0,
      );
      final items = (p.details["items"] as List)
          .map((e) => BoqItem.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      expect(items[0].rateEgp, 5000);
      expect(items[0].rateSource, "user");
      expect(items[1].rateSource, "missing");
      expect(p.warningKeys, contains("warn_boq_missing_rate"));
    });

    test("report pack manifest and CSV", () {
      final p = priceBoq(
          (quantityTakeoff(_sources()).details["items"] as List)
              .map((e) =>
                  BoqItem.fromJson(Map<String, dynamic>.from(e as Map)))
              .toList());
      final rp = reportPack(
          projectName: "Sample", sources: _sources(), boq: p,
          client: "Client", site: "Cairo");
      final toc = rp.details["toc"] as List;
      expect((toc.first as Map)["section"], "cover");
      expect(rp.values["calculations_passed"], 3);
      expect(boqToCsv(p), contains("CAB-2.5-3C"));
    });

    test("validation errors", () {
      expect(() => quantityTakeoff([]),
          throwsA(isA<CalcValidationException>()));
      expect(() => quantityTakeoff(_sources(), wastePct: 80),
          throwsA(isA<CalcValidationException>()));
      expect(() => priceBoq([]), throwsA(isA<CalcValidationException>()));
    });
  });
}
