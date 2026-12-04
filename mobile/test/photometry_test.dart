// Phase 13 — photometry import, UGR, daylight, isolux, DXF import.
// Mirrors tests/test_photometry.py + reference vectors BH-BL.
import "dart:math";

import "package:flutter_test/flutter_test.dart";

import "package:electro_engineer/core/calc/calc_result.dart";
import "package:electro_engineer/core/calc/drawing.dart";
import "package:electro_engineer/core/calc/photometry.dart";
import "package:electro_engineer/core/lighting/lighting_design.dart";
import "package:electro_engineer/core/lighting/luminaire_models.dart";
import "package:electro_engineer/core/lighting/luminaire_seed.dart";

void expectRel(double actual, double expected, [double rel = 1e-6]) {
  expect(actual, closeTo(expected, expected.abs() * rel + 1e-12),
      reason: "$actual vs $expected");
}

Luminaire ugrLuminaire() => Luminaire.fromJson(const {
      "id": "ugr-test",
      "name_en": "UGR test",
      "name_ar": "UGR test",
      "luminaire_type": "custom",
      "lumens": 1000,
      "watts": 10,
      "cct_k": 4000,
      "cri": 80,
      "distribution": "custom_table",
      "intensity_table": [
        {"angle_deg": 0, "cd_per_klm": 300},
        {"angle_deg": 90, "cd_per_klm": 0},
      ],
      "length_mm": 600,
      "width_mm": 600,
      "height_mm": 10,
      "mounting": "surface",
      "shr_max": 1.5,
      "verification_status": "user_defined",
      "custom": true,
    });

const dxfMm = "0\nSECTION\n2\nHEADER\n9\n\$INSUNITS\n70\n4\n"
    "0\nENDSEC\n0\nSECTION\n2\nENTITIES\n"
    "0\nLWPOLYLINE\n8\nA-WALL\n90\n4\n70\n1\n"
    "10\n0\n20\n0\n10\n6000\n20\n0\n"
    "10\n6000\n20\n4000\n10\n0\n20\n4000\n"
    "0\nENDSEC\n0\nEOF\n";

