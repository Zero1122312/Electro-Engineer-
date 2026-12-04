import "package:material_ui/material_ui.dart";
import "package:flutter/services.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";

import "../../core/calc/boq.dart";
import "../../core/calc/calc_result.dart";
import "../../core/l10n/app_strings.dart";
import "../../core/projects/project_models.dart";
import "../../core/projects/projects_provider.dart";
import "boq_pdf.dart";

List<BoqSource> _sourcesOf(Project project) => [
      for (final c in project.calculations) BoqSource(c.title, c.result),
    ];

List<BoqItem> _itemsOf(CalcResult r) => (r.details["items"] as List? ?? [])
    .map((e) => BoqItem.fromJson(Map<String, dynamic>.from(e as Map)))
    .toList();

String _fmt(double v) => v.toStringAsFixed(2);

/// Priced BOQ editor: takeoff preview with editable quantities and
/// rates, contingency/VAT, section subtotals, save-to-project and
/// PDF/CSV export.
class BoqScreen extends ConsumerStatefulWidget {
  final Project project;
  const BoqScreen({super.key, required this.project});

  @override
  ConsumerState<BoqScreen> createState() => _BoqScreenState();
}

class _BoqScreenState extends ConsumerState<BoqScreen> {
  final _wasteCtrl = TextEditingController(text: "10");
  final _contingencyCtrl = TextEditingController(text: "5");
  final _vatCtrl = TextEditingController(text: "14");
  List<BoqItem> _items = [];
  final Map<String, TextEditingController> _qtyCtrls = {};
  final Map<String, TextEditingController> _rateCtrls = {};
  CalcResult? _priced;
  String? _error;

  @override
  void initState() {
    super.initState();
    _runTakeoff();
  }

  @override
  void dispose() {
    _wasteCtrl.dispose();
    _contingencyCtrl.dispose();
    _vatCtrl.dispose();
    for (final c in _qtyCtrls.values) {
      c.dispose();
    }
    for (final c in _rateCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _runTakeoff() {
    try {
      final waste = double.tryParse(_wasteCtrl.text) ?? 10;
      final takeoff = quantityTakeoff(_sourcesOf(widget.project),
          wastePct: waste);
      _items = _itemsOf(takeoff);
      for (final it in _items) {
        _qtyCtrls[it.code] =
            TextEditingController(text: _fmt(it.qty));
        final seed = seedRateFor(it.code);
        _rateCtrls[it.code] =
            TextEditingController(text: _fmt(seed?.$4 ?? 0));
      }
      _error = null;
      _reprice();
    } on CalcValidationException catch (e) {
      _error = e.message;
    }
  }

  void _reprice() {
    final edited = [
      for (final it in _items)
        BoqItem(
          code: it.code,
          descriptionEn: it.descriptionEn,
          descriptionAr: it.descriptionAr,
          unit: it.unit,
          qty: double.tryParse(_qtyCtrls[it.code]?.text ?? "") ?? it.qty,
          section: it.section,
          source: it.source,
          note: it.note,
          rateEgp: double.tryParse(_rateCtrls[it.code]?.text ?? ""),
        ),
    ];
    try {
      _priced = priceBoq(
        edited,
        contingencyPct: double.tryParse(_contingencyCtrl.text) ?? 5,
        vatPct: double.tryParse(_vatCtrl.text) ?? 0,
      );
      _error = null;
    } on CalcValidationException catch (e) {
      _error = e.message;
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final isAr = s.t("app_title").contains("المهندس");
    final pricedItems = _priced == null ? <BoqItem>[] : _itemsOf(_priced!);
    final byCode = {for (final it in pricedItems) it.code: it};
    return Scaffold(
      appBar: AppBar(title: Text(s.t("boq_takeoff"))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(widget.project.name,
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _wasteCtrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: s.t("boq_waste")),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () => setState(_runTakeoff),
                child: Text(s.t("boq_recalculate")),
              ),
            ],
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          const SizedBox(height: 8),
          Text(s.t("boq_rates_note"),
              style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 12),
          for (final section in boqSections)
            if (_items.any((it) => it.section == section)) ...[
              Text(s.t("boq_section_$section"),
                  style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 4),
              for (final it in _items.where((e) => e.section == section))
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(isAr ? it.descriptionAr : it.descriptionEn),
                        Text("${it.code} • ${it.source}",
                            style: Theme.of(context).textTheme.bodySmall),
                        if (it.note.isNotEmpty)
                          Text(it.note,
                              style: Theme.of(context).textTheme.bodySmall),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _qtyCtrls[it.code],
                                keyboardType: TextInputType.number,
                                decoration: InputDecoration(
                                    labelText: "${s.t('boq_qty')} (${it.unit})"),
                                onChanged: (_) => setState(_reprice),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                controller: _rateCtrls[it.code],
                                keyboardType: TextInputType.number,
                                decoration:
                                    InputDecoration(labelText: s.t("boq_rate")),
                                onChanged: (_) => setState(_reprice),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                                "${s.t('boq_total')}: ${_fmt(byCode[it.code]?.totalEgp ?? 0)}"),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 8),
            ],
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _contingencyCtrl,
                  keyboardType: TextInputType.number,
                  decoration:
                      InputDecoration(labelText: s.t("boq_contingency")),
                  onChanged: (_) => setState(_reprice),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _vatCtrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: s.t("boq_vat")),
                  onChanged: (_) => setState(_reprice),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_priced != null) ...[
            Text(
                "${s.t('boq_subtotal')}: ${_fmt(_priced!.values['subtotal_egp'] ?? 0)} EGP"),
            Text(
                "${s.t('boq_grand_total')}: ${_fmt(_priced!.values['grand_total_egp'] ?? 0)} EGP",
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(
                  onPressed: () async {
                    await ref
                        .read(projectsProvider.notifier)
                        .addCalculation(widget.project.id,
                            s.t("boq_takeoff"), _priced!);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(s.t("boq_saved"))));
                    }
                  },
                  child: Text(s.t("boq_save")),
                ),
                OutlinedButton(
                  onPressed: () =>
                      exportBoqPdf(context, _priced!, widget.project, s),
                  child: Text(s.t("boq_export_pdf")),
                ),
                OutlinedButton(
                  onPressed: () async {
                    await Clipboard.setData(
                        ClipboardData(text: boqToCsv(_priced!)));
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(s.t("boq_csv_copied"))));
                    }
                  },
                  child: Text(s.t("boq_export_csv")),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Cable schedule view (from/to/type/size/length per panel circuit).
