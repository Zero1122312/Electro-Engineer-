import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "../../core/calc/cable_sizing.dart";
import "../../core/calc/calc_result.dart";
import "../../core/l10n/app_strings.dart";
import "widgets/number_field.dart";
import "widgets/result_view.dart";

class CableSizingScreen extends ConsumerStatefulWidget {
  const CableSizingScreen({super.key});
  @override
  ConsumerState<CableSizingScreen> createState() => _CableSizingScreenState();
}

class _CableSizingScreenState extends ConsumerState<CableSizingScreen> {
  final _form = GlobalKey<FormState>();
  final _power = TextEditingController(text: "15");
  final _current = TextEditingController(text: "25");
  final _voltage = TextEditingController(text: "400");
  final _pf = TextEditingController(text: "0.85");
  final _ambient = TextEditingController(text: "40");
  final _grouped = TextEditingController(text: "1");
  final _length = TextEditingController(text: "30");
  final _limit = TextEditingController(text: "5");
  final _scKa = TextEditingController();
  final _scTime = TextEditingController();
  bool _byPower = true;
  int _phases = 3;
  String _material = "Cu";
  String _insulation = "PVC";
  String _reference = "elsewedy_eg"; // approved default (Mohamed, 2026-12-04)
  String _installation = "free_air";
  CalcResult? _result;
  String? _error;

  @override
  void dispose() {
    for (final c in [
      _power, _current, _voltage, _pf, _ambient, _grouped, _length, _limit,
      _scKa, _scTime
    ]) {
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
      final scText = _scKa.text.trim();
      final tText = _scTime.text.trim();
      final r = calculateCableSizing(
        powerKw: _byPower ? parseNum(_power) : null,
        currentA: _byPower ? null : parseNum(_current),
        phases: _phases,
        voltageV: parseNum(_voltage) ?? 0,
        pf: parseNum(_pf) ?? 0,
        material: _material,
        insulation: _insulation,
        ambientC: parseNum(_ambient) ?? 0,
        groupedCircuits: int.tryParse(_grouped.text.trim()) ?? 0,
        lengthM: parseNum(_length) ?? 0,
        vdLimitPercent: parseNum(_limit) ?? 5,
        shortCircuitKa: scText.isEmpty ? null : double.tryParse(scText),
        faultTimeS: tText.isEmpty ? null : double.tryParse(tText),
        reference: _reference,
        installation: _installation,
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
      appBar: AppBar(title: Text(s.t("calc_cable"))),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SegmentedButton<bool>(
              segments: [
                ButtonSegment(value: true, label: Text(s.t("input_mode_power"))),
                ButtonSegment(
                    value: false, label: Text(s.t("input_mode_current"))),
              ],
              selected: {_byPower},
              onSelectionChanged: (v) => setState(() => _byPower = v.first),
            ),
            if (_byPower)
              NumberField(
                  label: s.t("power_kw"),
                  unit: "kW",
                  controller: _power,
                  validator: (v) => _num(v, s))
            else
              NumberField(
                  label: s.t("current_a"),
                  unit: "A",
                  controller: _current,
                  validator: (v) => _num(v, s)),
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
            DropdownButtonFormField<String>(
              initialValue: _insulation,
              decoration: InputDecoration(
                  labelText: s.t("insulation"),
                  border: const OutlineInputBorder()),
              items: [
                DropdownMenuItem(value: "PVC", child: Text(s.t("ins_pvc"))),
                DropdownMenuItem(value: "XLPE", child: Text(s.t("ins_xlpe"))),
              ],
              onChanged: (v) => setState(() => _insulation = v ?? "PVC"),
            ),
            DropdownButtonFormField<String>(
              initialValue: _reference,
              decoration: InputDecoration(
                  labelText: s.t("cable_reference"),
                  border: const OutlineInputBorder()),
              items: [
                DropdownMenuItem(
                    value: "iec_typical", child: Text(s.t("ref_iec_typical"))),
                DropdownMenuItem(
                    value: "elsewedy_eg", child: Text(s.t("ref_elsewedy_eg"))),
              ],
              onChanged: (v) => setState(() => _reference = v ?? "elsewedy_eg"),
            ),
            if (_reference == "elsewedy_eg") ...[
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: _installation,
                decoration: InputDecoration(
                    labelText: s.t("installation"),
                    border: const OutlineInputBorder()),
                items: [
                  DropdownMenuItem(
                      value: "free_air", child: Text(s.t("inst_free_air"))),
                  DropdownMenuItem(
                      value: "ground", child: Text(s.t("inst_ground"))),
                  DropdownMenuItem(
                      value: "duct", child: Text(s.t("inst_duct"))),
                ],
                onChanged: (v) =>
                    setState(() => _installation = v ?? "free_air"),
              ),
            ],
            NumberField(
                label: s.t("ambient"),
                unit: "C",
                controller: _ambient,
                validator: (v) => _num(v, s)),
            NumberField(
                label: s.t("grouped"),
                unit: "",
                controller: _grouped,
                allowDecimal: false,
                validator: (v) => _num(v, s)),
            NumberField(
                label: s.t("length_m"),
                unit: "m",
                controller: _length,
                validator: (v) => _num(v, s)),
            NumberField(
                label: s.t("vd_limit"),
                unit: "%",
                controller: _limit,
                validator: (v) => _num(v, s)),
            NumberField(
                label: s.t("sc_ka"), unit: "kA", controller: _scKa),
            NumberField(
                label: s.t("sc_time"), unit: "s", controller: _scTime),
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
              ResultView(result: _result!, title: s.t("calc_cable")),
            ],
          ],
        ),
      ),
    );
  }
}
