/// Project Manager mirror (Phase 11) — Dart counterpart of
/// calculation_engine/project_manager.py. Progress, schedule-health,
/// open-issues, register and dashboard formulas are identical so the
/// shared reference vectors (BB-BE) reproduce in both engines.
///
/// Inputs are the same JSON shapes the Python engine accepts (project
/// dicts with tasks / milestones / site_progress / calculations), which
/// keeps the parity tests a direct transcription of the vectors.
library;

import "calc_result.dart";
import "clause_links.dart";

const List<String> pmTaskStatuses = ["todo", "in_progress", "done", "blocked"];
const List<String> pmSiteSystems = ["lighting", "power", "fire", "earthing"];
const Map<String, double> _statusPct = {
  "done": 100.0,
  "in_progress": 50.0,
  "todo": 0.0,
  "blocked": 0.0,
};
const Map<String, int> pmHealthCodes = {
  "on_track": 0,
  "at_risk": 1,
  "overdue": 2,
  "no_schedule": 3,
};
const int pmAtRiskWindowDays = 14;
const double pmAtRiskMinPct = 80.0;

double _round2(double x) => (x * 100 + 1e-7).round() / 100;

double _num(Object? v, [double fallback = 0.0]) =>
    v is num ? v.toDouble() : (double.tryParse("$v") ?? fallback);

DateTime _parseDate(String field, Object? value) {
  final text = "${value ?? ""}".trim();
  final parsed = DateTime.tryParse(text.length >= 10 ? text.substring(0, 10) : text);
  if (parsed == null) {
    throw CalcValidationException(
        field, "val_pm_date", "must be an ISO date (YYYY-MM-DD), got $value");
  }
  return DateTime.utc(parsed.year, parsed.month, parsed.day);
}

String _iso(DateTime d) =>
    "${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}";

List<Map<String, dynamic>> _maps(Object? raw, String field) {
  if (raw == null) return [];
  if (raw is! List) {
    throw CalcValidationException(field, "val_pm_list", "must be a list");
  }
  return [
    for (final e in raw)
      if (e is Map)
        Map<String, dynamic>.from(e)
      else
        throw CalcValidationException(field, "val_pm_list", "entries must be dicts"),
  ];
}

List<Map<String, dynamic>> _normCalculations(Object? raw) {
  final entries = _maps(raw, "calculations");
  final out = <Map<String, dynamic>>[];
  for (var i = 0; i < entries.length; i++) {
    final entry = entries[i];
    final result = entry["result"] is Map
        ? Map<String, dynamic>.from(entry["result"] as Map)
        : entry;
    if (result["calculator"] == null) {
      throw CalcValidationException("calculations[$i]", "val_pm_calc",
          "must carry a calculator name");
    }
    out.add({
      "id": "${entry["id"] ?? result["id"] ?? "calc-${i + 1}"}",
      "calculator": "${result["calculator"]}",
      "title": "${entry["title"] ?? result["title"] ?? result["calculator"]}",
      "created_at": "${entry["created_at"] ?? result["created_at"] ?? ""}",
      "values": result["values"] is Map
          ? Map<String, dynamic>.from(result["values"] as Map)
          : <String, dynamic>{},
      "ok": result["ok"] != false,
      "_idx": i,
    });
  }
  return out;
}

List<Map<String, dynamic>> _chronological(List<Map<String, dynamic>> calcs) {
  final sorted = [...calcs];
  sorted.sort((a, b) {
    final byDate = "${a["created_at"]}".compareTo("${b["created_at"]}");
    return byDate != 0 ? byDate : (a["_idx"] as int).compareTo(b["_idx"] as int);
  });
  return sorted;
}

double? _latestValue(List<Map<String, dynamic>> calcs,
    List<String> calculators, List<String> keys) {
  double? found;
  for (final c in _chronological(calcs)) {
    if (!calculators.contains(c["calculator"])) continue;
    final values = c["values"] as Map<String, dynamic>;
    for (final k in keys) {
      if (values[k] != null) {
        found = _num(values[k]);
        break;
      }
    }
  }
  return found;
}

