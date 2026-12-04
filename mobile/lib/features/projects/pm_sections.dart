import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:intl/intl.dart" hide TextDirection;

import "../../core/l10n/app_strings.dart";
import "../../core/projects/project_models.dart";
import "../../core/projects/project_repository.dart";
import "../../core/projects/projects_provider.dart";
import "pm_helpers.dart";
import "pm_pdf.dart";

/// Phase 11 Project Manager sections for the project detail screen:
/// progress overview, tasks, milestones, site-progress log, document
/// register, pending sign-offs and open issues.
class PmSections extends ConsumerWidget {
  final Project project;
  const PmSections({super.key, required this.project});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final status = pmStatusOf(project);
    final v = status.values;
    final health = "${status.details["health"] ?? "no_schedule"}";
    final issues = (status.details["issues"] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final register = pmRegisterOf(project);
    final documents = (register.details["documents"] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final systems =
        Map<String, dynamic>.from(status.details["system_progress"] as Map? ?? {});
    final isAr = s.t("app_title").contains("المهندس");

    Widget sectionTitle(String key, {Widget? action}) => Padding(
          padding: const EdgeInsets.only(top: 20, bottom: 8),
          child: Row(children: [
            Expanded(
                child: Text(s.t(key),
                    style: Theme.of(context).textTheme.titleLarge)),
            if (action != null) action,
          ]),
        );

    Widget bar(String label, double pct) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            SizedBox(width: 120, child: Text(label)),
            Expanded(
                child: LinearProgressIndicator(
                    value: (pct / 100).clamp(0, 1), minHeight: 8)),
            const SizedBox(width: 8),
            Text("${pct.toStringAsFixed(0)}%",
                textDirection: TextDirection.ltr),
          ]),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        sectionTitle("pm_overall_progress",
            action: FilledButton.icon(
              onPressed: () => exportProgressReportPdf(context, project, s),
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: Text(s.t("pm_report_export")),
            )),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Chip(
                      label: Text(s.t(pmHealthKey(health))),
                      visualDensity: VisualDensity.compact),
                  const SizedBox(width: 8),
                  Text(
                      "${s.t("pm_open_issues")}: ${(v["open_issues_total"] ?? 0).toStringAsFixed(0)}"),
                ]),
                const SizedBox(height: 8),
                bar(s.t("pm_overall_progress"),
                    v["overall_progress_pct"] ?? 0),
                if ((v["task_progress_pct"] ?? -1) >= 0)
                  bar(s.t("pm_task_progress"), v["task_progress_pct"]!),
                if ((v["site_progress_pct"] ?? -1) >= 0)
                  bar(s.t("pm_site_progress"), v["site_progress_pct"]!),
                for (final system in ["lighting", "power", "fire", "earthing"])
                  if (systems[system] != null)
                    bar(s.t("pm_sys_$system"),
                        (systems[system] as num).toDouble()),
              ],
            ),
          ),
        ),
        sectionTitle("pm_open_issues"),
        if (issues.isEmpty)
          Card(
              child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(s.t("pm_no_issues"))))
        else
          for (final issue in issues)
            Card(
              child: ListTile(
                leading: const Icon(Icons.warning_amber_outlined),
                title: Text(s.t("pm_issue_${issue["kind"]}")),
                subtitle: Text("${issue["ref"]}",
                    textDirection: TextDirection.ltr),
              ),
            ),
        sectionTitle("pm_tasks",
            action: IconButton(
              icon: const Icon(Icons.add),
              tooltip: s.t("pm_task_add"),
              onPressed: () => _taskDialog(context, ref, project, s),
            )),
        if (project.tasks.isEmpty)
          Card(
              child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(s.t("pm_no_tasks"))))
        else
          for (final t in project.tasks)
            Card(
              child: ListTile(
                leading: IconButton(
                  icon: Icon(switch (t.status) {
                    "done" => Icons.check_circle,
                    "in_progress" => Icons.timelapse,
                    "blocked" => Icons.block,
                    _ => Icons.circle_outlined,
                  }),
                  onPressed: () => ref
                      .read(projectsProvider.notifier)
                      .saveTask(project.id,
                          t.copyWith(status: _nextStatus(t.status))),
                ),
                title: Text(isAr && t.titleAr.isNotEmpty ? t.titleAr : t.titleEn),
                subtitle: Text(
                    "${s.t("pm_status_${t.status}")}${t.dueDate.isEmpty ? "" : " • ${t.dueDate}"}",
                    textDirection: TextDirection.ltr),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () =>
                          _taskDialog(context, ref, project, s, existing: t)),
                  IconButton(
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => ref
                          .read(projectsProvider.notifier)
                          .deleteTask(project.id, t.id)),
                ]),
              ),
            ),
        sectionTitle("pm_milestones",
            action: IconButton(
              icon: const Icon(Icons.add),
              tooltip: s.t("pm_milestone_add"),
              onPressed: () => _milestoneDialog(context, ref, project, s),
            )),
        if (project.milestones.isEmpty)
          Card(
              child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(s.t("pm_no_milestones"))))
        else
          for (final m in ([...project.milestones]
            ..sort((a, b) => a.date.compareTo(b.date))))
            Card(
              child: ListTile(
                leading: Icon(m.percentComplete >= 100
                    ? Icons.flag
                    : Icons.flag_outlined),
                title: Text(isAr && m.nameAr.isNotEmpty ? m.nameAr : m.nameEn),
                subtitle: Text(
                    "${m.date} • ${m.percentComplete.toStringAsFixed(0)}%",
                    textDirection: TextDirection.ltr),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () => _milestoneDialog(context, ref, project,
                          s,
                          existing: m)),
                  IconButton(
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => ref
                          .read(projectsProvider.notifier)
                          .deleteMilestone(project.id, m.id)),
                ]),
              ),
            ),
        sectionTitle("pm_site_log",
            action: IconButton(
              icon: const Icon(Icons.add),
              tooltip: s.t("pm_site_add"),
              onPressed: () => _siteDialog(context, ref, project, s),
            )),
        if (project.siteProgress.isEmpty)
          Card(
              child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(s.t("pm_no_site"))))
        else
          for (final e in ([...project.siteProgress]
            ..sort((a, b) => b.date.compareTo(a.date))))
            Card(
              child: ListTile(
                leading: const Icon(Icons.construction_outlined),
                title: Text(e.date, textDirection: TextDirection.ltr),
                subtitle: Text(
                  [
                    if (e.lightingPct != null)
                      "${s.t("pm_sys_lighting")} ${e.lightingPct!.toStringAsFixed(0)}%",
                    if (e.powerPct != null)
                      "${s.t("pm_sys_power")} ${e.powerPct!.toStringAsFixed(0)}%",
                    if (e.firePct != null)
                      "${s.t("pm_sys_fire")} ${e.firePct!.toStringAsFixed(0)}%",
                    if (e.earthingPct != null)
                      "${s.t("pm_sys_earthing")} ${e.earthingPct!.toStringAsFixed(0)}%",
                    if (e.notes.isNotEmpty) e.notes,
                  ].join(" • "),
                ),
                trailing: IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => ref
                        .read(projectsProvider.notifier)
                        .deleteSiteProgress(project.id, e.id)),
              ),
            ),
        sectionTitle("pm_register"),
        if (documents.isEmpty)
          Card(
              child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(s.t("pm_no_documents"))))
        else
          for (final d in documents)
            Card(
              child: ListTile(
                leading: const Icon(Icons.description_outlined),
                title: Text("${d["title"]}"),
                subtitle: Text(
                    "${s.t("pm_kind_${d["kind"]}")} • ${s.t("pm_doc_version")}${d["version"]}${d["current"] == true ? " • ${s.t("pm_doc_current")}" : ""} • ${d["created_at"]}",
                    textDirection: TextDirection.ltr),
              ),
            ),
        sectionTitle("pm_signoffs"),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.t("pm_signoffs_hint")),
                const SizedBox(height: 8),
                Wrap(spacing: 8, children: [
                  for (final row in const [53, 54, 55, 56])
                    FilterChip(
                      label: Text("${s.t("pm_signoff_row")} $row"),
                      selected: project.pendingSignoffs.contains(row),
                      onSelected: (sel) {
                        final rows = {...project.pendingSignoffs};
                        if (sel) {
                          rows.add(row);
                        } else {
                          rows.remove(row);
                        }
                        ref.read(projectsProvider.notifier).setPendingSignoffs(
                            project.id, rows.toList()..sort());
                      },
                    ),
                ]),
                TextButton(
                  onPressed: () => ref
                      .read(projectsProvider.notifier)
                      .setPendingSignoffs(
                          project.id, pmSuggestedSignoffs(project)),
                  child: Text(s.t("pm_signoffs_suggest")),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  String _nextStatus(String status) => switch (status) {
        "todo" => "in_progress",
        "in_progress" => "done",
        "done" => "todo",
        _ => "in_progress",
      };

  Future<String?> _pickDate(BuildContext context, String initial) async {
    final parsed = DateTime.tryParse(initial) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: parsed,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    return picked == null
        ? null
        : DateFormat("yyyy-MM-dd").format(picked);
  }

  Future<void> _taskDialog(
      BuildContext context, WidgetRef ref, Project project, AppStrings s,
      {PmTask? existing}) async {
    final titleCtrl =
        TextEditingController(text: existing?.titleEn ?? existing?.titleAr ?? "");
    final weightCtrl =
        TextEditingController(text: "${existing?.weight ?? 1}");
    var status = existing?.status ?? "todo";
    var due = existing?.dueDate ?? "";
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Text(s.t("pm_task_add")),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                  controller: titleCtrl,
                  decoration:
                      InputDecoration(labelText: s.t("pm_task_title"))),
              DropdownButtonFormField<String>(
                initialValue: status,
                decoration:
                    InputDecoration(labelText: s.t("pm_task_status")),
                items: [
                  for (final st in ["todo", "in_progress", "done", "blocked"])
                    DropdownMenuItem(
                        value: st, child: Text(s.t("pm_status_$st"))),
                ],
                onChanged: (v) => setState(() => status = v ?? "todo"),
              ),
              ListTile(
                title: Text(s.t("pm_due_date")),
                subtitle: Text(due.isEmpty ? "—" : due,
                    textDirection: TextDirection.ltr),
                trailing: const Icon(Icons.calendar_month_outlined),
                onTap: () async {
                  final picked = await _pickDate(ctx, due);
                  if (picked != null) setState(() => due = picked);
                },
              ),
              TextField(
                  controller: weightCtrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: s.t("pm_weight"))),
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(s.t("cancel"))),
            FilledButton(
              onPressed: () async {
                if (titleCtrl.text.trim().isEmpty) return;
                final task = PmTask(
                  id: existing?.id ?? newProjectId(),
                  titleEn: titleCtrl.text.trim(),
                  titleAr: titleCtrl.text.trim(),
                  status: status,
                  dueDate: due,
                  weight: double.tryParse(weightCtrl.text) ?? 1,
                  linkedResultIds: existing?.linkedResultIds ?? const [],
                );
                await ref
                    .read(projectsProvider.notifier)
                    .saveTask(project.id, task);
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
              child: Text(s.t("save")),
            ),
          ],
        ),
      ),
    );
    titleCtrl.dispose();
    weightCtrl.dispose();
  }

  Future<void> _milestoneDialog(
      BuildContext context, WidgetRef ref, Project project, AppStrings s,
      {PmMilestone? existing}) async {
    final nameCtrl =
        TextEditingController(text: existing?.nameEn ?? existing?.nameAr ?? "");
    final pctCtrl =
        TextEditingController(text: "${existing?.percentComplete ?? 0}");
    var date = existing?.date ?? pmTodayIso();
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Text(s.t("pm_milestone_add")),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                  controller: nameCtrl,
                  decoration:
                      InputDecoration(labelText: s.t("pm_milestone_name"))),
              ListTile(
                title: Text(s.t("pm_milestone_date")),
                subtitle: Text(date, textDirection: TextDirection.ltr),
                trailing: const Icon(Icons.calendar_month_outlined),
                onTap: () async {
                  final picked = await _pickDate(ctx, date);
                  if (picked != null) setState(() => date = picked);
                },
              ),
              TextField(
                  controller: pctCtrl,
                  keyboardType: TextInputType.number,
                  decoration:
                      InputDecoration(labelText: s.t("pm_percent_complete"))),
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(s.t("cancel"))),
            FilledButton(
              onPressed: () async {
                if (nameCtrl.text.trim().isEmpty) return;
                final pct = (double.tryParse(pctCtrl.text) ?? 0).clamp(0, 100);
                await ref.read(projectsProvider.notifier).saveMilestone(
                      project.id,
                      PmMilestone(
                        id: existing?.id ?? newProjectId(),
                        nameEn: nameCtrl.text.trim(),
                        nameAr: nameCtrl.text.trim(),
                        date: date,
                        percentComplete: pct.toDouble(),
                      ),
                    );
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
              child: Text(s.t("save")),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    pctCtrl.dispose();
  }

  Future<void> _siteDialog(
      BuildContext context, WidgetRef ref, Project project, AppStrings s) async {
    final ctrls = {
      for (final sys in ["lighting", "power", "fire", "earthing"])
        sys: TextEditingController()
    };
    final notesCtrl = TextEditingController();
    var date = pmTodayIso();
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Text(s.t("pm_site_add")),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ListTile(
                title: Text(s.t("pm_site_date")),
                subtitle: Text(date, textDirection: TextDirection.ltr),
                trailing: const Icon(Icons.calendar_month_outlined),
                onTap: () async {
                  final picked = await _pickDate(ctx, date);
                  if (picked != null) setState(() => date = picked);
                },
              ),
              for (final sys in ["lighting", "power", "fire", "earthing"])
                TextField(
                    controller: ctrls[sys],
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                        labelText: "${s.t("pm_sys_$sys")} %")),
              TextField(
                  controller: notesCtrl,
                  decoration: InputDecoration(labelText: s.t("pm_notes"))),
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(s.t("cancel"))),
            FilledButton(
              onPressed: () async {
                double? pct(String sys) {
                  final t = ctrls[sys]!.text.trim();
                  if (t.isEmpty) return null;
                  return (double.tryParse(t) ?? 0).clamp(0, 100).toDouble();
                }

                await ref.read(projectsProvider.notifier).saveSiteProgress(
                      project.id,
                      PmSiteProgress(
                        id: newProjectId(),
                        date: date,
                        lightingPct: pct("lighting"),
                        powerPct: pct("power"),
                        firePct: pct("fire"),
                        earthingPct: pct("earthing"),
                        notes: notesCtrl.text.trim(),
                      ),
                    );
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
              child: Text(s.t("save")),
            ),
          ],
        ),
      ),
    );
    for (final c in ctrls.values) {
      c.dispose();
    }
    notesCtrl.dispose();
  }
}
