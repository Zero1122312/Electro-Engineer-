import "package:flutter/material.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";

import "../../core/calc/calc_result.dart";
import "../../core/calc/photometry.dart";
import "../../core/l10n/app_strings.dart";
import "../calculators/widgets/number_field.dart";
import "../calculators/widgets/result_view.dart";
import "widgets/room_fields.dart";

/// Daylighting screen (Phase 13): split-flux daylight factor with
/// sky/external/internal components and the LENI energy indicator.
/// Save-to-project and PDF come from [ResultView].
class DaylightScreen extends ConsumerStatefulWidget {
  const DaylightScreen({super.key});

  @override
  ConsumerState<DaylightScreen> createState() => _DaylightScreenState();
}

class _DaylightScreenState extends ConsumerState<DaylightScreen> {
  final _form = GlobalKey<FormState>();
  final _length = TextEditingController(text: "6");
  final _width = TextEditingController(text: "4");
  final _ceiling = TextEditingController(text: "3.2");
  final _windowArea = TextEditingController(text: "4.5");
  final _windowHeight = TextEditingController(text: "1.5");
  final _transmittance = TextEditingController(text: "0.7");
  final _skyAngle = TextEditingController(text: "65");
  final _mf = TextEditingController(text: "0.9");
  final _obstructionRefl = TextEditingController(text: "0.2");
  final _targetDf = TextEditingController(text: "2.0");
  final _installedPower = TextEditingController();
  final _annualHours = TextEditingController(text: "2500");
  final _occupancy = TextEditingController(text: "0.9");
  String _windowWall = "length";
  String _reflectance = "70/50/20";
  CalcResult? _result;
  String? _error;