List<Map<String, dynamic>> pmValidateTasks(Object? raw) {
  final tasks = _maps(raw, "tasks");
  final out = <Map<String, dynamic>>[];
  for (var i = 0; i < tasks.length; i++) {
    final t = tasks[i];
    final status = "${t["status"] ?? "todo"}";
    if (!pmTaskStatuses.contains(status)) {
      throw CalcValidationException(
          "tasks[$i].status", "val_pm_status", "unknown status $status");
    }
    final weight = _num(t["weight"], 1.0);
    if (weight <= 0) {
      throw CalcValidationException(
          "tasks[$i].weight", "val_pm_weight", "must be positive");
    }
    final due = t["due_date"];
    out.add({
      "id": "${t["id"] ?? "task-${i + 1}"}",
      "title_en": "${t["title_en"] ?? t["title"] ?? ""}",
      "title_ar": "${t["title_ar"] ?? t["title"] ?? ""}",
      "status": status,
      "due_date": (due == null || "$due".isEmpty)
          ? ""
          : _iso(_parseDate("tasks[$i].due_date", due)),
      "weight": weight,
      "linked_result_ids": [
        for (final x in (t["linked_result_ids"] as List? ?? [])) "$x"
      ],
    });
  }
  return out;
}

List<Map<String, dynamic>> pmValidateMilestones(Object? raw) {
  final items = _maps(raw, "milestones");
  final out = <Map<String, dynamic>>[];
  for (var i = 0; i < items.length; i++) {
    final m = items[i];
    final pct = _num(m["percent_complete"]);
    if (pct < 0 || pct > 100) {
      throw CalcValidationException("milestones[$i].percent_complete",
          "val_pm_pct", "must be within 0..100");
    }
    out.add({
      "id": "${m["id"] ?? "milestone-${i + 1}"}",
      "name_en": "${m["name_en"] ?? m["name"] ?? ""}",
      "name_ar": "${m["name_ar"] ?? m["name"] ?? ""}",
      "date": _iso(_parseDate("milestones[$i].date", m["date"])),
      "percent_complete": pct,
    });
  }
  return out;
}

List<Map<String, dynamic>> pmValidateSiteProgress(Object? raw) {
  final items = _maps(raw, "site_progress");
  final out = <Map<String, dynamic>>[];
  for (var i = 0; i < items.length; i++) {
    final e = items[i];
    final entry = <String, dynamic>{
      "id": "${e["id"] ?? "site-${i + 1}"}",
      "date": _iso(_parseDate("site_progress[$i].date", e["date"])),
      "notes": "${e["notes"] ?? ""}",
    };
    for (final system in pmSiteSystems) {
      final key = "${system}_pct";
      if (e[key] != null) {
        final pct = _num(e[key]);
        if (pct < 0 || pct > 100) {
          throw CalcValidationException(
              "site_progress[$i].$key", "val_pm_pct", "must be within 0..100");
        }
        entry[key] = pct;
      } else {
        entry[key] = null;
      }
    }
    out.add(entry);
  }
  return out;
}

Map<String, dynamic> pmValidateProject(Map<String, dynamic> project) {
  final name = "${project["name"] ?? ""}".trim();
  if (name.isEmpty) {
    throw const CalcValidationException(
        "project.name", "val_pm_name", "must be a non-empty string");
  }
  return {
    "id": "${project["id"] ?? ""}",
    "name": name,
    "client": "${project["client"] ?? ""}",
    "site": "${project["site"] ?? ""}",
    "jurisdiction": "${project["jurisdiction"] ?? "EG"}",
    "tasks": pmValidateTasks(project["tasks"]),
    "milestones": pmValidateMilestones(project["milestones"]),
    "site_progress": pmValidateSiteProgress(project["site_progress"]),
    "calculations": _normCalculations(project["calculations"]),
    "pending_signoffs": [
      for (final s in (project["pending_signoffs"] as List? ?? []))
        _num(s).toInt()
    ],
  };
}

