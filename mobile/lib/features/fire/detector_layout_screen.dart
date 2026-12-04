import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";

import "../../core/calc/calc_result.dart";
import "../../core/calc/fire_elv.dart";
import "../../core/l10n/app_strings.dart";
import "../calculators/widgets/number_field.dart";
import "../calculators/widgets/result_view.dart";
import "fire_pdf.dart";
import "widgets/detector_plan.dart";

/// Detector layout screen (Phase 6): EN 54-14 guidance spacing for
/// point smoke/heat detectors with a room plan visualisation and PDF
/// export, mirroring the Phase 3 layout assistant.
class DetectorLayoutScreen extends ConsumerStatefulWidget {
  const DetectorLayoutScreen({super.key});

  @override
  ConsumerState<DetectorLayoutScreen> createState() =>
      _DetectorLayoutScreenState();
}

class _DetectorLayoutScreenState extends ConsumerState<DetectorLayoutScreen> {
  final _form = GlobalKey<FormState>();
  final _length = TextEditingController(text: "12");
  final _width = TextEditingController(text: "8");
  final _ceiling = TextEditingController(text: "3");
  final _beamDepth = TextEditingController();
  final _beamBays = TextEditingController();
  final _maxArea = TextEditingController();
  final _maxSpacing = TextEditingController();
  final _wallDistance = TextEditingController();
  String _detectorType = "smoke";
  String _spaceKind = "room";
  DetectorLayoutOutcome? _outcome;
  String? _error;

  @override
  void dispose() {
    for (final c in [
      _length, _width, _ceiling, _beamDepth, _beamBays,
      _maxArea, _maxSpacing, _wallDistance,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _requiredNum(String? v, AppStrings s) {
    if (v == null || v.trim().isEmpty) return s.t("err_required");
    if (double.tryParse(v.trim()) == null) return s.t("err_number");
    return null;
  }

  String? _optionalNum(String? v, AppStrings s) {
    if (v == null || v.trim().isEmpty) return null;
    if (double.tryParse(v.trim()) == null) return s.t("err_number");
    return null;
  }

  void _calculate() {
    if (!_form.currentState!.validate()) return;
    try {
      final result = calculateDetectorLayout(
        lengthM: parseNum(_length) ?? 0,
        widthM: parseNum(_width) ?? 0,
        ceilingHeightM: parseNum(_ceiling) ?? 0,
        detectorType: _detectorType,
        spaceKind: _spaceKind,
        beamDepthM: parseNum(_beamDepth) ?? 0,
        beamBays: parseNum(_beamBays)?.round(),
        maxAreaPerDetectorM2: parseNum(_maxArea),
        maxSpacingM: parseNum(_maxSpacing),
        wallDistanceMaxM: parseNum(_wallDistance),
      );
      setState(() {
        _outcome = DetectorLayoutOutcome.fromResult(result);
        _error = null;
      });
    } on CalcValidationException catch (e) {
      setState(() {
        _outcome = null;
        _error = "${e.field}: ${e.message}";
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(s.t("fire_detector"))),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            NumberField(
              label: s.t("fe_length"),
              unit: "m",
              controller: _length,
              validator: (v) => _requiredNum(v, s),
            ),
            NumberField(
              label: s.t("fe_width"),
              unit: "m",
              controller: _width,
              validator: (v) => _requiredNum(v, s),
            ),
            NumberField(
              label: s.t("fe_ceiling_height"),
              unit: "m",
              controller: _ceiling,
              validator: (v) => _requiredNum(v, s),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: SegmentedButton<String>(
                segments: [
                  ButtonSegment(value: "smoke", label: Text(s.t("fe_smoke"))),
                  ButtonSegment(value: "heat", label: Text(s.t("fe_heat"))),
                ],
                selected: {_detectorType},
                onSelectionChanged: (v) =>
                    setState(() => _detectorType = v.first),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: SegmentedButton<String>(
                segments: [
                  ButtonSegment(value: "room", label: Text(s.t("fe_room"))),
                  ButtonSegment(
                      value: "corridor", label: Text(s.t("fe_corridor"))),
                ],
                selected: {_spaceKind},
                onSelectionChanged: (v) =>
                    setState(() => _spaceKind = v.first),
              ),
            ),
            NumberField(
              label: s.t("fe_beam_depth"),
              unit: "m",
              controller: _beamDepth,
              validator: (v) => _optionalNum(v, s),
            ),
            NumberField(
              label: s.t("fe_beam_bays"),
              unit: "",
              controller: _beamBays,
              validator: (v) => _optionalNum(v, s),
            ),
            NumberField(
              label: s.t("fe_max_area"),
              unit: "m2",
              controller: _maxArea,
              validator: (v) => _optionalNum(v, s),
            ),
            NumberField(
              label: s.t("fe_max_spacing"),
              unit: "m",
              controller: _maxSpacing,
              validator: (v) => _optionalNum(v, s),
            ),
            NumberField(
              label: s.t("fe_wall_distance"),
              unit: "m",
              controller: _wallDistance,
              validator: (v) => _optionalNum(v, s),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              icon: const Icon(Icons.calculate_outlined),
              label: Text(s.t("calculate")),
              onPressed: _calculate,
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Card(
                color: Theme.of(context).colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(_error!, textDirection: TextDirection.ltr),
                ),
              ),
            ],
            if (_outcome != null) ...[
              const SizedBox(height: 16),
              Text(s.t("plan_title"),
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              DetectorPlan(outcome: _outcome!),
              const SizedBox(height: 12),
              FilledButton.icon(
                icon: const Icon(Icons.picture_as_pdf),
                label: Text(s.t("export_fire_pdf")),
                onPressed: () => exportDetectorPdf(
                    context, _outcome!, s.t("fire_detector"), s),
              ),
              const SizedBox(height: 12),
              ResultView(
                  result: _outcome!.result, title: s.t("fire_detector")),
            ],
          ],
        ),
      ),
    );
  }
}
