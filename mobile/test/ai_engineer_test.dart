import "package:electro_engineer/core/calc/ai_engineer.dart";
import "package:electro_engineer/core/calc/calc_result.dart";
import "package:electro_engineer/core/codes/codes_repository.dart";
import "package:electro_engineer/core/codes/standard_models.dart";
import "package:flutter_test/flutter_test.dart";

/// Phase 10 AI Engineer tests: parser, pipeline (vector AZ),
/// Codes Q&A citations, project Q&A, number guard (vector BA).
/// Expected values mirror the Python reference vectors AX–BA.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const sampleText =
      "صمم مكتب 6×4 ارتفاع 3 متر فيه 2 تكييف 1.5 حصان و6 برايز وسخان 2000 واط ثلاثي الفاز";

  group("Brief parser (vectors AX/AY)", () {
    test("AX) English office brief", () {
      final r = parseBriefText(
          "Design an office 6x4 m, ceiling 3 m, with 2 air conditioners "
          "1.5 hp, 6 sockets and a 2000 W heater, three phase supply");
      expect(r.ok, isTrue);
      expect(r.values["length_m"], closeTo(6, 0.001));
      expect(r.values["width_m"], closeTo(4, 0.001));
      expect(r.values["load_count"], closeTo(2, 0.001));
      expect(r.values["socket_count"], closeTo(6, 0.001));
      expect(r.values["missing_count"], closeTo(0, 0.001));
      expect(r.details["complete"], isTrue);
      expect(r.details["language"], "en");
    });

    test("AY) Arabic incomplete brief asks questions", () {
      final r = parseBriefText("صمم مكتب");
      expect(r.ok, isFalse);
      expect(r.values["load_count"], closeTo(0, 0.001));
      expect(r.values["socket_count"], closeTo(0, 0.001));
      expect(r.values["missing_count"], closeTo(2, 0.001));
      expect(r.details["missing_fields"], ["dimensions", "loads"]);
      expect((r.details["questions"] as Map)["ar"], hasLength(2));
    });

    test("Arabic sample: hp conversion, supply vs load phases", () {
      final r = parseBriefText(sampleText);
      expect(r.ok, isTrue);
      final brief = r.details["brief"] as Map;
      expect(brief["space_type"], "office");
      expect(brief["supply_phases"], 3);
      final loads = {
        for (final l in brief["loads"] as List) (l as Map)["load_type"]: l
      };
      expect(loads["ac"]!["quantity"], 2);
      expect(loads["ac"]!["unit_power_w"], closeTo(1119, 0.01)); // 1.5 hp
      expect(loads["heater"]!["unit_power_w"], closeTo(2000, 0.01));
      // Trailing "ثلاثي الفاز" is the supply, not the heater's phases.
      expect(loads["heater"]!["phases"], 1);
    });

    test("Arabic-Indic digits and 3-phase motor", () {
      final r = parseBriefText("ورشة ١٠×٥ موتور ثلاثي ٥.٥ كيلو واط عدد ٣ كمبيوتر");
      final brief = r.details["brief"] as Map;
      expect(brief["length_m"], closeTo(10, 0.001));
      final loads = {
        for (final l in brief["loads"] as List) (l as Map)["load_type"]: l
      };
      expect(loads["motor"]!["phases"], 3);
      expect(loads["motor"]!["unit_power_w"], closeTo(5500, 0.01));
      expect(loads["computer"]!["quantity"], 3);
    });

    test("empty text throws", () {
      expect(() => parseBriefText("  "), throwsA(isA<CalcValidationException>()));
    });
  });

  group("Design pipeline (vector AZ)", () {
    late CalcResult package;
    setUpAll(() {
      package = designPackage(text: sampleText);
    });

    test("AZ) sample office design package values", () {
      final v = package.values;
      expect(package.ok, isTrue);
      expect(v["luminaire_count"], closeTo(8, 0.001));
      expect(v["detector_count"], closeTo(2, 0.001));
      expect(v["e_avg_lux"], closeTo(663.066, 0.7));
      expect(v["u0"], closeTo(0.819, 0.01));
      expect(v["circuit_count"], closeTo(5, 0.001));
      expect(v["circuits_failed"], closeTo(0, 0.001));
      expect(v["demand_kw"], closeTo(4.9022, 0.005));
      expect(v["demand_kva"], closeTo(5.3395, 0.006));
      expect(v["demand_current_a"], closeTo(8.6603, 0.01));
      expect(v["incoming_in_a"], closeTo(16, 0.001));
      expect(v["feeder_size_mm2"], closeTo(4, 0.001));
      expect(v["total_routed_length_m"], closeTo(50.7, 0.06));
      expect(v["plan_error_count"], closeTo(0, 0.001));
      expect(v["boq_grand_total_egp"], closeTo(48680.89, 50));
      expect(v["result_count"], closeTo(16, 0.001));
    });

    test("every headline number traces to a result entry", () {
      final results = package.details["results"] as List;
      Map byId(String id) => results.firstWhere((e) => e["result_id"] == id);
      expect(package.values["demand_kw"],
          closeTo((byId("R5_load_schedule")["values"] as Map)["demand_kw"], 1e-9));
      expect(package.values["incoming_in_a"],
          closeTo((byId("R8_panel_design")["values"] as Map)["incoming_in_a"], 1e-9));
      expect(package.values["feeder_size_mm2"],
          closeTo((byId("R10_feeder_cable")["values"] as Map)["size_mm2"], 1e-9));
      expect(package.values["boq_grand_total_egp"],
          closeTo((byId("R12_boq_pricing")["values"] as Map)["grand_total_egp"], 1e-9));
      expect(package.details["summary_en"], contains("(R8)"));
      expect(package.details["summary_ar"], contains("(R12)"));
      // Elsewedy default used and disclosed in cable inputs.
      final cables = results.where((e) => e["calculator"] == "cable_sizing");
      expect(cables, isNotEmpty);
      for (final c in cables) {
        expect((c["inputs"] as Map)["Reference"], "elsewedy_eg");
      }
      expect(package.clauseRefs, isNotEmpty);
    });

    test("plan carries rooms, panel, circuits and devices", () {
      final plan = package.details["plan"] as Map;
      expect((plan["rooms"] as List).length, 1);
      expect((plan["panels"] as List).length, 1);
      expect((plan["circuits"] as List).length, 5);
      final kinds = {
        for (final d in plan["devices"] as List) (d as Map)["kind"]
      };
      expect(kinds, containsAll(["luminaire", "socket", "switch", "detector"]));
    });

    test("incomplete brief asks instead of inventing", () {
      final r = designPackage(brief: {"space_type": "office"});
      expect(r.ok, isFalse);
      expect(r.details["missing_fields"], ["dimensions", "loads"]);
      expect(r.details["results"], isEmpty);
    });

    test("structured brief with transformer fault level", () {
      final r = designPackage(brief: {
        "space_type": "warehouse",
        "length_m": 12,
        "width_m": 8,
        "ceiling_height_m": 4,
        "supply_phases": 3,
        "transformer_kva": 100,
        "transformer_uk_pct": 4,
        "loads": [
          {
            "name": "Motor",
            "quantity": 1,
            "unit_power_w": 5500,
            "pf": 0.85,
            "phases": 3,
            "demand_factor": 0.8,
          }
        ],
        "socket_count": 4,
      });
      expect(r.ok, isTrue);
      expect(r.values["luminaire_count"], closeTo(12, 0.001));
      // Ik = c*S/(sqrt(3)*V*uk), c = 1.05
      expect(r.values["ik_ka"], closeTo(3.7889, 0.004));
    });

    test("aggregated small loads count fully in the schedule", () {
      final r = designPackage(brief: {
        "space_type": "office",
        "length_m": 5,
        "width_m": 4,
        "loads": [
          {
            "name": "Computer",
            "quantity": 3,
            "unit_power_w": 300,
            "pf": 0.9,
            "demand_factor": 0.8,
            "phases": 1,
          }
        ],
        "socket_count": 2,
      });
      expect(r.ok, isTrue);
      final schedule = (r.details["results"] as List)
          .firstWhere((e) => e["calculator"] == "load_schedule");
      // Lighting 6x36 + sockets 2x200x0.5 + computers 3x300x0.8 = 1136 W
      expect((schedule["values"] as Map)["demand_kw"], closeTo(1.136, 0.002));
    });

    test("deterministic: same brief, same package", () {
      final again = designPackage(text: sampleText);
      expect(again.values["boq_grand_total_egp"],
          package.values["boq_grand_total_egp"]);
      expect(again.details["summary_en"], package.details["summary_en"]);
    });

    test("bad briefs throw", () {
      expect(
          () => designPackage(brief: {
                "space_type": "castle",
                "length_m": 5,
                "width_m": 4,
                "loads": [
                  {"name": "X", "unit_power_w": 100}
                ],
              }),
          throwsA(isA<CalcValidationException>()));
      expect(() => designPackage(), throwsA(isA<CalcValidationException>()));
    });
  });

  group("Codes Q&A", () {
    late CodesDataset dataset;
    setUpAll(() async {
      dataset = await loadCodesDataset();
    });

    test("RCD answer cites IEC 60364-4-41", () {
      final r = codesQa(question: "What RCD protection is required?", dataset: dataset);
      expect(r.ok, isTrue);
      expect(r.values["answer_count"], greaterThanOrEqualTo(1));
      expect(r.details["answer_en"], contains("IEC 60364-4-41"));
      expect(r.clauseRefs, isNotEmpty);
      for (final a in r.details["answers"] as List) {
        expect((a as Map)["citation"], isNotEmpty);
        expect(a["summary_en"], isNotEmpty);
      }
    });

    test("Arabic question answers in Arabic", () {
      final r = codesQa(
          question: "إيه المطلوب لحماية الكابلات من الحمل الزائد؟", dataset: dataset);
      expect(r.ok, isTrue);
      expect(r.details["language"], "ar");
      expect(r.details["answers"], isNotEmpty);
    });

    test("no match never invents code text", () {
      final r = codesQa(question: "zzqqxx", dataset: dataset);
      expect(r.ok, isFalse);
      expect(r.values["answer_count"], closeTo(0, 0.001));
      expect(r.details["answer_en"], contains("No Codes Library entry matches"));
    });
  });

  group("Project Q&A", () {
    late List<AiProjectCalc> calcs;
    setUpAll(() {
      calcs = aiCalcsFromPackage(designPackage(text: sampleText));
    });

    test("incomer (Arabic)", () {
      final r = aiProjectQa(question: "القاطع الرئيسي كام؟", calcs: calcs);
      expect(r.ok, isTrue);
      expect(r.details["intent"], "incomer");
      expect(r.details["answer_en"], contains("16"));
      expect((r.details["sources"] as List).first["title"], "R8_panel_design");
    });

    test("failed circuits", () {
      final r = aiProjectQa(question: "which circuits failed?", calcs: calcs);
      expect(r.ok, isTrue);
      expect(r.details["answer_en"], contains("No circuits failed"));
    });

    test("cable size for a named circuit", () {
      final r = aiProjectQa(
          question: "cable size for Air conditioner 1", calcs: calcs);
      expect(r.ok, isTrue);
      expect(r.details["answer_en"], contains("Air conditioner 1: 1.5"));
    });

    test("BOQ total (Arabic)", () {
      final r = aiProjectQa(question: "إجمالي المقايسة كام؟", calcs: calcs);
      expect(r.ok, isTrue);
      expect(r.details["answer_en"], contains("48,680.89"));
    });

    test("unknown question lists available calculators", () {
      final r = aiProjectQa(question: "what is the weather?", calcs: calcs);
      expect(r.ok, isFalse);
      expect(r.details["answer_en"], contains("panel_design"));
    });

    test("empty project throws", () {
      expect(() => aiProjectQa(question: "incomer?", calcs: const []),
          throwsA(isA<CalcValidationException>()));
    });
  });

  group("Number guard (vector BA)", () {
    test("BA) invented number stripped", () {
      final r = guardNumbers(
        text: "The incomer is 16 A. The demand is 9.9 kW. Demand is 4.90 kW.",
        toolOutputs: [
          {
            "values": {"incoming_in_a": 16, "demand_kw": 4.9}
          }
        ],
      );
      expect(r.ok, isFalse);
      expect(r.values["checked_numbers"], closeTo(3, 0.001));
      expect(r.values["disallowed_count"], closeTo(1, 0.001));
      expect(r.values["stripped_sentences"], closeTo(1, 0.001));
      expect(r.details["cleaned_text"],
          "The incomer is 16 A. Demand is 4.90 kW.");
    });

    test("clean text passes, rounding tolerance applies", () {
      final g = guardLlmAnswer("Average is 663 lx.", [
        {
          "values": {"e_avg_lux": 663.066}
        }
      ]);
      expect(g.ok, isTrue);
      final g2 = guardLlmAnswer("Average is 664 lx.", [
        {
          "values": {"e_avg_lux": 663.066}
        }
      ]);
      expect(g2.ok, isFalse);
    });

    test("guard over a design package tool output", () {
      final package = designPackage(text: sampleText);
      final g = guardLlmAnswer(
        "The incomer is 63 A. The feeder is 4 mm2. Total is 999999 EGP.",
        [package.toJson()],
      );
      expect(g.ok, isFalse);
      expect(g.disallowedNumbers, contains(999999.0));
      expect(g.cleanedText, isNot(contains("999999")));
    });
  });

  group("aiAnswer routing", () {
    late CodesDataset dataset;
    setUpAll(() async {
      dataset = await loadCodesDataset();
    });

    test("design routing", () {
      final r = aiAnswer(question: sampleText, dataset: dataset);
      expect(r.details["intent"], "design");
      expect(r.ok, isTrue);
      expect(r.details["tool_calculator"], "ai_design_package");
    });

    test("codes routing", () {
      final r = aiAnswer(
          question: "What does the code say about voltage drop?",
          dataset: dataset);
      expect(r.details["intent"], "codes");
      expect(r.details["tool_calculator"], "ai_codes_qa");
    });

    test("project routing", () {
      final calcs = aiCalcsFromPackage(designPackage(text: sampleText));
      final r = aiAnswer(
          question: "القاطع الرئيسي كام؟", projectCalcs: calcs, dataset: dataset);
      expect(r.details["intent"], startsWith("project:"));
      expect(r.details["tool_calculator"], "ai_project_qa");
    });

    test("incomplete design asks questions", () {
      final r = aiAnswer(question: "صمم مكتب", dataset: dataset);
      expect(r.details["intent"], "design");
      expect(r.ok, isFalse);
      expect(r.details["answer_en"], contains("dimensions"));
    });
  });

  test("engine version is 1.13.1", () {
    expect(engineVersion, "1.13.1");
  });
}