(String, int) _milestoneStatus(Map<String, dynamic> m, DateTime today) {
  final days = _parseDate("date", m["date"]).difference(today).inDays;
  final pct = _num(m["percent_complete"]);
  if (pct >= 100) return ("complete", days);
  if (days < 0) return ("overdue", days);
  if (days <= pmAtRiskWindowDays && pct < pmAtRiskMinPct) {
    return ("at_risk", days);
  }
  return ("on_track", days);
}

Map<String, dynamic> _statusCore(Map<String, dynamic> p, DateTime today) {
  final tasks = p["tasks"] as List<Map<String, dynamic>>;
  final milestones = p["milestones"] as List<Map<String, dynamic>>;
  final calcs = p["calculations"] as List<Map<String, dynamic>>;

  double? taskPct;
  if (tasks.isNotEmpty) {
    final totalW = tasks.fold<double>(0, (a, t) => a + _num(t["weight"]));
    taskPct = _round2(tasks.fold<double>(
            0, (a, t) => a + _statusPct[t["status"]]! * _num(t["weight"])) /
        totalW);
  }
  final systems = <String, double>{};
  final entries = [...(p["site_progress"] as List<Map<String, dynamic>>)]
    ..sort((a, b) => "${a["date"]}".compareTo("${b["date"]}"));
  for (final e in entries) {
    for (final system in pmSiteSystems) {
      if (e["${system}_pct"] != null) systems[system] = _num(e["${system}_pct"]);
    }
  }
  final sitePct = systems.isEmpty
      ? null
      : _round2(systems.values.fold<double>(0, (a, b) => a + b) / systems.length);
  final components = [if (taskPct != null) taskPct, if (sitePct != null) sitePct];
  final overall = components.isEmpty
      ? 0.0
      : _round2(components.fold<double>(0, (a, b) => a + b) / components.length);

  final tasksDone = tasks.where((t) => t["status"] == "done").length;
  final tasksBlocked = tasks.where((t) => t["status"] == "blocked").length;
  final overdueTasks = tasks
      .where((t) =>
          t["status"] != "done" &&
          "${t["due_date"]}".isNotEmpty &&
          _parseDate("due_date", t["due_date"]).isBefore(today))
      .toList();

  final msRows = <Map<String, dynamic>>[];
  for (final m in milestones) {
    final (status, days) = _milestoneStatus(m, today);
    msRows.add({...m, "status": status, "days_left": days});
  }
  final msOverdue = msRows.where((m) => m["status"] == "overdue").length;
  final msAtRisk = msRows.where((m) => m["status"] == "at_risk").length;
  final upcoming = msRows
      .where((m) => m["status"] != "complete" && (m["days_left"] as int) >= 0)
      .toList()
    ..sort((a, b) => (a["days_left"] as int).compareTo(b["days_left"] as int));
  final nextMs = upcoming.isEmpty ? null : upcoming.first;

  final String health;
  if (tasks.isEmpty && milestones.isEmpty) {
    health = "no_schedule";
  } else if (msOverdue > 0) {
    health = "overdue";
  } else if (msAtRisk > 0 || overdueTasks.isNotEmpty || tasksBlocked > 0) {
    health = "at_risk";
  } else {
    health = "on_track";
  }

  final failedCalcs = calcs.where((c) => c["ok"] != true).toList();
  final failedCircuits = calcs
      .where((c) => c["calculator"] == "panel_design")
      .fold<int>(0, (a, c) => a + _num((c["values"] as Map)["circuits_failed"]).toInt());
  final failedRecords = calcs
      .where((c) => c["calculator"] == "test_session")
      .fold<int>(0, (a, c) => a + _num((c["values"] as Map)["failed_records"]).toInt());
  final boqTotal = _latestValue(
      calcs,
      ["boq_pricing", "report_pack", "ai_design_package"],
      ["grand_total_egp", "boq_grand_total_egp"]);
  final demandKw =
      _latestValue(calcs, ["load_schedule", "ai_design_package"], ["demand_kw"]);
  final signoffs = p["pending_signoffs"] as List<int>;
  final openIssues =
      failedCalcs.length + overdueTasks.length + tasksBlocked + signoffs.length;

  final issues = <Map<String, dynamic>>[
    for (final c in failedCalcs)
      {"kind": "failed_calculation", "ref": c["title"], "calculator": c["calculator"]},
    for (final t in overdueTasks)
      {
        "kind": "overdue_task",
        "ref": "${t["title_en"]}".isEmpty ? t["id"] : t["title_en"],
        "due_date": t["due_date"],
      },
    for (final t in tasks.where((t) => t["status"] == "blocked"))
      {
        "kind": "blocked_task",
        "ref": "${t["title_en"]}".isEmpty ? t["id"] : t["title_en"],
      },
    for (final row in signoffs)
      {"kind": "pending_signoff", "ref": "row $row", "row": row},
  ];

  return {
    "task_pct": taskPct,
    "site_pct": sitePct,
    "overall": overall,
    "systems": systems,
    "tasks_done": tasksDone,
    "tasks_blocked": tasksBlocked,
    "overdue_tasks": overdueTasks,
    "ms_rows": msRows,
    "ms_overdue": msOverdue,
    "ms_at_risk": msAtRisk,
    "next_ms": nextMs,
    "health": health,
    "failed_calcs": failedCalcs,
    "failed_circuits": failedCircuits,
    "failed_records": failedRecords,
    "boq_total": boqTotal,
    "demand_kw": demandKw,
    "open_issues": openIssues,
    "issues": issues,
  };
}

