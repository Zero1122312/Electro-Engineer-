import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:intl/intl.dart" hide TextDirection;

import "../../core/calc/calc_result.dart";
import "../../core/calc/site_testing.dart";
import "../../core/l10n/app_strings.dart";
import "../../core/testing/test_records_repository.dart";
import "../calculators/widgets/result_view.dart";
import "site_pdf.dart";

/// Test-session recorder (Phase 7): add structured test records
/// (persisted locally), see the live session summary with pass/fail
/// badges, save the summary to a project, and export the test
/// certificate PDF.
class SiteRecordsScreen extends ConsumerStatefulWidget {
  const SiteRecordsScreen({super.key});
  @override
  ConsumerState<SiteRecordsScreen> createState() => _SiteRecordsState();
}

class _SiteRecordsState extends ConsumerState<SiteRecordsScreen> {
  String _testType = "insulation";
  bool _passed = true;
  final _circuitRef = TextEditingController();
  final _panelName = TextEditingController();
  final _instrument = TextEditingController();
  final _tester = TextEditingController();
  final _notes = TextEditingController();
  CalcResult? _summary;
  String? _error;

  @override
  void dispose() {
    for (final c in [_circuitRef, _panelName, _instrument, _tester, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  String _typeLabel(AppStrings s, String type) {
    switch (type) {
      case "insulation":
        return s.t("st_tt_insulation");
      case "loop_impedance":
        return s.t("st_tt_loop");
      case "rcd":
        return s.t("st_tt_rcd");
      case "earth_electrode":
        return s.t("st_tt_earth");
      case "continuity":
        return s.t("st_tt_continuity");
      case "polarity":
        return s.t("st_tt_polarity");
      default:
        return s.t("st_tt_functional");
    }
  }

  Future<void> _addRecord() async {
    final record = TestRecord(
      id: newTestRecordId(),
      testType: _testType,
      passed: _passed,
      panelName: _panelName.text.trim(),
      circuitRef: _circuitRef.text.trim(),
      instrument: _instrument.text.trim(),
      tester: _tester.text.trim(),
      dateIso: DateFormat("yyyy-MM-dd").format(DateTime.now()),
      notes: _notes.text.trim(),
    );
    await ref.read(testRecordsProvider.notifier).add(record);
    _circuitRef.clear();
    _notes.clear();
    setState(() => _summary = null);
  }

  void _summarize(List<TestRecord> records) {
    try {
      setState(() {
        _summary = calculateTestSession(
          records: records,
          panelName: _panelName.text.trim(),
        );
        _error = null;
      });
    } on CalcValidationException catch (e) {
      setState(() => _error = "${e.field}: ${e.message}");
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final records = ref.watch(testRecordsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(s.t("site_records"))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          DropdownButtonFormField<String>(
            initialValue: _testType,
            decoration: InputDecoration(
              labelText: s.t("st_record_test_type"),
              border: const OutlineInputBorder(),
            ),
            items: testTypes
                .map((t) =>
                    DropdownMenuItem(value: t, child: Text(_typeLabel(s, t))))
                .toList(),
            onChanged: (v) => setState(() => _testType = v ?? _testType),
          ),
          const SizedBox(height: 8),
          SegmentedButton<bool>(
            segments: [
              ButtonSegment(value: true, label: Text(s.t("st_pass"))),
              ButtonSegment(value: false, label: Text(s.t("st_fail"))),
            ],
            selected: {_passed},
            onSelectionChanged: (sel) =>
                setState(() => _passed = sel.first),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _circuitRef,
            decoration: InputDecoration(
              labelText: s.t("st_circuit_ref"),
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _panelName,
            decoration: InputDecoration(
              labelText: s.t("st_panel_name"),
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _instrument,
            decoration: InputDecoration(
              labelText: s.t("st_instrument"),
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _tester,
            decoration: InputDecoration(
              labelText: s.t("st_tester"),
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _notes,
            decoration: InputDecoration(
              labelText: s.t("st_notes"),
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            icon: const Icon(Icons.add),
            label: Text(s.t("st_record_add")),
            onPressed: _addRecord,
          ),
          const SizedBox(height: 16),
          if (records.isEmpty)
            Text(s.t("st_no_records"))
          else ...[
            ...records.map((r) => Card(
                  child: ListTile(
                    leading: Icon(
                      r.passed ? Icons.check_circle : Icons.cancel,
                      color: r.passed ? Colors.green : Colors.red,
                    ),
                    title: Text(
                        "${_typeLabel(s, r.testType)} — ${r.circuitRef.isEmpty ? '-' : r.circuitRef}"),
                    subtitle: Text(
                        "${r.panelName} • ${r.dateIso} • ${r.tester}"),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => ref
                          .read(testRecordsProvider.notifier)
                          .remove(r.id),
                    ),
                  ),
                )),
            const SizedBox(height: 12),
            FilledButton.icon(
              icon: const Icon(Icons.summarize_outlined),
              label: Text(s.t("st_session_summary")),
              onPressed: () => _summarize(records),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: Text(s.t("st_export_certificate")),
              onPressed: () {
                _summarize(records);
                final summary = _summary;
                if (summary != null) {
                  exportTestCertificatePdf(
                      context, summary, records, s);
                }
              },
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, textDirection: TextDirection.ltr),
          ],
          if (_summary != null) ...[
            const SizedBox(height: 16),
            ResultView(result: _summary!, title: s.t("site_records")),
          ],
        ],
      ),
    );
  }
}

/// Commissioning checklist runner (Phase 7): pick panel type /
/// earthing / phases, tick items in IEC 60364-6 order, and see the
/// counts result (saveable to a project).
class SiteChecklistScreen extends ConsumerStatefulWidget {
  const SiteChecklistScreen({super.key});
  @override
  ConsumerState<SiteChecklistScreen> createState() =>
      _SiteChecklistState();
}

class _SiteChecklistState extends ConsumerState<SiteChecklistScreen> {
  String _panelType = "distribution";
  String _system = "TN";
  bool _hasRcd = true;
  int _phases = 3;
  final Set<String> _done = {};
  CalcResult? _result;

  List<ChecklistItem> get _items => commissioningChecklistItems(
        panelType: _panelType,
        earthingSystem: _system,
        hasRcd: _hasRcd,
        phases: _phases,
      );

  void _refreshResult() {
    _result = calculateCommissioningChecklist(
      panelType: _panelType,
      earthingSystem: _system,
      hasRcd: _hasRcd,
      phases: _phases,
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final items = _items;
    final visual = items.where((i) => i.group == "visual").toList();
    final tests = items.where((i) => i.group == "tests").toList();
    final allDone = _done.length == items.length && items.isNotEmpty;
    return Scaffold(
      appBar: AppBar(title: Text(s.t("site_checklist"))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          DropdownButtonFormField<String>(
            initialValue: _panelType,
            decoration: InputDecoration(
              labelText: s.t("st_panel_type"),
              border: const OutlineInputBorder(),
            ),
            items: [
              DropdownMenuItem(
                  value: "main", child: Text(s.t("st_panel_main"))),
              DropdownMenuItem(
                  value: "distribution",
                  child: Text(s.t("st_panel_distribution"))),
              DropdownMenuItem(
                  value: "final", child: Text(s.t("st_panel_final"))),
            ],
            onChanged: (v) => setState(() {
              _panelType = v ?? _panelType;
              _done.clear();
              _refreshResult();
            }),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: _system,
            decoration: InputDecoration(
              labelText: s.t("st_earthing"),
              border: const OutlineInputBorder(),
            ),
            items: const [
              DropdownMenuItem(value: "TN", child: Text("TN")),
              DropdownMenuItem(value: "TT", child: Text("TT")),
              DropdownMenuItem(value: "IT", child: Text("IT")),
            ],
            onChanged: (v) => setState(() {
              _system = v ?? _system;
              _done.clear();
              _refreshResult();
            }),
          ),
          SwitchListTile(
            title: Text(s.t("st_has_rcd")),
            value: _hasRcd,
            onChanged: (v) => setState(() {
              _hasRcd = v;
              _done.clear();
              _refreshResult();
            }),
          ),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 1, label: Text("1")),
              ButtonSegment(value: 3, label: Text("3")),
            ],
            selected: {_phases},
            onSelectionChanged: (sel) => setState(() {
              _phases = sel.first;
              _done.clear();
              _refreshResult();
            }),
          ),
          const SizedBox(height: 12),
          Text(s.t("st_checklist_visual"),
              style: Theme.of(context).textTheme.titleMedium),
          ...visual.map((i) => CheckboxListTile(
                title: Text(i.textEn),
                value: _done.contains(i.id),
                onChanged: (v) => setState(() {
                  if (v == true) {
                    _done.add(i.id);
                  } else {
                    _done.remove(i.id);
                  }
                }),
              )),
          Text(s.t("st_checklist_tests"),
              style: Theme.of(context).textTheme.titleMedium),
          ...tests.map((i) => CheckboxListTile(
                title: Text(i.textEn),
                value: _done.contains(i.id),
                onChanged: (v) => setState(() {
                  if (v == true) {
                    _done.add(i.id);
                  } else {
                    _done.remove(i.id);
                  }
                }),
              )),
          if (allDone) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(Icons.check_circle, color: Colors.green),
                const SizedBox(width: 8),
                Text(s.t("st_checklist_done")),
              ],
            ),
          ],
          const SizedBox(height: 12),
          FilledButton.icon(
            icon: const Icon(Icons.calculate_outlined),
            label: Text(s.t("calculate")),
            onPressed: () => setState(_refreshResult),
          ),
          if (_result != null) ...[
            const SizedBox(height: 16),
            ResultView(result: _result!, title: s.t("site_checklist")),
          ],
        ],
      ),
    );
  }
}
