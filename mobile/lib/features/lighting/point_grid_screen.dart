import "package:flutter/material.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";

import "../../core/calc/calc_result.dart";
import "../../core/l10n/app_strings.dart";
import "../../core/lighting/lighting_design.dart";
import "../../core/lighting/luminaire_models.dart";
import "../../core/lighting/luminaire_seed.dart";
import "../calculators/widgets/number_field.dart";
import "../calculators/widgets/result_view.dart";
import "lighting_pdf.dart";
import "widgets/heatmap.dart";
import "widgets/room3d_view.dart";
import "widgets/room_fields.dart";
import "widgets/ugr_card.dart";

enum _GridView { heatmap, isolux, view3d }

/// Point-by-point illuminance grid screen (Phase 3).
class PointGridScreen extends ConsumerStatefulWidget {
  const PointGridScreen({super.key});
  @override
  ConsumerState<PointGridScreen> createState() => _PointGridScreenState();
}

class _PointGridScreenState extends ConsumerState<PointGridScreen> {
  final _form = GlobalKey<FormState>();
  final _room = RoomControllers();
  final _rows = TextEditingController(text: "2");
  final _cols = TextEditingController(text: "3");
  final _targetLux = TextEditingController(text: "500");
  final _u0Target = TextEditingController(text: "0.6");
  bool _includeIndirect = true;
  Luminaire? _luminaire;
  LightingOutcome? _outcome;
  String? _error;
  _GridView _view = _GridView.heatmap;
  CalcResult? _ugr;
  String? _ugrError;
  Luminaire? _lastLuminaire;
  double _lastCeiling = 3.2;
  double _lastWorkplane = 0.8;
  double _lastMf = 0.8;

  @override
  void dispose() {
    _room.dispose();
    for (final c in [_rows, _cols, _targetLux, _u0Target]) {
      c.dispose();
    }
    super.dispose();
  }

  void _calculate(AppStrings s) {
    if (!_form.currentState!.validate()) return;
    final lum = _luminaire ?? seedLuminaireById["led_panel_600x600_36w"]!;
    try {
      final outcome = calculatePointGrid(
        lengthM: parseNum(_room.length) ?? 0,
        widthM: parseNum(_room.width) ?? 0,
        ceilingM: parseNum(_room.ceiling) ?? 0,
        workplaneM: parseNum(_room.workplane) ?? 0,
        luminaire: lum,
        rows: (parseNum(_rows) ?? 1).round(),
        cols: (parseNum(_cols) ?? 1).round(),
        maintenanceFactor: parseNum(_room.mf) ?? 0,
        reflectanceSet: _room.reflectance,
        includeIndirect: _includeIndirect,
        targetLux: parseNum(_targetLux),
        u0Target: parseNum(_u0Target),
        wallMarginM: parseNum(_room.wallMargin) ?? 0.5,
      );
      final (ugr, ugrError) = tryCalculateUgr(
        s,
        lengthM: parseNum(_room.length) ?? 0,
        widthM: parseNum(_room.width) ?? 0,
        ceilingM: parseNum(_room.ceiling) ?? 0,
        workplaneM: parseNum(_room.workplane) ?? 0,
        luminaire: lum,
        positions: outcome.positions,
        maintenanceFactor: parseNum(_room.mf) ?? 0.8,
        reflectanceSet: _room.reflectance,
      );
      setState(() {
        _outcome = outcome;
        _error = null;
        _ugr = ugr;
        _ugrError = ugrError;
        _lastLuminaire = lum;
        _lastCeiling = parseNum(_room.ceiling) ?? 3.2;
        _lastWorkplane = parseNum(_room.workplane) ?? 0.8;
        _lastMf = parseNum(_room.mf) ?? 0.8;
      });
    } on CalcValidationException catch (e) {
      setState(() {
        _outcome = null;
        _ugr = null;
        _ugrError = null;
        _error = "${s.t(e.messageKey)} (${e.field})";
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(s.t("lighting_point"))),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            LuminaireField(
              strings: s,
              luminaire: _luminaire ??
                  seedLuminaireById["led_panel_600x600_36w"],
              onChanged: (lum) => setState(() => _luminaire = lum),
            ),
            ...buildRoomFields(
              s,
              _room,
              onReflectanceChanged: (v) =>
                  setState(() => _room.reflectance = v),
            ),
            Row(
              children: [
                Expanded(
                  child: NumberField(
                      label: s.t("rows"),
                      unit: "",
                      controller: _rows,
                      allowDecimal: false,
                      validator: (v) => numValidator(v, s)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: NumberField(
                      label: s.t("cols"),
                      unit: "",
                      controller: _cols,
                      allowDecimal: false,
                      validator: (v) => numValidator(v, s)),
                ),
              ],
            ),
            NumberField(
                label: s.t("target_lux"),
                unit: "lx",
                controller: _targetLux,
                validator: (v) => numValidator(v, s)),
            NumberField(
                label: s.t("u0_target"),
                unit: "",
                controller: _u0Target,
                validator: (v) => numValidator(v, s)),
            SwitchListTile(
              title: Text(s.t("include_indirect")),
              value: _includeIndirect,
              onChanged: (v) => setState(() => _includeIndirect = v),
            ),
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
            if (_outcome != null) ...[
              const SizedBox(height: 16),
              Text(s.t("heatmap_title"),
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              SegmentedButton<_GridView>(
                segments: [
                  ButtonSegment(
                      value: _GridView.heatmap, label: Text(s.t("view_heatmap"))),
                  ButtonSegment(
                      value: _GridView.isolux, label: Text(s.t("view_isolux"))),
                  ButtonSegment(
                      value: _GridView.view3d, label: Text(s.t("view_3d"))),
                ],
                selected: {_view},
                onSelectionChanged: (sel) =>
                    setState(() => _view = sel.first),
              ),
              const SizedBox(height: 8),
              switch (_view) {
                _GridView.heatmap => LuxHeatmap(outcome: _outcome!),
                _GridView.isolux => LuxHeatmap(
                    outcome: _outcome!,
                    showIsolux: true,
                    showValues: false,
                  ),
                _GridView.view3d => Room3DView(
                    outcome: _outcome!,
                    luminaire: _lastLuminaire ??
                        seedLuminaireById["led_panel_600x600_36w"]!,
                    ceilingM: _lastCeiling,
                    workplaneM: _lastWorkplane,
                    maintenanceFactor: _lastMf,
                    strings: s,
                  ),
              },
              if (_ugr != null) ...[
                const SizedBox(height: 12),
                UgrCard(result: _ugr!, strings: s),
              ],
              if (_ugrError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_ugrError!,
                      style: Theme.of(context).textTheme.bodySmall),
                ),
              const SizedBox(height: 12),
              FilledButton.icon(
                icon: const Icon(Icons.picture_as_pdf),
                label: Text(s.t("export_lighting_pdf")),
                onPressed: () => exportLightingPdf(
                  context,
                  _outcome!,
                  s.t("lighting_point"),
                  s,
                  luminaire: _lastLuminaire,
                  ceilingM: _lastCeiling,
                  workplaneM: _lastWorkplane,
                  maintenanceFactor: _lastMf,
                  ugrResult: _ugr,
                ),
              ),
              const SizedBox(height: 12),
              ResultView(
                  result: _outcome!.result, title: s.t("lighting_point")),
            ],
          ],
        ),
      ),
    );
  }
}
