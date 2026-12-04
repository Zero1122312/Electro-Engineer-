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

/// Phase 11 — Project Manager items (mirror the engine JSON shapes).
class PmTask {
  final String id;
  final String titleEn;
  final String titleAr;

  /// todo | in_progress | done | blocked
  final String status;
  final String dueDate; // YYYY-MM-DD or ""
  final double weight;
  final List<String> linkedResultIds;

  const PmTask({
    required this.id,
    this.titleEn = "",
    this.titleAr = "",
    this.status = "todo",
    this.dueDate = "",
    this.weight = 1.0,
    this.linkedResultIds = const [],
  });

  PmTask copyWith({String? titleEn, String? titleAr, String? status,
      String? dueDate, double? weight, List<String>? linkedResultIds}) =>
      PmTask(
        id: id,
        titleEn: titleEn ?? this.titleEn,
        titleAr: titleAr ?? this.titleAr,
        status: status ?? this.status,
        dueDate: dueDate ?? this.dueDate,
        weight: weight ?? this.weight,
        linkedResultIds: linkedResultIds ?? this.linkedResultIds,
      );

  Map<String, dynamic> toJson() => {
        "id": id,
        "title_en": titleEn,
        "title_ar": titleAr,
        "status": status,
        "due_date": dueDate,
        "weight": weight,
        "linked_result_ids": linkedResultIds,
      };

  factory PmTask.fromJson(Map<String, dynamic> j) => PmTask(
        id: j["id"] as String? ?? "",
        titleEn: j["title_en"] as String? ?? j["title"] as String? ?? "",
        titleAr: j["title_ar"] as String? ?? j["title"] as String? ?? "",
        status: j["status"] as String? ?? "todo",
        dueDate: j["due_date"] as String? ?? "",
        weight: (j["weight"] as num?)?.toDouble() ?? 1.0,
        linkedResultIds: (j["linked_result_ids"] as List? ?? [])
            .map((e) => "$e")
            .toList(),
      );
}

class PmMilestone {
  final String id;
  final String nameEn;
  final String nameAr;
  final String date; // YYYY-MM-DD
  final double percentComplete;

  const PmMilestone({
    required this.id,
    this.nameEn = "",
    this.nameAr = "",
    required this.date,
    this.percentComplete = 0,
  });

  PmMilestone copyWith({String? nameEn, String? nameAr, String? date,
      double? percentComplete}) =>
      PmMilestone(
        id: id,
        nameEn: nameEn ?? this.nameEn,
        nameAr: nameAr ?? this.nameAr,
        date: date ?? this.date,
        percentComplete: percentComplete ?? this.percentComplete,
      );

  Map<String, dynamic> toJson() => {
        "id": id,
        "name_en": nameEn,
        "name_ar": nameAr,
        "date": date,
        "percent_complete": percentComplete,
      };

  factory PmMilestone.fromJson(Map<String, dynamic> j) => PmMilestone(
        id: j["id"] as String? ?? "",
        nameEn: j["name_en"] as String? ?? j["name"] as String? ?? "",
        nameAr: j["name_ar"] as String? ?? j["name"] as String? ?? "",
        date: j["date"] as String? ?? "",
        percentComplete: (j["percent_complete"] as num?)?.toDouble() ?? 0,
      );
}

class PmSiteProgress {
  final String id;
  final String date; // YYYY-MM-DD
  final double? lightingPct;
  final double? powerPct;
  final double? firePct;
  final double? earthingPct;
  final String notes;

  const PmSiteProgress({
    required this.id,
    required this.date,
    this.lightingPct,
    this.powerPct,
    this.firePct,
    this.earthingPct,
    this.notes = "",
  });

  Map<String, dynamic> toJson() => {
        "id": id,
        "date": date,
        "lighting_pct": lightingPct,
        "power_pct": powerPct,
        "fire_pct": firePct,
        "earthing_pct": earthingPct,
        "notes": notes,
      };

  factory PmSiteProgress.fromJson(Map<String, dynamic> j) => PmSiteProgress(
        id: j["id"] as String? ?? "",
        date: j["date"] as String? ?? "",
        lightingPct: (j["lighting_pct"] as num?)?.toDouble(),
        powerPct: (j["power_pct"] as num?)?.toDouble(),
        firePct: (j["fire_pct"] as num?)?.toDouble(),
        earthingPct: (j["earthing_pct"] as num?)?.toDouble(),
        notes: j["notes"] as String? ?? "",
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

  /// Phase 11 Project Manager data.
  final List<PmTask> tasks;
  final List<PmMilestone> milestones;
  final List<PmSiteProgress> siteProgress;

  /// TABLE_VERIFICATION rows pending Mohamed's sign-off for this
  /// project (explicit list; the UI suggests rows from saved results).
  final List<int> pendingSignoffs;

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
    this.tasks = const [],
    this.milestones = const [],
    this.siteProgress = const [],
    this.pendingSignoffs = const [],
  });

  Project copyWith({
    String? name,
    String? client,
    String? site,
    String? jurisdiction,
    String? standardEditionId,
    DateTime? updatedAt,
    List<ProjectCalculation>? calculations,
    List<PmTask>? tasks,
    List<PmMilestone>? milestones,
    List<PmSiteProgress>? siteProgress,
    List<int>? pendingSignoffs,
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
        tasks: tasks ?? this.tasks,
        milestones: milestones ?? this.milestones,
        siteProgress: siteProgress ?? this.siteProgress,
        pendingSignoffs: pendingSignoffs ?? this.pendingSignoffs,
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
        "tasks": tasks.map((t) => t.toJson()).toList(),
        "milestones": milestones.map((m) => m.toJson()).toList(),
        "siteProgress": siteProgress.map((e) => e.toJson()).toList(),
        "pendingSignoffs": pendingSignoffs,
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
        tasks: (j["tasks"] as List? ?? [])
            .map((e) => PmTask.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        milestones: (j["milestones"] as List? ?? [])
            .map((e) =>
                PmMilestone.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        siteProgress: (j["siteProgress"] as List? ?? [])
            .map((e) =>
                PmSiteProgress.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        pendingSignoffs: (j["pendingSignoffs"] as List? ?? [])
            .map((e) => (e as num).toInt())
            .toList(),
      );
}
