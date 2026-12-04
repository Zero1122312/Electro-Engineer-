import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";

import "../../core/calc/calc_result.dart";
import "../../core/calc/power_design.dart";
import "../../core/l10n/app_strings.dart";
import "../calculators/widgets/number_field.dart";
import "../calculators/widgets/result_view.dart";

/// Phase 5 calculator screens: transformer, generator, UPS, PF
/// correction and earthing. Each form validates, runs the Dart mirror
/// (power_design.dart) and shows the shared ResultView (values, steps,
/// warnings, clause refs, save-to-project, PDF export).

abstract class _PowerFormState<T extends ConsumerStatefulWidget>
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
// Transformer
// ---------------------------------------------------------------------------

class TransformerScreen extends ConsumerStatefulWidget {
  const TransformerScreen({super.key});
  @override
  ConsumerState<TransformerScreen> createState() => _TransformerState();
}

class _TransformerState extends _PowerFormState<TransformerScreen> {
  final _kva = TextEditingController(text: "400");
  final _kw = TextEditingController();
  final _pf = TextEditingController(text: "0.9");
  final _target = TextEditingController(text: "0.8");
  final _voltage = TextEditingController(text: "400");
  final _growth = TextEditingController(text: "0");
  final _units = TextEditingController(text: "1");
  final _uk = TextEditingController();
  final _lf = TextEditingController(text: "0.6");
  final _hours = TextEditingController(text: "8760");

  @override
  String get titleKey => "power_transformer";
  @override
  List<TextEditingController> get controllers =>
      [_kva, _kw, _pf, _target, _voltage, _growth, _units, _uk, _lf, _hours];

  @override
  List<Widget> fields(AppStrings s) => [
        NumberField(label: s.t("pw_demand_kva"), unit: "kVA", controller: _kva,
            validator: (v) => optionalNum(v, s)),
        NumberField(label: s.t("pw_demand_kw"), unit: "kW", controller: _kw,
            validator: (v) => optionalNum(v, s)),
        NumberField(label: s.t("pw_pf"), unit: "", controller: _pf,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("pw_loading_target"), unit: "", controller: _target,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("pw_voltage"), unit: "V", controller: _voltage,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("pw_growth"), unit: "%", controller: _growth,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("pw_units"), unit: "", controller: _units,
            validator: (v) => requiredNum(v, s), allowDecimal: false),
        NumberField(label: s.t("pw_uk"), unit: "%", controller: _uk,
            validator: (v) => optionalNum(v, s)),
        NumberField(label: s.t("pw_load_factor"), unit: "", controller: _lf,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("pw_hours"), unit: "h", controller: _hours,
            validator: (v) => requiredNum(v, s)),
      ];

  @override
  CalcResult compute(AppStrings s) => calculateTransformerSizing(
        demandKva: opt(_kva),
        demandKw: opt(_kw),
        pf: req(_pf),
        loadingTarget: req(_target),
        voltageV: req(_voltage),
        futureGrowthPct: req(_growth),
        parallelUnits: int.tryParse(_units.text.trim()) ?? 1,
        ukPct: opt(_uk),
        loadFactor: req(_lf),
        operatingHours: req(_hours),
      );
}

// ---------------------------------------------------------------------------
// Generator
// ---------------------------------------------------------------------------

class GeneratorScreen extends ConsumerStatefulWidget {
  const GeneratorScreen({super.key});
  @override
  ConsumerState<GeneratorScreen> createState() => _GeneratorState();
}

class _GeneratorState extends _PowerFormState<GeneratorScreen> {
  final _kw = TextEditingController(text: "100");
  final _pf = TextEditingController(text: "0.8");
  final _motorKw = TextEditingController(text: "30");
  final _motorPf = TextEditingController(text: "0.85");
  final _motorEff = TextEditingController(text: "0.9");
  final _target = TextEditingController(text: "0.85");
  final _tank = TextEditingController(text: "500");
  String _method = "dol";

  @override
  String get titleKey => "power_generator";
  @override
  List<TextEditingController> get controllers =>
      [_kw, _pf, _motorKw, _motorPf, _motorEff, _target, _tank];