class CableScheduleScreen extends ConsumerWidget {
  final Project project;
  const CableScheduleScreen({super.key, required this.project});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    CalcResult? result;
    String? error;
    try {
      result = cableSchedule(_sourcesOf(project));
    } on CalcValidationException catch (e) {
      error = e.message;
    }
    final cables = (result?.details["cables"] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    return Scaffold(
      appBar: AppBar(title: Text(s.t("boq_cable_schedule"))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (error != null) Text(error),
          if (result != null)
            Text(
                "${s.t('boq_length')}: ${_fmt(result.values['total_length_with_waste_m'] ?? 0)} m"),
          const SizedBox(height: 8),
          for (final c in cables)
            Card(
              child: ListTile(
                leading: CircleAvatar(child: Text("${c['cable_no']}")),
                title: Text("${c['from']} → ${c['to']}"),
                subtitle: Text(
                    "${c['type']} • ${c['size_mm2']} mm² • ${s.t('boq_length')} ${c['length_with_waste_m']} m • ${c['breaker']}"),
              ),
            ),
        ],
      ),
    );
  }
}

/// Report-pack builder: choose sections, then export the combined PDF.
class ReportPackScreen extends ConsumerStatefulWidget {
  final Project project;
  const ReportPackScreen({super.key, required this.project});

  @override
  ConsumerState<ReportPackScreen> createState() => _ReportPackScreenState();
}

class _ReportPackScreenState extends ConsumerState<ReportPackScreen> {
  final Set<String> _chosen = {for (final s in packSections) s.$1};

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final isAr = s.t("app_title").contains("المهندس");
    return Scaffold(
      appBar: AppBar(title: Text(s.t("boq_report_pack"))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(widget.project.name,
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(s.t("boq_sections_pick")),
          for (final (sid, en, ar) in packSections)
            CheckboxListTile(
              value: _chosen.contains(sid),
              title: Text(isAr ? ar : en),
              onChanged: (v) => setState(() {
                if (v == true) {
                  _chosen.add(sid);
                } else {
                  _chosen.remove(sid);
                }
              }),
            ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _chosen.isEmpty
                ? null
                : () async {
                    final sources = _sourcesOf(widget.project);
                    CalcResult? priced;
                    try {
                      final takeoff = quantityTakeoff(sources);
                      priced = priceBoq(_itemsOf(takeoff),
                          contingencyPct: 5, vatPct: 14);
                    } on CalcValidationException {
                      priced = null;
                    }
                    final pack = reportPack(
                      projectName: widget.project.name,
                      sources: sources,
                      sections: [
                        for (final sec in packSections)
                          if (_chosen.contains(sec.$1)) sec.$1
                      ],
                      boq: priced,
                      client: widget.project.client,
                      site: widget.project.site,
                      jurisdiction: widget.project.jurisdiction,
                    );
                    if (!context.mounted) return;
                    await exportReportPackPdf(
                        context, pack, widget.project, priced, s);
                  },
            child: Text(s.t("boq_build_pack")),
          ),
        ],
      ),
    );
  }
}
