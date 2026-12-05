/// Phase 5 Dart parity tests: reference vectors S-X from
/// calculation_engine/reference_vectors.json (hand-computed), plus
/// behaviour checks for the extended incoming-device data.
import "dart:math";

import "package:electro_engineer/core/calc/calc_result.dart";
import "package:electro_engineer/core/calc/power_design.dart";
import "package:flutter_test/flutter_test.dart";

void expectClose(double actual, double expected, [String? label]) {
  expect(actual, closeTo(expected, expected.abs() * 0.001 + 1e-9),
      reason: label);
}

void main() {
  test("engine version is 1.13.1", () {
    expect(engineVersion, "1.13.1");
  });

  test("S transformer vector", () {
    final r = calculateTransformerSizing(
        demandKva: 400, loadingTarget: 0.8, pf: 0.9, voltageV: 400);
    final v = r.values;
    expectClose(v["required_kva"]!, 500);
    expect(v["selected_kva"], 500);
    expectClose(v["loading_pct"]!, 80);
    expectClose(v["rated_current_a"]!, 500000 / (sqrt(3) * 400));
    expectClose(v["total_loss_w"]!, 4450);
    expectClose(v["efficiency_pct"]!, 360000 / 364450 * 100);
    expectClose(v["annual_loss_kwh"]!, 25491.6);
    expectClose(v["ik_terminal_ka"]!, 500 / (sqrt(3) * 0.4 * 0.04) / 1000);
    expect(r.ok, isTrue);
    expect(r.clauseRefs.map((c) => c.clauseId),
        contains("eg-code:power-supply"));
  });

  test("T generator vector (DOL)", () {
    final r = calculateGeneratorSizing(
        runningKw: 100,
        runningPf: 0.8,
        largestMotorKw: 30,
        motorPf: 0.85,
        motorEfficiency: 0.9,
        startMethod: "dol");
    final v = r.values;
    final motorKva = 30 / (0.9 * 0.85);
    expectClose(v["running_kva"]!, 125);
    expectClose(v["motor_kva"]!, motorKva);
    expectClose(v["starting_kva"]!, motorKva * 6);
    expectClose(v["peak_kva"]!, 87.5 + motorKva * 6);
    expectClose(v["required_kva"]!, (motorKva * 6 - motorKva) / 0.6);
    expect(v["selected_kva"], 400);
    expectClose(v["voltage_dip_pct"]!,
        motorKva * 6 / (motorKva * 6 + 400 / 0.12) * 100);
    expectClose(v["fuel_lph"]!, 320 * (0.06 + 0.21 * (100 / 320)));
    expect(r.ok, isTrue);
  });

  test("generator VSD reduces size; validation throws", () {
    final r = calculateGeneratorSizing(
        runningKw: 100, largestMotorKw: 30, startMethod: "vsd");
    expect(r.values["selected_kva"], 150);
    expect(
        () => calculateGeneratorSizing(runningKw: 50, largestMotorKw: 60),
        throwsA(isA<CalcValidationException>()));
  });

  test("U UPS vector", () {
    final r = calculateUpsSizing(
        loadKw: 18, loadPf: 0.9, autonomyMin: 15, batteryVoltageV: 192);
    final v = r.values;
    expectClose(v["load_kva"]!, 20);
    expect(v["selected_kva"], 30);
    expectClose(v["battery_wh"]!, 18000 * 0.25 / (0.92 * 0.85 * 0.8));
    expectClose(v["battery_ah"]!, v["battery_wh"]! / 192);
    expect(v["blocks_per_string"], 16);
    expect(v["block_ah"], 38);
    expect(v["total_blocks"], 16);
    expect(r.ok, isTrue);
    expect(() => calculateUpsSizing(loadKw: 10, batteryVoltageV: 100),
        throwsA(isA<CalcValidationException>()));
  });

  test("V PF correction vector + resonance", () {
    final r = calculatePfCorrection(
        loadKw: 100,
        pfInitial: 0.75,
        pfTarget: 0.95,
        voltageV: 400,
        phases: 3,
        shortCircuitKva: 10000);
    final v = r.values;
    double tan(double pf) => sqrt(1 - pf * pf) / pf;
    expectClose(v["q1_kvar"]!, 100 * tan(0.75));
    expectClose(v["qc_required_kvar"]!, 100 * (tan(0.75) - tan(0.95)));
    expect(v["bank_kvar"], 60);
    expect(v["steps_count"], 12);
    expectClose(v["achieved_pf"]!,
        100 / sqrt(100 * 100 + pow(100 * tan(0.75) - 60, 2)));
    expectClose(v["capacitor_current_a"]!, 60000 / (sqrt(3) * 400));
    expect(v["recommended_breaker_a"], 160);
    expectClose(v["resonance_order"]!, sqrt(10000 / 60));
    expect(v["detuned_recommended"], 0);
    final r5 = calculatePfCorrection(
        loadKw: 100, pfInitial: 0.75, shortCircuitKva: 1500);
    expectClose(r5.values["resonance_order"]!, 5);
    expect(r5.values["detuned_recommended"], 1);
    expect(r5.warningKeys, contains("warn_resonance"));
  });

  test("W earthing vector", () {
    final r = calculateEarthing(
        soilResistivityOhmM: 100,
        rodLengthM: 3,
        rodDiameterMm: 16,
        rodCount: 4,
        targetOhm: 10,
        earthingSystem: "TT",
        rcdMa: 30,
        plateAreaM2: 0.5);
    final v = r.values;
    final r1 = 100 / (2 * pi * 3) * log(4 * 3 / 0.016);
    expectClose(v["r_single_rod_ohm"]!, r1);
    expectClose(v["utilization_factor"]!, 0.75);
    expectClose(v["r_rods_ohm"]!, r1 / 3);
    expect(v["required_rods"], 5);
    expectClose(v["r_plate_ohm"]!, 100 / (4 * sqrt(0.5 / pi)));
    expect(r.ok, isFalse);
    expect(r.warningKeys, contains("warn_earth_target"));
    expect(r.clauseRefs.map((c) => c.clauseId),
        contains("iec60364-5-54:542"));
  });

  test("extended incoming device selection", () {
    final d = selectIncomingDevice(900, 40)!;
    expect(d.ratingA, 1000);
    expect(d.deviceType, "MCCB");
    expect(d.icuKa, 50);
    expect(d.icuOk, isTrue);
    final acb = selectIncomingDevice(1700, 70)!;
    expect(acb.deviceType, "ACB");
    expect(acb.icuOk, isFalse);
    expect(selectIncomingDevice(4000), isNull);
    final small = selectIncomingDevice(100, 25)!;
    expect(small.ratingA, 100);
    expect(small.icuKa, 25);
  });

  test("X SLD vector", () {
    final sld = generateSld(
      panelName: "MDB-1",
      voltageV: 400,
      phases: 3,
      earthing: "TN",
      incomingInA: 250,
      incomingCurve: "C",
      busbarA: 250,
      ikKa: 18,
      circuits: const [
        SldFeederInput(
            name: "Lighting",
            phases: 1,
            assignedPhase: "L1",
            breakerInA: 16,
            breakerCurve: "B",
            cableSizeMm2: 2.5,
            lengthM: 30,
            demandKw: 2.3,
            rcdMa: 30,
            ok: true),
        SldFeederInput(
            name: "Sockets",
            phases: 1,
            assignedPhase: "L2",
            breakerInA: 20,
            breakerCurve: "C",
            cableSizeMm2: 4,
            lengthM: 25,
            demandKw: 3.0,
            rcdMa: 30,
            ok: true),
        SldFeederInput(
            name: "AC",
            phases: 3,
            breakerInA: 32,
            breakerCurve: "C",
            cableSizeMm2: 10,
            lengthM: 40,
            demandKw: 15,
            ok: true),
      ],
      sourceLabel: "Transformer 500 kVA",
      sourceDetail: "uk 4%",
    );
    final v = sld.result.values;
    expect(v["feeder_count"], 3);
    expect(v["width_px"], 640);
    expect(v["height_px"], 560);
    expect(v["first_feeder_x"], 115);
    expect(v["last_feeder_x"], 415);
    expect(v["failed_feeders"], 0);
    expect(sld.result.ok, isTrue);
    expect(sld.feeders[0].breakerLabel, "B16 A");
    expect(sld.feeders[0].cableLabel, "2.5 mm² · 30 m");
    expect(sld.feeders[2].phaseLabel, "L1+L2+L3");
    expect(sld.result.details["feeders"], isA<List>());
  });

  test("SLD failed feeder + width scaling", () {
    final sld = generateSld(
      panelName: "DB",
      circuits: [
        for (var i = 0; i < 8; i++)
          SldFeederInput(name: "C$i", ok: i != 3, breakerInA: 16),
      ],
    );
    expect(sld.widthPx, 2 * 40 + 8 * 150);
    expect(sld.result.values["failed_feeders"], 1);
    expect(sld.result.ok, isFalse);
    expect(sld.result.warningKeys, contains("warn_sld_failed_feeders"));
  });
}