CalcResult pmProjectStatus(
    {required Map<String, dynamic> project, required String today}) {
  final p = pmValidateProject(project);
  final todayD = _parseDate("today", today);
  final c = _statusCore(p, todayD);
  final tasks = p["tasks"] as List;
  final health = c["health"] as String;
  final nextMs = c["next_ms"] as Map<String, dynamic>?;

  final warnings = <String>[
    if (c["task_pct"] == null && c["site_pct"] == null) "warn_pm_no_progress",
    if (health == "overdue") "warn_pm_overdue",
    if (health == "at_risk") "warn_pm_at_risk",
    if ((c["failed_calcs"] as List).isNotEmpty) "warn_pm_failed_checks",
    if ((p["pending_signoffs"] as List).isNotEmpty) "warn_pm_signoffs",
    "warn_pm_guidance",
  ];

  return CalcResult(
    calculator: "pm_project_status",
    inputs: {
      "project_name": "${p["name"]}",
      "today": _iso(todayD),
      "task_count": "${tasks.length}",
      "milestone_count": "${(p["milestones"] as List).length}",
      "site_entry_count": "${(p["site_progress"] as List).length}",
      "calculation_count": "${(p["calculations"] as List).length}",
    },
    values: {
      "overall_progress_pct": c["overall"] as double,
      "task_progress_pct": (c["task_pct"] as double?) ?? -1.0,
      "site_progress_pct": (c["site_pct"] as double?) ?? -1.0,
      "tasks_total": tasks.length.toDouble(),
      "tasks_done": (c["tasks_done"] as int).toDouble(),
      "tasks_overdue": (c["overdue_tasks"] as List).length.toDouble(),
      "tasks_blocked": (c["tasks_blocked"] as int).toDouble(),
      "milestones_total": (p["milestones"] as List).length.toDouble(),
      "milestones_overdue": (c["ms_overdue"] as int).toDouble(),
      "milestones_at_risk": (c["ms_at_risk"] as int).toDouble(),
      "failed_calculations": (c["failed_calcs"] as List).length.toDouble(),
      "failed_circuits": (c["failed_circuits"] as int).toDouble(),
      "failed_test_records": (c["failed_records"] as int).toDouble(),
      "pending_signoffs": (p["pending_signoffs"] as List).length.toDouble(),
      "open_issues_total": (c["open_issues"] as int).toDouble(),
      "health_code": pmHealthCodes[health]!.toDouble(),
      "boq_total_egp": (c["boq_total"] as double?) ?? -1.0,
      "demand_kw": (c["demand_kw"] as double?) ?? -1.0,
      "next_milestone_days":
          (nextMs == null ? -1 : nextMs["days_left"] as int).toDouble(),
    },
    steps: [
      "Task progress = weighted status mean = ${c["task_pct"] ?? "n/a"} % (${c["tasks_done"]}/${tasks.length} done).",
      "Site progress = mean of latest per-system entries = ${c["site_pct"] ?? "n/a"} %.",
      "Overall progress = mean of available components = ${c["overall"]} %.",
      "Schedule health = $health (${c["ms_overdue"]} overdue milestone(s), ${c["ms_at_risk"]} at-risk, ${(c["overdue_tasks"] as List).length} overdue task(s), ${c["tasks_blocked"]} blocked).",
      "Open issues = ${(c["failed_calcs"] as List).length} failed calculation(s) + ${(c["overdue_tasks"] as List).length} overdue + ${c["tasks_blocked"]} blocked + ${(p["pending_signoffs"] as List).length} pending sign-off(s) = ${c["open_issues"]}.",
      if (nextMs != null)
        "Next milestone: ${"${nextMs["name_en"]}".isEmpty ? nextMs["id"] : nextMs["name_en"]} on ${nextMs["date"]} (${nextMs["days_left"]} day(s)).",
    ],
    assumptions: const [
      "Project Manager rollups are arithmetic over the tasks, milestones, site-progress entries and stored results you entered — progress percentages, the 50 % in-progress convention, the 14-day at-risk window and the 80 % milestone threshold are management guidance defaults pending Mohamed's sign-off (TABLE_VERIFICATION row 56). Verify site progress on site before reporting it externally.",
      "In-progress tasks count 50 %; blocked tasks count 0 % and raise the at-risk health flag.",
      "BOQ total and demand are copied from the latest stored boq_pricing / load_schedule results (-1 when absent).",
    ],
    warningKeys: warnings,
    references: const [
      "Electro Engineer blueprint module 12 (Project Manager)"
    ],
    clauseRefs: clauseRefsFor("pm_project_status"),
    ok: health == "on_track" && (c["failed_calcs"] as List).isEmpty,
    details: {
      "health": health,
      "system_progress": c["systems"],
      "milestones": c["ms_rows"],
      "next_milestone": nextMs == null
          ? null
          : {
              "name_en": nextMs["name_en"],
              "name_ar": nextMs["name_ar"],
              "date": nextMs["date"],
              "days_left": nextMs["days_left"],
            },
      "issues": c["issues"],
    },
  );
}

