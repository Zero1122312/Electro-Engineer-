/// Saved-projects model (Phase 2).
///
/// A project pins a jurisdiction and a standards edition (by standard id,
/// e.g. "eg-code") and collects calculation results. Mirrors the backend
/// Project schema (backend/app/schemas.py) so local projects can sync
/// later without reshaping.
library;

import "../calc/calc_result.dart";

class ProjectCalculation {
  final String id;
  final String title;
  final DateTime createdAt;
  final CalcResult result;

  const ProjectCalculation({
    required this.id,
    required this.title,
    required this.createdAt,
    required this.result,
  });

  Map<String, dynamic> toJson() => {
        "id": id,
        "title": title,
        "createdAt": createdAt.toIso8601String(),
        "result": result.toJson(),
      };

  factory ProjectCalculation.fromJson(Map<String, dynamic> j) =>
      ProjectCalculation(
        id: j["id"] as String? ?? "",
        title: j["title"] as String? ?? "",
        createdAt:
            DateTime.tryParse(j["createdAt"] as String? ?? "") ?? DateTime.now(),
        result: CalcResult.fromJson(
            Map<String, dynamic>.from(j["result"] as Map? ?? {})),
      );
}

class Project {
  final String id;
  final String name;
  final String client;
  final String site;

  /// EG | SA | INT
  final String jurisdiction;

  /// Standard id pinning the governing edition (e.g. "eg-code").
  final String standardEditionId;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<ProjectCalculation> calculations;

  const Project({
    required this.id,
    required this.name,
    this.client = "",
    this.site = "",
    this.jurisdiction = "EG",
    this.standardEditionId = "",
    required this.createdAt,
    required this.updatedAt,
    this.calculations = const [],
  });

  Project copyWith({
    String? name,
    String? client,
    String? site,
    String? jurisdiction,
    String? standardEditionId,
    DateTime? updatedAt,
    List<ProjectCalculation>? calculations,
  }) =>
      Project(
        id: id,
        name: name ?? this.name,
        client: client ?? this.client,
        site: site ?? this.site,
        jurisdiction: jurisdiction ?? this.jurisdiction,
        standardEditionId: standardEditionId ?? this.standardEditionId,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        calculations: calculations ?? this.calculations,
      );

  Map<String, dynamic> toJson() => {
        "id": id,
        "name": name,
        "client": client,
        "site": site,
        "jurisdiction": jurisdiction,
        "standardEditionId": standardEditionId,
        "createdAt": createdAt.toIso8601String(),
        "updatedAt": updatedAt.toIso8601String(),
        "calculations": calculations.map((c) => c.toJson()).toList(),
      };

  factory Project.fromJson(Map<String, dynamic> j) => Project(
        id: j["id"] as String? ?? "",
        name: j["name"] as String? ?? "",
        client: j["client"] as String? ?? "",
        site: j["site"] as String? ?? "",
        jurisdiction: j["jurisdiction"] as String? ?? "EG",
        standardEditionId: j["standardEditionId"] as String? ?? "",
        createdAt:
            DateTime.tryParse(j["createdAt"] as String? ?? "") ?? DateTime.now(),
        updatedAt:
            DateTime.tryParse(j["updatedAt"] as String? ?? "") ?? DateTime.now(),
        calculations: (j["calculations"] as List? ?? [])
            .map((e) => ProjectCalculation.fromJson(
                Map<String, dynamic>.from(e as Map)))
            .toList(),
      );
}