  @override
  List<Widget> fields(AppStrings s) => [
        NumberField(label: s.t("pw_running_kw"), unit: "kW", controller: _kw,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("pw_running_pf"), unit: "", controller: _pf,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("pw_motor_kw"), unit: "kW", controller: _motorKw,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("pw_motor_pf"), unit: "", controller: _motorPf,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("pw_motor_eff"), unit: "", controller: _motorEff,
            validator: (v) => requiredNum(v, s)),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: DropdownButtonFormField<String>(
            initialValue: _method,
            decoration: InputDecoration(
              labelText: s.t("pw_start_method"),
              border: const OutlineInputBorder(),
            ),
            items: [
              DropdownMenuItem(value: "dol", child: Text(s.t("pw_start_dol"))),
              DropdownMenuItem(
                  value: "star_delta", child: Text(s.t("pw_start_star_delta"))),
              DropdownMenuItem(
                  value: "soft_start", child: Text(s.t("pw_start_soft"))),
              DropdownMenuItem(value: "vsd", child: Text(s.t("pw_start_vsd"))),
            ],
            onChanged: (v) => setState(() => _method = v ?? "dol"),
          ),
        ),
        NumberField(label: s.t("pw_loading_target"), unit: "", controller: _target,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("pw_tank"), unit: "L", controller: _tank,
            validator: (v) => optionalNum(v, s)),
      ];

  @override
  CalcResult compute(AppStrings s) => calculateGeneratorSizing(
        runningKw: req(_kw),
        runningPf: req(_pf),
        largestMotorKw: req(_motorKw),
        motorPf: req(_motorPf),
        motorEfficiency: req(_motorEff),
        startMethod: _method,
        loadingTarget: req(_target),
        tankLitres: opt(_tank),
      );
}

// ---------------------------------------------------------------------------
// UPS
// ---------------------------------------------------------------------------

class UpsScreen extends ConsumerStatefulWidget {
  const UpsScreen({super.key});
  @override
  ConsumerState<UpsScreen> createState() => _UpsState();
}

class _UpsState extends _PowerFormState<UpsScreen> {
  final _kw = TextEditingController(text: "18");
  final _pf = TextEditingController(text: "0.9");
  final _autonomy = TextEditingController(text: "15");
  final _voltage = TextEditingController(text: "192");
  final _eff = TextEditingController(text: "0.92");
  final _dis = TextEditingController(text: "0.85");
  final _aging = TextEditingController(text: "0.8");
  final _temp = TextEditingController(text: "1.0");
  final _maxLoad = TextEditingController(text: "0.8");

  @override
  String get titleKey => "power_ups";
  @override
  List<TextEditingController> get controllers =>
      [_kw, _pf, _autonomy, _voltage, _eff, _dis, _aging, _temp, _maxLoad];

  @override
  List<Widget> fields(AppStrings s) => [
        NumberField(label: s.t("pw_load_kw"), unit: "kW", controller: _kw,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("pw_load_pf"), unit: "", controller: _pf,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("pw_autonomy"), unit: "min", controller: _autonomy,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("pw_battery_v"), unit: "V", controller: _voltage,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("pw_inv_eff"), unit: "", controller: _eff,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("pw_discharge_factor"), unit: "", controller: _dis,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("pw_aging_factor"), unit: "", controller: _aging,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("pw_temp_factor"), unit: "", controller: _temp,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("pw_max_loading"), unit: "", controller: _maxLoad,
            validator: (v) => requiredNum(v, s)),
      ];

  @override
  CalcResult compute(AppStrings s) => calculateUpsSizing(
        loadKw: req(_kw),
        loadPf: req(_pf),
        autonomyMin: req(_autonomy),
        batteryVoltageV: req(_voltage),
        inverterEfficiency: req(_eff),
        dischargeFactor: req(_dis),
        agingFactor: req(_aging),
        temperatureFactor: req(_temp),
        maxLoading: req(_maxLoad),
      );
}

// ---------------------------------------------------------------------------
// PF correction
// ---------------------------------------------------------------------------

class PfCorrectionScreen extends ConsumerStatefulWidget {
  const PfCorrectionScreen({super.key});
  @override
  ConsumerState<PfCorrectionScreen> createState() => _PfState();
}

class _PfState extends _PowerFormState<PfCorrectionScreen> {
  final _kw = TextEditingController(text: "100");
  final _pf1 = TextEditingController(text: "0.75");
  final _pf2 = TextEditingController(text: "0.95");
  final _voltage = TextEditingController(text: "400");
  final _step = TextEditingController();
  final _ssc = TextEditingController(text: "10000");
  int _phases = 3;
  bool _harmonics = false;

  @override
  String get titleKey => "power_pf";
  @override
  List<TextEditingController> get controllers =>
      [_kw, _pf1, _pf2, _voltage, _step, _ssc];

