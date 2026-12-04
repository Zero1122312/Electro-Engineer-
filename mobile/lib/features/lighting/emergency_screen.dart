import "package:flutter/material.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";

import "../../core/calc/calc_result.dart";
import "../../core/l10n/app_strings.dart";
import "../../core/lighting/lighting_design.dart";
import "../../core/lighting/luminaire_models.dart";
import "../../core/lighting/luminaire_seed.dart";
import "../calculators/widgets/number_field.dart";
import "../calculators/widgets/result_view.dart";
import "widgets/room_fields.dart";
import "widgets/route_chart.dart";

/// Emergency escape-route lighting checker (Phase 3, EN 1838 guidance).
class EmergencyScreen extends ConsumerStatefulWidget {
  const EmergencyScreen({super.key});
  @override
  ConsumerState<EmergencyScreen> createState() => _EmergencyScreenState();
}

class _EmergencyScreenState extends ConsumerState<EmergencyScreen> {
  final _form = GlobalKey<FormState>();
  final _routeLength = TextEditingController(text: "20");
  final _routeWidth = TextEditingController(text: "1.8");
  final _mountingHeight = TextEditingController(text: "2.6");
  final _spacing = TextEditingController(text: "5");
  final _minLux = TextEditingController(text: "1");
  final _maxRatio = TextEditingController(text: "40");
  double _duration = 1.0;
  Luminaire? _luminaire;
  CalcResult? _result;
  String? _error;

  @override
  void dispose() {
    for (final c in [
      _routeLength, _routeWidth, _mountingHeight, _spacing, _minLux, _maxRatio
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _calculate(AppStrings s) {
    if (!_form.currentState!.validate()) return;
    try {
      final result = calculateEmergency(
        routeLengthM: parseNum(_routeLength) ?? 0,
        routeWidthM: parseNum(_routeWidth) ?? 0,
        mountingHeightM: parseNum(_mountingHeight) ?? 0,
        spacingM: parseNum(_spacing) ?? 0,
        luminaire: _luminaire ?? seedLuminaireById["led_emergency_3w"],
        durationH: _duration,
        minLux: parseNum(_minLux) ?? 1,
        maxMinRatio: parseNum(_maxRatio) ?? 40,
      );
      setState(() {
        _result = result;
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
    final result = _result;
    return Scaffold(
      appBar: AppBar(title: Text(s.t("lighting_emergency"))),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            LuminaireField(
              strings: s,
              luminaire: _luminaire ?? seedLuminaireById["led_emergency_3w"],
              onChanged: (lum) => setState(() => _luminaire = lum),
            ),
            NumberField(
                label: s.t("route_length"),
                unit: "m",
                controller: _routeLength,
                validator: (v) => numValidator(v, s)),
            NumberField(
                label: s.t("route_width"),
                unit: "m",
                controller: _routeWidth,
                validator: (v) => numValidator(v, s)),
            NumberField(
                label: s.t("mounting_height"),
                unit: "m",
                controller: _mountingHeight,
                validator: (v) => numValidator(v, s)),
            NumberField(
                label: s.t("spacing"),
                unit: "m",
                controller: _spacing,
                validator: (v) => numValidator(v, s)),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: InputDecorator(
                decoration: InputDecoration(
                  labelText: s.t("duration"),
                  border: const OutlineInputBorder(),
                ),
                child: SegmentedButton<double>(
                  segments: [
                    ButtonSegment(
                        value: 1.0, label: Text(s.t("duration_1h"))),
                    ButtonSegment(
                        value: 3.0, label: Text(s.t("duration_3h"))),
                  ],
                  selected: {_duration},
                  onSelectionChanged: (sel) =>
                      setState(() => _duration = sel.first),
                ),
              ),
            ),
            NumberField(
                label: s.t("min_lux"),
                unit: "lx",
                controller: _minLux,
                validator: (v) => numValidator(v, s)),
            NumberField(
                label: s.t("max_ratio"),
                unit: ":1",
                controller: _maxRatio,
                validator: (v) => numValidator(v, s)),
            const SizedBox(height: 8),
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
            if (result != null) ...[
              const SizedBox(height: 16),
              Text(s.t("route_profile_title"),
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              RouteProfileChart(
                xs: [
                  for (final v in (result.details["route_profile_x_m"]
                          as List? ??
                      const []))
                    (v as num).toDouble()
                ],
                lux: [
                  for (final v in (result.details["route_profile_lux"]
                          as List? ??
                      const []))
                    (v as num).toDouble()
                ],
                minLux: parseNum(_minLux) ?? 1,
                spacingM: parseNum(_spacing) ?? 5,
                routeLengthM: parseNum(_routeLength) ?? 20,
              ),
              const SizedBox(height: 12),
              ResultView(result: result, title: s.t("lighting_emergency")),
            ],
          ],
        ),
      ),
    );
  }
}