void main() {
  group("IES", () {
    test("parse and interpolation", () {
      final photo = parseIes(sampleIes, sourceFile: "synthetic_panel.ies");
      expect(photo.symmetry, "axial");
      expect(photo.lampLumens, 3600);
      expect(photo.inputWatts, 36);
      expectRel(photometryIntensityCd(photo, 30), 992.16);
      expectRel(photometryIntensityCd(photo, 37.5), 901.26);
      expectRel(photometryIntensityCd(photo, 0), 1145.88);
      expect(photometryIntensityCd(photo, 120), 0);
    });

    test("flux hand trapezoid (BH)", () {
      final photo = parseIes(sampleIes);
      expectRel(photo.totalFluxLm, 3391.2549120449794);
      expectRel(photo.downwardFluxLm, 3391.2549120449794);
      expect(photo.upwardFluxLm, closeTo(0, 1e-9));
      final (down, up, total) = photometryFlux(photo);
      expectRel(total, 3391.2549120449794);
      expectRel(down, total);
      expect(up, closeTo(0, 1e-9));
    });

    test("absolute photometry and quadrant symmetry", () {
      const ies = "IESNA:LM-63-2002\n"
          "[MANUFAC] Test Co\n"
          "[LUMINAIRE] Absolute quadrant test\n"
          "TILT=NONE\n"
          "1 -1 2.0 3 3 1 2 0.3 0.3 0.05\n"
          "1.0 1.0 20\n"
          "0 45 90\n"
          "0 45 90\n"
          "100 50 0\n"
          "200 100 0\n"
          "100 50 0\n";
      final photo = parseIes(ies);
      expect(photo.absolutePhotometry, isTrue);
      expect(photo.symmetry, "quadrant");
      expectRel(photometryIntensityCd(photo, 0, 45), 400);
      expectRel(photometryIntensityCd(photo, 0, 135), 400);
      expectRel(photometryIntensityCd(photo, 0, 225), 400);
      expectRel(photometryIntensityCd(photo, 0, 315), 400);
      expectRel(photometryIntensityCd(photo, 0, 22.5), 300);
    });

    test("TILT=INCLUDE factor at zero", () {
      const ies = "IESNA:LM-63-2002\n"
          "[LUMINAIRE] Tilt test\n"
          "TILT=INCLUDE\n"
          "2\n"
          "0 30\n"
          "0.9 1.1\n"
          "1 1000 1.0 2 1 1 2 0.2 0.2 0.05\n"
          "1.0 1.0 10\n"
          "0 90\n"
          "0\n"
          "500 0\n";
      final photo = parseIes(ies);
      expectRel(photo.extras["tilt_factor"] as double, 0.9);
      expectRel(photometryIntensityCd(photo, 0), 450);
    });

    test("rejects non-IES", () {
      expect(() => parseIes("not a photometry file"),
          throwsA(isA<CalcValidationException>()));
    });

    test("JSON round-trip keeps extras and intensity", () {
      final photo = parseIes(sampleIes, sourceFile: "synthetic_panel.ies");
      final restored = PhotometryData.fromJson(photo.toJson());
      expect(restored.extras["candela_multiplier"], 1.0);
      expect(restored.extras["keywords"], isA<Map>());
      expectRel(photometryIntensityCd(restored, 30), 992.16);
      expectRel(restored.totalFluxLm, 3391.2549120449794);
    });
  });

  group("LDT", () {
    test("parse", () {
      final photo = parseLdt(sampleLdt, sourceFile: "synthetic_downlight.ldt");
      expect(photo.symmetry, "axial");
      expect(photo.lampLumens, 1800);
      expect(photo.inputWatts, 18);
      expect(photo.cctK, 4000);
      expectRel(photometryIntensityCd(photo, 0), 900);
      expect(photo.totalFluxLm, closeTo(1792.24, 0.05));
      expectRel(photo.luminousLengthM, 0.15);
    });

    test("autodetect", () {
      expect(parsePhotometry(sampleIes).format, "ies");
      expect(parsePhotometry(sampleLdt).format, "ldt");
    });

    test("LORL mismatch warning", () {
      final doctored = sampleLdt.replaceFirst("\n98\n", "\n50\n");
      final r = calculatePhotometryImport(text: doctored, filename: "x.ldt");
      expect(r.warningKeys, contains("warn_lorl_mismatch"));
      final clean = calculatePhotometryImport(text: sampleLdt, filename: "x.ldt");
      expect(clean.warningKeys, isNot(contains("warn_lorl_mismatch")));
    });
  });

  group("import", () {
    test("builds luminaire (BH vector)", () {
      final r = calculatePhotometryImport(
          text: sampleIes, filename: "synthetic_panel.ies");
      expect(r.ok, isTrue);
      expect(r.calculator, "photometry_import");
      expectRel(r.values["total_flux_lm"]!, 3391.2549120449794);
      expectRel(r.values["downward_fraction"]!, 1.0);
      expectRel(r.values["i0_cd"]!, 1145.88);
      expect(r.values["n_c_planes"], 1);
      expect(r.values["n_gamma_angles"], 5);
      expect(r.values["input_watts"], 36);
      expect(r.warningKeys, contains("warn_photometry_import"));
      final lumJson =
          Map<String, dynamic>.from(r.details["luminaire"] as Map);
      expect(lumJson["verification_status"], "manufacturer_file");
      expect(lumJson["distribution"], "manufacturer_file");
      final restored = Luminaire.fromJson(lumJson);
      expect(restored.photometry, isNotNull);
      expectRel(restored.intensityCdPhi(30, 200), 992.16);
      final (down, _, total) = restored.fluxFractions();
      expectRel(down, 1.0);
      expectRel(total, 3391.2549120449794);
      expect(restored.id, startsWith("custom-imported-"));
    });

    test("grid-short warning when gamma max < 90", () {
      const ies = "IESNA:LM-63-2002\n"
          "[LUMINAIRE] Short grid\n"
          "TILT=NONE\n"
          "1 1000 1.0 3 1 1 2 0.2 0.2 0.05\n"
          "1.0 1.0 10\n"
          "0 30 60\n"
          "0\n"
          "300 250 150\n";
      final r = calculatePhotometryImport(text: ies);
      expect(r.warningKeys, contains("warn_photometry_grid_short"));
    });

    test("point grid uses file photometry phi + manufacturer warning", () {
      const ies = "IESNA:LM-63-2002\n"
          "[LUMINAIRE] Asymmetric test\n"
          "TILT=NONE\n"
          "1 -1 1.0 3 3 1 2 0.3 0.3 0.05\n"
          "1.0 1.0 20\n"
          "0 45 90\n"
          "0 90 180\n"
          "100 50 0\n"
          "300 150 0\n"
          "100 50 0\n";
      final lum = photometryToLuminaire(parsePhotometry(ies));
      final outcome = calculatePointGrid(
        lengthM: 4,
        widthM: 4,
        ceilingM: 3.0,
        workplaneM: 0.75,
        luminaire: lum,
        positions: const [(2, 2)],
        gridNx: 2,
        gridNy: 2,
        includeIndirect: false,
        wallMarginM: 0,
      );
      expect(outcome.result.values["e_avg_lux"]!, greaterThan(0));
      expect(outcome.result.warningKeys, contains("warn_manufacturer_file"));
      expect(outcome.result.warningKeys,
          isNot(contains("warn_photometry_typical")));
    });
  });

  group("UGR", () {
    test("hand case (BI vector)", () {
      final r = calculateUgr(
        lengthM: 4,
        widthM: 3,
        ceilingM: 3.0,
        luminaire: ugrLuminaire(),
        positions: const [(2, 1.5)],
        observers: const [(0.5, 1.5, 0)],
        ugrLimit: 19,
      );
      expectRel(r.values["ugr_max"]!, 8.251047166714022);
      expectRel(r.values["background_luminance_cd_m2"]!, 3.1434946573057942);
      expect(r.values["observer_count"], 1);
      expect(r.ok, isTrue);
      // Hand recomputation with the engine Lb.
      const dz = 1.8, forward = 1.5;
      final d = sqrt(forward * forward + dz * dz);
      final gamma = atan2(forward, dz) * 180 / pi;
      final intensity = 300 * (1 - gamma / 90) * 0.8;
      final aProj = 0.36 * cos(gamma * pi / 180);
      final luminance = intensity / aProj;
      final omega = aProj / (d * d);
      final sigma = acos(forward / d) * 180 / pi;
      final p = exp((35.2 - 1.22) * 1e-3 * sigma + 21e-5 * sigma * sigma);
      final lb = r.values["background_luminance_cd_m2"]!;
      final expected = 8 * log(0.25 / lb * luminance * luminance * omega / (p * p)) / ln10;
      expectRel(r.values["ugr_max"]!, expected, 1e-9);
    });

    test("limit failure and behind observer", () {
      final r = calculateUgr(
        lengthM: 4,
        widthM: 3,
        ceilingM: 3.0,
        luminaire: ugrLuminaire(),
        positions: const [(2, 1.5)],
        observers: const [(0.5, 1.5, 0)],
        ugrLimit: 5,
      );
      expect(r.ok, isFalse);
      expect(r.warningKeys, contains("warn_ugr_exceeded"));
      final away = calculateUgr(
        lengthM: 4,
        widthM: 3,
        ceilingM: 3.0,
        luminaire: ugrLuminaire(),
        positions: const [(2, 1.5)],
        observers: const [(0.5, 1.5, 180)],
        ugrLimit: 19,
      );
      final obs = (away.details["observers"] as List).first as Map;
      expect(obs["contributing_luminaires"], 0);
      expect(away.values["ugr_max"], 0);
    });

    test("office layout passes with space-type limit", () {
      final r = calculateUgr(
        lengthM: 6,
        widthM: 4,
        ceilingM: 3.0,
        luminaire: seedLuminaireById["led_panel_600x600_36w"]!,
        rows: 2,
        cols: 3,
        spaceType: "office",
      );
      expect(r.values["ugr_limit"], 19);
      expect(r.values["ugr_max"]!, lessThan(19));
      expect(r.ok, isTrue);
      expect(r.warningKeys, contains("warn_ugr_guidance"));
      expect(r.warningKeys, contains("warn_ugr_typical"));
    });
  });

  group("daylight", () {
    test("hand case (BJ vector)", () {
      final r = calculateDaylight(
        lengthM: 6,
        widthM: 4,
        ceilingM: 3.0,
        windowAreaM2: 4.5,
        installedPowerW: 216,
      );
      expectRel(r.values["df_avg_pct"]!, 2.2109462486002243);
      expectRel(r.values["rho_avg"]!, 0.47777777777777775);
      expectRel(r.values["area_total_m2"]!, 108);
      expectRel(r.values["leni_kwh_m2_yr"]!, 16.2);
      expectRel(r.values["annual_kwh"]!, 388.8);
      final total = r.values["df_sky_pct"]! +
          r.values["df_external_pct"]! +
          r.values["df_internal_pct"]!;
      expectRel(total, r.values["df_avg_pct"]!);
      expect(r.values["df_internal_pct"]!, greaterThan(0));
      expect(r.values["daylight_factor_fd"], 0.8);
      expect(r.ok, isTrue);
    });

    test("below target warns, no LENI without power", () {
      final r = calculateDaylight(
        lengthM: 10,
        widthM: 8,
        ceilingM: 3.0,
        windowAreaM2: 2.0,
      );
      expect(r.ok, isFalse);
      expect(r.warningKeys, contains("warn_df_below_target"));
      expect(r.warningKeys, contains("warn_leni_no_power"));
      expect(r.values.containsKey("leni_kwh_m2_yr"), isFalse);
    });
  });

  group("isolux + wall", () {
    test("segments hand case (BL vector)", () {
      final r = calculateIsolux(
        gridLux: const [
          [0, 10],
          [10, 20]
        ],
        gridXM: const [0, 1],
        gridYM: const [0, 1],
        levels: const [5, 15],
      );
      expect(r.values["total_segments"], 2);
      expect(r.values["e_min_lux"], 0);
      expect(r.values["e_max_lux"], 20);
      final contours = r.details["contours"] as List;
      final seg5 = ((contours[0] as Map)["segments"] as List).first as List;
      expect(seg5[0], closeTo(0.0, 1e-12));
      expect(seg5[1], closeTo(0.5, 1e-12));
      expect(seg5[2], closeTo(0.5, 1e-12));
      expect(seg5[3], closeTo(0.0, 1e-12));
      final seg15 = ((contours[1] as Map)["segments"] as List).first as List;
      expect(seg15[0], closeTo(1.0, 1e-12));
      expect(seg15[1], closeTo(0.5, 1e-12));
      expect(seg15[2], closeTo(0.5, 1e-12));
      expect(seg15[3], closeTo(1.0, 1e-12));
      // Direct API agrees.
      final direct = isoluxSegments(
          const [
            [0, 10],
            [10, 20]
          ],
          const [0, 1],
          const [0, 1],
          const [5, 15]);
      expect(direct.length, 2);
      expect(direct[0].segments.single.$2, closeTo(0.5, 1e-12));
    });

    test("wall illuminance hand case", () {
      final lum = ugrLuminaire();
      final e = wallIlluminanceDirect(
        lum,
        const [(2, 2)],
        wall: "south",
        alongM: 2,
        heightM: 1.5,
        roomLengthM: 4,
        roomWidthM: 4,
        ceilingM: 3.0,
      );
      final gamma = atan2(2.0, 1.5) * 180 / pi;
      final expected = 300 * (1 - gamma / 90) * 0.8 / 6.25;
      expectRel(e, expected, 1e-9);
      final eNorth = wallIlluminanceDirect(
        lum,
        const [(2, 2)],
        wall: "north",
        alongM: 2,
        heightM: 1.5,
        roomLengthM: 4,
        roomWidthM: 4,
        ceilingM: 3.0,
      );
      expectRel(eNorth, expected, 1e-9);
    });
  });

  group("DXF", () {
    test("mm closed polyline (BK vector)", () {
      final r = calculateDxfImport(dxfText: dxfMm, filename: "office_mm.dxf");
      expect(r.ok, isTrue);
      expectRel(r.values["scale"]!, 0.001);
      expect(r.values["insunits"], 4);
      expect(r.values["room_count"], 1);
      expect(r.values["segment_count"], 4);
      final room = (r.details["rooms"] as List).first as Map;
      expectRel(room["length_m"] as double, 6.0);
      expectRel(room["width_m"] as double, 4.0);
      final background = r.details["background"] as Map;
      expect((background["segments"] as List).length, 4);
    });

    test("two-point calibration", () {
      final r = calculateDxfImport(
        dxfText: dxfMm,
        calibration: const {
          "p1": [0, 0],
          "p2": [6000, 0],
          "distance_m": 3.0,
        },
      );
      expectRel(r.values["scale"]!, 0.0005);
      final room = (r.details["rooms"] as List).first as Map;
      expectRel(room["length_m"] as double, 3.0);
    });

    test("round trip with own export", () {
      final plan = FloorPlan(
        name: "Round trip",
        rooms: [
          PlanRoom.fromJson(const {
            "id": "R1",
            "name": "Office",
            "x": 0,
            "y": 0,
            "length_m": 6,
            "width_m": 4,
          }),
          PlanRoom.fromJson(const {
            "id": "R2",
            "name": "Store",
            "x": 6,
            "y": 0,
            "length_m": 3,
            "width_m": 4,
          }),
        ],
      );
      final dxf = planToDxf(plan);
      final r = calculateDxfImport(dxfText: dxf);
      expect(r.values["room_count"], 2);
      final dims = [
        for (final room in r.details["rooms"] as List)
          ((room as Map)["length_m"] as double, room["width_m"] as double)
      ]..sort((a, b) => a.$1.compareTo(b.$1));
      expect(dims, [(3.0, 4.0), (6.0, 4.0)]);
    });

    test("rejects garbage", () {
      expect(() => calculateDxfImport(dxfText: "hello"),
          throwsA(isA<CalcValidationException>()));
    });

    test("parse entities exposes units", () {
      final parsed = parseDxfEntities(dxfMm);
      expect(parsed.insunits, 4);
      expectRel(parsed.unitScaleToM, 0.001);
      expect(parsed.segments.length, 4);
      expect(parsed.polylines.single.closed, isTrue);
    });

    test("background survives plan round-trip and renders in SVG", () {
      final imported = calculateDxfImport(dxfText: dxfMm);
      final background = PlanBackground.fromJson(
          Map<String, dynamic>.from(imported.details["background"] as Map));
      final plan = FloorPlan(
        name: "Traced",
        rooms: [
          PlanRoom.fromJson(const {
            "id": "R1",
            "name": "Office",
            "x": 0,
            "y": 0,
            "length_m": 6,
            "width_m": 4,
          }),
        ],
        background: background,
      );
      final restored = FloorPlan.fromJson(plan.toJson());
      expect(restored.background, isNotNull);
      expect(restored.background!.segments.length, 4);
      expect(planToSvg(plan), contains("#b0b7bd"));
    });
  });

  group("plan with inline imported luminaire", () {
    test("validates and recomputes lux from file photometry", () {
      final lumJson = Map<String, dynamic>.from(
          calculatePhotometryImport(text: sampleIes).details["luminaire"]
              as Map);
      final plan = FloorPlan.fromJson({
        "name": "T",
        "rooms": [
          {
            "id": "R1",
            "name": "Office",
            "x": 0,
            "y": 0,
            "length_m": 6,
            "width_m": 4,
            "ceiling_height_m": 3.0,
            "use_type": "office",
          }
        ],
        "panels": [],
        "circuits": [],
        "devices": [
          {
            "id": "L1",
            "kind": "luminaire",
            "room_id": "R1",
            "x": 3,
            "y": 2,
            "luminaire": lumJson,
          }
        ],
      });
      // Inline luminaire survives normalisation round-trip.
      final device = plan.devices.single;
      expect(device.luminaire, isNotNull);
      expect(device.luminaire!.id, lumJson["id"]);
      expect(device.luminaireId, lumJson["id"]);
      expect(device.luminaire!.photometry!.format, "ies");
      final normalised = FloorPlan.fromJson(plan.toJson());
      expect(normalised.devices.single.luminaire!.photometry!.format, "ies");

      final r = validatePlanCalc(plan);
      final report =
          (r.details["room_reports"] as List).first as Map<String, dynamic>;
      expect(report["e_avg_lux"], closeTo(107.26, 0.1));
      final codes = [
        for (final i in r.details["issues"] as List) (i as Map)["code"]
      ];
      expect(codes, isNot(contains("lux_check_failed")));
    });
  });
}
