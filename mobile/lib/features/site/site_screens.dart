import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";

import "../../core/calc/calc_result.dart";
import "../../core/calc/site_testing.dart";
import "../../core/l10n/app_strings.dart";
import "../calculators/widgets/number_field.dart";
import "../calculators/widgets/result_view.dart";

/// Phase 7 calculator screens: insulation resistance, earth fault
/// loop impedance, RCD test, earth electrode and continuity R1+R2.
/// Each form validates, runs the Dart mirror (site_testing.dart)
/// and shows the shared ResultView (values with pass/fail badges,
/// steps, warnings, clause refs, save-to-project, PDF export).

abstract class _SiteFormState<T extends ConsumerStatefulWidget>
    extends ConsumerState<T> {
  final formKey = GlobalKey<FormState>();
  CalcResult? result;
  String? error;

  String get titleKey;
  List<Widget> fields(AppStrings s);
  CalcResult compute(AppStrings s);
  List<TextEditingController> get controllers;

  @override
  void dispose() {
    for (final c in controllers) {
      c.dispose();
    }
    super.dispose();
  }

  String? requiredNum(String? v, AppStrings s) {
    if (v == null || v.trim().isEmpty) return s.t("err_required");
    if (double.tryParse(v.trim()) == null) return s.t("err_number");
    return null;
  }

  String? optionalNum(String? v, AppStrings s) {
    if (v == null || v.trim().isEmpty) return null;
    if (double.tryParse(v.trim()) == null) return s.t("err_number");
    return null;
  }

  double? opt(TextEditingController c) => parseNum(c);
  double req(TextEditingController c) => parseNum(c) ?? 0;

  Widget dropdown({
    required String label,
    required String value,
    required List<(String, String)> options,
    required void Function(String) onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: DropdownButtonFormField<String>(
        initialValue: value,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
        items: options
            .map((o) => DropdownMenuItem(value: o.$1, child: Text(o.$2)))
            .toList(),
        onChanged: (v) {
          if (v != null) onChanged(v);
        },
      ),
    );
  }

  void _calculate(AppStrings s) {
    if (!formKey.currentState!.validate()) return;
    try {
      setState(() {
        result = compute(s);
        error = null;
      });
    } on CalcValidationException catch (e) {
      setState(() {
        result = null;
        error = "${e.field}: ${e.message}";
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(s.t(titleKey))),
      body: Form(
        key: formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            ...fields(s),
            const SizedBox(height: 12),
            FilledButton.icon(
              icon: const Icon(Icons.calculate_outlined),
              label: Text(s.t("calculate")),
              onPressed: () => _calculate(s),
            ),
            if (error != null) ...[
              const SizedBox(height: 12),
              Card(
                color: Theme.of(context).colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(error!, textDirection: TextDirection.ltr),
                ),
              ),
            ],
            if (result != null) ...[
              const SizedBox(height: 16),
              ResultView(result: result!, title: s.t(titleKey)),
            ],
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Insulation resistance
// ---------------------------------------------------------------------------

class InsulationTestScreen extends ConsumerStatefulWidget {
  const InsulationTestScreen({super.key});
  @override
  ConsumerState<InsulationTestScreen> createState() =>
      _InsulationTestState();
}

class _InsulationTestState extends _SiteFormState<InsulationTestScreen> {
  final _measured = TextEditingController(text: "2.0");
  final _voltage = TextEditingController(text: "400");
  final _testVoltage = TextEditingController(text: "500");
  final _ambient = TextEditingController(text: "30");
  final _minOverride = TextEditingController();
  String _kind = "power";

  @override
  String get titleKey => "site_insulation";

  @override
  List<TextEditingController> get controllers =>
      [_measured, _voltage, _testVoltage, _ambient, _minOverride];

  @override
  List<Widget> fields(AppStrings s) => [
        NumberField(
          label: s.t("st_measured_mohm"),
          unit: "MOhm",
          controller: _measured,
          validator: (v) => requiredNum(v, s),
        ),
        NumberField(
          label: s.t("st_circuit_voltage"),
          unit: "V",
          controller: _voltage,
          validator: (v) => requiredNum(v, s),
        ),
        dropdown(
          label: s.t("st_circuit_kind"),
          value: _kind,
          options: [
            ("power", s.t("st_kind_power")),
            ("selv_pelv", s.t("st_kind_selv")),
          ],
          onChanged: (v) => setState(() => _kind = v),
        ),
        NumberField(
          label: s.t("st_test_voltage"),
          unit: "V",
          controller: _testVoltage,
          validator: (v) => optionalNum(v, s),
        ),
        NumberField(
          label: s.t("st_ambient_temp"),
          unit: "°C",
          controller: _ambient,
          validator: (v) => optionalNum(v, s),
        ),
        NumberField(
          label: s.t("st_min_override"),
          unit: "MOhm",
          controller: _minOverride,
          validator: (v) => optionalNum(v, s),
        ),
      ];

  @override
  CalcResult compute(AppStrings s) => calculateInsulationTest(
        measuredMohm: req(_measured),
        circuitVoltageV: req(_voltage),
        circuitKind: _kind,
        testVoltageV: opt(_testVoltage),
        ambientTempC: opt(_ambient),
        minRequiredMohm: opt(_minOverride),
      );
}

// ---------------------------------------------------------------------------
// Earth fault loop impedance
// ---------------------------------------------------------------------------

class LoopImpedanceTestScreen extends ConsumerStatefulWidget {
  const LoopImpedanceTestScreen({super.key});
  @override
  ConsumerState<LoopImpedanceTestScreen> createState() =>
      _LoopImpedanceTestState();
}

class _LoopImpedanceTestState
    extends _SiteFormState<LoopImpedanceTestScreen> {
  final _zs = TextEditingController(text: "0.8");
  final _u0 = TextEditingController(text: "230");
  final _in = TextEditingController(text: "16");
  final _rcdMa = TextEditingController(text: "30");
  String _curve = "C";
  String _device = "mcb";
  String _system = "TN";
  String _ctype = "final";

  @override
  String get titleKey => "site_loop";

  @override
  List<TextEditingController> get controllers => [_zs, _u0, _in, _rcdMa];

  @override
  List<Widget> fields(AppStrings s) => [
        NumberField(
          label: s.t("st_measured_zs"),
          unit: "Ω",
          controller: _zs,
          validator: (v) => requiredNum(v, s),
        ),
        NumberField(
          label: s.t("st_u0"),
          unit: "V",
          controller: _u0,
          validator: (v) => requiredNum(v, s),
        ),
        dropdown(
          label: s.t("st_device_type"),
          value: _device,
          options: [
            ("mcb", s.t("st_device_mcb")),
            ("rcd", s.t("st_device_rcd")),
          ],
          onChanged: (v) => setState(() => _device = v),
        ),
        if (_device == "mcb") ...[
          NumberField(
            label: s.t("val_in"),
            unit: "A",
            controller: _in,
            validator: (v) => requiredNum(v, s),
          ),
          dropdown(
            label: "Curve",
            value: _curve,
            options: const [("B", "B"), ("C", "C"), ("D", "D")],
            onChanged: (v) => setState(() => _curve = v),
          ),
        ] else
          NumberField(
            label: s.t("st_rcd_ma"),
            unit: "mA",
            controller: _rcdMa,
            validator: (v) => requiredNum(v, s),
          ),
        dropdown(
          label: s.t("st_earthing"),
          value: _system,
          options: const [("TN", "TN"), ("TT", "TT"), ("IT", "IT")],
          onChanged: (v) => setState(() => _system = v),
        ),
        dropdown(
          label: s.t("st_circuit_type"),
          value: _ctype,
          options: [
            ("final", s.t("st_final")),
            ("distribution", s.t("st_distribution")),
          ],
          onChanged: (v) => setState(() => _ctype = v),
        ),
      ];

  @override
  CalcResult compute(AppStrings s) => calculateLoopImpedanceTest(
        measuredZsOhm: req(_zs),
        u0V: req(_u0),
        breakerInA: req(_in),
        breakerCurve: _curve,
        deviceType: _device,
        rcdMa: opt(_rcdMa),
        earthingSystem: _system,
        circuitType: _ctype,
      );
}

// ---------------------------------------------------------------------------
// RCD test
// ---------------------------------------------------------------------------

class RcdTestScreen extends ConsumerStatefulWidget {
  const RcdTestScreen({super.key});
  @override
  ConsumerState<RcdTestScreen> createState() => _RcdTestState();
}

class _RcdTestState extends _SiteFormState<RcdTestScreen> {
  final _idn = TextEditingController(text: "30");
  final _t1 = TextEditingController(text: "180");
  final _t5 = TextEditingController(text: "25");
  final _ramp = TextEditingController(text: "22");
  String _type = "general";

  @override
  String get titleKey => "site_rcd";

  @override
  List<TextEditingController> get controllers => [_idn, _t1, _t5, _ramp];

  @override
  List<Widget> fields(AppStrings s) => [
        NumberField(
          label: s.t("st_rcd_ma"),
          unit: "mA",
          controller: _idn,
          validator: (v) => requiredNum(v, s),
        ),
        dropdown(
          label: s.t("st_rcd_type"),
          value: _type,
          options: [
            ("general", s.t("st_rcd_general")),
            ("s_type", s.t("st_rcd_stype")),
          ],
          onChanged: (v) => setState(() => _type = v),
        ),
        NumberField(
          label: s.t("st_trip_1x"),
          unit: "ms",
          controller: _t1,
          validator: (v) => optionalNum(v, s),
        ),
        NumberField(
          label: s.t("st_trip_5x"),
          unit: "ms",
          controller: _t5,
          validator: (v) => optionalNum(v, s),
        ),
        NumberField(
          label: s.t("st_ramp"),
          unit: "mA",
          controller: _ramp,
          validator: (v) => optionalNum(v, s),
        ),
      ];

  @override
  CalcResult compute(AppStrings s) => calculateRcdTest(
        idnMa: req(_idn),
        tripTime1xMs: opt(_t1),
        tripTime5xMs: opt(_t5),
        rampTripMa: opt(_ramp),
        rcdType: _type,
      );
}

// ---------------------------------------------------------------------------
// Earth electrode
// ---------------------------------------------------------------------------

class EarthElectrodeTestScreen extends ConsumerStatefulWidget {
  const EarthElectrodeTestScreen({super.key});
  @override
  ConsumerState<EarthElectrodeTestScreen> createState() =>
      _EarthElectrodeTestState();
}

class _EarthElectrodeTestState
    extends _SiteFormState<EarthElectrodeTestScreen> {
  final _ra = TextEditingController(text: "18");
  final _idn = TextEditingController(text: "30");
  final _target = TextEditingController();
  final _length = TextEditingController(text: "3");
  final _seasonal = TextEditingController(text: "1.0");

  @override
  String get titleKey => "site_earth";

  @override
  List<TextEditingController> get controllers =>
      [_ra, _idn, _target, _length, _seasonal];

  @override
  List<Widget> fields(AppStrings s) => [
        NumberField(
          label: s.t("st_measured_ra"),
          unit: "Ω",
          controller: _ra,
          validator: (v) => requiredNum(v, s),
        ),
        NumberField(
          label: s.t("st_rcd_ma"),
          unit: "mA",
          controller: _idn,
          validator: (v) => optionalNum(v, s),
        ),
        NumberField(
          label: s.t("st_target_ra"),
          unit: "Ω",
          controller: _target,
          validator: (v) => optionalNum(v, s),
        ),
        NumberField(
          label: s.t("st_electrode_length"),
          unit: "m",
          controller: _length,
          validator: (v) => optionalNum(v, s),
        ),
        NumberField(
          label: s.t("st_seasonal"),
          unit: "x",
          controller: _seasonal,
          validator: (v) => requiredNum(v, s),
        ),
      ];

  @override
  CalcResult compute(AppStrings s) => calculateEarthElectrodeTest(
        measuredRaOhm: req(_ra),
        idnMa: opt(_idn),
        targetRaOhm: opt(_target),
        electrodeLengthM: opt(_length),
        seasonalFactor: req(_seasonal),
      );
}

// ---------------------------------------------------------------------------
// Continuity R1+R2
// ---------------------------------------------------------------------------

class ContinuityTestScreen extends ConsumerStatefulWidget {
  const ContinuityTestScreen({super.key});
  @override
  ConsumerState<ContinuityTestScreen> createState() =>
      _ContinuityTestState();
}

class _ContinuityTestState extends _SiteFormState<ContinuityTestScreen> {
  final _length = TextEditingController(text: "30");
  final _phase = TextEditingController(text: "2.5");
  final _cpc = TextEditingController(text: "1.5");
  final _temp = TextEditingController(text: "20");
  final _measured = TextEditingController(text: "0.58");
  final _ze = TextEditingController(text: "0.35");
  final _in = TextEditingController(text: "16");
  String _material = "Cu";
  String _insulation = "PVC";
  String _curve = "C";

  @override
  String get titleKey => "site_continuity";

  @override
  List<TextEditingController> get controllers =>
      [_length, _phase, _cpc, _temp, _measured, _ze, _in];

  @override
  List<Widget> fields(AppStrings s) => [
        NumberField(
          label: s.t("st_length"),
          unit: "m",
          controller: _length,
          validator: (v) => requiredNum(v, s),
        ),
        NumberField(
          label: s.t("st_phase_size"),
          unit: "mm²",
          controller: _phase,
          validator: (v) => requiredNum(v, s),
        ),
        NumberField(
          label: s.t("st_cpc_size"),
          unit: "mm²",
          controller: _cpc,
          validator: (v) => requiredNum(v, s),
        ),
        dropdown(
          label: s.t("val_rho"),
          value: _material,
          options: const [("Cu", "Cu"), ("Al", "Al")],
          onChanged: (v) => setState(() => _material = v),
        ),
        dropdown(
          label: "Insulation",
          value: _insulation,
          options: const [("PVC", "PVC"), ("XLPE", "XLPE")],
          onChanged: (v) => setState(() => _insulation = v),
        ),
        NumberField(
          label: s.t("st_test_temp"),
          unit: "°C",
          controller: _temp,
          validator: (v) => requiredNum(v, s),
        ),
        NumberField(
          label: s.t("st_measured_ohm"),
          unit: "Ω",
          controller: _measured,
          validator: (v) => optionalNum(v, s),
        ),
        NumberField(
          label: s.t("st_ze"),
          unit: "Ω",
          controller: _ze,
          validator: (v) => optionalNum(v, s),
        ),
        NumberField(
          label: s.t("val_in"),
          unit: "A",
          controller: _in,
          validator: (v) => optionalNum(v, s),
        ),
        dropdown(
          label: "Curve",
          value: _curve,
          options: const [("B", "B"), ("C", "C"), ("D", "D")],
          onChanged: (v) => setState(() => _curve = v),
        ),
      ];

  @override
  CalcResult compute(AppStrings s) => calculateContinuityR1R2(
        lengthM: req(_length),
        phaseSizeMm2: req(_phase),
        cpcSizeMm2: req(_cpc),
        material: _material,
        insulation: _insulation,
        testTempC: req(_temp),
        measuredOhm: opt(_measured),
        zeOhm: opt(_ze),
        breakerInA: opt(_in),
        breakerCurve: _curve,
      );
}
