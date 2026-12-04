import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "../../core/calc/calc_result.dart";
import "../../core/calc/lighting.dart";
import "../../core/l10n/app_strings.dart";
import "widgets/number_field.dart";
import "widgets/result_view.dart";

class LightingScreen extends ConsumerStatefulWidget {
  const LightingScreen({super.key});
  @override
  ConsumerState<LightingScreen> createState() => _LightingScreenState();
}

class _LightingScreenState extends ConsumerState<LightingScreen> {
  final _form = GlobalKey<FormState>();
  final _length = TextEditingController(text: "6");
  final _width = TextEditingController(text: "4");
  final _ceiling = TextEditingController(text: "3.2");
  final _workplane = TextEditingController(text: "0.8");
  final _lux = TextEditingController(text: "300");
  final _lumens = TextEditingController(text: "3200");
  final _watts = TextEditingController(text: "32");
  final _mf = TextEditingController(text: "0.8");
  final _shr = TextEditingController(text: "1.5");
  String _refl = "70/50/20";
  CalcResult? _result;
  String? _error;

  @override
  void dispose() {
    for (final c in [
      _length, _width, _ceiling, _workplane, _lux, _lumens, _watts, _mf, _shr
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
      final r = calculateLighting(
        lengthM: parseNum(_length) ?? 0,
        widthM: parseNum(_width) ?? 0,
        ceilingM: parseNum(_ceiling) ?? 0,
        workplaneM: parseNum(_workplane) ?? 0,
        targetLux: parseNum(_lux) ?? 0,
        lumens: parseNum(_lumens) ?? 0,
        watts: parseNum(_watts) ?? 0,
        maintenanceFactor: parseNum(_mf) ?? 0,
        reflectanceSet: _refl,
        shrMax: parseNum(_shr) ?? 1.5,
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
      appBar: AppBar(title: Text(s.t("calc_lighting"))),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            NumberField(
                label: s.t("room_length"),
                unit: "m",
                controller: _length,
                validator: (v) => _num(v, s)),
            NumberField(
                label: s.t("room_width"),
                unit: "m",
                controller: _width,
                validator: (v) => _num(v, s)),
            NumberField(
                label: s.t("ceiling_h"),
                unit: "m",
                controller: _ceiling,
                validator: (v) => _num(v, s)),
            NumberField(
                label: s.t("workplane_h"),
                unit: "m",
                controller: _workplane,
                validator: (v) => _num(v, s)),
            NumberField(
                label: s.t("target_lux"),
                unit: "lx",
                controller: _lux,
                validator: (v) => _num(v, s)),
            NumberField(
                label: s.t("lumens"),
                unit: "lm",
                controller: _lumens,
                validator: (v) => _num(v, s)),
            NumberField(
                label: s.t("lum_watts"),
                unit: "W",
                controller: _watts,
                validator: (v) => _num(v, s)),
            NumberField(
                label: s.t("mf"),
                unit: "",
                controller: _mf,
                validator: (v) => _num(v, s)),
            DropdownButtonFormField<String>(
              initialValue: _refl,
              decoration: InputDecoration(
                  labelText: s.t("reflectance"),
                  border: const OutlineInputBorder()),
              items: const [
                DropdownMenuItem(value: "70/50/20", child: Text("70/50/20")),
                DropdownMenuItem(value: "50/30/20", child: Text("50/30/20")),
                DropdownMenuItem(value: "30/10/10", child: Text("30/10/10")),
              ],
              onChanged: (v) => setState(() => _refl = v ?? "70/50/20"),
            ),
            NumberField(
                label: s.t("shr_max"),
                unit: "",
                controller: _shr,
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
              ResultView(result: _result!, title: s.t("calc_lighting")),
            ],
          ],
        ),
      ),
    );
  }
}
