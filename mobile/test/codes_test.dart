import "package:electro_engineer/core/calc/cable_sizing.dart";
import "package:electro_engineer/core/calc/clause_links.dart";
import "package:electro_engineer/core/calc/lighting.dart";
import "package:electro_engineer/core/calc/voltage_drop.dart";
import "package:electro_engineer/core/codes/codes_repository.dart";
import "package:electro_engineer/core/codes/codes_search.dart";
import "package:electro_engineer/core/codes/standard_models.dart";
import "package:flutter_test/flutter_test.dart";

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group("Codes dataset (bundled asset)", () {
    late CodesDataset dataset;

    setUpAll(() async {
      dataset = await loadCodesDataset();
    });

    test("loads standards and clauses", () {
      expect(dataset.standards.length, greaterThanOrEqualTo(9));
      expect(dataset.clauses.length, greaterThanOrEqualTo(19));
      expect(dataset.version, "phase13-seed-1");
      for (final clause in dataset.clauses) {
        expect(dataset.standardById(clause.standardId), isNotNull,
            reason: clause.id);
      }
    });

    test("Arabic normalisation folds variants", () {
      expect(normalizeText("سَعَةُ التَّحَمُّل"), normalizeText("سعه التحمل"));
      expect(normalizeText("الألف"), normalizeText("الالف"));
    });

    test("search EN ampacity finds 523", () {
      final hits = searchCodes(dataset, "ampacity");
      expect(
        hits.where((h) => h.kind == "clause").map((h) => h.id),
        contains("iec60364-5-52:523"),
      );
    });

    test("search AR voltage drop ranks 525 first (Python parity)", () {
      final hits = searchCodes(dataset, "هبوط الجهد");
      expect(hits.first.id, "iec60364-5-52:525");
    });

    test("search Egyptian code", () {
      final hits = searchCodes(dataset, "الكود المصري");
      expect(hits.first.id, "eg-code");
    });

    test("filters: country + topic", () {
      final hits = searchCodes(dataset, "",
          filters: const SearchFilters(country: "SA", topic: "cables"));
      expect(hits, isNotEmpty);
      expect(hits.every((h) => h.standard?.country == "SA"), isTrue);
      expect(hits.map((h) => h.id), contains("sbc401:cables"));
    });

    test("filters: calculator", () {
      final hits = searchCodes(dataset, "",
          filters: const SearchFilters(calculatorId: "lumen_method"));
      final ids = hits.map((h) => h.id).toSet();
      expect(ids, contains("en12464-1:illuminance"));
      expect(ids, isNot(contains("iec60364-5-52:523")));
    });

    test("clause links resolve to real clauses", () {
      for (final entry in clauseLinksByCalculator.entries) {
        for (final ref in entry.value) {
          expect(dataset.clauseById(ref.clauseId), isNotNull,
              reason: "${entry.key} -> ${ref.clauseId}");
        }
      }
    });
  });

  group("Calculator clause refs", () {
    test("cable sizing carries 523/433/434", () {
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
      );
      final ids = r.clauseRefs.map((c) => c.clauseId).toSet();
      expect(ids,
          containsAll(["iec60364-5-52:523", "iec60364-4-43:433", "iec60364-4-43:434"]));
    });

    test("voltage drop carries 525", () {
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
      expect(r.clauseRefs.map((c) => c.clauseId),
          contains("iec60364-5-52:525"));
    });

    test("lighting carries EN 12464-1 illuminance", () {
      final r = calculateLighting(
        lengthM: 6,
        widthM: 4,
        ceilingM: 3.2,
        workplaneM: 0.8,
        targetLux: 300,
        lumens: 4000,
        watts: 40,
        maintenanceFactor: 0.8,
        reflectanceSet: "70/50/20",
        shrMax: 1.5,
      );
      expect(r.clauseRefs.map((c) => c.clauseId),
          contains("en12464-1:illuminance"));
    });

    test("clause refs survive JSON round-trip", () {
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
      final restored = r.toJson();
      expect((restored["clauseRefs"] as List).length, r.clauseRefs.length);
    });
  });
}
