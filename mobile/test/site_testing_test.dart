import "package:electro_engineer/core/calc/calc_result.dart";
import "package:electro_engineer/core/calc/site_testing.dart";
import "package:electro_engineer/core/testing/test_records_repository.dart";
import "package:flutter_test/flutter_test.dart";

/// Phase 7 parity: cases AF-AL from
/// calculation_engine/reference_vectors.json (hand-computed there,
/// mirrored here) plus behaviour checks.
void main() {
  group("reference vectors AF-AL", () {
    test("AF insulation 2 MOhm at 30C", () {
      final r = calculateInsulationTest(
        measuredMohm: 2.0,
        circuitVoltageV: 400,
        testVoltageV: 500,
        ambientTempC: 30,
      );
      expect(r.ok, isTrue);
      expect(r.values["min_required_mohm"], 0.5);
      expect(r.values["recommended_test_voltage_v"], 500);
      expect(r.values["corrected_resistance_mohm"], closeTo(4.0, 1e-9));
      expect(r.values["temperature_factor"], closeTo(2.0, 1e-9));
      expect(r.values["margin_ratio"], closeTo(8.0, 1e-9));
      expect(r.values["passed"], 1);
    });

    test("AG loop impedance C16", () {
      final r = calculateLoopImpedanceTest(
        measuredZsOhm: 0.8,
        u0V: 230,
        breakerInA: 16,
        breakerCurve: "C",
      );
      expect(r.ok, isTrue);
      expect(r.values["ia_a"], 160);
      expect(r.values["zs_max_ohm"], closeTo(1.4375, 1e-9));
      expect(r.values["zs_80pct_limit_ohm"], closeTo(1.15, 1e-9));
      expect(r.values["prospective_fault_current_a"], closeTo(287.5, 1e-9));
      expect(r.values["margin_ratio"], closeTo(1.796875, 1e-9));
      expect(r.values["required_disconnection_time_s"], 0.4);
    });

    test("AH RCD 30 mA", () {
      final r = calculateRcdTest(
        idnMa: 30,
        tripTime1xMs: 180,
        tripTime5xMs: 25,
        rampTripMa: 22,
      );
      expect(r.ok, isTrue);
      expect(r.values["passed_1x"], 1);
      expect(r.values["passed_5x"], 1);
      expect(r.values["passed_ramp"], 1);
      expect(r.values["ramp_trip_factor"], closeTo(22 / 30, 1e-9));
    });

    test("AI earth electrode TT 30 mA", () {
      final r = calculateEarthElectrodeTest(
        measuredRaOhm: 18,
        idnMa: 30,
        electrodeLengthM: 3,
      );
      expect(r.ok, isTrue);
      expect(r.values["target_ra_ohm"], closeTo(50 / 0.03, 1e-9));
      expect(r.values["touch_voltage_v"], closeTo(0.54, 1e-9));
      expect(r.values["current_probe_distance_m"], 15);
      expect(r.values["voltage_probe_distance_m"], closeTo(9.3, 1e-9));
    });

    test("AJ continuity 30 m 2.5/1.5", () {
      final r = calculateContinuityR1R2(
        lengthM: 30,
        phaseSizeMm2: 2.5,
        cpcSizeMm2: 1.5,
        measuredOhm: 0.58,
        zeOhm: 0.35,
        breakerInA: 16,
        breakerCurve: "C",
      );
      expect(r.ok, isTrue);
      expect(r.values["r1_ohm"], closeTo(0.21, 1e-9));
      expect(r.values["r2_ohm"], closeTo(0.35, 1e-9));
      expect(r.values["expected_r1r2_ohm"], closeTo(0.56, 1e-9));
      expect(r.values["expected_r1r2_hot_ohm"], closeTo(0.67004, 1e-9));
      expect(r.values["deviation_pct"], closeTo(3.5714285714285716, 1e-9));
      expect(r.values["zs_estimated_ohm"], closeTo(1.02004, 1e-9));
      expect(r.values["zs_max_ohm"], closeTo(1.4375, 1e-9));
    });

    test("AK session summary with one failure", () {
      final r = calculateTestSession(records: const [
        TestRecord(id: "1", testType: "insulation", passed: true),
        TestRecord(id: "2", testType: "insulation", passed: true),
        TestRecord(id: "3", testType: "loop_impedance", passed: true),
        TestRecord(id: "4", testType: "rcd", passed: false),
        TestRecord(id: "5", testType: "continuity", passed: true),
      ]);
      expect(r.ok, isFalse);
      expect(r.values["total_records"], 5);
      expect(r.values["pass_rate_pct"], 80);
      expect(r.values["count_insulation"], 2);
      expect(r.values["passed_rcd"], 0);
      expect((r.details["records"] as List).length, 5);
    });

    test("AL checklist final panel", () {
      final r = calculateCommissioningChecklist(
        panelType: "final",
        earthingSystem: "TN",
        hasRcd: true,
        phases: 3,
      );
      expect(r.ok, isTrue);
      expect(r.values["visual_items"], 10);
      expect(r.values["test_items"], 8);
      expect(r.values["total_items"], 18);
      final items = commissioningChecklistItems(panelType: "final");
      expect(items.first.group, "visual");
      expect(items.map((i) => i.order).toList(),
          List.generate(items.length, (i) => i + 1));
    });
  });

  group("behaviour", () {
    test("insulation failure and bands", () {
      final r = calculateInsulationTest(measuredMohm: 0.4);
      expect(r.ok, isFalse);
      expect(r.warningKeys, contains("warn_insulation_fail"));
      final r2 = calculateInsulationTest(
          measuredMohm: 0.8, circuitVoltageV: 690);
      expect(r2.values["min_required_mohm"], 1.0);
      expect(r2.values["recommended_test_voltage_v"], 1000);
    });

    test("loop impedance 80 % band warns", () {
      final r = calculateLoopImpedanceTest(measuredZsOhm: 1.3);
      expect(r.ok, isTrue);
      expect(r.warningKeys, contains("warn_zs_marginal"));
      final fail = calculateLoopImpedanceTest(measuredZsOhm: 2.0);
      expect(fail.ok, isFalse);
    });

    test("RCD failures", () {
      expect(calculateRcdTest(idnMa: 30, tripTime1xMs: 350).ok, isFalse);
      expect(calculateRcdTest(idnMa: 30, rampTripMa: 12).ok, isFalse);
      expect(
          calculateRcdTest(
                  idnMa: 100, tripTime1xMs: 300, rcdType: "s_type")
              .ok,
          isTrue);
      expect(() => calculateRcdTest(idnMa: 30),
          throwsA(isA<CalcValidationException>()));
    });

    test("earth electrode seasonal failure", () {
      final r = calculateEarthElectrodeTest(
          measuredRaOhm: 8, targetRaOhm: 10, seasonalFactor: 1.5);
      expect(r.ok, isFalse);
      expect(r.values["corrected_ra_ohm"], closeTo(12.0, 1e-9));
    });

    test("continuity high reading fails", () {
      final r = calculateContinuityR1R2(
        lengthM: 30,
        phaseSizeMm2: 2.5,
        cpcSizeMm2: 1.5,
        measuredOhm: 0.9,
      );
      expect(r.ok, isFalse);
    });

    test("checklist variants drop items", () {
      final items = commissioningChecklistItems(
        panelType: "main",
        earthingSystem: "TT",
        hasRcd: false,
        phases: 1,
      );
      final ids = items.map((i) => i.id).toList();
      expect(ids, isNot(contains("tst_rcd")));
      expect(ids, isNot(contains("tst_phase_sequence")));
      expect(ids, contains("vis_incoming"));
    });

    test("records repository round-trip", () async {
      final repo = InMemoryTestRecordsRepository();
      await repo.saveAll(const [
        TestRecord(
            id: "x", testType: "rcd", passed: true, circuitRef: "DB1"),
      ]);
      final loaded = await repo.loadAll();
      expect(loaded.length, 1);
      expect(loaded.first.circuitRef, "DB1");
      expect(loaded.first.passed, isTrue);
    });

    test("engine version is 1.13.0", () {
      expect(engineVersion, "1.13.0");
    });
  });
}
