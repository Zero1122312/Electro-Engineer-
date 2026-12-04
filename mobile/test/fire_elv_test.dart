import "package:electro_engineer/core/calc/calc_result.dart";
import "package:electro_engineer/core/calc/fire_elv.dart";
import "package:flutter_test/flutter_test.dart";

/// Phase 6 parity: cases Y-AE from
/// calculation_engine/reference_vectors.json (hand-computed there,
/// mirrored here) plus behaviour checks.
void main() {
  group("reference vectors Y-AE", () {
    test("Y detector layout 12x8 smoke", () {
      final r = calculateDetectorLayout(
          lengthM: 12, widthM: 8, ceilingHeightM: 3);
      expect(r.ok, isTrue);
      expect(r.values["rows"], 2);
      expect(r.values["cols"], 2);
      expect(r.values["n_detectors"], 4);
      expect(r.values["spacing_x_m"], closeTo(6.0, 1e-9));
      expect(r.values["spacing_y_m"], closeTo(4.0, 1e-9));
      expect(r.values["area_per_detector_m2"], closeTo(24.0, 1e-9));
      expect(r.values["max_point_distance_m"], closeTo(3.605551275463989, 1e-9));
      expect(r.values["coverage_ok"], 1);
      final o = DetectorLayoutOutcome.fromResult(r);
      expect(o.positions.length, 4);
      expect(o.positions.first.$1, closeTo(3.0, 1e-9));
      expect(o.positions.first.$2, closeTo(2.0, 1e-9));
    });

    test("Z fire loop 136 devices", () {
      final r = calculateFireLoop(
        detectors: 100,
        callPoints: 20,
        sounders: 10,
        ioModules: 6,
        loopLengthM: 800,
      );
      expect(r.ok, isTrue);
      expect(r.values["total_devices"], 136);
      expect(r.values["loops_required"], 2);
      expect(r.values["devices_per_loop_used"], 68);
      expect(r.values["isolators_total"], 6);
      expect(r.values["alarm_current_ma"], closeTo(149.0, 1e-9));
      expect(r.values["loop_resistance_ohm"], closeTo(18.666666666666668, 1e-9));
      expect(r.values["end_voltage_break_v"], closeTo(21.218666666666667, 1e-9));
    });

    test("AA fire battery 500/2000 mA", () {
      final r = calculateFireBattery(
          quiescentCurrentMa: 500, alarmCurrentMa: 2000);
      expect(r.ok, isTrue);
      expect(r.values["required_ah"], closeTo(16.25, 1e-9));
      expect(r.values["selected_ah"], 17);
      expect(r.values["total_blocks"], 2);
      expect(r.values["achieved_standby_h"], closeTo(25.2, 1e-9));
      expect(r.values["charger_required_a"], closeTo(1.0666666666666667, 1e-9));
    });

    test("AB sounder coverage 2000 m2", () {
      final r = calculateSounderCoverage(areaM2: 2000, ambientNoiseDba: 70);
      expect(r.ok, isTrue);
      expect(r.values["required_dba"], 75);
      expect(r.values["coverage_radius_m"], closeTo(8.912509381337454, 1e-9));
      expect(r.values["sounder_count"], 13);
      expect(r.values["min_spl_dba"], closeTo(75.13943352306836, 1e-9));
      expect(r.values["beacons_recommended"], 0);
    });

    test("AC CCTV budget mixed groups", () {
      final r = calculateCctvBudget(
        cameras: const [
          CameraGroup(count: 16, wattsEach: 7, bitrateMbpsEach: 4, motionPct: 50),
          CameraGroup(count: 4, poeClass: "at", bitrateMbpsEach: 8),
        ],
        switchPoeBudgetW: 370,
        diskSizeTb: 8,
      );
      expect(r.ok, isTrue);
      expect(r.values["total_cameras"], 20);
      expect(r.values["poe_total_w"], closeTo(232.0, 1e-9));
      expect(r.values["poe_utilization_pct"], closeTo(62.70270270270271, 1e-9));
      expect(r.values["required_storage_tb"], closeTo(22.8096, 1e-9));
      expect(r.values["disks_required"], 3);
      expect(r.values["ups_selected_va"], 500);
      expect(r.values["battery_wh"], closeTo(249.36061381074168, 1e-9));
    });

    test("AD access control 8 doors strike", () {
      final r = calculateAccessControl(
          doors: 8, lockType: "strike", psuCurrentA: 5);
      expect(r.ok, isTrue);
      expect(r.values["controllers_required"], 4);
      expect(r.values["quiescent_current_a"], closeTo(2.24, 1e-9));
      expect(r.values["peak_current_a"], closeTo(4.4, 1e-9));
      expect(r.values["psu_loading_pct"], closeTo(88.0, 1e-9));
      expect(r.values["recommended_psu_a"], 7);
      expect(r.values["battery_selected_ah"], 17);
      expect(r.values["achieved_standby_h"], closeTo(5.0892857142857135, 1e-9));
    });

    test("AE structured cabling Cat6 at 88 m", () {
      final r = calculateStructuredCabling(
        horizontalLengthM: 80,
        patchCordM: 8,
        pdPowerW: 20,
      );
      expect(r.ok, isTrue);
      expect(r.values["channel_length_m"], 88);
      expect(r.values["loop_resistance_ohm"], closeTo(16.544, 1e-9));
      expect(r.values["pd_voltage_v"], closeTo(44.262280227062305, 1e-9));
      expect(r.values["max_pd_power_w"], closeTo(25.5, 1e-9));
    });
  });

  group("behaviour", () {
    test("corridor rule: 30x1.8 m smoke -> 2 detectors", () {
      final r = calculateDetectorLayout(
          lengthM: 30, widthM: 1.8, ceilingHeightM: 2.7,
          spaceKind: "corridor");
      expect(r.values["corridor_applied"], 1);
      expect(r.values["n_detectors"], 2);
      expect(r.ok, isTrue);
    });

    test("ceiling above guidance fails height check", () {
      final r = calculateDetectorLayout(
          lengthM: 10, widthM: 6, ceilingHeightM: 13);
      expect(r.ok, isFalse);
      expect(r.warningKeys, contains("warn_detector_height"));
    });

    test("loop voltage failure recommends larger cable", () {
      final r = calculateFireLoop(
        detectors: 126,
        sounders: 20,
        loopLengthM: 1500,
        alarmDetectors: 5,
      );
      expect(r.ok, isFalse);
      expect(r.values["voltage_ok"], 0);
      expect(r.values["recommended_cable_mm2"], isNotNull);
      expect(r.warningKeys, contains("warn_loop_voltage"));
    });

    test("undersized charger fails battery check", () {
      final r = calculateFireBattery(
          quiescentCurrentMa: 500, alarmCurrentMa: 2000, chargerCurrentA: 0.5);
      expect(r.ok, isFalse);
      expect(r.warningKeys, contains("warn_charger"));
    });

    test("noisy plant room recommends VADs", () {
      final r = calculateSounderCoverage(areaM2: 400, ambientNoiseDba: 88);
      expect(r.values["beacons_recommended"], 1);
      expect(r.warningKeys, contains("warn_sounder_vad"));
    });

    test("PoE over budget fails CCTV check", () {
      final r = calculateCctvBudget(
        cameras: const [CameraGroup(count: 24, poeClass: "at")],
        switchPoeBudgetW: 370,
      );
      expect(r.ok, isFalse);
      expect(r.warningKeys, contains("warn_poe_budget"));
    });

    test("PSU overload fails access check", () {
      final r = calculateAccessControl(doors: 8, psuCurrentA: 3);
      expect(r.ok, isFalse);
      expect(r.warningKeys, contains("warn_psu_overload"));
      expect(r.warningKeys, contains("warn_fire_release"));
    });

    test("channel over 100 m fails cabling check", () {
      final r = calculateStructuredCabling(
          horizontalLengthM: 95, patchCordM: 10, pdPowerW: 10);
      expect(r.ok, isFalse);
      expect(r.warningKeys, contains("warn_channel_horizontal"));
      expect(r.warningKeys, contains("warn_channel_total"));
    });

    test("every result carries clause refs and engine version", () {
      final r = calculateDetectorLayout(
          lengthM: 6, widthM: 4, ceilingHeightM: 3);
      expect(r.clauseRefs.map((c) => c.clauseId),
          contains("en5414:detector-siting"));
      expect(engineVersion, "1.11.0");
    });
  });
}