String _docKind(String calculator) {
  if (calculator == "report_pack") return "report_pack";
  if (calculator == "boq_pricing") return "boq";
  if (const [
    "drawing_suggest_layout",
    "drawing_route",
    "drawing_validate",
    "drawing_export"
  ].contains(calculator)) {
    return "plan";
  }
  if (const [
    "insulation_test",
    "loop_impedance_test",
    "rcd_test",
    "earth_electrode_test",
    "continuity_test",
    "test_session",
    "commissioning_checklist"
  ].contains(calculator)) {
    return "certificate";
  }
  if (calculator == "ai_design_package") return "design_package";
  return "calculation";
}

List<Map<String, dynamic>> _registerCore(
    List<Map<String, dynamic>> calcs, List<Map<String, dynamic>> extra) {
  final docs = <Map<String, dynamic>>[
    for (final c in calcs)
      {
        "doc_id": c["id"],
        "kind": _docKind("${c["calculator"]}"),
        "title": c["title"],
        "calculator": c["calculator"],
        "created_at": c["created_at"],
        "_idx": c["_idx"],
      },
  ];
  const kinds = [
    "report_pack",
    "boq",
    "plan",
    "certificate",
    "design_package",
    "calculation"
  ];
  for (var i = 0; i < extra.length; i++) {
    final d = extra[i];
    final kind = "${d["kind"] ?? "calculation"}";
    if (!kinds.contains(kind)) {
      throw CalcValidationException(
          "documents[$i].kind", "val_pm_kind", "unknown kind $kind");
    }
    docs.add({
      "doc_id": "${d["id"] ?? "doc-${i + 1}"}",
      "kind": kind,
      "title": "${d["title"] ?? kind}",
      "calculator": "${d["calculator"] ?? ""}",
      "created_at": "${d["created_at"] ?? ""}",
      "_idx": 100000 + i,
    });
  }
  docs.sort((a, b) {
    final byDate = "${a["created_at"]}".compareTo("${b["created_at"]}");
    return byDate != 0 ? byDate : (a["_idx"] as int).compareTo(b["_idx"] as int);
  });
  final versions = <String, int>{};
  for (final d in docs) {
    final key = "${d["kind"]}|${"${d["title"]}".trim().toLowerCase()}";
    versions[key] = (versions[key] ?? 0) + 1;
    d["version"] = versions[key];
  }
  for (final d in docs) {
    final key = "${d["kind"]}|${"${d["title"]}".trim().toLowerCase()}";
    d["current"] = d["version"] == versions[key];
    d.remove("_idx");
  }
  return docs;
}

