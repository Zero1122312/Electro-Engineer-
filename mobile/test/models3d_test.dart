// Phase 15B1 parametric 3D library tests — Dart mirror of
// tests/test_models3d.py and reference vectors CA-CD. CE (range
// rejection) and CF (schema compatibility) are asserted here too.
import "dart:convert";
import "dart:math";

import "package:electro_engineer/core/calc/calc_result.dart";
import "package:electro_engineer/core/calc/drawing.dart";
import "package:electro_engineer/core/calc/models3d.dart";
import "package:electro_engineer/core/drawing/model3d_seed.dart";
import "package:flutter_test/flutter_test.dart";

const _roomJson = <String, dynamic>{
  "id": "R1",
  "name": "Office",
  "x": 0,
  "y": 0,
  "length_m": 6,
  "width_m": 4,
  "ceiling_height_m": 3.0,
  "use_type": "office",
};

FloorPlan _planFrom(Map<String, dynamic> extra) => FloorPlan.fromJson({
      "name": "15B1",
      "rooms": [_roomJson],
      ...extra,
    });

Matcher _field(String field) => throwsA(
      isA<CalcValidationException>().having((e) => e.field, "field", field),
    );

void main() {
  group("CA-CD reference vectors", () {
    test("CA desk defaults", () {
      final r = model3dGeometryCalc(modelId: "desk");
      expect(r.values["footprint_area_m2"], closeTo(0.72, 1e-9));
      expect(r.values["bbox_w_m"], closeTo(1.2, 1e-9));
      expect(r.values["bbox_d_m"], closeTo(0.6, 1e-9));
      expect(r.values["bbox_h_m"], closeTo(0.75, 1e-9));
      expect(r.values["volume_m3"], closeTo(0.0612, 1e-9));
      expect(r.values["face_count"], 18);
      expect(r.values["primitive_count"], 3);
      expect(r.assumptions, contains(model3dCaveatEn));
    });

    test("CB desk rotated 90 degrees at (2,2)", () {
      final r =
          model3dGeometryCalc(modelId: "desk", x: 2, y: 2, rotationDeg: 90);
      final bbox = r.details["bbox"] as List;
      expect((bbox[0] as List)[0], closeTo(1.7, 1e-9));
      expect((bbox[0] as List)[1], closeTo(1.4, 1e-9));
      expect((bbox[2] as List)[0], closeTo(2.3, 1e-9));
      expect((bbox[2] as List)[1], closeTo(2.6, 1e-9));
      expect(r.values["bbox_w_m"], closeTo(0.6, 1e-9));
      expect(r.values["bbox_d_m"], closeTo(1.2, 1e-9));
    });

    test("CC desk rotated 45 degrees", () {
      final r = model3dGeometryCalc(modelId: "desk", rotationDeg: 45);
      final expected = 1.8 * cos(pi / 4);
      expect(r.values["bbox_w_m"], closeTo(expected, 1e-9));
      expect(r.values["bbox_d_m"], closeTo(expected, 1e-9));
    });

    test("CD desk width and drawer overrides", () {
      final base = model3dGeometryCalc(modelId: "desk");
      final over = model3dGeometryCalc(
          modelId: "desk", params: const {"width_m": 1.6, "drawers": 2});
      expect(over.values["footprint_area_m2"], closeTo(0.96, 1e-9));
      expect(over.values["volume_m3"], closeTo(0.138, 1e-9));
      expect(over.values["face_count"]! - base.values["face_count"]!, 6);
      expect(over.values["primitive_count"], 4);
    });
  });

  group("CE parameter validation", () {
    test("out-of-range width names its field", () {
      expect(
        () => model3dGeometryCalc(
            modelId: "desk", params: const {"width_m": 3.0}),
        _field("params.width_m"),
      );
    });

    test("rejection table", () {
      final cases = <(Map<String, double>, String)>[
        (const {"depth_m": 0.10}, "params.depth_m"),
        (const {"height_m": 2.0}, "params.height_m"),
        (const {"drawers": 4}, "params.drawers"),
        (const {"drawers": 1.5}, "params.drawers"),
        (const {"bogus": 1}, "params.bogus"),
      ];
      for (final (params, field) in cases) {
        expect(() => resolveModelParams("desk", params), _field(field),
            reason: "$params");
      }
    });

    test("enum presets and explicit overrides", () {
      expect(() => resolveModelParams("panel_surface", const {"ways": 20}),
          _field("params.ways"));
      final panel12 = resolveModelParams("panel_surface", const {"ways": 12});
      expect(panel12["width_m"], 0.40);
      expect(panel12["height_m"], 0.60);
      final panel36 = resolveModelParams(
          "panel_surface", const {"ways": 36, "width_m": 0.70});
      expect(panel36["width_m"], 0.70);
      expect(panel36["height_m"], 1.20);

      final ac3 = resolveModelParams("ac_indoor", const {"hp": 3.0});
      expect(ac3["width_m"], 1.20);
      expect(ac3["load_w"], 2400);
      final ac225 =
          resolveModelParams("ac_indoor", const {"hp": 2.25, "load_w": 2000});
      expect(ac225["width_m"], 1.05);
      expect(ac225["load_w"], 2000);
    });

    test("unknown model and bad material are rejected", () {
      expect(() => model3dGeometryCalc(modelId: "spaceship"),
          _field("model_id"));
      expect(
        () => validateModelMaterials("desk", const {"body": "neon"}),
        _field("material_overrides.body"),
      );
    });
  });

  group("geometry invariants", () {
    test("every model volume is the sum of primitive volumes", () {
      for (final def in model3dCatalog) {
        final params = resolveModelParams(def.id, const {});
        final pts = def.mount == "run"
            ? const [(0.0, 0.0), (3.0, 0.0), (3.0, 2.0)]
            : null;
        final built = buildModel(def.id, params, points: pts);
        final geo = modelGeometry(def.id, params, 0, 0, 0, 0, points: pts);
        final sum =
            built.primitives.fold<double>(0, (total, p) => total + p.volume);
        expect(geo.volumeM3, closeTo(sum, 1e-9), reason: def.id);
        expect(geo.primitiveCount, lessThanOrEqualTo(24), reason: def.id);
        expect(geo.footprintAreaM2, greaterThan(0), reason: def.id);
      }
    });

    test("mesh faces have unit normals and catalog materials", () {
      for (final def in model3dCatalog) {
        final params = resolveModelParams(def.id, const {});
        final pts = def.mount == "run"
            ? const [(0.0, 0.0), (3.0, 0.0), (3.0, 2.0)]
            : null;
        final built = buildModel(def.id, params, points: pts);
        final faces = [for (final p in built.primitives) ...p.faces];
        final geo = modelGeometry(def.id, params, 1, 1, 30, 0.5,
            includeMesh: true, points: pts);
        expect(geo.faceCount, faces.length, reason: def.id);
        expect(geo.mesh, hasLength(faces.length), reason: def.id);
        for (final face in geo.mesh!) {
          final n = face.normal;
          expect(
              sqrt(n.$1 * n.$1 + n.$2 * n.$2 + n.$3 * n.$3), closeTo(1, 1e-9),
              reason: def.id);
          expect(face.verts, hasLength(4), reason: def.id);
          expect(def.materials, contains(face.material), reason: def.id);
        }
      }
    });

    test("desk footprint is CCW with catalog area", () {
      final geo = modelGeometry(
          "desk", resolveModelParams("desk", const {}), 0, 0, 0, 0);
      var signed = 0.0;
      for (var i = 0; i < geo.footprint.length; i++) {
        final a = geo.footprint[i];
        final b = geo.footprint[(i + 1) % geo.footprint.length];
        signed += a.$1 * b.$2 - b.$1 * a.$2;
      }
      expect(signed, greaterThan(0));
      expect(signed.abs() / 2, closeTo(0.72, 1e-9));
    });

    test("chair footprint is an octagon with catalog bbox", () {
      final geo = modelGeometry("office_chair",
          resolveModelParams("office_chair", const {}), 0, 0, 0, 0);
      expect(geo.footprint, hasLength(8));
      expect(geo.bboxWM, closeTo(0.65, 1e-9));
      expect(geo.bboxDM, closeTo(0.65, 1e-9));
      expect(geo.bboxHM, closeTo(1.05, 1e-9));
    });

    test("bed bbox height is the headboard height", () {
      final r = model3dGeometryCalc(modelId: "bed_double");
      expect(r.values["bbox_h_m"], closeTo(1.0, 1e-9));
      expect(r.values["z_top_m"], closeTo(1.0, 1e-9));
    });

    test("wall models use their default mount heights", () {
      final panel = model3dGeometryCalc(modelId: "panel_surface");
      expect(panel.values["z_base_m"], closeTo(0.8, 1e-9));
      expect(panel.values["z_top_m"], closeTo(1.8, 1e-9));
      final ac = model3dGeometryCalc(modelId: "ac_indoor");
      expect(ac.values["z_base_m"], closeTo(2.4, 1e-9));
      expect(ac.values["z_top_m"], closeTo(2.7, 1e-9));
      expect(ac.values["load_w"], closeTo(1200, 1e-9));
    });

    test("catalog shape and category filter", () {
      final all = model3dCatalogCalc();
      expect(all.values["model_count"], 25);
      final models = all.details["models"] as List;
      expect(models.map((m) => (m as Map)["id"]).toSet(), {
        "desk",
        "office_chair",
        "bed_double",
        "panel_surface",
        "ac_indoor",
        "dining_chair",
        "cabinet",
        "bed_single",
        "sofa",
        "dining_table",
        "panel_recessed",
        "generator",
        "transformer",
        "cable_tray",
        "kitchen_counter",
        "kitchen_wall_cabinet",
        "fridge",
        "stove",
        "washing_machine",
        "basin",
        "wc",
        "bathtub",
        "shower",
        "water_heater",
        "mirror_cabinet",
      });
      for (final raw in models) {
        final m = Map<String, dynamic>.from(raw as Map);
        expect((m["defaults"] as Map), isNotEmpty);
      }
      expect(
          model3dCatalogCalc(category: "furniture").values["model_count"], 8);
      expect(
          model3dCatalogCalc(category: "equipment").values["model_count"], 6);
      expect(model3dCatalogCalc(category: "kitchen").values["model_count"], 5);
      expect(
          model3dCatalogCalc(category: "bathroom").values["model_count"], 6);
      expect(
          () => model3dCatalogCalc(category: "plumbing"), _field("category"));
    });

    test("placed mesh cache returns world faces", () {
      modelMeshCache.clear();
      const obj =
          PlacedObject(id: "o1", modelId: "desk", x: 2, y: 2, rotationDeg: 90);
      final faces = placedObjectMesh(obj);
      expect(faces, hasLength(18));
      expect(modelMeshCache.size, 1);
      final geo = placedObjectGeometry(obj);
      expect(geo.bboxWM, closeTo(0.6, 1e-9));
      expect(geo.bboxDM, closeTo(1.2, 1e-9));
    });
  });

  group("CF plan schema compatibility", () {
    test("old plan without placed_objects loads with an empty list", () {
      final plan = _planFrom(const {});
      expect(plan.placedObjects, isEmpty);
      final json = plan.toJson();
      expect(json["placed_objects"], isEmpty);
      expect(json, isNot(contains("schema_version")));
      expect(plan.layers.map((l) => l.id),
          containsAll(["furniture", "equipment"]));
      expect(validatePlan(plan), same(plan));
    });

    test("new plan round-trips byte-stable and keeps overrides only", () {
      final plan = _planFrom({
        "placed_objects": [
          {
            "id": "obj-1",
            "model_id": "desk",
            "x": 2.4,
            "y": 1.1,
            "rotation_deg": 90,
            "params": {"width_m": 1.6, "drawers": 2},
            "material_overrides": {"top": "wood_dark"},
            "label": "مكتب 2",
          },
          {
            "id": "obj-2",
            "model_id": "ac_indoor",
            "x": 3.0,
            "y": 3.89,
            "rotation_deg": 180,
            "mount_height_m": 2.4,
            "params": {"hp": 2.25},
          },
        ],
      });
      validatePlan(plan);
      final once = jsonEncode(plan.toJson());
      final twice = jsonEncode(
          FloorPlan.fromJson(jsonDecode(once) as Map<String, dynamic>)
              .toJson());
      expect(twice, once);
      final decoded = jsonDecode(once) as Map<String, dynamic>;
      expect(decoded["schema_version"], 2);
      final placed = decoded["placed_objects"] as List;
      expect((placed.first as Map)["params"], {"width_m": 1.6, "drawers": 2});

      final exported = exportPlan(plan);
      expect(exported.values["placed_object_count"], 2);
      expect(exported.values["furniture_count"], 1);
      expect(exported.values["equipment_count"], 1);
    });

    test("schema v2 is retained even when placed_objects is empty", () {
      final plan = _planFrom(const {
        "schema_version": 2,
        "placed_objects": <dynamic>[],
      });
      expect(plan.toJson()["schema_version"], 2);
    });

    test("unknown glTF model is preserved verbatim", () {
      final plan = _planFrom({
        "placed_objects": [
          {
            "id": "obj-9",
            "model_id": "future_sofa",
            "source": "gltf",
            "x": 1,
            "y": 1,
            "asset_ref": "sofa.glb",
            "bbox": {"w": 2, "d": 1, "h": 1},
          },
        ],
      });
      validatePlan(plan);
      final obj = plan.placedObjects.single;
      expect(obj.raw, isNotNull);
      final json = obj.toJson();
      expect(json["asset_ref"], "sofa.glb");
      expect(json["source"], "gltf");
      expect(json["bbox"], {"w": 2, "d": 1, "h": 1});
      expect(plan.toJson()["schema_version"], 2);
    });

    test("placed validation names plan fields", () {
      final badWidth = _planFrom({
        "placed_objects": [
          {
            "id": "o1",
            "model_id": "desk",
            "x": 1,
            "y": 1,
            "params": {"width_m": 9},
          },
        ],
      });
      expect(() => validatePlan(badWidth),
          _field("plan.placed_objects[0].params.width_m"));

      final duplicate = _planFrom({
        "placed_objects": [
          {"id": "o1", "model_id": "desk", "x": 1, "y": 1},
          {"id": "o1", "model_id": "desk", "x": 2, "y": 2},
        ],
      });
      expect(() => validatePlan(duplicate), _field("plan.placed_objects"));

      final badCircuit = _planFrom({
        "placed_objects": [
          {
            "id": "o1",
            "model_id": "ac_indoor",
            "x": 1,
            "y": 1,
            "circuit_id": "nope",
          },
        ],
      });
      expect(() => validatePlan(badCircuit),
          _field("plan.placed_objects[0].circuit_id"));

      final badMaterial = _planFrom({
        "placed_objects": [
          {
            "id": "o1",
            "model_id": "desk",
            "x": 1,
            "y": 1,
            "material_overrides": {"body": "neon"},
          },
        ],
      });
      expect(() => validatePlan(badMaterial),
          _field("plan.placed_objects[0].material_overrides.body"));
    });

    test("layer objects count placed furniture and equipment", () {
      final plan = _planFrom({
        "placed_objects": [
          {"id": "obj-1", "model_id": "desk", "x": 2, "y": 2},
          {"id": "obj-2", "model_id": "bed_double", "x": 3, "y": 2},
          {"id": "obj-3", "model_id": "panel_surface", "x": 1, "y": 3.9},
        ],
      });
      final furniture = layerObjectsCalc(plan: plan, layerId: "furniture");
      expect(furniture.details["object_ids"], ["obj-1", "obj-2"]);
      final equipment = layerObjectsCalc(plan: plan, layerId: "equipment");
      expect(equipment.details["object_ids"], ["obj-3"]);
    });

    test("plan validation carries the layout-only caveat issue", () {
      final withObject = validatePlanCalc(_planFrom({
        "placed_objects": [
          {"id": "obj-1", "model_id": "desk", "x": 2, "y": 2},
        ],
      }));
      final codes = [
        for (final issue in withObject.details["issues"] as List)
          (issue as Map)["code"]
      ];
      expect(codes, contains("model3d_layout_only"));
      expect(withObject.warningKeys, contains("warn_model3d_layout_only"));

      final clean = validatePlanCalc(_planFrom(const {}));
      final cleanCodes = [
        for (final issue in clean.details["issues"] as List)
          (issue as Map)["code"]
      ];
      expect(cleanCodes, isNot(contains("model3d_layout_only")));
    });
  });

  group("Phase 15B2 catalog, tray and collisions", () {
    test("15B2 presets: recessed ways, generator bands, BOQ codes", () {
      final rec = resolveModelParams("panel_recessed", const {"ways": 36});
      expect(rec["width_m"], 0.80);
      expect(rec["height_m"], 1.20);
      final gen = resolveModelParams("generator", const {"kva": 400});
      expect(gen["width_m"], 3.40);
      expect(gen["depth_m"], 1.40);
      expect(gen["height_m"], 1.80);
      final tr = resolveModelParams("transformer", const {"kva": 100});
      expect(tr["width_m"], 1.40);
      expect(resolvedBoqCode("generator", gen), "GEN-400");
      expect(resolvedBoqCode("transformer", tr), "TR-100");
      expect(
          resolvedBoqCode(
              "cable_tray", resolveModelParams("cable_tray", const {})),
          "TRAY-300");
      expect(
          resolvedBoqCode("water_heater",
              resolveModelParams("water_heater", const {"load_w": 2000})),
          "ELEC-HEATER-2000");
      expect(
          resolvedBoqCode(
              "fridge", resolveModelParams("fridge", const {})),
          "ELEC-APP-FRIDGE");
      expect(resolvedBoqCode("desk", resolveModelParams("desk", const {})),
          isNull);
    });

    test("CL tray run geometry: length, area, ladder rails", () {
      final r = model3dGeometryCalc(
        modelId: "cable_tray",
        points: const [(0.5, 3.8), (5.5, 3.8), (5.5, 1.0)],
      );
      expect(r.values["length_m"], closeTo(7.8, 1e-9));
      expect(r.values["footprint_area_m2"], closeTo(2.34, 1e-9));
      expect(r.values["bbox_w_m"], closeTo(5.15, 1e-9));
      expect(r.values["bbox_d_m"], closeTo(2.95, 1e-9));
      expect(r.values["bbox_h_m"], closeTo(0.05, 1e-9));
      expect(r.values["primitive_count"], 2);
      expect(r.values["face_count"], 12);
      expect(r.details["boq_code"], "TRAY-300");
      final ladder = model3dGeometryCalc(
        modelId: "cable_tray",
        params: const {"tray_type": 1},
        points: const [(0.5, 3.8), (5.5, 3.8), (5.5, 1.0)],
      );
      expect(ladder.values["primitive_count"], 6);
      expect(ladder.values["bbox_h_m"], closeTo(0.10, 1e-9));
    });

    test("run validation: points required, non-runs reject points", () {
      expect(() => model3dGeometryCalc(modelId: "cable_tray"),
          _field("points"));
      expect(
          () => model3dGeometryCalc(
              modelId: "cable_tray", points: const [(1.0, 1.0)]),
          _field("points"));
      expect(
          () => model3dGeometryCalc(
              modelId: "desk", points: const [(0.0, 0.0), (1.0, 0.0)]),
          _field("points"));
      expect(
          () => validatePlan(_planFrom({
                "placed_objects": [
                  {"id": "o1", "model_id": "cable_tray"},
                ],
              })),
          _field("plan.placed_objects[0].points"));
      expect(
          () => validatePlan(_planFrom({
                "placed_objects": [
                  {
                    "id": "o1",
                    "model_id": "desk",
                    "x": 2,
                    "y": 2,
                    "points": [
                      [0, 0],
                      [1, 0]
                    ]
                  },
                ],
              })),
          _field("plan.placed_objects[0].points"));
    });

    test("CG-CK collision vectors through the calculator", () {
      FloorPlan twoDesks(double dx) => _planFrom({
            "placed_objects": [
              {"id": "d1", "model_id": "desk", "x": 2, "y": 2},
              {"id": "d2", "model_id": "desk", "x": 2 + dx, "y": 2},
            ],
          });
      // CG: 0.30 m x-overlap over the 0.60 m depth -> 0.18 m².
      final cg = model3dCollisionsCalc(plan: twoDesks(0.9));
      expect(cg.values["finding_count"], 1);
      expect(cg.values["overlap_count"], 1);
      expect(cg.values["max_overlap_m2"], closeTo(0.18, 1e-9));
      expect(cg.values["hard_count"], 1);
      // CH: touching edge-to-edge is clean.
      final ch = model3dCollisionsCalc(plan: twoDesks(1.2));
      expect(ch.values["finding_count"], 0);
      // CK: chair tucked under the desk overlaps (advisory).
      final ck = model3dCollisionsCalc(
          plan: _planFrom({
        "placed_objects": [
          {"id": "d1", "model_id": "desk", "x": 3, "y": 2},
          {"id": "c1", "model_id": "dining_chair", "x": 3, "y": 2},
        ],
      }));
      expect(ck.values["overlap_count"], 1);
      expect(ck.values["max_overlap_m2"], closeTo(0.225, 1e-6));
      // CJ: AC top 2.70 m in a 2.60 m ceiling room.
      final cj = model3dCollisionsCalc(
          plan: FloorPlan.fromJson({
        "name": "CJ",
        "rooms": [
          {..._roomJson, "ceiling_height_m": 2.6}
        ],
        "placed_objects": [
          {
            "id": "ac1",
            "model_id": "ac_indoor",
            "x": 3,
            "y": 3.89,
            "rotation_deg": 180,
            "mount_height_m": 2.4,
          },
        ],
      }));
      expect(cj.values["ceiling_exceed_count"], 1);
      expect(cj.values["min_clearance_m"], closeTo(0.1, 1e-9));
    });

    test("z-separation: wall cabinet above counter never overlaps", () {
      final r = model3dCollisionsCalc(
          plan: _planFrom({
        "placed_objects": [
          {
            "id": "k1",
            "model_id": "kitchen_counter",
            "x": 3,
            "y": 0.30,
          },
          {
            "id": "k2",
            "model_id": "kitchen_wall_cabinet",
            "x": 3,
            "y": 0.175,
          },
        ],
      }));
      expect(r.values["overlap_count"], 0);
      expect(r.values["wall_mount_off_count"], 0);
    });

    test("outside room and door swing findings", () {
      final r = model3dCollisionsCalc(
          plan: FloorPlan.fromJson({
        "name": "door",
        "rooms": [
          {
            ..._roomJson,
            "openings": [
              {
                "wall": "south",
                "offset_m": 1.0,
                "width_m": 0.9,
                "kind": "door",
                "hinge": "start",
                "swing_deg": 90,
              },
            ],
          }
        ],
        "placed_objects": [
          {"id": "w1", "model_id": "wc", "x": 1.45, "y": 0.45},
          {"id": "x1", "model_id": "desk", "x": 7.5, "y": 2},
        ],
      }));
      expect(r.values["door_swing_count"], 1);
      expect(r.values["outside_room_count"], 1);
      final findings = r.details["findings"] as List;
      expect(
          findings.any((f) =>
              (f as Map)["kind"] == "door_swing" && f["a_id"] == "w1"),
          isTrue);
    });

    test("validation merge carries collision warnings", () {
      final r = validatePlanCalc(_planFrom({
        "placed_objects": [
          {"id": "d1", "model_id": "desk", "x": 2, "y": 2},
          {"id": "d2", "model_id": "desk", "x": 2.9, "y": 2},
        ],
      }));
      final codes = [
        for (final issue in r.details["issues"] as List)
          (issue as Map)["code"]
      ];
      expect(codes, contains("model3d_overlap"));
      expect(r.ok, isTrue);
    });
  });
}
