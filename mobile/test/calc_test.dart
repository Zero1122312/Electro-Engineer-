import "package:electro_engineer/core/calc/cable_sizing.dart";
import "package:electro_engineer/core/calc/calc_result.dart";
import "package:electro_engineer/core/calc/lighting.dart";
import "package:electro_engineer/core/calc/load_schedule.dart";
import "package:electro_engineer/core/calc/voltage_drop.dart";
import "package:flutter_test/flutter_test.dart";

void main() {
  group("Reference vectors", () {
    test("A) Voltage drop", () {
      final r = calculateVoltageDrop(
        currentA: 40,
        lengthM: 50,
        sizeMm2: 10,
        material: "Cu",
        phases: 3,
        voltageV: 400,
        pf: 0.9,
        conductorTempC: 70,
        reactanceOhmPerKm: 0.08,
      );
      expect(r.values["r_ohm_km"]!, closeTo(2.093875, 0.001));
      expect(r.values["vd_v"]!, closeTo(6.649, 0.01));
      expect(r.values["vd_percent"]!, closeTo(1.662, 0.01));
      expect(r.ok, isTrue);
    });

    test("B) Cable sizing", () {
      final r = calculateCableSizing(
        powerKw: 15,
        phases: 3,
        voltageV: 400,
        pf: 0.85,
        material: "Cu",
        insulation: "PVC",
        ambientC: 40,
        groupedCircuits: 1,
        lengthM: 30,
        vdLimitPercent: 5,
        reference: "iec_typical", // vector B is the IEC method-C hand case
      );
      expect(r.values["ib_a"]!, closeTo(25.47, 0.02));
      expect(r.values["in_a"]!, closeTo(32, 0.001));
      expect(r.values["kt"]!, closeTo(0.86603, 0.001));
      expect(r.values["it_a"]!, closeTo(36.95, 0.02));
      expect(r.values["size_mm2"]!, closeTo(10, 0.001));
      expect(r.values["iz_a"]!, closeTo(43.30, 0.02));
      expect(r.values["vd_v"]!, closeTo(2.411, 0.01));
      expect(r.values["vd_percent"]!, closeTo(0.603, 0.005));
      expect(r.ok, isTrue);
    });

    test("C) Lighting", () {
      final r = calculateLighting(
        lengthM: 6,
        widthM: 4,
        ceilingM: 3.2,
        workplaneM: 0.8,
        targetLux: 300,
        lumens: 3200,
        watts: 32,
        maintenanceFactor: 0.8,
        reflectanceSet: "70/50/20",
      );
      expect(r.values["k"]!, closeTo(1.0, 0.001));
      expect(r.values["uf"]!, closeTo(0.52, 0.001));
      expect(r.values["n_required"]!, closeTo(6, 0.001));
      expect(r.values["cols"]!, closeTo(3, 0.001));
      expect(r.values["rows"]!, closeTo(2, 0.001));
      expect(r.values["spacing_l_m"]!, closeTo(2.0, 0.001));
      expect(r.values["spacing_w_m"]!, closeTo(2.0, 0.001));
      expect(r.values["achieved_lux"]!, closeTo(332.8, 0.5));
      expect(r.values["total_w"]!, closeTo(192, 0.1));
      expect(r.values["lpd_w_m2"]!, closeTo(8.0, 0.01));
    });

    test("D) Load schedule", () {
      final r = calculateLoadSchedule(
        voltageV: 400,
        items: const [
          LoadItem(
              name: "Lighting",
              qty: 10,
              unitW: 36,
              pf: 0.95,
              demandFactor: 0.9,
              phases: 1),
          LoadItem(
              name: "Sockets",
              qty: 5,
              unitW: 200,
              pf: 0.9,
              demandFactor: 0.5,
              phases: 1),
          LoadItem(
              name: "AC",
              qty: 1,
              unitW: 3000,
              pf: 0.85,
              demandFactor: 1,
              phases: 3),
        ],
      );
      expect(r.values["connected_w"]!, closeTo(4360, 0.1));
      expect(r.values["demand_w"]!, closeTo(3824, 0.1));
      expect(r.values["l1_kva"]!, closeTo(1.7320, 0.001));
      expect(r.values["l2_kva"]!, closeTo(1.5176, 0.001));
      expect(r.values["l3_kva"]!, closeTo(1.1765, 0.001));
      expect(r.values["imbalance_percent"]!, closeTo(37.65, 0.05));
      expect(r.values["breaker_a"]!, closeTo(10, 0.001));
      expect(r.values["transformer_kva"]!, closeTo(25, 0.001));
      expect(r.warningKeys, contains("warn_imbalance"));
    });
  });

  group("Elsewedy Egyptian reference (vectors AM-AO)", () {
    test("AM) free air Cu/PVC", () {
      final r = calculateCableSizing(
        currentA: 100,
        phases: 3,
        voltageV: 400,
        pf: 0.9,
        material: "Cu",
        insulation: "PVC",
        ambientC: 40,
        groupedCircuits: 2,
        lengthM: 50,
        reference: "elsewedy_eg",
        installation: "free_air",
      );
      expect(r.values["kt"]!, closeTo(0.84, 0.0001));
      expect(r.values["kg"]!, closeTo(0.88, 0.0001));
      expect(r.values["it_a"]!, closeTo(135.2814, 0.001));
      expect(r.values["size_mm2"]!, closeTo(50, 0.001));
      expect(r.values["iz0_a"]!, closeTo(151, 0.001));
      expect(r.values["iz_a"]!, closeTo(111.6192, 0.001));
      expect(r.values["vd_v"]!, closeTo(3.9156, 0.001));
      expect(r.values["vd_percent"]!, closeTo(0.9789, 0.001));
      expect(r.warningKeys, isNot(contains("warn_elsewedy_pending")));
      expect(r.references.join(" "), contains("p.70"));
      expect(r.references.join(" "),
          contains("approved reference (Mohamed, 2026-12-04)"));
      expect(r.ok, isTrue);
    });

    test("AN) ground Cu/XLPE with SC upsize", () {
      final r = calculateCableSizing(
        currentA: 200,
        phases: 3,
        voltageV: 400,
        pf: 0.85,
        material: "Cu",
        insulation: "XLPE",
        ambientC: 25,
        groupedCircuits: 3,
        lengthM: 80,
        shortCircuitKa: 20,
        faultTimeS: 0.5,
        reference: "elsewedy_eg",
        installation: "ground",
      );
      expect(r.values["kt"]!, closeTo(0.96, 0.0001));
      expect(r.values["kg"]!, closeTo(0.69, 0.0001));
      expect(r.values["size_mm2"]!, closeTo(120, 0.001));
      expect(r.values["iz_a"]!, closeTo(243.7632, 0.001));
      expect(r.values["sc_min_mm2"]!, closeTo(98.666, 0.001));
      expect(r.values["vd_percent"]!, closeTo(1.4182, 0.001));
      expect(r.ok, isTrue);
    });

    test("AO) voltage-drop upsizing", () {
      final r = calculateCableSizing(
        currentA: 50,
        phases: 3,
        voltageV: 400,
        pf: 0.9,
        material: "Cu",
        insulation: "PVC",
        ambientC: 30,
        groupedCircuits: 1,
        lengthM: 200,
        reference: "elsewedy_eg",
        installation: "free_air",
      );
      expect(r.values["size_mm2"]!, closeTo(25, 0.001));
      expect(r.values["vd_v"]!, closeTo(14.2186, 0.001));
      expect(r.ok, isTrue);
    });

    test("default reference is Elsewedy (approved 2026-12-04)", () {
      final r = calculateCableSizing(
        currentA: 100,
        phases: 3,
        voltageV: 400,
        pf: 0.9,
        material: "Cu",
        insulation: "PVC",
        ambientC: 40,
        groupedCircuits: 2,
        lengthM: 50,
      );
      expect(r.values["size_mm2"]!, closeTo(50, 0.001)); // Elsewedy path
      expect(r.inputs["Reference"], "elsewedy_eg");
      expect(r.warningKeys, isNot(contains("warn_elsewedy_pending")));
      // IEC typical remains selectable with its method-C result.
      final rIec = calculateCableSizing(
        currentA: 100,
        phases: 3,
        voltageV: 400,
        pf: 0.9,
        material: "Cu",
        insulation: "PVC",
        ambientC: 40,
        groupedCircuits: 2,
        lengthM: 50,
        reference: "iec_typical",
      );
      expect(rIec.values["size_mm2"]!, closeTo(70, 0.001));
    });

    test("anomaly A1 warning on Cu/PVC 10 mm2 free air", () {
      final r = calculateCableSizing(
        currentA: 50,
        phases: 3,
        voltageV: 400,
        pf: 0.9,
        material: "Cu",
        insulation: "PVC",
        ambientC: 30,
        groupedCircuits: 1,
        lengthM: 20,
      );
      expect(r.values["size_mm2"]!, closeTo(10, 0.001));
      expect(r.warningKeys, contains("warn_elsewedy_a1"));
    });
  });

  group("Validation", () {
    test("pf out of range throws", () {
      expect(
        () => calculateVoltageDrop(
          currentA: 10,
          lengthM: 10,
          sizeMm2: 4,
          material: "Cu",
          phases: 3,
          voltageV: 400,
          pf: 1.2,
          conductorTempC: 70,
        ),
        throwsA(isA<CalcValidationException>()),
      );
    });

    test("workplane above ceiling throws", () {
      expect(
        () => calculateLighting(
          lengthM: 6,
          widthM: 4,
          ceilingM: 2.5,
          workplaneM: 3.0,
          targetLux: 300,
          lumens: 3200,
          watts: 32,
          maintenanceFactor: 0.8,
        ),
        throwsA(isA<CalcValidationException>()),
      );
    });

    test("demand factor out of range throws", () {
      expect(
        () => calculateLoadSchedule(
          voltageV: 400,
          items: const [
            LoadItem(
                name: "X",
                qty: 1,
                unitW: 100,
                pf: 0.9,
                demandFactor: 1.5,
                phases: 1),
          ],
        ),
        throwsA(isA<CalcValidationException>()),
      );
    });
  });
}