CalcResult pmDocumentRegister(
    {List<dynamic>? calculations, List<dynamic>? documents}) {
  final calcs = _normCalculations(calculations);
  final docs = _registerCore(
      calcs, _maps(documents, "documents"));
  final counts = <String, int>{};
  for (final d in docs) {
    counts["${d["kind"]}"] = (counts["${d["kind"]}"] ?? 0) + 1;
  }
  double countOf(String k) => (counts[k] ?? 0).toDouble();
  return CalcResult(
    calculator: "pm_document_register",
    inputs: {
      "calculation_count": "${calcs.length}",
      "extra_document_count": "${(documents ?? []).length}",
    },
    values: {
      "document_count": docs.length.toDouble(),
      "report_pack_count": countOf("report_pack"),
      "boq_count": countOf("boq"),
      "plan_count": countOf("plan"),
      "certificate_count": countOf("certificate"),
      "design_package_count": countOf("design_package"),
      "calculation_count": countOf("calculation"),
      "current_count": docs.where((d) => d["current"] == true).length.toDouble(),
    },
    steps: [
      "Register holds ${docs.length} document(s): ${counts.entries.map((e) => "${e.key} ×${e.value}").join(", ")}.",
      "Repeated (kind, title) pairs are versioned chronologically; the newest is flagged current.",
    ],
    assumptions: const [
      "Project Manager rollups are arithmetic over the tasks, milestones, site-progress entries and stored results you entered — management guidance defaults pending Mohamed's sign-off (TABLE_VERIFICATION row 56)."
    ],
    warningKeys: const ["warn_pm_guidance"],
    references: const [
      "Electro Engineer blueprint module 12 (Project Manager)"
    ],
    clauseRefs: clauseRefsFor("pm_document_register"),
    ok: true,
    details: {"documents": docs.reversed.toList()},
  );
}

