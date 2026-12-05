import "dart:math";

import "package:electro_engineer/core/calc/calc_result.dart";
import "package:electro_engineer/core/lighting/lighting_design.dart";
import "package:electro_engineer/core/lighting/luminaire_models.dart";
import "package:electro_engineer/core/lighting/luminaire_repository.dart";
import "package:electro_engineer/core/lighting/luminaire_seed.dart";
import "package:flutter_test/flutter_test.dart";

/// Phase 3 parity tests: values mirror
/// calculation_engine/reference_vectors.json (cases I/J/K) and the
/// hand-computed cases in tests/test_lighting_design.py.

Luminaire customLuminaire() => const Luminaire(
      id: "custom-test",
      nameEn: "Test luminaire",
      nameAr: "Test luminaire",
      luminaireType: "custom",
      lumens: 1000,
      watts: 10,
      cctK: 4000,
      cri: 80,
      distribution: "custom_table",
      intensityTable: [
        (0.0, 300.0),
        (30.0, 260.0),
        (60.0, 120.0),
        (90.0, 0.0),
      ],
      verificationStatus: "user_defined",
      custom: true,
    );

void main() {
  group("Photometry primitives", () {
    test("point directly below luminaire = I(0)/hm^2 = 75 lx", () {
      final e = pointIlluminanceDirect(
          customLuminaire(), [(1.0, 1.0)], 1.0, 1.0, 2.0);
      expect(e, closeTo(75.0, 1e-9));
    });

    test("point at 45 degrees", () {
      final e = pointIlluminanceDirect(
          customLuminaire(), [(0.0, 0.0)], 2.0, 0.0, 2.0);
      final expected = 190 * pow(cos(pi / 4), 3) / 4;
      expect(e, closeTo(expected, 1e-9));
    });

    test("seed tables normalised to ~1000 lm per klm", () {
      expect(seedLuminaires.length, greaterThanOrEqualTo(12));
      final panel = seedLuminaireById["led_panel_600x600_36w"]!;
      expect(panel.intensityCdPerKlm(0), closeTo(1000 / pi, 0.5));
      // Generic seeds carry relative cd/klm tables normalised to
      // 1000 lm; Philips manufacturer tables are absolute candela
      // and integrate to the rated lumens instead (Phase 16).
      for (final lum in seedLuminaires) {
        final (down, _, total) = lum.fluxFractions();
        if (lum.verificationStatus == "manufacturer_file") {
          expect(total, closeTo(lum.lumens, lum.lumens * 0.03),
              reason: lum.id);
        } else {
          expect(total, closeTo(1000, 15), reason: lum.id);
          expect(down, closeTo(1.0, 1e-9), reason: lum.id);
        }
      }
    });

    test("analytic table generation matches seed cosine table", () {
      final generated = tableForDistribution("cosine");
      final seed = seedLuminaireById["led_panel_600x600_36w"]!.intensityTable;
      expect(generated.length, seed.length);
      for (var i = 0; i < seed.length; i++) {
        expect(generated[i].$1, seed[i].$1);
        expect(generated[i].$2, closeTo(seed[i].$2, 0.011));
      }
    });
  });

  group("Reference vector I: point grid (custom luminaire)", () {
    test("grid statistics match hand computation", () {
      final outcome = calculatePointGrid(
        lengthM: 4,
        widthM: 2,
        ceilingM: 2.8,
        workplaneM: 0.8,
        luminaire: customLuminaire(),
        rows: 1,
        cols: 2,
        maintenanceFactor: 1.0,
        includeIndirect: false,
        gridNx: 4,
        gridNy: 2,
        wallMarginM: 0,
      );
      final v = outcome.result.values;
      expect(v["e_avg_lux"]!, closeTo(75.39819884476859, 0.001));
      expect(v["e_min_lux"]!, closeTo(66.6940161420142, 0.001));
      expect(v["e_max_lux"]!, closeTo(84.10238154752295, 0.001));
      expect(v["u0"]!, closeTo(0.8845571534052857, 0.0001));
      expect(v["u1"]!, closeTo(0.7930098400879175, 0.0001));
      expect(v["n_luminaires"]!, 2);
      expect(v["e_indirect_lux"]!, 0.0);
      expect(outcome.result.ok, isTrue);
      expect(outcome.grid.length, 2);
      expect(outcome.grid.first.length, 4);
    });

    test("targets flip ok", () {
      final failing = calculatePointGrid(
        lengthM: 4,
        widthM: 2,
        ceilingM: 2.8,
        workplaneM: 0.8,
        luminaire: customLuminaire(),
        rows: 1,
        cols: 2,
        maintenanceFactor: 1.0,
        includeIndirect: false,
        gridNx: 4,
        gridNy: 2,
        wallMarginM: 0,
        targetLux: 500,
      );
      expect(failing.result.ok, isFalse);
      expect(failing.result.warningKeys, contains("warn_below_target_lux"));
    });
  });

  group("Photometric UF", () {
    test("split-flux sanity + monotonicity", () {
      final panel = seedLuminaireById["led_panel_600x600_36w"]!;
      final bright = photometricUf(panel,
          lengthM: 6,
          widthM: 4,
          mountingHeightM: 2.4,
          rhoCeiling: 0.7,
          rhoWall: 0.5,
          rhoFloor: 0.2);
      final dark = photometricUf(panel,
          lengthM: 6,
          widthM: 4,
          mountingHeightM: 2.4,
          rhoCeiling: 0.3,
          rhoWall: 0.1,
          rhoFloor: 0.1);
      expect(bright.directRatio, closeTo(dark.directRatio, 1e-12));
      expect(bright.uf, greaterThan(dark.uf));
      expect(bright.roomIndexK, closeTo(1.0, 1e-9));
      expect(bright.uf, inInclusiveRange(0.45, 0.75));
      // Python parity (reference vector J uf_photometric).
      expect(bright.uf, closeTo(0.6134709083067486, 1e-9));
    });
  });

  group("Reference vector J: office layout", () {
    test("layout matches Python engine", () {
      final outcome = calculateLayout(
        lengthM: 6,
        widthM: 4,
        ceilingM: 3.2,
        workplaneM: 0.8,
        luminaire: seedLuminaireById["led_panel_600x600_36w"]!,
        spaceTypeId: "office",
      );
      final v = outcome.result.values;
      expect(outcome.result.ok, isTrue);
      expect(v["rows"]!, 2);
      expect(v["cols"]!, 4);
      expect(v["n_installed"]!, 8);
      expect(v["iterations"]!, 0);
      expect(v["e_avg_lux"]!, closeTo(634.3271151985485, 0.01));
      expect(v["e_min_lux"]!, closeTo(520.3544470724154, 0.01));
      expect(v["e_max_lux"]!, closeTo(711.1531193332127, 0.01));
      expect(v["u0"]!, closeTo(0.8203250887510004, 0.0001));
      expect(v["uf_photometric"]!, closeTo(0.6134709083067486, 1e-9));
      expect(v["spacing_x_m"]!, closeTo(1.5, 1e-9));
      expect(v["spacing_y_m"]!, closeTo(2.0, 1e-9));
      expect(v["total_power_w"]!, closeTo(288, 1e-9));
      expect(v["lpd_w_per_m2"]!, closeTo(12.0, 1e-9));
      expect(outcome.result.clauseRefs.map((c) => c.clauseId),
          contains("en12464-1:illuminance"));
    });

    test("strict SHR forces search iterations", () {
      final outcome = calculateLayout(
        lengthM: 8,
        widthM: 6,
        ceilingM: 3.0,
        workplaneM: 0.8,
        luminaire: seedLuminaireById["led_downlight_12w"]!,
        targetLux: 500,
        u0Target: 0.6,
        shrMax: 0.45,
      );
      final v = outcome.result.values;
      expect(outcome.result.ok, isTrue);
      expect(v["iterations"]!, greaterThan(0));
      expect(v["shr_x"]!, lessThanOrEqualTo(0.45));
      expect(v["shr_y"]!, lessThanOrEqualTo(0.45));
    });

    test("cap is a hard constraint", () {
      final outcome = calculateLayout(
        lengthM: 6,
        widthM: 4,
        ceilingM: 3.2,
        workplaneM: 0.8,
        luminaire: seedLuminaireById["led_panel_600x600_36w"]!,
        targetLux: 500,
        maxLuminaires: 2,
      );
      expect(outcome.result.ok, isFalse);
      expect(outcome.result.values["n_installed"]!, lessThanOrEqualTo(2));
    });
  });

  group("Reference vector K: emergency route", () {
    test("centre-line check + battery match Python", () {
      final lum = Luminaire(
        id: "custom-emergency",
        nameEn: "Test emergency luminaire",
        nameAr: "Test emergency luminaire",
        luminaireType: "emergency",
        lumens: 300,
        watts: 3,
        cctK: 4000,
        cri: 80,
        distribution: "wide",
        intensityTable: tableForDistribution("wide"),
        verificationStatus: "user_defined",
        custom: true,
      );
      final r = calculateEmergency(
        routeLengthM: 10,
        routeWidthM: 1.8,
        mountingHeightM: 2.5,
        spacingM: 5,
        luminaire: lum,
        durationH: 1,
      );
      expect(r.ok, isTrue);
      expect(r.values["e_min_lux"]!, closeTo(3.7034628179970044, 0.001));
      expect(r.values["e_max_lux"]!, closeTo(12.89696438243867, 0.001));
      expect(r.values["ratio_max_min"]!, closeTo(3.482406876009603, 0.001));
      expect(r.values["n_luminaires"]!, 2);
      expect(r.values["max_spacing_m"]!, closeTo(8.8, 1e-9));
      expect(r.values["battery_wh"]!, closeTo(4.411764705882352, 1e-9));
      expect(r.values["battery_ah"]!, closeTo(1.2254901960784312, 1e-9));
      expect(r.clauseRefs.map((c) => c.clauseId),
          contains("en1838:escape-route"));
    });

    test("wide spacing fails the 1 lux minimum", () {
      final r = calculateEmergency(
        routeLengthM: 30,
        routeWidthM: 1.8,
        mountingHeightM: 2.6,
        spacingM: 15,
        durationH: 3,
      );
      expect(r.ok, isFalse);
      expect(r.values["e_min_lux"]!, lessThan(1.0));
      expect(r.warningKeys, contains("warn_emergency_min_lux"));
    });
  });

  group("Validation + persistence", () {
    test("invalid duration rejected", () {
      expect(
        () => calculateEmergency(
          routeLengthM: 10,
          routeWidthM: 1.8,
          mountingHeightM: 2.5,
          spacingM: 5,
          durationH: 2,
        ),
        throwsA(isA<CalcValidationException>()
            .having((e) => e.field, "field", "duration_h")),
      );
    });

    test("wall margin validation", () {
      expect(
        () => calculatePointGrid(
          lengthM: 4,
          widthM: 2,
          ceilingM: 2.8,
          workplaneM: 0.8,
          luminaire: customLuminaire(),
          rows: 1,
          cols: 1,
          wallMarginM: 1.5,
        ),
        throwsA(isA<CalcValidationException>()
            .having((e) => e.field, "field", "wall_margin_m")),
      );
    });

    test("result details survive JSON round-trip (saved heatmap)", () {
      final outcome = calculatePointGrid(
        lengthM: 6,
        widthM: 4,
        ceilingM: 3.2,
        workplaneM: 0.8,
        luminaire: seedLuminaireById["led_panel_600x600_36w"]!,
        rows: 2,
        cols: 3,
      );
      final restored = CalcResult.fromJson(outcome.result.toJson());
      final rebuilt = LightingOutcome.fromResult(restored);
      expect(rebuilt.grid.length, outcome.grid.length);
      expect(rebuilt.grid.first.first,
          closeTo(outcome.grid.first.first, 1e-9));
      expect(rebuilt.positions.length, 6);
      expect(restored.values["e_avg_lux"]!,
          closeTo(outcome.result.values["e_avg_lux"]!, 1e-9));
    });

    test("custom luminaire repository round-trip", () async {
      final repo = InMemoryLuminaireRepository();
      final notifier = CustomLuminairesNotifier(repo);
      final saved = await notifier.add(customLuminaire());
      expect(saved.custom, isTrue);
      expect(repo.stored.length, 1);
      final reloaded = await repo.loadCustom();
      expect(reloaded.first.id, "custom-test");
      expect(reloaded.first.intensityCd(0), closeTo(300, 1e-9));
      await notifier.delete("custom-test");
      expect(repo.stored, isEmpty);
    });
  });
}
