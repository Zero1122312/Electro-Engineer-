import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "../../core/calc/calc_result.dart";
import "../../core/calc/constants.dart";
import "../../core/calc/voltage_drop.dart";
import "../../core/l10n/app_strings.dart";
import "widgets/number_field.dart";
import "widgets/result_view.dart";

class VoltageDropScreen extends ConsumerStatefulWidget {
  const VoltageDropScreen({super.key});
  @override
  ConsumerState<VoltageDropScreen> createState() => _VoltageDropScreenState();
}

class _VoltageDropScreenState extends ConsumerState<VoltageDropScreen> {
  final _form = GlobalKey<FormState>();
  final _current = TextEditingController(text: "40");
  final _length = TextEditingController(text: "50");
  final _voltage = TextEditingController(text: "400");
  final _pf = TextEditingController(text: "0.9");
  final _temp = TextEditingController(text: "70");
  final _limit = TextEditingController(text: "5");
  double _size = 10;
  String _material = "Cu";
  int _phases = 3;
  CalcResult? _result;
  String? _error;

  @override
  void dispose() {
    for (final c in [_current, _length, _voltage, _pf, _temp, _limit]) {
      c.dispose();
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
      final r = calculateVoltageDrop(
        currentA: parseNum(_current) ?? 0,
        lengthM: parseNum(_length) ?? 0,
        sizeMm2: _size,
        material: _material,
        phases: _phases,
        voltageV: parseNum(_voltage) ?? 0,
        pf: parseNum(_pf) ?? 0,
        conductorTempC: parseNum(_temp) ?? 0,
        limitPercent: parseNum(_limit) ?? 5,
      );
      setState(() {
        _result = r;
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
      appBar: AppBar(title: Text(s.t("calc_vd"))),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            NumberField(
                label: s.t("current_a"),
                unit: "A",
                controller: _current,
                validator: (v) => _num(v, s)),
            NumberField(
                label: s.t("length_m"),
                unit: "m",
                controller: _length,
                validator: (v) => _num(v, s)),
            DropdownButtonFormField<double>(
              initialValue: _size,
              decoration: InputDecoration(
                  labelText: s.t("cable_size"),
                  border: const OutlineInputBorder()),
              items: standardSizes
                  .map((sz) => DropdownMenuItem(
                        value: sz,
                        child: Text("$sz mm2", textDirection: TextDirection.ltr),
                      ))
                  .toList(),
              onChanged: (v) => setState(() => _size = v ?? 10),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: _material,
              decoration: InputDecoration(
                  labelText: s.t("material"),
                  border: const OutlineInputBorder()),
              items: [
                DropdownMenuItem(value: "Cu", child: Text(s.t("mat_cu"))),
                DropdownMenuItem(value: "Al", child: Text(s.t("mat_al"))),
              ],
              onChanged: (v) => setState(() => _material = v ?? "Cu"),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<int>(
              initialValue: _phases,
              decoration: InputDecoration(
                  labelText: s.t("phases"), border: const OutlineInputBorder()),
              items: [
                DropdownMenuItem(value: 1, child: Text(s.t("phases_1"))),
                DropdownMenuItem(value: 3, child: Text(s.t("phases_3"))),
              ],
              onChanged: (v) => setState(() => _phases = v ?? 3),
            ),
            NumberField(
                label: s.t("voltage"),
                unit: "V",
                controller: _voltage,
                validator: (v) => _num(v, s)),
            NumberField(
                label: s.t("pf"),
                unit: "",
                controller: _pf,
                validator: (v) => _num(v, s)),
            NumberField(
                label: s.t("conductor_temp"),
                unit: "C",
                controller: _temp,
                validator: (v) => _num(v, s)),
            NumberField(
                label: s.t("vd_limit"),
                unit: "%",
                controller: _limit,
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
              ResultView(result: _result!, title: s.t("calc_vd")),
            ],
          ],
        ),
      ),
    );
  }
}