CalcResult pmDashboard(
    {required List<dynamic> projects, required String today}) {
  final todayD = _parseDate("today", today);
  final summaries = <Map<String, dynamic>>[];
  for (final raw in projects) {
    final p = pmValidateProject(Map<String, dynamic>.from(raw as Map));
    final c = _statusCore(p, todayD);
    final nextMs = c["next_ms"] as Map<String, dynamic>?;
    summaries.add({
      "id": p["id"],
      "name": p["name"],
      "overall_progress_pct": c["overall"],
      "health": c["health"],
      "health_code": pmHealthCodes[c["health"]],
      "boq_total_egp": c["boq_total"],
      "demand_kw": c["demand_kw"],
      "open_issues_total": c["open_issues"],
      "failed_calculations": (c["failed_calcs"] as List).length,
      "next_milestone": nextMs == null
          ? null
          : {
              "name_en": nextMs["name_en"],
              "name_ar": nextMs["name_ar"],
              "date": nextMs["date"],
              "days_left": nextMs["days_left"],
            },
    });
  }
  final totalBoq = _round2(
      summaries.fold<double>(0, (a, s) => a + ((s["boq_total_egp"] as double?) ?? 0)));
  final totalDemand = _round2(
      summaries.fold<double>(0, (a, s) => a + ((s["demand_kw"] as double?) ?? 0)));
  final avgProgress = summaries.isEmpty
      ? 0.0
      : _round2(summaries.fold<double>(
              0, (a, s) => a + (s["overall_progress_pct"] as double)) /
          summaries.length);
  return CalcResult(
    calculator: "pm_dashboard",
    inputs: {"project_count": "${summaries.length}", "today": _iso(todayD)},
    values: {
      "project_count": summaries.length.toDouble(),
      "total_boq_egp": totalBoq,
      "total_demand_kw": totalDemand,
      "total_open_issues":
          summaries.fold<int>(0, (a, s) => a + (s["open_issues_total"] as int)).toDouble(),
      "projects_overdue":
          summaries.where((s) => s["health"] == "overdue").length.toDouble(),
      "projects_at_risk":
          summaries.where((s) => s["health"] == "at_risk").length.toDouble(),
      "avg_progress_pct": avgProgress,
    },
    steps: [
      "Portfolio: ${summaries.length} project(s), BOQ total ${totalBoq.toStringAsFixed(2)} EGP, demand $totalDemand kW, average progress $avgProgress %.",
    ],
    assumptions: const [
      "Project Manager rollups are arithmetic over the tasks, milestones, site-progress entries and stored results you entered — management guidance defaults pending Mohamed's sign-off (TABLE_VERIFICATION row 56)."
    ],
    warningKeys: [
      if (summaries.any((s) => s["health"] == "overdue")) "warn_pm_overdue",
      "warn_pm_guidance",
    ],
    references: const [
      "Electro Engineer blueprint module 12 (Project Manager)"
    ],
    clauseRefs: clauseRefsFor("pm_dashboard"),
    ok: !summaries.any((s) => s["health"] == "overdue"),
    details: {"summaries": summaries},
  );
}