  @override
  void dispose() {
    for (final c in [
      _length,
      _width,
      _ceiling,
      _windowArea,
      _windowHeight,
      _transmittance,
      _skyAngle,
      _mf,
      _obstructionRefl,
      _targetDf,
      _installedPower,
      _annualHours,
      _occupancy,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _optionalNumValidator(String? v, AppStrings s) {
    if (v == null || v.trim().isEmpty) return null;
    if (double.tryParse(v.trim()) == null) return s.t("err_number");
    return null;
  }

  void _calculate(AppStrings s) {
    if (!_form.currentState!.validate()) return;
    try {
      final result = calculateDaylight(
        lengthM: parseNum(_length) ?? 0,
        widthM: parseNum(_width) ?? 0,
        ceilingM: parseNum(_ceiling) ?? 0,
        windowAreaM2: parseNum(_windowArea) ?? 0,
        windowWall: _windowWall,
        windowHeightM: parseNum(_windowHeight) ?? 1.5,
        glazingTransmittance: parseNum(_transmittance) ?? 0.7,
        visibleSkyAngleDeg: parseNum(_skyAngle) ?? 65,
        maintenanceFactor: parseNum(_mf) ?? 0.9,
        reflectanceSet: _reflectance,
        obstructionReflectance: parseNum(_obstructionRefl) ?? 0.2,
        targetDfPct: parseNum(_targetDf) ?? 2.0,
        installedPowerW: parseNum(_installedPower),
        annualHours: parseNum(_annualHours) ?? 2500,
        occupancyFactor: parseNum(_occupancy) ?? 0.9,
      );
      setState(() {
        _result = result;
        _error = null;
      });
    } on CalcValidationException catch (e) {
      setState(() {
        _result = null;
        _error = "${s.t(e.messageKey)} (${e.field}) — ${e.message}";
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final theme = Theme.of(context);
    final result = _result;
    final dfAvg = result?.values["df_avg_pct"];
    final dfMin = result?.values["df_min_est_pct"] ??
        result?.values["df_min_pct"];
    final leni = result?.values["leni_kwh_m2_yr"];

    return Scaffold(
      appBar: AppBar(title: Text(s.t("daylight_title"))),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            NumberField(
                label: s.t("room_length"),
                unit: "m",
                controller: _length,
                validator: (v) => numValidator(v, s)),
            NumberField(
                label: s.t("room_width"),
                unit: "m",
                controller: _width,
                validator: (v) => numValidator(v, s)),
            NumberField(
                label: s.t("ceiling_h"),
                unit: "m",
                controller: _ceiling,
                validator: (v) => numValidator(v, s)),
            NumberField(
                label: s.t("daylight_window_area"),
                unit: "m²",
                controller: _windowArea,
                validator: (v) => numValidator(v, s)),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: DropdownButtonFormField<String>(
                value: _windowWall,
                decoration: InputDecoration(
                  labelText: s.t("daylight_window_wall"),
                  border: const OutlineInputBorder(),
                ),
                items: [
                  DropdownMenuItem(
                      value: "length", child: Text(s.t("daylight_wall_length"))),
                  DropdownMenuItem(
                      value: "width", child: Text(s.t("daylight_wall_width"))),
                ],
                onChanged: (v) => setState(() => _windowWall = v ?? "length"),
              ),
            ),
            NumberField(
                label: s.t("daylight_window_height"),
                unit: "m",
                controller: _windowHeight,
                validator: (v) => numValidator(v, s)),
            NumberField(
                label: s.t("daylight_transmittance"),
                unit: "",
                controller: _transmittance,
                validator: (v) => numValidator(v, s)),
            NumberField(
                label: s.t("daylight_sky_angle"),
                unit: "°",
                controller: _skyAngle,
                validator: (v) => numValidator(v, s)),
            NumberField(
                label: s.t("mf"),
                unit: "",
                controller: _mf,
                validator: (v) => numValidator(v, s)),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: DropdownButtonFormField<String>(
                value: _reflectance,
                decoration: InputDecoration(
                  labelText: s.t("reflectance"),
                  border: const OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: "70/50/20", child: Text("70/50/20")),
                  DropdownMenuItem(value: "50/30/20", child: Text("50/30/20")),
                  DropdownMenuItem(value: "30/10/10", child: Text("30/10/10")),
                ],
                onChanged: (v) => setState(() => _reflectance = v ?? "70/50/20"),
              ),
            ),
            NumberField(
                label: s.t("daylight_obstruction_refl"),
                unit: "",
                controller: _obstructionRefl,
                validator: (v) => numValidator(v, s)),
            NumberField(
                label: s.t("daylight_target_df"),
                unit: "%",
                controller: _targetDf,
                validator: (v) => numValidator(v, s)),
            NumberField(
                label: s.t("daylight_installed_power"),
                unit: "W",
                controller: _installedPower,
                validator: (v) => _optionalNumValidator(v, s)),
            NumberField(
                label: s.t("daylight_annual_hours"),
                unit: "h",
                controller: _annualHours,
                validator: (v) => numValidator(v, s)),
            NumberField(
                label: s.t("daylight_occupancy"),
                unit: "",
                controller: _occupancy,
                validator: (v) => numValidator(v, s)),
            const SizedBox(height: 8),
            FilledButton(
              key: const Key("daylight_calculate"),
              onPressed: () => _calculate(s),
              child: Text(s.t("calculate")),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_error!,
                    style: TextStyle(color: theme.colorScheme.error)),
              ),
            if (result != null) ...[
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (dfAvg != null)
                    Chip(
                      key: const Key("daylight_df_avg"),
                      avatar: const Icon(Icons.wb_sunny, size: 16),
                      label: Text(
                        "${s.t("daylight_df_avg")}: ${dfAvg.toStringAsFixed(2)}%",
                        textDirection: TextDirection.ltr,
                      ),
                    ),
                  if (dfMin != null)
                    Chip(
                      label: Text(
                        "${s.t("daylight_df_min")}: ${dfMin.toStringAsFixed(2)}%",
                        textDirection: TextDirection.ltr,
                      ),
                    ),
                  if (leni != null)
                    Chip(
                      key: const Key("daylight_leni"),
                      avatar: const Icon(Icons.bolt, size: 16),
                      label: Text(
                        "${s.t("daylight_leni")}: ${leni.toStringAsFixed(1)} kWh/m²·yr",
                        textDirection: TextDirection.ltr,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              ResultView(result: result, title: s.t("daylight_title")),
            ],
          ],
        ),
      ),
    );
  }
}
