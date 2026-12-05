/// Phase 4 panel-design parity tests — same hand-computed vectors as
/// calculation_engine/reference_vectors.json (cases P/Q/R) and
/// tests/test_panels.py.
library;

import "package:electro_engineer/core/calc/calc_result.dart";
import "package:electro_engineer/core/calc/panel_design.dart";
import "package:flutter_test/flutter_test.dart";

void main() {
  group("Fault level vectors", () {
    test("P) Transformer 500 kVA uk5 + 20 m 240 mm2", () {
      final r = calculateFaultLevel(
        voltageV: 400,
        phases: 3,
        sourceType: "transformer",
        transformerKva: 500,
        ukPct: 5,
        xrRatio: 5,
        cableChain: const [CableSegment(lengthM: 20, sizeMm2: 240)],
      );
      expect(r.values["ik_ka"]!, closeTo(13.554498160610985, 0.001));
      expect(r.values["ik_1ph_ka"]!, closeTo(12.224664425790865, 0.001));
      expect(r.values["ip_ka"]!, closeTo(28.014187632920763, 0.001));
      expect(r.values["kappa"]!, closeTo(1.461435296972859, 0.0001));
      expect(r.values["source_ik_ka"]!, closeTo(15.155444566227676, 0.001));
      expect(r.ok, isTrue);
    });

    test("Q) Utility Ik 25 kA + 50 m 95 mm2 x2", () {
      final r = calculateFaultLevel(
        voltageV: 400,
        phases: 3,
        sourceType: "utility",
        utilityIkKa: 25,
        xrRatio: 10,
        cableChain: const [
          CableSegment(lengthM: 50, sizeMm2: 95, parallelRuns: 2)
        ],
      );
      expect(r.values["ik_ka"]!, closeTo(19.42852811546508, 0.001));
      expect(r.values["ip_ka"]!, closeTo(34.149903209211594, 0.001));
      expect(r.values["kappa"]!, closeTo(1.2428953955022604, 0.0001));
    });

    test("disconnection times", () {
      expect(requiredDisconnectionTimeS("TN", "final", 16), 0.4);
      expect(requiredDisconnectionTimeS("TN", "distribution", 16), 5.0);
      expect(requiredDisconnectionTimeS("TT", "final", 16), 0.2);
      expect(requiredDisconnectionTimeS("IT", "final", 16), isNull);
    });
  });

  group("Panel design vector R", () {
    PanelOutcome db1() {
      final fault = computeFaultLevel(
        voltageV: 400,
        phases: 3,
        sourceType: "transformer",
        transformerKva: 500,
        ukPct: 5,
        xrRatio: 5,
        cableChain: const [CableSegment(lengthM: 20, sizeMm2: 240)],
      );
      return designPanel(
        panel: const PanelConfig(
            name: "DB-1", phases: 3, voltageV: 400, earthing: "TN", diversity: 0.9),
        circuits: const [
          PanelCircuit(
              name: "Lighting", loadKw: 2.3, pf: 0.95, phases: 1, phase: "L1",
              lengthM: 30, breakerCurve: "B", rcdMa: 30),
          PanelCircuit(
              name: "Sockets", loadKw: 3.68, pf: 0.9, phases: 1, phase: "L2",
              lengthM: 25, rcdMa: 30),
          PanelCircuit(name: "AC", loadKw: 7.5, pf: 0.85, phases: 3, lengthM: 20),
          PanelCircuit(
              name: "Water heater", loadKw: 2.3, pf: 1.0, phases: 1,
              lengthM: 15, rcdMa: 30),
        ],
        fault: fault,
      );
    }

    test("totals match hand computation", () {
      final o = db1();
      final v = o.result.values;
      expect(v["ik_ka"]!, closeTo(13.554498160610985, 0.001));
      expect(v["demand_kw"]!, closeTo(14.202, 0.001));
      expect(v["demand_kva"]!, closeTo(15.870123839009286, 0.001));
      expect(v["demand_current_a"]!, closeTo(27.39696836207477, 0.001));
      expect(v["phase_l1_a"]!, closeTo(20.89721980525051, 0.001));
      expect(v["phase_l3_a"]!, closeTo(20.42546386161004, 0.001));
      expect(v["imbalance_percent"]!, closeTo(30.43454511758566, 0.001));
      expect(v["incoming_in_a"]!, closeTo(32, 0.001));
      expect(v["busbar_suggested_a"]!, closeTo(63, 0.001));
      expect(v["neutral_current_a"]!, closeTo(6.74800563026956, 0.001));
      expect(v["modules_used"]!, closeTo(13, 0.001));
      expect(v["modules_with_spare"]!, closeTo(16, 0.001));
      expect(v["circuits_passed"]!, closeTo(4, 0.001));
      expect(o.result.ok, isTrue);
    });

    test("circuit checks", () {
      final o = db1();
      final light = o.circuits.firstWhere((c) => c.name == "Lighting");
      expect(light.breakerInA, 16);
      expect(light.cableSizeMm2, 2.5);
      expect(light.vdPct!, closeTo(2.1739643859772024, 0.001));
      // Phase 15C: loop impedance now includes the supply PE
      // conductor (2x supply chain), so If = 0.95*230.94/0.509136
      // = 430.91 A (was 432.21 with phase-only supply impedance).
      expect(light.faultCurrentEndA!, closeTo(430.91262421378707, 0.1));
      expect(light.disconnectionOk, isTrue);
      expect(light.icuRequiredKa, 15);
      expect(light.selectivity, "likely_indicative");
      final sockets = o.circuits.firstWhere((c) => c.name == "Sockets");
      expect(sockets.selectivity, "partial_indicative");
      final heater = o.circuits.firstWhere((c) => c.name == "Water heater");
      expect(heater.assignedPhase, "L3");
    });
  });

  group("Protection failures", () {
    test("Icu below Ik fails", () {
      final o = designPanel(
        panel: const PanelConfig(name: "DB-I"),
        circuits: const [
          PanelCircuit(
              name: "Sockets", currentA: 16, phases: 1, lengthM: 10, breakerIcuKa: 6),
        ],
        ikKa: 13.55,
      );
      expect(o.circuits.single.icuOk, isFalse);
      expect(o.result.ok, isFalse);
    });

    test("TT without RCD fails; with RCD passes via RCD", () {
      const base = PanelCircuit(
          name: "Long run", currentA: 16, phases: 1, lengthM: 120, breakerCurve: "C");
      final o = designPanel(
        panel: const PanelConfig(name: "DB-T", earthing: "TT"),
        circuits: const [base],
        ikKa: 6,
      );
      expect(o.circuits.single.disconnectionOk, isFalse);
      expect(o.circuits.single.rcdOk, isFalse);
      final o2 = designPanel(
        panel: const PanelConfig(name: "DB-T", earthing: "TT"),
        circuits: const [
          PanelCircuit(
              name: "Long run", currentA: 16, phases: 1, lengthM: 120,
              breakerCurve: "C", rcdMa: 30),
        ],
        ikKa: 6,
      );
      expect(o2.circuits.single.disconnectionOk, isTrue);
      expect(o2.circuits.single.disconnectionMode, "rcd");
      expect(o2.circuits.single.ok, isTrue);
    });

    test("balance suggestion moves movable circuit", () {
      final o = designPanel(
        panel: const PanelConfig(name: "DB-B"),
        circuits: const [
          PanelCircuit(name: "A", currentA: 20, phases: 1, phase: "L1", lengthM: 10),
          PanelCircuit(name: "B", currentA: 20, phases: 1, phase: "L1", lengthM: 10),
          PanelCircuit(name: "C", currentA: 5, phases: 1, phase: "L2", lengthM: 10),
        ],
        ikKa: 10,
      );
      expect(o.balanceChanges, isNotEmpty);
      expect(o.suggestedImbalancePct!, lessThan(o.result.values["imbalance_percent"]!));
    });

    test("validation", () {
      expect(
        () => designPanel(
            panel: const PanelConfig(name: "X"), circuits: const [], ikKa: 10),
        throwsA(isA<CalcValidationException>()),
      );
      expect(
        () => calculateFaultLevel(
            voltageV: 400, phases: 3, sourceType: "utility"),
        throwsA(isA<CalcValidationException>()),
      );
    });
  });
}