CalcResult pmProgressReport(
    {required Map<String, dynamic> project,
    required String today,
    List<dynamic>? documents}) {
  final p = pmValidateProject(project);
  final todayD = _parseDate("today", today);
  final c = _statusCore(p, todayD);
  final docs = _registerCore(p["calculations"] as List<Map<String, dynamic>>,
      _maps(documents, "documents"));
  final health = c["health"] as String;
  final tasks = p["tasks"] as List<Map<String, dynamic>>;

  final siteSeries = [
    for (final e in ([...(p["site_progress"] as List<Map<String, dynamic>>)]
      ..sort((a, b) => "${a["date"]}".compareTo("${b["date"]}"))))
      {
        "date": e["date"],
        for (final s in pmSiteSystems) "${s}_pct": e["${s}_pct"],
      }
  ];
  final taskCounts = {
    for (final s in pmTaskStatuses) s: tasks.where((t) => t["status"] == s).length
  };
  const sections = [
    ("cover", "Cover & project data", "الغلاف وبيانات المشروع"),
    ("summary", "Progress summary", "ملخص التقدم"),
    ("milestones", "Milestone timeline", "الخط الزمني للمعالم"),
    ("tasks", "Task table", "جدول المهام"),
    ("site", "Site progress", "تقدم الموقع"),
    ("documents", "Document register", "سجل المستندات"),
    ("issues", "Open issues", "المشاكل المفتوحة"),
  ];
  final sectionItems = {
    "milestones": (c["ms_rows"] as List).length,
    "tasks": tasks.length,
    "site": siteSeries.length,
    "documents": docs.length,
    "issues": (c["issues"] as List).length,
  };
  final toc = <Map<String, dynamic>>[];
  var page = 1;
  for (final (sid, en, ar) in sections) {
    final est = (sid == "cover" || sid == "summary")
        ? 1
        : ((sectionItems[sid] ?? 1) < 1 ? 1 : sectionItems[sid]!);
    toc.add({
      "section": sid,
      "title_en": en,
      "title_ar": ar,
      "start_page": page,
      "estimated_pages": est,
    });
    page += est;
  }
  const healthLabels = {
    "on_track": ("On track", "على المسار"),
    "at_risk": ("At risk", "معرض للخطر"),
    "overdue": ("Overdue", "متأخر"),
    "no_schedule": ("No schedule data", "لا توجد بيانات جدول"),
  };
  final summaryEn = <String>[
    "Project: ${p["name"]}",
    "Overall progress: ${c["overall"]} % (tasks ${c["task_pct"] ?? "n/a"} %, site ${c["site_pct"] ?? "n/a"} %)",
    "Schedule health: ${healthLabels[health]!.$1}",
    "Open issues: ${c["open_issues"]} (${(c["failed_calcs"] as List).length} failed calculation(s), ${(c["overdue_tasks"] as List).length} overdue task(s), ${c["tasks_blocked"]} blocked, ${(p["pending_signoffs"] as List).length} pending sign-off(s))",
    if (c["boq_total"] != null)
      "BOQ total (latest): ${(c["boq_total"] as double).toStringAsFixed(2)} EGP",
    if (c["demand_kw"] != null) "Demand load (latest): ${c["demand_kw"]} kW",
  ];
  final summaryAr = <String>[
    "المشروع: ${p["name"]}",
    "التقدم الإجمالي: ${c["overall"]} %",
    "حالة الجدول: ${healthLabels[health]!.$2}",
    "المشاكل المفتوحة: ${c["open_issues"]}",
  ];

  return CalcResult(
    calculator: "pm_progress_report",
    inputs: {
      "project_name": "${p["name"]}",
      "today": _iso(todayD),
      "task_count": "${tasks.length}",
      "milestone_count": "${(p["milestones"] as List).length}",
    },
    values: {
      "overall_progress_pct": c["overall"] as double,
      "task_progress_pct": (c["task_pct"] as double?) ?? -1.0,
      "site_progress_pct": (c["site_pct"] as double?) ?? -1.0,
      "health_code": pmHealthCodes[health]!.toDouble(),
      "open_issues_total": (c["open_issues"] as int).toDouble(),
      "task_count": tasks.length.toDouble(),
      "milestone_count": (p["milestones"] as List).length.toDouble(),
      "document_count": docs.length.toDouble(),
      "total_estimated_pages": (page - 1).toDouble(),
    },
    steps: [
      "Progress report for '${p["name"]}': ${toc.length} section(s), ≈${page - 1} page(s), progress ${c["overall"]} %, health $health.",
    ],
    assumptions: const [
      "Project Manager rollups are arithmetic over the tasks, milestones, site-progress entries and stored results you entered — management guidance defaults pending Mohamed's sign-off (TABLE_VERIFICATION row 56). Verify site progress on site before reporting it externally.",
      "The report references stored results as-is; re-run calculations after any design change before issuing.",
    ],
    warningKeys: [
      if (health == "overdue") "warn_pm_overdue",
      if (health == "at_risk") "warn_pm_at_risk",
      if ((c["failed_calcs"] as List).isNotEmpty) "warn_pm_failed_checks",
      "warn_pm_guidance",
    ],
    references: const [
      "Electro Engineer blueprint module 12 (Project Manager)"
    ],
    clauseRefs: clauseRefsFor("pm_progress_report"),
    ok: health == "on_track" && (c["failed_calcs"] as List).isEmpty,
    details: {
      "health": health,
      "toc": toc,
      "summary_lines_en": summaryEn,
      "summary_lines_ar": summaryAr,
      "milestones": c["ms_rows"],
      "tasks": tasks,
      "task_status_counts": taskCounts,
      "site_series": siteSeries,
      "system_progress": c["systems"],
      "documents": docs.reversed.toList(),
      "issues": c["issues"],
    },
  );
}
