import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "../../core/calc/calc_result.dart";
import "../../core/calc/load_schedule.dart";
import "../../core/l10n/app_strings.dart";
import "widgets/number_field.dart";
import "widgets/result_view.dart";

class _Row {
  final name = TextEditingController();
  final qty = TextEditingController(text: "1");
  final unitW = TextEditingController(text: "100");
  final pf = TextEditingController(text: "0.9");
  final df = TextEditingController(text: "1");
  int phases = 1;
  String? phase; // null = auto
  void dispose() {
    name.dispose();
    qty.dispose();
    unitW.dispose();
    pf.dispose();
    df.dispose();
  }
}

class LoadScheduleScreen extends ConsumerStatefulWidget {
  const LoadScheduleScreen({super.key});
  @override
  ConsumerState<LoadScheduleScreen> createState() => _LoadScheduleScreenState();
}

class _LoadScheduleScreenState extends ConsumerState<LoadScheduleScreen> {
  final _form = GlobalKey<FormState>();
  final _voltage = TextEditingController(text: "400");
  final _diversity = TextEditingController(text: "1");
  final List<_Row> _rows = [_Row()];
  CalcResult? _result;
  String? _error;

  @override
  void dispose() {
    _voltage.dispose();
    _diversity.dispose();
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  String? _num(String? v, AppStrings s) {
    if (v == null || v.trim().isEmpty) return s.t("err_required");
    if (double.tryParse(v.trim()) == null) return s.t("err_number");
    return null;
  }

  void _calculate(AppStrings s) {
    if (!_form.currentState!.validate()) return;
    try {
      final items = <LoadItem>[];
      for (var i = 0; i < _rows.length; i++) {
        final r = _rows[i];
        items.add(LoadItem(
          name: r.name.text.trim().isEmpty ? "Load ${i + 1}" : r.name.text.trim(),
          qty: int.tryParse(r.qty.text.trim()) ?? 0,
          unitW: parseNum(r.unitW) ?? 0,
          pf: parseNum(r.pf) ?? 0,
          demandFactor: parseNum(r.df) ?? 0,
          phases: r.phases,
          phase: r.phases == 1 ? r.phase : null,
        ));
      }
      final res = calculateLoadSchedule(
        items: items,
        voltageV: parseNum(_voltage) ?? 0,
        diversity: parseNum(_diversity) ?? 1,
      );
      setState(() {
        _result = res;
        _error = null;
      });
    } on CalcValidationException catch (e) {
      setState(() {
        _result = null;
        _error = "${s.t(e.messageKey)} (${e.field})";
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(s.t("calc_loads"))),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            ..._rows.asMap().entries.map((entry) {
              final i = entry.key;
              final r = entry.value;
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: r.name,
                              decoration: InputDecoration(
                                labelText: s.t("item_name"),
                                border: const OutlineInputBorder(),
                              ),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline),
                            tooltip: s.t("remove_item"),
                            onPressed: _rows.length <= 1
                                ? null
                                : () => setState(() {
                                      r.dispose();
                                      _rows.removeAt(i);
                                    }),
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: NumberField(
                                label: s.t("qty"),
                                unit: "",
                                controller: r.qty,
                                allowDecimal: false,
                                validator: (v) => _num(v, s)),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: NumberField(
                                label: s.t("unit_w"),
                                unit: "W",
                                controller: r.unitW,
                                validator: (v) => _num(v, s)),
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: NumberField(
                                label: s.t("pf"),
                                unit: "",
                                controller: r.pf,
                                validator: (v) => _num(v, s)),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: NumberField(
                                label: s.t("demand_factor"),
                                unit: "",
                                controller: r.df,
                                validator: (v) => _num(v, s)),
                          ),
                        ],
                      ),
                      DropdownButtonFormField<int>(
                        initialValue: r.phases,
                        decoration: InputDecoration(
                            labelText: s.t("phases"),
                            border: const OutlineInputBorder()),
                        items: [
                          DropdownMenuItem(
                              value: 1, child: Text(s.t("phases_1"))),
                          DropdownMenuItem(
                              value: 3, child: Text(s.t("phases_3"))),
                        ],
                        onChanged: (v) =>
                            setState(() => r.phases = v ?? 1),
                      ),
                      if (r.phases == 1) ...[
                        const SizedBox(height: 8),
                        DropdownButtonFormField<String?>(
                          initialValue: r.phase,
                          decoration: InputDecoration(
                              labelText: s.t("phase_assign"),
                              border: const OutlineInputBorder()),
                          items: [
                            DropdownMenuItem<String?>(
                                value: null, child: Text(s.t("phase_auto"))),
                            const DropdownMenuItem<String?>(
                                value: "L1", child: Text("L1")),
                            const DropdownMenuItem<String?>(
                                value: "L2", child: Text("L2")),
                            const DropdownMenuItem<String?>(
                                value: "L3", child: Text("L3")),
                          ],
                          onChanged: (v) => setState(() => r.phase = v),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            }),
            OutlinedButton.icon(
              icon: const Icon(Icons.add),
              label: Text(s.t("add_item")),
              onPressed: () => setState(() => _rows.add(_Row())),
            ),
            NumberField(
                label: s.t("voltage"),
                unit: "V",
                controller: _voltage,
                validator: (v) => _num(v, s)),
            NumberField(
                label: s.t("diversity"),
                unit: "",
                controller: _diversity,
                validator: (v) => _num(v, s)),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => _calculate(s),
              child: Text(s.t("calculate")),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_error!,
                    style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            if (_result != null) ...[
              const SizedBox(height: 16),
              ResultView(result: _result!, title: s.t("calc_loads")),
            ],
          ],
        ),
      ),
    );
  }
}
