import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "../../core/calc/calc_result.dart";
import "../../core/calc/constants.dart";
import "../../core/calc/panel_design.dart";
import "../../core/l10n/app_strings.dart";
import "widgets/number_field.dart";
import "widgets/result_view.dart";

/// Earth-fault loop impedance (Zs) + automatic-disconnection check
/// (Phase 15C). Mirrors calculation_engine.panels.earth_fault_loop.
class EarthFaultLoopScreen extends ConsumerStatefulWidget {
  const EarthFaultLoopScreen({super.key});
  @override
  ConsumerState<EarthFaultLoopScreen> createState() =>
      _EarthFaultLoopScreenState();
}

class _EarthFaultLoopScreenState extends ConsumerState<EarthFaultLoopScreen> {
  final _form = GlobalKey<FormState>();
  final _kva = TextEditingController(text: "500");
  final _uk = TextEditingController(text: "5");
  final _length = TextEditingController(text: "30");
  final _breakerIn = TextEditingController(text: "16");
  final _rcd = TextEditingController(text: "");
  final _ra = TextEditingController(text: "");
  double _size = 2.5;
  double _peSize = 2.5;
  String _material = "Cu";
  String _insulation = "PVC";
  String _curve = "C";
  String _earthing = "TN";
  String _circuitType = "final";
  int _phases = 3;
  CalcResult? _result;
  String? _error;

  @override
  void dispose() {
    for (final c in [_kva, _uk, _length, _breakerIn, _rcd, _ra]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _num(String? v, AppStrings s) {
    if (v == null || v.trim().isEmpty) return s.t("err_required");
    if (double.tryParse(v.trim()) == null) return s.t("err_number");
    return null;
  }

  String? _optNum(String? v, AppStrings s) {
    if (v == null || v.trim().isEmpty) return null;
    if (double.tryParse(v.trim()) == null) return s.t("err_number");
    return null;
  }

  void _calculate(AppStrings s) {
    if (!_form.currentState!.validate()) return;
    try {
      final r = calculateEarthFaultLoop(
        phases: _phases,
        earthingSystem: _earthing,
        transformerKva: parseNum(_kva) ?? 0,
        ukPct: parseNum(_uk) ?? 0,
        lengthM: parseNum(_length) ?? 0,
        sizeMm2: _size,
        peSizeMm2: _peSize,
        material: _material,
        insulation: _insulation,
        breakerInA: parseNum(_breakerIn) ?? 0,
        breakerCurve: _curve,
        circuitType: _circuitType,
        rcdMa: parseNum(_rcd),
        earthElectrodeOhm: parseNum(_ra),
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

  Widget _choice<T>(String label, T value, List<DropdownMenuItem<T>> items,
      ValueChanged<T?> onChanged) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: DropdownButtonFormField<T>(
        initialValue: value,
        decoration: InputDecoration(
            labelText: label, border: const OutlineInputBorder()),
        items: items,
        onChanged: onChanged,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(s.t("calc_zs"))),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            NumberField(
                label: s.t("transformer_kva"),
                unit: "kVA",
                controller: _kva,
                validator: (v) => _num(v, s)),
            NumberField(
                label: s.t("uk_pct"),
                unit: "%",
                controller: _uk,
                validator: (v) => _num(v, s)),
            _choice<int>(s.t("phases"), _phases, [
              DropdownMenuItem(value: 1, child: Text(s.t("phases_1"))),
              DropdownMenuItem(value: 3, child: Text(s.t("phases_3"))),
            ], (v) => setState(() => _phases = v ?? 3)),
            _choice<String>(s.t("earthing_system"), _earthing, [
              const DropdownMenuItem(value: "TN", child: Text("TN")),
              const DropdownMenuItem(value: "TT", child: Text("TT")),
              const DropdownMenuItem(value: "IT", child: Text("IT")),
            ], (v) => setState(() => _earthing = v ?? "TN")),
            NumberField(
                label: s.t("length_m"),
                unit: "m",
                controller: _length,
                validator: (v) => _num(v, s)),
            _choice<double>(
                s.t("cable_size"),
                _size,
                standardSizes
                    .map((sz) => DropdownMenuItem(
                          value: sz,
                          child: Text("$sz mm2",
                              textDirection: TextDirection.ltr),
                        ))
                    .toList(),
                (v) => setState(() => _size = v ?? 2.5)),
            _choice<double>(
                s.t("pe_size"),
                _peSize,
                standardSizes
                    .map((sz) => DropdownMenuItem(
                          value: sz,
                          child: Text("$sz mm2",
                              textDirection: TextDirection.ltr),
                        ))
                    .toList(),
                (v) => setState(() => _peSize = v ?? 2.5)),
            _choice<String>(s.t("material"), _material, [
              DropdownMenuItem(value: "Cu", child: Text(s.t("mat_cu"))),
              DropdownMenuItem(value: "Al", child: Text(s.t("mat_al"))),
            ], (v) => setState(() => _material = v ?? "Cu")),
            _choice<String>(s.t("insulation"), _insulation, [
              const DropdownMenuItem(value: "PVC", child: Text("PVC")),
              const DropdownMenuItem(value: "XLPE", child: Text("XLPE")),
            ], (v) => setState(() => _insulation = v ?? "PVC")),
            NumberField(
                label: s.t("breaker_in"),
                unit: "A",
                controller: _breakerIn,
                validator: (v) => _num(v, s)),
            _choice<String>(s.t("breaker_curve"), _curve, [
              const DropdownMenuItem(value: "B", child: Text("B")),
              const DropdownMenuItem(value: "C", child: Text("C")),
              const DropdownMenuItem(value: "D", child: Text("D")),
            ], (v) => setState(() => _curve = v ?? "C")),
            _choice<String>(s.t("circuit_type"), _circuitType, [
              DropdownMenuItem(
                  value: "final", child: Text(s.t("circuit_final"))),
              DropdownMenuItem(
                  value: "distribution",
                  child: Text(s.t("circuit_distribution"))),
            ], (v) => setState(() => _circuitType = v ?? "final")),
            NumberField(
                label: s.t("rcd_ma"),
                unit: "mA",
                controller: _rcd,
                validator: (v) => _optNum(v, s)),
            NumberField(
                label: s.t("earth_electrode"),
                unit: "ohm",
                controller: _ra,
                validator: (v) => _optNum(v, s)),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => _calculate(s),
              child: Text(s.t("calculate")),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_error!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            if (_result != null) ...[
              const SizedBox(height: 16),
              ResultView(result: _result!, title: s.t("calc_zs")),
            ],
          ],
        ),
      ),
    );
  }
}
