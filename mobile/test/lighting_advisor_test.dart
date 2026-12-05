/// Phase 16 — room geometry + lighting advisor tests.
///
/// Expected numbers are hand-verified against the Python engine
/// (calculation_engine/lighting_advisor.py, the source of truth):
/// rectangle/L-shape geometry, office panel PASS / need_more /
/// overlit, clinic Ra failure, spot uniformity failure fixed by a
/// panel alternative, and an efficacy tip.
library;

import "package:flutter_test/flutter_test.dart";

import "package:electro_engineer/core/calc/calc_result.dart";
import "package:electro_engineer/core/calc/lighting_advisor.dart";
import "package:electro_engineer/core/lighting/luminaire_models.dart";
import "package:electro_engineer/core/lighting/luminaire_seed.dart";

/// Relative-tolerance matcher (parity tolerance is 0.1%).
Matcher relClose(double expected, [double relTol = 0.001]) =>
    closeTo(expected, expected.abs() * relTol + 1e-9);

Map<String, dynamic> suggestion(CalcResult r, String kind) {
  final list = (r.details["suggestions"] as List).cast<Map<String, dynamic>>();
  return list.firstWhere((s) => s["kind"] == kind,
      orElse: () => throw StateError("no $kind suggestion in $list"));
}

void main() {
  group("roomGeometryCalc", () {
    test("rectangle 6x4: area 24, perimeter 20, K 1.0909", () {
      final r = roomGeometryCalc(
        points: const [(0, 0), (6, 0), (6, 4), (0, 4)],
        ceilingHeightM: 3.0,
      );
      expect(r.calculator, "room_geometry");
      expect(r.ok, isTrue);
      expect(r.values["area_m2"], relClose(24.0));
      expect(r.values["perimeter_m"], relClose(20.0));
      expect(r.values["bbox_length_m"], relClose(6.0));
      expect(r.values["bbox_width_m"], relClose(4.0));
      expect(r.values["centroid_x_m"], relClose(3.0));
      expect(r.values["centroid_y_m"], relClose(2.0));
      expect(r.values["vertex_count"], 4.0);
      expect(r.values["mounting_height_m"], relClose(2.2));
      expect(r.values["room_index_k"], relClose(1.0909090909090908));
      final walls = (r.details["walls"] as List).cast<Map<String, dynamic>>();
      expect(walls.map((w) => w["length_m"]), [6.0, 4.0, 6.0, 4.0]);
      expect(walls.map((w) => w["index"]), [1, 2, 3, 4]);
    });

    test("repeated closing vertex is dropped", () {
      final r = roomGeometryCalc(
        points: const [(0, 0), (6, 0), (6, 4), (0, 4), (0, 0)],
        ceilingHeightM: 3.0,
      );
      expect(r.values["vertex_count"], 4.0);
      expect(r.values["area_m2"], relClose(24.0));
    });

    test("L-shape: area 18, centroid 2.5/1.6667, K 0.81818", () {
      final r = roomGeometryCalc(
        points: const [(0, 0), (6, 0), (6, 2), (3, 2), (3, 4), (0, 4)],
        ceilingHeightM: 3.0,
      );
      expect(r.values["area_m2"], relClose(18.0));
      expect(r.values["perimeter_m"], relClose(20.0));
      expect(r.values["centroid_x_m"], relClose(2.5));
      expect(r.values["centroid_y_m"], relClose(1.6666666666666667));
      expect(r.values["room_index_k"], relClose(0.8181818181818182));
      final walls = (r.details["walls"] as List).cast<Map<String, dynamic>>();
      expect(walls.map((w) => w["length_m"]), [6.0, 2.0, 3.0, 2.0, 3.0, 4.0]);
    });

    test("invalid polygons are rejected on field points", () {
      void expectPointsError(List<(double, double)> pts, String field) {
        expect(
          () => roomGeometryCalc(points: pts, ceilingHeightM: 3.0),
          throwsA(isA<CalcValidationException>()
              .having((e) => e.field, "field", field)
              .having((e) => e.messageKey, "code", "err_validation")),
        );
      }

      // Self-intersecting bowtie.
      expectPointsError(const [(0, 0), (4, 4), (4, 0), (0, 4)], "points");
      // Collinear (zero area).
      expectPointsError(const [(0, 0), (1, 0), (2, 0)], "points");
      // Fewer than 3 points.
      expectPointsError(const [(0, 0), (6, 0)], "points");
      // Repeated point -> zero-length wall at index 1.
      expectPointsError(const [(0, 0), (6, 0), (6, 0), (0, 4)], "points[1]");
    });
  });

  group("lightingAdvisorCalc", () {
    final panel = seedLuminaireById["led_panel_600x600_36w"]!;

    test("office panel 2x3 = PASS (E 508.86, U0 0.8268, UGR 12.77)", () {
      final r = lightingAdvisorCalc(
        lengthM: 6,
        widthM: 4,
        ceilingHeightM: 3.0,
        luminaire: panel,
        spaceType: "office",
        rows: 2,
        cols: 3,
      );
      expect(r.ok, isTrue);
      expect(r.details["verdict"], "pass");
      expect(r.details["findings"], isEmpty);
      expect(r.details["suggestions"], isEmpty);
      expect(r.values["e_avg_lux"], relClose(508.8622923308565));
      expect(r.values["e_min_lux"], relClose(420.7398065022562));
      expect(r.values["e_max_lux"], relClose(569.3164042642129));
      expect(r.values["u0"], relClose(0.826824492290531));
      expect(r.values["ugr"], relClose(12.768672862572991));
      expect(r.values["target_lux"], 500.0);
      expect(r.values["u0_required"], 0.6);
      expect(r.values["ugr_limit"], 19.0);
      expect(r.values["ra_required"], 80.0);
      expect(r.values["pass_eavg"], 1.0);
      expect(r.values["pass_u0"], 1.0);
      expect(r.values["pass_ugr"], 1.0);
      expect(r.values["pass_ra"], 1.0);
      expect(r.values["overall_pass"], 1.0);
      expect(r.values["n_installed"], 6.0);
      expect(r.values["n_exact"], relClose(6.424912868711577));
      expect(r.values["uf_photometric"], relClose(0.6485172253397781));
      expect(r.values["room_index_k"], relClose(1.0909090909090908));
      expect(r.values["total_power_w"], 216.0);
      expect(r.values["lpd_w_per_m2"], relClose(9.0));
      expect(r.values["leni_kwh_m2_year"], relClose(22.5));
      expect(r.values["e_margin_pct"], relClose(1.7724584661713116));
      expect(r.values["ugr_margin"], relClose(6.231327137427009));
      final positions = (r.details["positions"] as List)
          .map((p) => (p as List).cast<double>())
          .toList();
      expect(positions.length, 6);
      expect(positions.first, [1.0, 1.0]);
      expect(r.warningKeys,
          containsAll(["warn_space_guidance", "warn_photometry_typical"]));
    });

    test("office panel 1x1 = need_more with 2x3 suggestion", () {
      final r = lightingAdvisorCalc(
        lengthM: 6,
        widthM: 4,
        ceilingHeightM: 3.0,
        luminaire: panel,
        spaceType: "office",
        rows: 1,
        cols: 1,
      );
      expect(r.ok, isFalse);
      expect(r.details["verdict"], "need_more");
      expect(r.details["findings"], ["need_more", "uniformity_fail"]);
      expect(r.values["e_avg_lux"], relClose(112.27773662418797));
      expect(r.values["u0"], relClose(0.4732525645370598));
      expect(r.values["ugr"], 0.0);
      expect(r.values["pass_eavg"], 0.0);
      expect(r.values["pass_u0"], 0.0);
      expect(r.values["pass_ugr"], 1.0);
      expect(r.values["finding_count"], 2.0);
      expect(r.values["suggestion_count"], 2.0);

      final need = suggestion(r, "need_more");
      expect(need["luminaire_id"], "led_panel_600x600_36w");
      expect(need["rows"], 2);
      expect(need["cols"], 3);
      expect(need["count"], 6);
      expect(need["e_avg_lux"], relClose(508.8622923308565));
      expect(need["u0"], relClose(0.826824492290531));
      expect(need["ugr"], relClose(12.768672862572991));
      expect(need["total_power_w"], 216.0);
      expect(need["saving_w"], 0.0);

      final uni = suggestion(r, "uniformity_fail");
      expect(uni["rows"], 1);
      expect(uni["cols"], 2);
      expect(uni["count"], 2);
      expect(uni["e_avg_lux"], relClose(197.6672843334633));
      expect(uni["u0"], relClose(0.7014197944944707));
      expect(uni["saving_w"], -36.0);

      expect(r.warningKeys,
          containsAll(["warn_advisor_need_more", "warn_advisor_uniformity"]));
    });

    test("office panel 3x4 = overlit, shrink to 3x2 saves 216 W", () {
      final r = lightingAdvisorCalc(
        lengthM: 6,
        widthM: 4,
        ceilingHeightM: 3.0,
        luminaire: panel,
        spaceType: "office",
        rows: 3,
        cols: 4,
      );
      expect(r.ok, isFalse);
      expect(r.details["verdict"], "overlit");
      expect(r.details["findings"], ["overlit"]);
      expect(r.values["e_avg_lux"], relClose(992.9128493662384));
      expect(r.values["u0"], relClose(0.8153080267705474));
      expect(r.values["overall_pass"], 0.0);

      final over = suggestion(r, "overlit");
      expect(over["rows"], 3);
      expect(over["cols"], 2);
      expect(over["count"], 6);
      expect(over["e_avg_lux"], relClose(515.1313553553806));
      expect(over["u0"], relClose(0.814287382053566));
      expect(over["ugr"], relClose(12.218670257904169));
      expect(over["total_power_w"], 216.0);
      expect(over["saving_w"], 216.0);
      expect(r.warningKeys, contains("warn_advisor_overlit"));
    });

    test("clinic_exam downlight Ra 80 = ra_fail, spot Ra 90 fixes it", () {
      final r = lightingAdvisorCalc(
        lengthM: 4,
        widthM: 3,
        ceilingHeightM: 3.0,
        luminaire: seedLuminaireById["led_downlight_12w"]!,
        alternatives: [seedLuminaireById["led_spot_7w"]!],
        spaceType: "clinic_exam",
        rows: 3,
        cols: 4,
      );
      expect(r.ok, isFalse);
      expect(r.details["verdict"], "ra_fail");
      expect(r.details["findings"], ["ra_fail"]);
      expect(r.values["e_avg_lux"], relClose(641.6384452858819));
      expect(r.values["u0"], relClose(0.8523262290159573));
      expect(r.values["ugr"], relClose(14.253523884189775));
      expect(r.values["ra_required"], 90.0);
      expect(r.values["ra_luminaire"], 80.0);
      expect(r.values["pass_ra"], 0.0);
      expect(r.values["pass_eavg"], 1.0);

      final ra = suggestion(r, "ra_fail");
      expect(ra["luminaire_id"], "led_spot_7w");
      expect(ra["rows"], 4);
      expect(ra["cols"], 4);
      expect(ra["count"], 16);
      expect(ra["e_avg_lux"], relClose(517.2909759203286));
      expect(ra["u0"], relClose(0.8437731209050544));
      expect(ra["ugr"], relClose(15.039390324530281));
      expect(ra["total_power_w"], 112.0);
      expect(ra["saving_w"], 32.0);
      expect(r.warningKeys, contains("warn_advisor_ra"));
    });

    test("spot uniformity fail in office 8x4 -> panel alternative", () {
      final spot = Luminaire(
        id: "custom_spot_8000",
        nameEn: "Custom spot 8000",
        nameAr: "سبوت مخصص ٨٠٠٠",
        luminaireType: "spot",
        lumens: 8000,
        watts: 40,
        cctK: 4000,
        cri: 80,
        distribution: "spot",
        intensityTable: tableForDistribution("spot"),
        lengthMm: 200,
        widthMm: 200,
        heightMm: 100,
        mounting: "recessed",
        shrMax: 1.0,
        verificationStatus: "user_defined",
        custom: true,
      );
      final r = lightingAdvisorCalc(
        lengthM: 8,
        widthM: 4,
        ceilingHeightM: 3.2,
        luminaire: spot,
        alternatives: [panel],
        spaceType: "office",
        rows: 1,
        cols: 3,
      );
      expect(r.ok, isFalse);
      expect(r.details["verdict"], "uniformity_fail");
      expect(r.details["findings"], ["uniformity_fail", "overlit"]);
      expect(r.values["e_avg_lux"], relClose(712.1687961406097, 0.002));
      expect(r.values["u0"], relClose(0.5621142023583271, 0.002));
      expect(r.values["ugr"], relClose(18.02212256417802, 0.002));
      expect(r.values["suggestion_count"], 1.0);

      final uni = suggestion(r, "uniformity_fail");
      expect(uni["luminaire_id"], "led_panel_600x600_36w");
      expect(uni["rows"], 2);
      expect(uni["cols"], 4);
      expect(uni["count"], 8);
      expect(uni["e_avg_lux"], relClose(504.43221202842614));
      expect(uni["u0"], relClose(0.7992195150493977));
      expect(uni["ugr"], relClose(13.686339840892078));
      expect(uni["total_power_w"], 288.0);
      expect(uni["saving_w"], -168.0);
      expect(
          r.warningKeys,
          containsAll(
              ["warn_advisor_uniformity", "warn_advisor_overlit"]));
      expect(r.warningKeys, isNot(contains("warn_photometry_typical")));
    });

    test("efficacy tip: spot 7 W office auto layout -> panel saves 29 W",
        () {
      final r = lightingAdvisorCalc(
        lengthM: 6,
        widthM: 4,
        ceilingHeightM: 3.0,
        luminaire: seedLuminaireById["led_spot_7w"]!,
        alternatives: [panel],
        spaceType: "office",
      );
      expect(r.ok, isTrue);
      expect(r.details["verdict"], "pass");
      expect(r.details["findings"], ["efficacy_tip"]);
      expect(r.values["rows"], 5.0);
      expect(r.values["cols"], 7.0);
      expect(r.values["n_installed"], 35.0);
      expect(r.values["e_avg_lux"], relClose(645.2822231030244));
      expect(r.values["u0"], relClose(0.7839176554497241));
      expect(r.values["ugr"], relClose(15.719785302478257));
      expect(r.values["total_power_w"], 245.0);
      expect(r.values["n_exact"], relClose(28.550971414784158));

      final tip = suggestion(r, "efficacy_tip");
      expect(tip["luminaire_id"], "led_panel_600x600_36w");
      expect(tip["rows"], 2);
      expect(tip["cols"], 3);
      expect(tip["count"], 6);
      expect(tip["e_avg_lux"], relClose(508.8622923308565));
      expect(tip["total_power_w"], 216.0);
      expect(tip["saving_w"], 29.0);
    });

    test("L-shaped polygon room: positions filtered, K uses true area",
        () {
      final r = lightingAdvisorCalc(
        points: const [(10, 5), (16, 5), (16, 7), (13, 7), (13, 9), (10, 9)],
        ceilingHeightM: 3.0,
        luminaire: panel,
        spaceType: "office",
        rows: 2,
        cols: 3,
      );
      expect(r.values["area_m2"], relClose(18.0));
      // True-area K = 18/(2.2*10), not the bounding-box 1.0909.
      expect(r.values["room_index_k"], relClose(0.8181818181818182));
      expect(r.values["uf_photometric"], relClose(0.6485172253397781));
      // The (5,3) layout position falls in the missing quadrant.
      expect(r.values["n_installed"], 5.0);
      final positions = (r.details["positions"] as List)
          .map((p) => (p as List).cast<double>())
          .toList();
      expect(positions, [
        [1.0, 1.0],
        [3.0, 1.0],
        [5.0, 1.0],
        [1.0, 3.0],
        [3.0, 3.0],
      ]);
      expect(r.values["e_avg_lux"], relClose(490.7958814033574));
      expect(r.values["u0"], relClose(0.7566824798271496));
      expect(r.values["ugr"], relClose(10.993882865642142));
      expect(r.details["verdict"], "need_more");
      final need = suggestion(r, "need_more");
      expect(need["rows"], 2);
      expect(need["cols"], 4);
      expect(need["count"], 6);
      expect(need["e_avg_lux"], relClose(590.8019348558767));
      expect(need["u0"], relClose(0.7452379830598531));
    });

    test("published_specs photometry carries its own warning", () {
      final r = lightingAdvisorCalc(
        lengthM: 6,
        widthM: 4,
        ceilingHeightM: 3.0,
        luminaire: panel.copyWith(verificationStatus: "published_specs"),
        spaceType: "office",
        rows: 2,
        cols: 3,
      );
      expect(r.warningKeys, contains("warn_photometry_published_specs"));
      expect(r.warningKeys, isNot(contains("warn_photometry_typical")));
      expect(warningTextsEn["warn_photometry_published_specs"],
          contains("analytic distribution fitted"));
    });

    test("validation errors mirror the Python fields/codes", () {
      void expectError(void Function() run, String field, String code) {
        expect(
          run,
          throwsA(isA<CalcValidationException>()
              .having((e) => e.field, "field", field)
              .having((e) => e.messageKey, "code", code)),
        );
      }

      // No target and no space type.
      expectError(
        () => lightingAdvisorCalc(
            lengthM: 6, widthM: 4, ceilingHeightM: 3.0, luminaire: panel),
        "target_lux",
        "err_validation",
      );
      // Unknown space type.
      expectError(
        () => lightingAdvisorCalc(
            lengthM: 6,
            widthM: 4,
            ceilingHeightM: 3.0,
            luminaire: panel,
            spaceType: "dungeon"),
        "space_type",
        "err_choice",
      );
      // rows < 1.
      expectError(
        () => lightingAdvisorCalc(
            lengthM: 6,
            widthM: 4,
            ceilingHeightM: 3.0,
            luminaire: panel,
            spaceType: "office",
            rows: 0,
            cols: 2),
        "rows",
        "err_validation",
      );
      // Maintenance factor out of (0, 1].
      expectError(
        () => lightingAdvisorCalc(
            lengthM: 6,
            widthM: 4,
            ceilingHeightM: 3.0,
            luminaire: panel,
            spaceType: "office",
            maintenanceFactor: 1.5),
        "maintenance_factor",
        "err_pf",
      );
      // Missing room dimensions in rectangle mode.
      expectError(
        () => lightingAdvisorCalc(
            widthM: 4,
            ceilingHeightM: 3.0,
            luminaire: panel,
            spaceType: "office"),
        "length_m",
        "err_required",
      );
    });
  });

  group("catalog fields (Phase 16)", () {
    test("space types carry Ra minima incl. new residential/clinic types",
        () {
      SpaceType byId(String id) =>
          spaceTypes.firstWhere((s) => s.id == id);
      expect(byId("office").raMin, 80.0);
      expect(byId("corridor").raMin, 40.0);
      expect(byId("warehouse").raMin, 60.0);
      expect(byId("kitchen").targetLux, 300.0);
      expect(byId("kitchen").raMin, 80.0);
      expect(byId("bathroom").targetLux, 200.0);
      expect(byId("living_room").targetLux, 100.0);
      expect(byId("bedroom").ugrLimit, 22.0);
      expect(byId("clinic_exam").targetLux, 500.0);
      expect(byId("clinic_exam").ugrLimit, 19.0);
      expect(byId("clinic_exam").raMin, 90.0);
    });

    test("luminaire catalog fields round-trip through JSON", () {
      final lum = seedLuminaireById["led_panel_600x600_36w"]!.copyWith(
        brand: "philips",
        sourceUrl: "https://example.invalid/panel",
        beamAngleDeg: 90,
        ipRating: "IP20",
        cctOptionsK: const [3000, 4000, 6500],
        ugrRating: 19,
      );
      final back = Luminaire.fromJson(lum.toJson());
      expect(back.brand, "philips");
      expect(back.sourceUrl, "https://example.invalid/panel");
      expect(back.beamAngleDeg, 90.0);
      expect(back.ipRating, "IP20");
      expect(back.cctOptionsK, [3000.0, 4000.0, 6500.0]);
      expect(back.ugrRating, 19.0);
      // Defaults for pre-Phase-16 JSON.
      final legacy = Luminaire.fromJson(
          seedLuminaireById["led_panel_600x600_36w"]!.toJson()
            ..remove("brand")
            ..remove("cct_options_k"));
      expect(legacy.brand, "generic");
      expect(legacy.cctOptionsK, isEmpty);
    });
  });
}
