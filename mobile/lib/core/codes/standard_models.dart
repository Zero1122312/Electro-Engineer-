/// Codes Library data models (Phase 2).
///
/// Mirror of knowledge_core/models.py. The library stores metadata and
/// originally-written topic summaries only — never reproduced code text.
library;

class Standard {
  final String id;
  final String code;
  final String nameEn;
  final String nameAr;
  final String country; // EG | SA | INT
  final String publisherEn;
  final String publisherAr;
  final String edition;
  final String status;
  final String verificationStatus;
  final List<String> topics;
  final List<String> keywordsEn;
  final List<String> keywordsAr;
  final String noteEn;
  final String noteAr;

  const Standard({
    required this.id,
    required this.code,
    required this.nameEn,
    required this.nameAr,
    required this.country,
    required this.publisherEn,
    required this.publisherAr,
    required this.edition,
    required this.status,
    required this.verificationStatus,
    required this.topics,
    required this.keywordsEn,
    required this.keywordsAr,
    required this.noteEn,
    required this.noteAr,
  });

  factory Standard.fromJson(Map<String, dynamic> j) => Standard(
        id: j["id"] as String,
        code: j["code"] as String,
        nameEn: j["name_en"] as String,
        nameAr: j["name_ar"] as String,
        country: j["country"] as String,
        publisherEn: j["publisher_en"] as String,
        publisherAr: j["publisher_ar"] as String,
        edition: j["edition"] as String,
        status: j["status"] as String? ?? "current",
        verificationStatus:
            j["verification_status"] as String? ?? "needs_licensed_verification",
        topics: List<String>.from(j["topics"] as List? ?? []),
        keywordsEn: List<String>.from(j["keywords_en"] as List? ?? []),
        keywordsAr: List<String>.from(j["keywords_ar"] as List? ?? []),
        noteEn: j["note_en"] as String? ?? "",
        noteAr: j["note_ar"] as String? ?? "",
      );

  String name(String locale) => locale == "ar" ? nameAr : nameEn;
  String publisher(String locale) =>
      locale == "ar" ? publisherAr : publisherEn;
  String note(String locale) => locale == "ar" ? noteAr : noteEn;
}

class Clause {
  final String id;
  final String standardId;
  final String refLabel;
  final String section;
  final String titleEn;
  final String titleAr;
  final String topic;
  final String summaryEn;
  final String summaryAr;
  final String applicabilityEn;
  final String applicabilityAr;
  final String requirementKind;
  final String verificationStatus;
  final List<String> keywordsEn;
  final List<String> keywordsAr;
  final List<String> calculatorIds;

  const Clause({
    required this.id,
    required this.standardId,
    required this.refLabel,
    required this.section,
    required this.titleEn,
    required this.titleAr,
    required this.topic,
    required this.summaryEn,
    required this.summaryAr,
    required this.applicabilityEn,
    required this.applicabilityAr,
    required this.requirementKind,
    required this.verificationStatus,
    required this.keywordsEn,
    required this.keywordsAr,
    required this.calculatorIds,
  });

  factory Clause.fromJson(Map<String, dynamic> j) => Clause(
        id: j["id"] as String,
        standardId: j["standard_id"] as String,
        refLabel: j["ref_label"] as String,
        section: j["section"] as String,
        titleEn: j["title_en"] as String,
        titleAr: j["title_ar"] as String,
        topic: j["topic"] as String,
        summaryEn: j["summary_en"] as String,
        summaryAr: j["summary_ar"] as String,
        applicabilityEn: j["applicability_en"] as String? ?? "",
        applicabilityAr: j["applicability_ar"] as String? ?? "",
        requirementKind: j["requirement_kind"] as String? ?? "referenced_standard",
        verificationStatus:
            j["verification_status"] as String? ?? "needs_licensed_verification",
        keywordsEn: List<String>.from(j["keywords_en"] as List? ?? []),
        keywordsAr: List<String>.from(j["keywords_ar"] as List? ?? []),
        calculatorIds: List<String>.from(j["calculator_ids"] as List? ?? []),
      );

  String title(String locale) => locale == "ar" ? titleAr : titleEn;
  String summary(String locale) => locale == "ar" ? summaryAr : summaryEn;
  String applicability(String locale) =>
      locale == "ar" ? applicabilityAr : applicabilityEn;
}

/// Lightweight reference from a calculation result to a clause.
class ClauseRef {
  final String clauseId;
  final String standardId;
  final String refLabel;
  final String topic;

  const ClauseRef({
    required this.clauseId,
    required this.standardId,
    required this.refLabel,
    required this.topic,
  });

  Map<String, dynamic> toJson() => {
        "clause_id": clauseId,
        "standard_id": standardId,
        "ref_label": refLabel,
        "topic": topic,
      };

  factory ClauseRef.fromJson(Map<String, dynamic> j) => ClauseRef(
        clauseId: j["clause_id"] as String? ?? "",
        standardId: j["standard_id"] as String? ?? "",
        refLabel: j["ref_label"] as String? ?? "",
        topic: j["topic"] as String? ?? "",
      );
}

class CodesDataset {
  final List<Standard> standards;
  final List<Clause> clauses;
  final String version;

  const CodesDataset({
    required this.standards,
    required this.clauses,
    required this.version,
  });

  factory CodesDataset.fromJson(Map<String, dynamic> j) => CodesDataset(
        standards: (j["standards"] as List? ?? [])
            .map((e) => Standard.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        clauses: (j["clauses"] as List? ?? [])
            .map((e) => Clause.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        version: j["dataset_version"] as String? ?? "",
      );

  Standard? standardById(String id) {
    for (final s in standards) {
      if (s.id == id) return s;
    }
    return null;
  }

  Clause? clauseById(String id) {
    for (final c in clauses) {
      if (c.id == id) return c;
    }
    return null;
  }

  List<Clause> clausesForStandard(String standardId) =>
      clauses.where((c) => c.standardId == standardId).toList();

  List<String> get topics {
    final set = <String>{};
    for (final c in clauses) {
      set.add(c.topic);
    }
    return set.toList()..sort();
  }
}