  @override
  List<Widget> fields(AppStrings s) => [
        NumberField(label: s.t("pw_load_kw"), unit: "kW", controller: _kw,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("pw_pf_initial"), unit: "", controller: _pf1,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("pw_pf_target"), unit: "", controller: _pf2,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("pw_voltage"), unit: "V", controller: _voltage,
            validator: (v) => requiredNum(v, s)),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: SegmentedButton<int>(
            segments: [
              ButtonSegment(value: 3, label: Text(s.t("panel_3ph"))),
              ButtonSegment(value: 1, label: Text(s.t("panel_1ph"))),
            ],
            selected: {_phases},
            onSelectionChanged: (v) => setState(() => _phases = v.first),
          ),
        ),
        NumberField(label: s.t("pw_step_kvar"), unit: "kvar", controller: _step,
            validator: (v) => optionalNum(v, s)),
        NumberField(label: s.t("pw_ssc_kva"), unit: "kVA", controller: _ssc,
            validator: (v) => optionalNum(v, s)),
        SwitchListTile(
          title: Text(s.t("pw_harmonics")),
          value: _harmonics,
          onChanged: (v) => setState(() => _harmonics = v),
        ),
      ];

  @override
  CalcResult compute(AppStrings s) => calculatePfCorrection(
        loadKw: req(_kw),
        pfInitial: req(_pf1),
        pfTarget: req(_pf2),
        voltageV: req(_voltage),
        phases: _phases,
        stepKvar: opt(_step),
        shortCircuitKva: opt(_ssc),
        harmonicsPresent: _harmonics,
      );
}

// ---------------------------------------------------------------------------
// Earthing
// ---------------------------------------------------------------------------

class EarthingScreen extends ConsumerStatefulWidget {
  const EarthingScreen({super.key});
  @override
  ConsumerState<EarthingScreen> createState() => _EarthingState();
}

class _EarthingState extends _PowerFormState<EarthingScreen> {
  final _rho = TextEditingController(text: "100");
  final _length = TextEditingController(text: "3");
  final _dia = TextEditingController(text: "16");
  final _count = TextEditingController(text: "4");
  final _spacing = TextEditingController();
  final _target = TextEditingController(text: "10");
  final _rcd = TextEditingController(text: "30");
  final _plate = TextEditingController();
  final _gridArea = TextEditingController();
  final _gridLength = TextEditingController();
  final _gridDepth = TextEditingController(text: "0.5");
  String _system = "TT";

  @override
  String get titleKey => "power_earthing";
  @override
  List<TextEditingController> get controllers => [
        _rho, _length, _dia, _count, _spacing, _target, _rcd, _plate,
        _gridArea, _gridLength, _gridDepth
      ];

  @override
  List<Widget> fields(AppStrings s) => [
        NumberField(label: s.t("pw_soil_rho"), unit: "Ω·m", controller: _rho,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("pw_rod_length"), unit: "m", controller: _length,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("pw_rod_dia"), unit: "mm", controller: _dia,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("pw_rod_count"), unit: "", controller: _count,
            validator: (v) => requiredNum(v, s), allowDecimal: false),
        NumberField(label: s.t("pw_rod_spacing"), unit: "m", controller: _spacing,
            validator: (v) => optionalNum(v, s)),
        NumberField(label: s.t("pw_target_ohm"), unit: "Ω", controller: _target,
            validator: (v) => optionalNum(v, s)),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: "TN", label: Text("TN")),
              ButtonSegment(value: "TT", label: Text("TT")),
              ButtonSegment(value: "IT", label: Text("IT")),
            ],
            selected: {_system},
            onSelectionChanged: (v) => setState(() => _system = v.first),
          ),
        ),
        NumberField(label: s.t("pw_rcd_ma"), unit: "mA", controller: _rcd,
            validator: (v) => optionalNum(v, s)),
        NumberField(label: s.t("pw_plate_area"), unit: "m²", controller: _plate,
            validator: (v) => optionalNum(v, s)),
        NumberField(label: s.t("pw_grid_area"), unit: "m²", controller: _gridArea,
            validator: (v) => optionalNum(v, s)),
        NumberField(label: s.t("pw_grid_length"), unit: "m", controller: _gridLength,
            validator: (v) => optionalNum(v, s)),
        NumberField(label: s.t("pw_grid_depth"), unit: "m", controller: _gridDepth,
            validator: (v) => requiredNum(v, s)),
      ];

  @override
  CalcResult compute(AppStrings s) => calculateEarthing(
        soilResistivityOhmM: req(_rho),
        rodLengthM: req(_length),
        rodDiameterMm: req(_dia),
        rodCount: int.tryParse(_count.text.trim()) ?? 1,
        rodSpacingM: opt(_spacing),
        targetOhm: opt(_target),
        earthingSystem: _system,
        rcdMa: opt(_rcd),
        plateAreaM2: opt(_plate),
        gridAreaM2: opt(_gridArea),
        gridLengthM: opt(_gridLength),
        gridDepthM: req(_gridDepth),
      );
}
