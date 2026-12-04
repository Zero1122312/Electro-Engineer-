import "dart:math";

import "package:flutter/material.dart";

import "../calc/calc_result.dart";
import "../l10n/app_strings.dart";
import "device_illustrations.dart";
import "visual_style.dart";

/// Result visual dispatcher.
///
/// Every calculator result gets at least one diagram/chart here. The
/// dispatcher reads only [CalcResult] (values, inputs and details), so
/// live results, saved results and project results all render the same
/// visuals. Dedicated screens keep their richer interactive views
/// (lux heatmap, SLD, detector plan, panel front) and this dispatcher
/// adds complementary diagrams rather than replacing them.
class ResultVisuals extends StatelessWidget {
  final CalcResult result;
  final AppStrings strings;

  const ResultVisuals({
    super.key,
    required this.result,
    required this.strings,
  });

  @override
  Widget build(BuildContext context) {
    final visuals = _buildVisuals(context);
    if (visuals.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < visuals.length; i++) ...[
          if (i > 0) const SizedBox(height: 12),
          visuals[i],
        ],
      ],
    );
  }

  double? _v(String key) => result.values[key];

  double _num(String key, [double fallback = 0]) =>
      result.values[key] ?? fallback;

  List<double> _numbersIn(String? text) {
    if (text == null) return const [];
    return RegExp(r"-?\d+(?:\.\d+)?")
        .allMatches(text.replaceAll(",", "."))
        .map((m) => double.parse(m.group(0)!))
        .toList();
  }

  double? _inputNum(String key, {int index = 0}) {
    final nums = _numbersIn(result.inputs[key]);
    if (index < 0 || index >= nums.length) return null;
    return nums[index];
  }

  String _inputText(String key, String fallback) =>
      result.inputs[key] ?? fallback;

  int _phases() {
    final p = _inputNum("Phases") ?? _inputNum("System");
    if (p != null) return p.round().clamp(1, 3);
    final system = _inputText("System", "");
    if (system.contains("1ph") || system.contains("1 ph")) return 1;
    return 3;
  }

  String _fmt(double v, [int decimals = 1]) => v.toStringAsFixed(decimals);

  BarDatum _bar(
    BuildContext context,
    String label,
    double value,
    String display, {
    Color? color,
    bool emphasized = false,
  }) {
    final palette = VisualPalette.of(context);
    return BarDatum(
      label: label,
      value: value,
      display: display,
      color: color ?? palette.primary,
      emphasized: emphasized,
    );
  }

  Widget _frame(
    String titleKey,
    Widget child, {
    String? captionKey,
    List<VisualLegendItem> legend = const [],
    String? semanticsKey,
  }) {
    return VisualFrame(
      title: strings.t(titleKey),
      caption: captionKey == null ? null : strings.t(captionKey),
      legend: legend,
      semanticsLabel: strings.t(semanticsKey ?? titleKey),
      child: child,
    );
  }

  List<Widget> _buildVisuals(BuildContext context) {
    switch (result.calculator) {
      case "cable_sizing":
        return _cableVisuals(context);
      case "voltage_drop":
        return _voltageDropVisuals(context);
      case "load_schedule":
        return _loadScheduleVisuals(context);
      case "lighting":
        return _lumenVisuals(context);
      case "lighting_point_grid":
      case "lighting_layout":
        return _pointLightingVisuals(context);
      case "emergency_lighting":
        return _emergencyVisuals(context);
      case "lighting_ugr":
        return _ugrVisuals(context);
      case "lighting_daylight":
        return _daylightVisuals(context);
      case "photometry_import":
        return _photometryVisuals(context);
      case "drawing_dxf_import":
        return _dxfVisuals(context);
      case "fault_level":
        return _faultVisuals(context);
      case "panel_design":
        return _panelVisuals(context);
      case "transformer_sizing":
        return _transformerVisuals(context);
      case "generator_sizing":
        return _generatorVisuals(context);
      case "ups_sizing":
        return _upsVisuals(context);
      case "pf_correction":
        return _pfVisuals(context);
      case "earthing":
        return _earthingVisuals(context);
      case "sld_generation":
        return _sldVisuals(context);
      case "detector_layout":
        return _detectorVisuals(context);
      case "fire_loop":
        return _fireLoopVisuals(context);
      case "fire_battery":
        return _fireBatteryVisuals(context);
      case "sounder_coverage":
        return _sounderVisuals(context);
      case "cctv_budget":
        return _cctvVisuals(context);
      case "access_control":
        return _accessVisuals(context);
      case "structured_cabling":
        return _cablingVisuals(context);
      case "insulation_test":
        return _insulationVisuals(context);
      case "loop_impedance_test":
        return _loopTestVisuals(context);
      case "rcd_test":
        return _rcdVisuals(context);
      case "earth_electrode_test":
        return _earthTestVisuals(context);
      case "continuity_test":
        return _continuityVisuals(context);
      case "test_session":
        return _sessionVisuals(context);
      case "commissioning_checklist":
        return _checklistVisuals(context);
      default:
        return _fallbackVisuals(context);
    }
  }

  Widget _voltageProfileFor(
    BuildContext context, {
    required double sourceV,
    required double dropV,
    required double lengthM,
    required double? limitPct,
  }) {
    final endV = sourceV - dropV;
    final threshold = limitPct == null ? null : sourceV * (1 - limitPct / 100);
    return EngineeringLineChart(
      series: [
        LineSeries(
          points: [Offset(0, sourceV), Offset(max(lengthM, 1), endV)],
          color: VisualPalette.of(context).primary,
          fill: true,
          label: "V",
        ),
      ],
      xLabel: "m",
      yLabel: "V",
      thresholdY: threshold,
      thresholdLabel: limitPct == null ? null : "-${_fmt(limitPct, 1)}%",
      minX: 0,
      maxX: max(lengthM, 1),
      semanticsLabel: strings.t("vis_voltage_profile"),
    );
  }

  List<Widget> _cableVisuals(BuildContext context) {
    final palette = VisualPalette.of(context);
    final size = _v("size_mm2");
    final sourceV = _inputNum("V") ?? 400;
    final length = _inputNum("L") ?? 1;
    final limit = _inputNum("VD limit") ?? _inputNum("Limit");
    return [
      _frame(
        "vis_cable_coordination",
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (size != null)
              CableCrossSection(
                sizeMm2: size,
                phases: _phases(),
                material: _inputText("Material", "Cu"),
                insulation: _inputText("Insulation", "PVC"),
                semanticsLabel: strings.t("vis_cable_section"),
              ),
            const SizedBox(height: 10),
            HorizontalBarChart(
              bars: [
                _bar(context, "Ib", _num("ib_a"), "${_fmt(_num("ib_a"), 1)} A",
                    color: palette.phase("L3")),
                _bar(context, "In", _num("in_a"), "${_fmt(_num("in_a"), 0)} A",
                    color: palette.warning, emphasized: true),
                _bar(context, "Iz", _num("iz_a"), "${_fmt(_num("iz_a"), 1)} A",
                    color: palette.success),
                if (_v("it_a") != null)
                  _bar(
                      context, "It", _num("it_a"), "${_fmt(_num("it_a"), 1)} A",
                      color: palette.tertiary),
              ],
              markerValue: _v("in_a"),
              markerLabel: "In",
              semanticsLabel: strings.t("vis_cable_coordination"),
            ),
            const SizedBox(height: 8),
            BreakerGlyph(
              family: "mcb",
              label: "In ${_fmt(_num("in_a"), 0)} A",
              phase: "L1",
              ok: result.ok,
              width: 58,
              height: 78,
              semanticsLabel: strings.t("vis_breaker_glyph"),
            ),
          ],
        ),
        captionKey: "vis_cable_caption",
        legend: [
          VisualLegendItem("Ib", palette.phase("L3")),
          VisualLegendItem("In", palette.warning),
          VisualLegendItem("Iz", palette.success),
        ],
      ),
      _frame(
        "vis_voltage_profile",
        _voltageProfileFor(
          context,
          sourceV: sourceV,
          dropV: _num("vd_v"),
          lengthM: length,
          limitPct: limit,
        ),
      ),
    ];
  }

  List<Widget> _voltageDropVisuals(BuildContext context) {
    final sourceV = _inputNum("V") ?? 400;
    final length = _inputNum("L") ?? 1;
    final limit = _inputNum("Limit");
    final size = _inputNum("S");
    return [
      _frame(
        "vis_voltage_profile",
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _voltageProfileFor(
              context,
              sourceV: sourceV,
              dropV: _num("vd_v"),
              lengthM: length,
              limitPct: limit,
            ),
            if (size != null) ...[
              const SizedBox(height: 10),
              CableCrossSection(
                sizeMm2: size,
                phases: _phases(),
                material: _inputText("Material", "Cu"),
                height: 130,
                semanticsLabel: strings.t("vis_cable_section"),
              ),
            ],
          ],
        ),
      ),
    ];
  }

  Widget _phaseBalance(
    BuildContext context, {
    required double l1,
    required double l2,
    required double l3,
    required String unit,
  }) {
    final palette = VisualPalette.of(context);
    final avg = (l1 + l2 + l3) / 3;
    return HorizontalBarChart(
      bars: [
        _bar(context, "L1", l1, "${_fmt(l1, 2)} $unit",
            color: palette.phase("L1")),
        _bar(context, "L2", l2, "${_fmt(l2, 2)} $unit",
            color: palette.phase("L2")),
        _bar(context, "L3", l3, "${_fmt(l3, 2)} $unit",
            color: palette.phase("L3")),
      ],
      markerValue: avg,
      markerLabel: strings.t("vis_average"),
      semanticsLabel: strings.t("vis_phase_balance"),
    );
  }

  List<Widget> _loadScheduleVisuals(BuildContext context) {
    final palette = VisualPalette.of(context);
    return [
      _frame(
        "vis_phase_balance",
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _phaseBalance(
              context,
              l1: _num("l1_kva"),
              l2: _num("l2_kva"),
              l3: _num("l3_kva"),
              unit: "kVA",
            ),
            const SizedBox(height: 10),
            HorizontalBarChart(
              bars: [
                _bar(
                    context,
                    strings.t("val_connected"),
                    _num("connected_w") / 1000,
                    "${_fmt(_num("connected_w") / 1000, 2)} kW",
                    color: palette.outline),
                _bar(context, strings.t("val_demand_kva"), _num("demand_kva"),
                    "${_fmt(_num("demand_kva"), 2)} kVA",
                    color: palette.primary, emphasized: true),
                _bar(
                    context,
                    strings.t("val_transformer"),
                    _num("transformer_kva"),
                    "${_fmt(_num("transformer_kva"), 0)} kVA",
                    color: palette.success),
              ],
              semanticsLabel: strings.t("vis_load_source"),
            ),
          ],
        ),
        legend: [
          VisualLegendItem("L1", palette.phase("L1")),
          VisualLegendItem("L2", palette.phase("L2")),
          VisualLegendItem("L3", palette.phase("L3")),
        ],
      ),
    ];
  }

  (double, double) _roomDims() {
    final d = result.details;
    final length = (d["length_m"] as num?)?.toDouble();
    final width = (d["width_m"] as num?)?.toDouble();
    if (length != null && width != null) return (length, width);
    final nums = _numbersIn(result.inputs["Room"]);
    if (nums.length >= 2) return (nums[0], nums[1]);
    return (6, 4);
  }

  List<(double, double)> _detailPositions() {
    final raw = result.details["positions"];
    if (raw is! List) return const [];
    return [
      for (final p in raw)
        if (p is List && p.length >= 2)
          (((p[0] as num).toDouble()), ((p[1] as num).toDouble()))
    ];
  }

  String _inferLuminaireType() {
    final id = "${result.details["luminaire_id"] ?? ""}".toLowerCase();
    for (final t in [
      "downlight",
      "batten",
      "highbay",
      "street",
      "flood",
      "bulkhead",
      "emergency",
      "spot",
      "panel",
    ]) {
      if (id.contains(t)) return t;
    }
    return "panel";
  }

  List<Widget> _lumenVisuals(BuildContext context) {
    final (length, width) = _roomDims();
    final rows = max(1, _num("rows", 1).round());
    final cols = max(1, _num("cols", 1).round());
    final positions = <(double, double)>[
      for (var r = 0; r < rows; r++)
        for (var c = 0; c < cols; c++)
          ((c + 0.5) * length / cols, (r + 0.5) * width / rows)
    ];
    final target = _inputNum("E target") ?? _num("achieved_lux");
    return [
      _frame(
        "vis_room_plan",
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            RoomPlan(
              lengthM: length,
              widthM: width,
              positions: positions,
              luminaireType: "panel",
              semanticsLabel: strings.t("vis_room_plan"),
            ),
            const SizedBox(height: 10),
            HorizontalBarChart(
              bars: [
                _bar(context, strings.t("target_lux"), target,
                    "${_fmt(target, 0)} lx",
                    color: VisualPalette.of(context).outline),
                _bar(context, strings.t("val_achieved"), _num("achieved_lux"),
                    "${_fmt(_num("achieved_lux"), 0)} lx",
                    color: VisualPalette.of(context).primary, emphasized: true),
              ],
              markerValue: target,
              markerLabel: strings.t("target_lux"),
              semanticsLabel: strings.t("vis_lux_compare"),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _pointLightingVisuals(BuildContext context) {
    final (length, width) = _roomDims();
    final positions = _detailPositions();
    final target = _inputNum("E target");
    return [
      _frame(
        "vis_room_plan",
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            RoomPlan(
              lengthM: length,
              widthM: width,
              positions: positions,
              wallMarginM:
                  (result.details["wall_margin_m"] as num?)?.toDouble() ?? 0,
              luminaireType: _inferLuminaireType(),
              semanticsLabel: strings.t("vis_room_plan"),
            ),
            const SizedBox(height: 10),
            HorizontalBarChart(
              bars: [
                _bar(context, "Emin", _num("e_min_lux"),
                    "${_fmt(_num("e_min_lux"), 0)} lx",
                    color: VisualPalette.of(context).error),
                _bar(context, "Eavg", _num("e_avg_lux"),
                    "${_fmt(_num("e_avg_lux"), 0)} lx",
                    color: VisualPalette.of(context).primary, emphasized: true),
                _bar(context, "Emax", _num("e_max_lux"),
                    "${_fmt(_num("e_max_lux"), 0)} lx",
                    color: VisualPalette.of(context).success),
              ],
              markerValue: target,
              markerLabel: target == null ? null : strings.t("target_lux"),
              semanticsLabel: strings.t("vis_lux_compare"),
            ),
          ],
        ),
        captionKey: "vis_room_plan_caption",
      ),
    ];
  }

  List<Offset> _batteryPoints({
    required double totalHours,
    double alarmFraction = 0,
  }) {
    final total = max(totalHours, 0.1);
    final points = <Offset>[];
    for (var i = 0; i <= 24; i++) {
      final t = total * i / 24;
      final f = i / 24;
      double v;
      if (alarmFraction > 0 && f > 1 - alarmFraction) {
        final af = (f - (1 - alarmFraction)) / alarmFraction;
        v = 96 - 13 * pow(af, 1.6).toDouble();
      } else {
        v = 100 - 4 * f - 2 * pow(f, 3).toDouble();
      }
      points.add(Offset(t, v));
    }
    return points;
  }

  Widget _batteryChart(
    BuildContext context, {
    required double totalHours,
    double alarmFraction = 0,
    String xLabel = "h",
  }) {
    return EngineeringLineChart(
      series: [
        LineSeries(
          points: _batteryPoints(
              totalHours: totalHours, alarmFraction: alarmFraction),
          color: VisualPalette.of(context).success,
          fill: true,
          label: "battery",
        ),
      ],
      xLabel: xLabel,
      yLabel: "%",
      thresholdY: 87,
      thresholdLabel: "87%",
      minX: 0,
      maxX: max(totalHours, 0.1),
      minY: 80,
      maxY: 102,
      semanticsLabel: strings.t("vis_battery_discharge"),
    );
  }

  List<Widget> _emergencyVisuals(BuildContext context) {
    return [
      _frame(
        "vis_battery_discharge",
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                LuminaireIllustration(
                  luminaireType: "emergency",
                  distribution: "wide",
                  size: 72,
                  semanticsLabel: strings.t("type_emergency"),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: HorizontalBarChart(
                    bars: [
                      _bar(context, "Emin", _num("e_min_lux"),
                          "${_fmt(_num("e_min_lux"), 2)} lx",
                          color: VisualPalette.of(context).error),
                      _bar(context, "Emax", _num("e_max_lux"),
                          "${_fmt(_num("e_max_lux"), 2)} lx",
                          color: VisualPalette.of(context).success),
                    ],
                    semanticsLabel: strings.t("vis_lux_compare"),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _batteryChart(context, totalHours: _num("duration_h", 1)),
          ],
        ),
      ),
    ];
  }

  // ---------------------------------------------------------------------
  // Phase 13 — 3D & photometry visuals
  // ---------------------------------------------------------------------

  double? _detailNum(Map<dynamic, dynamic>? map, List<String> keys) {
    if (map == null) return null;
    for (final k in keys) {
      final v = map[k];
      if (v is num) return v.toDouble();
    }
    return null;
  }

  Map<dynamic, dynamic>? _detailMap(String key) {
    final v = result.details[key];
    return v is Map ? v : null;
  }

  List<Widget> _ugrVisuals(BuildContext context) {
    final palette = VisualPalette.of(context);
    final ugrMax = _num("ugr_max");
    final limit = _v("ugr_limit");
    final passed = limit == null ? result.ok : ugrMax <= limit;
    final statusColor =
        limit == null ? palette.mutedText : (passed ? palette.success : palette.error);
    final bars = <BarDatum>[
      _bar(context, "UGRmax", ugrMax, _fmt(ugrMax, 1),
          color: statusColor, emphasized: true),
    ];
    final rawObs = result.details["observers"];
    if (rawObs is List) {
      for (var i = 0; i < rawObs.length && i < 8; i++) {
        final e = rawObs[i];
        if (e is! Map) continue;
        final ugr = _detailNum(e, const ["ugr", "ugr_value", "value"]);
        if (ugr == null) continue;
        bars.add(_bar(context, "O${i + 1}", ugr, _fmt(ugr, 1),
            color: limit != null && ugr > limit
                ? palette.error
                : palette.primary));
      }
    }
    return [
      _frame(
        "vis_ugr",
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            HorizontalBarChart(
              bars: bars,
              maxValue: 30,
              markerValue: limit,
              markerLabel: limit == null ? null : strings.t("ugr_limit"),
              semanticsLabel: strings.t("vis_ugr"),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                Chip(
                  avatar: Icon(
                    limit == null
                        ? Icons.info_outline
                        : (passed ? Icons.check_circle : Icons.warning_amber),
                    size: 16,
                    color: statusColor,
                  ),
                  label: Text(
                    limit == null
                        ? "UGR ${_fmt(ugrMax, 1)}"
                        : "UGR ${_fmt(ugrMax, 1)} / ${_fmt(limit, 0)} — ${passed ? strings.t("ugr_pass") : strings.t("ugr_fail")}",
                    textDirection: TextDirection.ltr,
                  ),
                  visualDensity: VisualDensity.compact,
                ),
                if (_v("background_luminance_cd_m2") != null)
                  Chip(
                    label: Text(
                      "Lb ${_fmt(_num("background_luminance_cd_m2"), 1)} cd/m²",
                      textDirection: TextDirection.ltr,
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
          ],
        ),
        legend: [
          VisualLegendItem("UGRmax", statusColor),
          if (limit != null) VisualLegendItem(strings.t("ugr_limit"), palette.warning),
        ],
      ),
    ];
  }

  List<Widget> _daylightVisuals(BuildContext context) {
    final palette = VisualPalette.of(context);
    final sky = _num("df_sky_pct");
    final external = _num("df_external_pct");
    final internal = _num("df_internal_pct");
    final dfAvg = _num("df_avg_pct", sky + external + internal);
    final target = _inputNum("DF target") ?? _inputNum("Target DF") ?? 2.0;
    final leni = _v("leni_kwh_m2_yr");
    final dfMin = _v("df_min_est_pct") ?? _v("df_min_pct");
    return [
      _frame(
        "vis_daylight",
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _StackedDfBar(
              sky: sky,
              external: external,
              internal: internal,
              total: dfAvg,
              target: target,
              skyColor: palette.phase("L3"),
              externalColor: palette.tertiary,
              internalColor: palette.success,
              trackColor: palette.surfaceMuted,
              targetColor: palette.error,
            ),
            const SizedBox(height: 10),
            HorizontalBarChart(
              bars: [
                _bar(context, strings.t("daylight_df_sky"), sky,
                    "${_fmt(sky, 2)}%",
                    color: palette.phase("L3")),
                _bar(context, strings.t("daylight_df_external"), external,
                    "${_fmt(external, 2)}%",
                    color: palette.tertiary),
                _bar(context, strings.t("daylight_df_internal"), internal,
                    "${_fmt(internal, 2)}%",
                    color: palette.success),
                _bar(context, strings.t("daylight_df_avg"), dfAvg,
                    "${_fmt(dfAvg, 2)}%",
                    color: palette.primary, emphasized: true),
              ],
              markerValue: target,
              markerLabel: strings.t("daylight_target_df"),
              semanticsLabel: strings.t("vis_daylight"),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                Chip(
                  avatar: const Icon(Icons.wb_sunny, size: 16),
                  label: Text(
                    "DF ${_fmt(dfAvg, 2)}%",
                    textDirection: TextDirection.ltr,
                  ),
                  visualDensity: VisualDensity.compact,
                ),
                if (dfMin != null)
                  Chip(
                    label: Text(
                      "DFmin ${_fmt(dfMin, 2)}%",
                      textDirection: TextDirection.ltr,
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
                if (leni != null)
                  Chip(
                    avatar: const Icon(Icons.bolt, size: 16),
                    label: Text(
                      "LENI ${_fmt(leni, 1)} kWh/m²·yr",
                      textDirection: TextDirection.ltr,
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
          ],
        ),
        legend: [
          VisualLegendItem(strings.t("daylight_df_sky"), palette.phase("L3")),
          VisualLegendItem(strings.t("daylight_df_external"), palette.tertiary),
          VisualLegendItem(strings.t("daylight_df_internal"), palette.success),
        ],
      ),
    ];
  }

  List<Widget> _photometryVisuals(BuildContext context) {
    final palette = VisualPalette.of(context);
    final photo = _detailMap("photometry");
    final total = _v("total_flux_lm") ??
        _detailNum(photo, const ["total_flux_lm", "totalFluxLm"]) ??
        0;
    final down = _detailNum(
            photo, const ["downward_flux_lm", "down_flux_lm", "downwardFluxLm"]) ??
        _v("downward_flux_lm") ??
        0;
    final up = _detailNum(
            photo, const ["upward_flux_lm", "up_flux_lm", "upwardFluxLm"]) ??
        _v("upward_flux_lm") ??
        0;
    final i0 = _v("i0_cd");
    final efficacy = _v("efficacy_lm_per_w");

    // Polar mini chart from the luminaire intensity table when present.
    final lumMap = _detailMap("luminaire");
    final points = <Offset>[];
    final table = lumMap?["intensity_table"];
    if (table is List) {
      for (final e in table) {
        if (e is! Map) continue;
        final angle = _detailNum(e, const ["angle_deg", "angleDeg"]);
        final cd = _detailNum(e, const ["cd_per_klm", "cdPerKlm"]);
        if (angle != null && cd != null) points.add(Offset(angle, cd));
      }
    }

    return [
      _frame(
        "vis_photometry",
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            HorizontalBarChart(
              bars: [
                _bar(context, strings.t("photometry_flux_down"), down,
                    "${_fmt(down, 0)} lm",
                    color: palette.primary, emphasized: true),
                _bar(context, strings.t("photometry_flux_up"), up,
                    "${_fmt(up, 0)} lm",
                    color: palette.warning),
                _bar(context, strings.t("photometry_flux_total"), total,
                    "${_fmt(total, 0)} lm",
                    color: palette.success),
              ],
              markerValue: total > 0 ? total : null,
              markerLabel: strings.t("photometry_flux_total"),
              semanticsLabel: strings.t("vis_photometry"),
            ),
            if (points.length >= 2) ...[
              const SizedBox(height: 10),
              EngineeringLineChart(
                series: [
                  LineSeries(
                    points: points,
                    color: palette.primary,
                    fill: true,
                    label: "I",
                  ),
                ],
                xLabel: "γ°",
                yLabel: "cd/klm",
                minX: 0,
                semanticsLabel: strings.t("photometry_intensity_chart"),
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (i0 != null)
                  Chip(
                    label: Text("I(0) ${_fmt(i0, 0)} cd",
                        textDirection: TextDirection.ltr),
                    visualDensity: VisualDensity.compact,
                  ),
                if (efficacy != null)
                  Chip(
                    label: Text("${_fmt(efficacy, 0)} lm/W",
                        textDirection: TextDirection.ltr),
                    visualDensity: VisualDensity.compact,
                  ),
                if (photo?["format"] != null)
                  Chip(
                    label: Text("${photo!["format"]}",
                        textDirection: TextDirection.ltr),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
          ],
        ),
        legend: [
          VisualLegendItem(strings.t("photometry_flux_down"), palette.primary),
          VisualLegendItem(strings.t("photometry_flux_up"), palette.warning),
        ],
      ),
    ];
  }

  List<Widget> _dxfVisuals(BuildContext context) {
    final palette = VisualPalette.of(context);
    final background = _detailMap("background");
    final segments = <(double, double, double, double)>[];
    final rawSegs = background?["segments"];
    if (rawSegs is List) {
      for (final e in rawSegs) {
        if (e is List && e.length >= 4) {
          segments.add((
            (e[0] as num).toDouble(),
            (e[1] as num).toDouble(),
            (e[2] as num).toDouble(),
            (e[3] as num).toDouble(),
          ));
        }
      }
    }
    final rooms = <(double, double, double, double, String)>[];
    final rawRooms = result.details["rooms"];
    if (rawRooms is List) {
      for (final e in rawRooms) {
        if (e is! Map) continue;
        final x = _detailNum(e, const ["x"]) ?? 0;
        final y = _detailNum(e, const ["y"]) ?? 0;
        final l = _detailNum(e, const ["length_m", "lengthM"]) ?? 0;
        final w = _detailNum(e, const ["width_m", "widthM"]) ?? 0;
        rooms.add((x, y, l, w, "${e["name"] ?? e["id"] ?? ""}"));
      }
    }
    var minX = double.infinity, minY = double.infinity;
    var maxX = double.negativeInfinity, maxY = double.negativeInfinity;
    for (final (x1, y1, x2, y2) in segments) {
      minX = min(minX, min(x1, x2));
      minY = min(minY, min(y1, y2));
      maxX = max(maxX, max(x1, x2));
      maxY = max(maxY, max(y1, y2));
    }
    for (final (x, y, l, w, _) in rooms) {
      minX = min(minX, x);
      minY = min(minY, y);
      maxX = max(maxX, x + l);
      maxY = max(maxY, y + w);
    }
    if (!minX.isFinite) {
      minX = 0;
      minY = 0;
      maxX = 1;
      maxY = 1;
    }
    final scale = _detailNum(background, const ["scale", "scale_factor"]);
    return [
      _frame(
        "vis_dxf",
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _DxfBoundsView(
              segments: segments,
              rooms: rooms,
              minX: minX,
              minY: minY,
              maxX: maxX,
              maxY: maxY,
              palette: palette,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                Chip(
                  label: Text(
                    "${strings.t("dxf_segments")}: ${segments.length}",
                    textDirection: TextDirection.ltr,
                  ),
                  visualDensity: VisualDensity.compact,
                ),
                Chip(
                  label: Text(
                    "${strings.t("dxf_rooms_found")}: ${rooms.length}",
                    textDirection: TextDirection.ltr,
                  ),
                  visualDensity: VisualDensity.compact,
                ),
                Chip(
                  label: Text(
                    "${strings.t("dxf_bounds")}: ${_fmt(maxX - minX, 1)} × ${_fmt(maxY - minY, 1)} m",
                    textDirection: TextDirection.ltr,
                  ),
                  visualDensity: VisualDensity.compact,
                ),
                if (scale != null)
                  Chip(
                    label: Text(
                      "${strings.t("dxf_scale")}: ${_fmt(scale, 4)}",
                      textDirection: TextDirection.ltr,
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
          ],
        ),
        legend: [
          VisualLegendItem(strings.t("dxf_background"), palette.mutedText),
          VisualLegendItem(strings.t("dxf_rooms_found"), palette.primary),
        ],
      ),
    ];
  }

  List<Offset> _faultPoints(double ikKa, double ipKa, double kappa) {
    final symPeak = sqrt(2) * ikKa;
    final asym = max(0.0, kappa - 1);
    final points = <Offset>[];
    for (var i = 0; i <= 40; i++) {
      final t = i * 0.003;
      final wave = sin(2 * pi * 50 * t - 1.15) + asym * exp(-t / 0.045);
      final value = symPeak * wave.abs();
      points.add(Offset(t, min(value, max(ipKa, symPeak))));
    }
    return points;
  }

  Widget _faultChart(BuildContext context) {
    final ik = _num("ik_ka", _num("ik_3ph_ka"));
    final ip = _num("ip_ka", sqrt(2) * ik);
    final kappa = _num("kappa", 1.4);
    final palette = VisualPalette.of(context);
    return EngineeringLineChart(
      series: [
        LineSeries(
          points: _faultPoints(ik, ip, kappa),
          color: palette.error,
          fill: true,
          label: "i(t)",
        ),
        LineSeries(
          points: [Offset(0, sqrt(2) * ik), Offset(0.12, sqrt(2) * ik)],
          color: palette.primary,
          label: "sqrt2 Ik",
          strokeWidth: 1.4,
        ),
      ],
      xLabel: "s",
      yLabel: "kA",
      minX: 0,
      maxX: 0.12,
      minY: 0,
      semanticsLabel: strings.t("vis_fault_decay"),
    );
  }

  List<Widget> _faultVisuals(BuildContext context) {
    return [
      _frame(
        "vis_fault_decay",
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _faultChart(context),
            const SizedBox(height: 8),
            HorizontalBarChart(
              bars: [
                _bar(context, "Ik", _num("ik_ka"),
                    "${_fmt(_num("ik_ka"), 2)} kA",
                    color: VisualPalette.of(context).primary, emphasized: true),
                _bar(context, "ip", _num("ip_ka"),
                    "${_fmt(_num("ip_ka"), 2)} kA",
                    color: VisualPalette.of(context).error),
                _bar(context, "Source Ik", _num("source_ik_ka"),
                    "${_fmt(_num("source_ik_ka"), 2)} kA",
                    color: VisualPalette.of(context).outline),
              ],
              semanticsLabel: strings.t("vis_fault_decay"),
            ),
          ],
        ),
        captionKey: "vis_fault_caption",
      ),
    ];
  }

  List<Widget> _panelVisuals(BuildContext context) {
    return [
      _frame(
        "vis_phase_balance",
        _phaseBalance(
          context,
          l1: _num("phase_l1_a"),
          l2: _num("phase_l2_a"),
          l3: _num("phase_l3_a"),
          unit: "A",
        ),
        legend: [
          VisualLegendItem("L1", VisualPalette.of(context).phase("L1")),
          VisualLegendItem("L2", VisualPalette.of(context).phase("L2")),
          VisualLegendItem("L3", VisualPalette.of(context).phase("L3")),
        ],
      ),
      _frame(
        "vis_fault_decay",
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _faultChart(context),
            const SizedBox(height: 8),
            HorizontalBarChart(
              bars: [
                _bar(
                    context,
                    strings.t("val_circuits_passed"),
                    _num("circuits_passed"),
                    "${_fmt(_num("circuits_passed"), 0)}",
                    color: VisualPalette.of(context).success),
                _bar(
                    context,
                    strings.t("val_circuits_failed"),
                    _num("circuits_failed"),
                    "${_fmt(_num("circuits_failed"), 0)}",
                    color: VisualPalette.of(context).error),
              ],
              semanticsLabel: strings.t("panel_checks"),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _transformerVisuals(BuildContext context) {
    final selected = _num("selected_kva");
    final demand = _inputNum("Demand") ?? selected * _num("loading_pct") / 100;
    return [
      _frame(
        "vis_source_load",
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SourceLoadDiagram(
              kind: "transformer",
              loadFraction: _num("loading_pct") / 100,
              loadLabel:
                  "${strings.t("val_loading")} ${_fmt(_num("loading_pct"), 1)}%",
              ratingLabel: "${_fmt(selected, 0)} kVA",
              semanticsLabel: strings.t("power_transformer"),
            ),
            const SizedBox(height: 8),
            HorizontalBarChart(
              bars: [
                _bar(context, strings.t("val_demand_kva"), demand,
                    "${_fmt(demand, 1)} kVA",
                    color: VisualPalette.of(context).primary),
                _bar(context, strings.t("val_selected_kva"), selected,
                    "${_fmt(selected, 0)} kVA",
                    color: VisualPalette.of(context).success, emphasized: true),
                _bar(
                    context,
                    strings.t("val_efficiency"),
                    _num("efficiency_pct"),
                    "${_fmt(_num("efficiency_pct"), 2)}%",
                    color: VisualPalette.of(context).tertiary),
              ],
              semanticsLabel: strings.t("vis_source_load"),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _generatorVisuals(BuildContext context) {
    final selected = _num("selected_kva");
    return [
      _frame(
        "vis_source_load",
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SourceLoadDiagram(
              kind: "generator",
              loadFraction: _num("loading_pct") / 100,
              loadLabel:
                  "${strings.t("val_loading")} ${_fmt(_num("loading_pct"), 1)}% · dip ${_fmt(_num("voltage_dip_pct"), 1)}%",
              ratingLabel: "${_fmt(selected, 0)} kVA",
              semanticsLabel: strings.t("power_generator"),
            ),
            const SizedBox(height: 8),
            HorizontalBarChart(
              bars: [
                _bar(context, strings.t("val_running_kva"), _num("running_kva"),
                    "${_fmt(_num("running_kva"), 1)} kVA",
                    color: VisualPalette.of(context).primary),
                _bar(
                    context,
                    strings.t("val_starting_kva"),
                    _num("starting_kva"),
                    "${_fmt(_num("starting_kva"), 1)} kVA",
                    color: VisualPalette.of(context).warning),
                _bar(context, strings.t("val_peak_kva"), _num("peak_kva"),
                    "${_fmt(_num("peak_kva"), 1)} kVA",
                    color: VisualPalette.of(context).error),
                _bar(context, strings.t("val_selected_kva"), selected,
                    "${_fmt(selected, 0)} kVA",
                    color: VisualPalette.of(context).success, emphasized: true),
              ],
              markerValue: selected,
              markerLabel: strings.t("val_selected_kva"),
              semanticsLabel: strings.t("vis_source_load"),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _upsVisuals(BuildContext context) {
    final autonomyMin = _inputNum("Autonomy") ?? 10;
    return [
      _frame(
        "vis_source_load",
        SourceLoadDiagram(
          kind: "ups",
          loadFraction: _num("loading_pct") / 100,
          loadLabel:
              "${strings.t("val_loading")} ${_fmt(_num("loading_pct"), 1)}%",
          ratingLabel: "${_fmt(_num("selected_kva"), 0)} kVA",
          semanticsLabel: strings.t("power_ups"),
        ),
      ),
      _frame(
        "vis_battery_discharge",
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _batteryChart(context, totalHours: autonomyMin / 60, xLabel: "h"),
            const SizedBox(height: 8),
            BatteryBlocksVisual(
              blocksPerString: _num("blocks_per_string", 1).round(),
              strings: _num("strings", 1).round(),
              label:
                  "${_fmt(_num("total_blocks"), 0)} × 12 V · ${_fmt(_num("battery_ah"), 1)} Ah",
              semanticsLabel: strings.t("vis_battery_blocks"),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _pfVisuals(BuildContext context) {
    final p = _inputNum("Load") ?? 0;
    final q1 = _num("q1_kvar");
    final q2 = _num("q2_kvar");
    return [
      _frame(
        "vis_power_triangle",
        _PowerTriangleVisual(
          pKw: p,
          q1Kvar: q1,
          q2Kvar: q2,
          strings: strings,
        ),
        legend: [
          VisualLegendItem(
              strings.t("vis_before"), VisualPalette.of(context).error),
          VisualLegendItem(
              strings.t("vis_after"), VisualPalette.of(context).success),
        ],
      ),
      _frame(
        "vis_capacitor_steps",
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CapacitorBankVisual(
              steps: _num("steps_count", 1).round(),
              stepKvar: _num("step_kvar"),
              bankKvar: _num("bank_kvar"),
              semanticsLabel: strings.t("vis_capacitor_steps"),
            ),
            const SizedBox(height: 8),
            HorizontalBarChart(
              bars: [
                _bar(context, strings.t("vis_before"), _num("current_before_a"),
                    "${_fmt(_num("current_before_a"), 1)} A",
                    color: VisualPalette.of(context).error),
                _bar(context, strings.t("vis_after"), _num("current_after_a"),
                    "${_fmt(_num("current_after_a"), 1)} A",
                    color: VisualPalette.of(context).success, emphasized: true),
              ],
              semanticsLabel: strings.t("vis_current_compare"),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _earthingVisuals(BuildContext context) {
    final rodNums = _numbersIn(result.inputs["Rod"]);
    final rodLength = rodNums.isNotEmpty ? rodNums.first : 3.0;
    final rodCount = rodNums.length >= 3
        ? rodNums.last.round()
        : _num("required_rods", 1).round();
    final target = _inputNum("Target");
    return [
      _frame(
        "vis_earthing_diagram",
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            EarthingDiagram(
              rodCount: rodCount,
              rodLengthM: rodLength,
              actualOhm: _v("r_rods_ohm"),
              targetOhm: target,
              semanticsLabel: strings.t("vis_earthing_diagram"),
            ),
            const SizedBox(height: 8),
            HorizontalBarChart(
              bars: [
                _bar(
                    context,
                    strings.t("val_r_single"),
                    _num("r_single_rod_ohm"),
                    "${_fmt(_num("r_single_rod_ohm"), 2)} Ω",
                    color: VisualPalette.of(context).outline),
                _bar(context, strings.t("val_r_rods"), _num("r_rods_ohm"),
                    "${_fmt(_num("r_rods_ohm"), 2)} Ω",
                    color: VisualPalette.of(context).primary, emphasized: true),
                if (target != null)
                  _bar(context, strings.t("vis_target"), target,
                      "${_fmt(target, 1)} Ω",
                      color: VisualPalette.of(context).success),
                if (_num("max_ra_for_rcd_ohm") > 0)
                  _bar(
                      context,
                      strings.t("val_max_ra"),
                      _num("max_ra_for_rcd_ohm"),
                      "${_fmt(_num("max_ra_for_rcd_ohm"), 0)} Ω",
                      color: VisualPalette.of(context).warning),
              ],
              markerValue: target,
              markerLabel: target == null ? null : strings.t("vis_target"),
              semanticsLabel: strings.t("vis_earthing_diagram"),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _sldVisuals(BuildContext context) {
    final total = _num("feeder_count");
    final failed = _num("failed_feeders");
    return [
      _frame(
        "vis_sld_summary",
        HorizontalBarChart(
          bars: [
            _bar(context, strings.t("panel_pass"), max(0, total - failed),
                "${_fmt(max(0, total - failed), 0)}",
                color: VisualPalette.of(context).success),
            _bar(context, strings.t("panel_fail"), failed, "${_fmt(failed, 0)}",
                color: VisualPalette.of(context).error),
          ],
          semanticsLabel: strings.t("vis_sld_summary"),
        ),
        captionKey: "vis_sld_caption",
      ),
    ];
  }

  List<Widget> _detectorVisuals(BuildContext context) {
    return [
      _frame(
        "vis_detector_coverage",
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ModuleIllustration(
              kind: "detector",
              size: 72,
              semanticsLabel: strings.t("fire_detector"),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: HorizontalBarChart(
                bars: [
                  _bar(
                      context,
                      strings.t("val_area_per_det"),
                      _num("area_per_detector_m2"),
                      "${_fmt(_num("area_per_detector_m2"), 1)} m²",
                      color: VisualPalette.of(context).primary,
                      emphasized: true),
                  _bar(
                      context,
                      strings.t("val_max_area_det"),
                      _num("max_area_per_detector_m2"),
                      "${_fmt(_num("max_area_per_detector_m2"), 0)} m²",
                      color: VisualPalette.of(context).success),
                  _bar(context, strings.t("val_spacing_x"), _num("spacing_x_m"),
                      "${_fmt(_num("spacing_x_m"), 1)} m",
                      color: VisualPalette.of(context).phase("L3")),
                  _bar(context, strings.t("val_spacing_y"), _num("spacing_y_m"),
                      "${_fmt(_num("spacing_y_m"), 1)} m",
                      color: VisualPalette.of(context).phase("L1")),
                ],
                markerValue: _v("max_spacing_m"),
                markerLabel: strings.t("val_max_spacing"),
                semanticsLabel: strings.t("vis_detector_coverage"),
              ),
            ),
          ],
        ),
        captionKey: "vis_detector_caption",
      ),
    ];
  }

  List<Widget> _fireLoopVisuals(BuildContext context) {
    final supply = _inputNum("Supply") ?? 24;
    return [
      _frame(
        "vis_fire_loop",
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FireLoopVisual(
              devices:
                  _num("devices_per_loop_used", _num("total_devices")).round(),
              isolators: _num("isolators_per_loop").round(),
              endVoltageBreakV: _num("end_voltage_break_v"),
              supplyVoltageV: supply,
              semanticsLabel: strings.t("vis_fire_loop"),
            ),
            const SizedBox(height: 8),
            HorizontalBarChart(
              bars: [
                _bar(
                    context,
                    strings.t("val_end_v_normal"),
                    _num("end_voltage_normal_v"),
                    "${_fmt(_num("end_voltage_normal_v"), 1)} V",
                    color: VisualPalette.of(context).success),
                _bar(
                    context,
                    strings.t("val_end_v_break"),
                    _num("end_voltage_break_v"),
                    "${_fmt(_num("end_voltage_break_v"), 1)} V",
                    color: VisualPalette.of(context).warning,
                    emphasized: true),
                _bar(context, strings.t("fe_supply_v"), supply,
                    "${_fmt(supply, 0)} V",
                    color: VisualPalette.of(context).primary),
              ],
              semanticsLabel: strings.t("vis_fire_loop"),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _fireBatteryVisuals(BuildContext context) {
    final standbyNums = _numbersIn(result.inputs["Standby"]);
    final standbyH = standbyNums.isNotEmpty ? standbyNums.first : 24.0;
    final alarmMin = standbyNums.length > 1 ? standbyNums[1] : 30.0;
    final totalH = standbyH + alarmMin / 60;
    return [
      _frame(
        "vis_battery_discharge",
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _batteryChart(
              context,
              totalHours: totalH,
              alarmFraction: totalH <= 0 ? 0 : (alarmMin / 60) / totalH,
            ),
            const SizedBox(height: 8),
            BatteryBlocksVisual(
              blocksPerString: _num("blocks_per_string", 2).round(),
              strings: _num("strings", 1).round(),
              label:
                  "${_fmt(_num("selected_ah"), 0)} Ah · ${_fmt(_num("achieved_standby_h"), 1)} h",
              semanticsLabel: strings.t("vis_battery_blocks"),
            ),
            const SizedBox(height: 8),
            HorizontalBarChart(
              bars: [
                _bar(context, strings.t("val_standby_ah"), _num("standby_ah"),
                    "${_fmt(_num("standby_ah"), 2)} Ah",
                    color: VisualPalette.of(context).primary),
                _bar(context, strings.t("val_alarm_ah"), _num("alarm_ah"),
                    "${_fmt(_num("alarm_ah"), 2)} Ah",
                    color: VisualPalette.of(context).error),
                _bar(context, strings.t("val_selected_ah"), _num("selected_ah"),
                    "${_fmt(_num("selected_ah"), 0)} Ah",
                    color: VisualPalette.of(context).success, emphasized: true),
              ],
              semanticsLabel: strings.t("vis_battery_discharge"),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _sounderVisuals(BuildContext context) {
    return [
      _frame(
        "vis_sounder_coverage",
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SounderCoverageVisual(
              radiusM: _num("coverage_radius_m"),
              spacingM: _num("spacing_m"),
              count: _num("sounder_count", 1).round(),
              semanticsLabel: strings.t("vis_sounder_coverage"),
            ),
            const SizedBox(height: 8),
            HorizontalBarChart(
              bars: [
                _bar(
                    context,
                    strings.t("val_required_dba"),
                    _num("required_dba"),
                    "${_fmt(_num("required_dba"), 0)} dB(A)",
                    color: VisualPalette.of(context).warning),
                _bar(context, strings.t("val_min_spl"), _num("min_spl_dba"),
                    "${_fmt(_num("min_spl_dba"), 1)} dB(A)",
                    color: VisualPalette.of(context).success, emphasized: true),
              ],
              markerValue: _v("required_dba"),
              markerLabel: strings.t("val_required_dba"),
              semanticsLabel: strings.t("vis_sounder_coverage"),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _cctvVisuals(BuildContext context) {
    return [
      _frame(
        "vis_cctv_coverage",
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CctvVisual(
              cameras: _num("total_cameras", 1).round(),
              semanticsLabel: strings.t("vis_cctv_coverage"),
            ),
            const SizedBox(height: 8),
            HorizontalBarChart(
              bars: [
                _bar(context, "PoE", _num("poe_total_w"),
                    "${_fmt(_num("poe_total_w"), 1)} W",
                    color: VisualPalette.of(context).primary, emphasized: true),
                _bar(
                    context,
                    strings.t("val_recommended_budget"),
                    _num("recommended_budget_w"),
                    "${_fmt(_num("recommended_budget_w"), 0)} W",
                    color: VisualPalette.of(context).success),
                _bar(context, strings.t("val_storage_tb"), _num("storage_tb"),
                    "${_fmt(_num("storage_tb"), 2)} TB",
                    color: VisualPalette.of(context).phase("L3")),
                _bar(
                    context,
                    strings.t("val_required_tb"),
                    _num("required_storage_tb"),
                    "${_fmt(_num("required_storage_tb"), 2)} TB",
                    color: VisualPalette.of(context).warning),
              ],
              semanticsLabel: strings.t("vis_cctv_coverage"),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _accessVisuals(BuildContext context) {
    return [
      _frame(
        "vis_access_diagram",
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AccessControlVisual(
              doors:
                  _inputNum("Doors")?.round() ?? _num("locks_total", 1).round(),
              readers: _num("readers_total").round(),
              locks: _num("locks_total").round(),
              semanticsLabel: strings.t("vis_access_diagram"),
            ),
            const SizedBox(height: 8),
            HorizontalBarChart(
              bars: [
                _bar(
                    context,
                    strings.t("val_quiescent_a"),
                    _num("quiescent_current_a"),
                    "${_fmt(_num("quiescent_current_a"), 2)} A",
                    color: VisualPalette.of(context).primary),
                _bar(context, strings.t("val_peak_a"), _num("peak_current_a"),
                    "${_fmt(_num("peak_current_a"), 2)} A",
                    color: VisualPalette.of(context).error, emphasized: true),
                if (_v("recommended_psu_a") != null)
                  _bar(
                      context,
                      strings.t("val_recommended_psu"),
                      _num("recommended_psu_a"),
                      "${_fmt(_num("recommended_psu_a"), 0)} A",
                      color: VisualPalette.of(context).success),
              ],
              semanticsLabel: strings.t("vis_access_diagram"),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _cablingVisuals(BuildContext context) {
    return [
      _frame(
        "vis_cabling_channel",
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StructuredCablingVisual(
              channelLengthM: _num("channel_length_m"),
              pdVoltageV: _v("pd_voltage_v"),
              pdPowerW: _inputNum("PoE", index: 1),
              semanticsLabel: strings.t("vis_cabling_channel"),
            ),
            const SizedBox(height: 8),
            HorizontalBarChart(
              bars: [
                _bar(
                    context,
                    strings.t("val_channel_length"),
                    _num("channel_length_m"),
                    "${_fmt(_num("channel_length_m"), 0)} m",
                    color: VisualPalette.of(context).primary,
                    emphasized: true),
                _bar(
                    context,
                    strings.t("val_max_pd_power"),
                    _num("max_pd_power_w"),
                    "${_fmt(_num("max_pd_power_w"), 1)} W",
                    color: VisualPalette.of(context).success),
                if (_v("pse_power_w") != null)
                  _bar(context, strings.t("val_pse_power"), _num("pse_power_w"),
                      "${_fmt(_num("pse_power_w"), 1)} W",
                      color: VisualPalette.of(context).warning),
              ],
              markerValue: 100,
              markerLabel: "100 m",
              semanticsLabel: strings.t("vis_cabling_channel"),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _insulationVisuals(BuildContext context) {
    return [
      _frame(
        "vis_test_diagram",
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TestInstrumentVisual(
              kind: "insulation",
              passed: result.ok,
              semanticsLabel: strings.t("site_insulation"),
            ),
            const SizedBox(height: 8),
            HorizontalBarChart(
              bars: [
                _bar(
                    context,
                    strings.t("val_min_mohm"),
                    _num("min_required_mohm"),
                    "${_fmt(_num("min_required_mohm"), 2)} MΩ",
                    color: VisualPalette.of(context).warning),
                _bar(
                    context,
                    strings.t("val_corrected_mohm"),
                    _num("corrected_resistance_mohm"),
                    "${_fmt(_num("corrected_resistance_mohm"), 2)} MΩ",
                    color: result.ok
                        ? VisualPalette.of(context).success
                        : VisualPalette.of(context).error,
                    emphasized: true),
              ],
              markerValue: _v("min_required_mohm"),
              markerLabel: strings.t("val_min_mohm"),
              semanticsLabel: strings.t("site_insulation"),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _loopTestVisuals(BuildContext context) {
    final measured = _inputNum("Measured Zs") ?? 0;
    final device = _inputText("Device", "C16");
    final curve = device.isNotEmpty ? device[0].toUpperCase() : "C";
    final deviceNums = _numbersIn(device);
    final inA = deviceNums.isEmpty ? 16.0 : deviceNums.first;
    final ifA = _num("prospective_fault_current_a");
    return [
      _frame(
        "vis_test_diagram",
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TestInstrumentVisual(
              kind: "loop",
              passed: result.ok,
              semanticsLabel: strings.t("site_loop"),
            ),
            const SizedBox(height: 8),
            HorizontalBarChart(
              bars: [
                _bar(context, "Zs", measured, "${_fmt(measured, 3)} Ω",
                    color: result.ok
                        ? VisualPalette.of(context).success
                        : VisualPalette.of(context).error,
                    emphasized: true),
                _bar(
                    context,
                    strings.t("val_zs_80"),
                    _num("zs_80pct_limit_ohm"),
                    "${_fmt(_num("zs_80pct_limit_ohm"), 3)} Ω",
                    color: VisualPalette.of(context).warning),
                _bar(context, strings.t("val_zs_max"), _num("zs_max_ohm"),
                    "${_fmt(_num("zs_max_ohm"), 3)} Ω",
                    color: VisualPalette.of(context).primary),
              ],
              markerValue: _v("zs_80pct_limit_ohm"),
              markerLabel: "80%",
              semanticsLabel: strings.t("site_loop"),
            ),
            const SizedBox(height: 8),
            BreakerCurveChart(
              selectedCurve: ["B", "C", "D"].contains(curve) ? curve : "C",
              operatingMultiple: inA > 0 ? ifA / inA : null,
              semanticsLabel: strings.t("vis_breaker_curve"),
            ),
          ],
        ),
        captionKey: "vis_breaker_curve_caption",
      ),
    ];
  }

  List<Widget> _rcdVisuals(BuildContext context) {
    return [
      _frame(
        "vis_test_diagram",
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TestInstrumentVisual(
              kind: "rcd",
              passed: result.ok,
              semanticsLabel: strings.t("site_rcd"),
            ),
            const SizedBox(height: 8),
            HorizontalBarChart(
              bars: [
                if (_v("trip_time_1x_ms") != null)
                  _bar(
                      context,
                      strings.t("val_trip_1x"),
                      _num("trip_time_1x_ms"),
                      "${_fmt(_num("trip_time_1x_ms"), 0)} ms",
                      color: VisualPalette.of(context).primary),
                _bar(
                    context,
                    strings.t("val_limit_1x_max"),
                    _num("limit_1x_max_ms"),
                    "${_fmt(_num("limit_1x_max_ms"), 0)} ms",
                    color: VisualPalette.of(context).warning),
                if (_v("trip_time_5x_ms") != null)
                  _bar(
                      context,
                      strings.t("val_trip_5x"),
                      _num("trip_time_5x_ms"),
                      "${_fmt(_num("trip_time_5x_ms"), 0)} ms",
                      color: VisualPalette.of(context).phase("L3")),
                _bar(
                    context,
                    strings.t("val_limit_5x_max"),
                    _num("limit_5x_max_ms"),
                    "${_fmt(_num("limit_5x_max_ms"), 0)} ms",
                    color: VisualPalette.of(context).success),
                if (_v("ramp_trip_ma") != null)
                  _bar(
                      context,
                      strings.t("val_ramp_trip"),
                      _num("ramp_trip_ma"),
                      "${_fmt(_num("ramp_trip_ma"), 0)} mA",
                      color: VisualPalette.of(context).tertiary,
                      emphasized: true),
              ],
              semanticsLabel: strings.t("site_rcd"),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _earthTestVisuals(BuildContext context) {
    return [
      _frame(
        "vis_earthing_diagram",
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            EarthingDiagram(
              rodCount: 1,
              rodLengthM: _inputNum("Electrode") ?? 3,
              actualOhm: _v("corrected_ra_ohm"),
              targetOhm: _v("target_ra_ohm"),
              semanticsLabel: strings.t("site_earth"),
            ),
            const SizedBox(height: 8),
            HorizontalBarChart(
              bars: [
                _bar(
                    context,
                    strings.t("val_corrected_ra"),
                    _num("corrected_ra_ohm"),
                    "${_fmt(_num("corrected_ra_ohm"), 2)} Ω",
                    color: result.ok
                        ? VisualPalette.of(context).success
                        : VisualPalette.of(context).error,
                    emphasized: true),
                _bar(context, strings.t("val_target_ra"), _num("target_ra_ohm"),
                    "${_fmt(_num("target_ra_ohm"), 1)} Ω",
                    color: VisualPalette.of(context).primary),
                _bar(
                    context,
                    strings.t("val_probe_current"),
                    _num("current_probe_distance_m"),
                    "${_fmt(_num("current_probe_distance_m"), 1)} m",
                    color: VisualPalette.of(context).outline),
                _bar(
                    context,
                    strings.t("val_probe_voltage"),
                    _num("voltage_probe_distance_m"),
                    "${_fmt(_num("voltage_probe_distance_m"), 1)} m",
                    color: VisualPalette.of(context).tertiary),
              ],
              markerValue: _v("target_ra_ohm"),
              markerLabel: strings.t("val_target_ra"),
              semanticsLabel: strings.t("site_earth"),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _continuityVisuals(BuildContext context) {
    final conductorNums = _numbersIn(result.inputs["Conductors"]);
    final phaseSize = conductorNums.isNotEmpty ? conductorNums.first : 2.5;
    final cpcSize = conductorNums.length > 1 ? conductorNums[1] : phaseSize;
    return [
      _frame(
        "vis_test_diagram",
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CableCrossSection(
              sizeMm2: phaseSize,
              phases: 1,
              peSizeMm2: cpcSize,
              height: 140,
              semanticsLabel: strings.t("vis_cable_section"),
            ),
            const SizedBox(height: 8),
            HorizontalBarChart(
              bars: [
                _bar(context, "R1", _num("r1_ohm"),
                    "${_fmt(_num("r1_ohm"), 3)} Ω",
                    color: VisualPalette.of(context).phase("L1")),
                _bar(context, "R2", _num("r2_ohm"),
                    "${_fmt(_num("r2_ohm"), 3)} Ω",
                    color: VisualPalette.of(context).phase("PE")),
                _bar(
                    context,
                    strings.t("val_expected_r1r2"),
                    _num("expected_r1r2_ohm"),
                    "${_fmt(_num("expected_r1r2_ohm"), 3)} Ω",
                    color: VisualPalette.of(context).primary),
                if (_v("measured_ohm") != null)
                  _bar(context, strings.t("val_measured"), _num("measured_ohm"),
                      "${_fmt(_num("measured_ohm"), 3)} Ω",
                      color: result.ok
                          ? VisualPalette.of(context).success
                          : VisualPalette.of(context).error,
                      emphasized: true),
              ],
              semanticsLabel: strings.t("site_continuity"),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _sessionVisuals(BuildContext context) {
    return [
      _frame(
        "vis_test_summary",
        HorizontalBarChart(
          bars: [
            _bar(context, strings.t("val_passed_records"),
                _num("passed_records"), "${_fmt(_num("passed_records"), 0)}",
                color: VisualPalette.of(context).success, emphasized: true),
            _bar(context, strings.t("val_failed_records"),
                _num("failed_records"), "${_fmt(_num("failed_records"), 0)}",
                color: VisualPalette.of(context).error),
            _bar(context, strings.t("val_total_records"), _num("total_records"),
                "${_fmt(_num("total_records"), 0)}",
                color: VisualPalette.of(context).primary),
          ],
          semanticsLabel: strings.t("vis_test_summary"),
        ),
      ),
    ];
  }

  List<Widget> _checklistVisuals(BuildContext context) {
    return [
      _frame(
        "vis_test_summary",
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ModuleIllustration(
              kind: "checklist",
              size: 72,
              semanticsLabel: strings.t("site_checklist"),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: HorizontalBarChart(
                bars: [
                  _bar(context, strings.t("st_checklist_visual"),
                      _num("visual_items"), "${_fmt(_num("visual_items"), 0)}",
                      color: VisualPalette.of(context).primary),
                  _bar(context, strings.t("st_checklist_tests"),
                      _num("test_items"), "${_fmt(_num("test_items"), 0)}",
                      color: VisualPalette.of(context).success),
                  _bar(context, strings.t("val_total_items"),
                      _num("total_items"), "${_fmt(_num("total_items"), 0)}",
                      color: VisualPalette.of(context).warning,
                      emphasized: true),
                ],
                semanticsLabel: strings.t("vis_test_summary"),
              ),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _fallbackVisuals(BuildContext context) {
    final entries = result.values.entries.take(5).toList();
    if (entries.isEmpty) {
      return [
        _frame(
          "vis_diagram",
          ModuleIllustration(
            kind: "tools",
            size: 84,
            semanticsLabel: strings.t("vis_diagram"),
          ),
        ),
      ];
    }
    final palette = VisualPalette.of(context);
    final colors = [
      palette.primary,
      palette.success,
      palette.warning,
      palette.tertiary,
      palette.phase("L3")
    ];
    return [
      _frame(
        "vis_diagram",
        HorizontalBarChart(
          bars: [
            for (var i = 0; i < entries.length; i++)
              _bar(
                context,
                entries[i].key.replaceAll("_", " "),
                entries[i].value,
                _fmt(entries[i].value, 2),
                color: colors[i % colors.length],
              ),
          ],
          semanticsLabel: strings.t("vis_diagram"),
        ),
      ),
    ];
  }
}

class _PowerTriangleVisual extends StatelessWidget {
  final double pKw;
  final double q1Kvar;
  final double q2Kvar;
  final AppStrings strings;

  const _PowerTriangleVisual({
    required this.pKw,
    required this.q1Kvar,
    required this.q2Kvar,
    required this.strings,
  });

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: SizedBox(
        height: 210,
        child: CustomPaint(
          painter: _PowerTrianglePainter(
            pKw: pKw,
            q1Kvar: q1Kvar,
            q2Kvar: q2Kvar,
            palette: VisualPalette.of(context),
          ),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _PowerTrianglePainter extends CustomPainter {
  final double pKw;
  final double q1Kvar;
  final double q2Kvar;
  final VisualPalette palette;
  final VisualTextPainter _text = VisualTextPainter();

  _PowerTrianglePainter({
    required this.pKw,
    required this.q1Kvar,
    required this.q2Kvar,
    required this.palette,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final origin = Offset(size.width * 0.16, size.height * 0.72);
    final maxQ = max(max(q1Kvar.abs(), q2Kvar.abs()), max(pKw.abs() * 0.2, 1));
    final scaleX = (size.width * 0.68) / max(pKw.abs(), 1);
    final scaleY = (size.height * 0.52) / maxQ;
    Offset point(double p, double q) =>
        Offset(origin.dx + p * scaleX, origin.dy - q * scaleY);

    final axis = Paint()
      ..color = palette.outline
      ..strokeWidth = 1.2;
    canvas.drawLine(origin, Offset(size.width - 14, origin.dy), axis);
    canvas.drawLine(origin, Offset(origin.dx, 14), axis);

    void triangle(double q, Color color, String qLabel, String sLabel) {
      final pEnd = point(pKw, 0);
      final top = point(pKw, q);
      final path = Path()
        ..moveTo(origin.dx, origin.dy)
        ..lineTo(pEnd.dx, pEnd.dy)
        ..lineTo(top.dx, top.dy)
        ..close();
      canvas.drawPath(path, Paint()..color = color.withValues(alpha: 0.10));
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2,
      );
      _text.draw(
        canvas,
        qLabel,
        Offset(top.dx + 6, (top.dy + origin.dy) / 2),
        color: color,
        fontSize: 10.5,
        fontWeight: FontWeight.w700,
        maxWidth: 90,
      );
      _text.draw(
        canvas,
        sLabel,
        Offset((origin.dx + top.dx) / 2, (origin.dy + top.dy) / 2 - 10),
        color: color,
        fontSize: 10.5,
        fontWeight: FontWeight.w700,
        align: TextAlign.center,
        maxWidth: 90,
      );
    }

    triangle(q1Kvar, palette.error, "Q1 ${q1Kvar.toStringAsFixed(1)}", "S1");
    triangle(q2Kvar, palette.success, "Q2 ${q2Kvar.toStringAsFixed(1)}", "S2");

    _text.draw(
      canvas,
      "P ${pKw.toStringAsFixed(1)} kW",
      Offset((origin.dx + point(pKw, 0).dx) / 2, origin.dy + 16),
      color: palette.text,
      fontSize: 11,
      fontWeight: FontWeight.w700,
      align: TextAlign.center,
      maxWidth: 140,
    );
    _text.draw(
      canvas,
      "φ1 > φ2",
      origin + const Offset(34, -18),
      color: palette.mutedText,
      fontSize: 10.5,
      align: TextAlign.center,
      maxWidth: 80,
    );
    canvas.drawArc(
      Rect.fromCenter(center: origin, width: 72, height: 72),
      -0.65,
      0.65,
      false,
      Paint()
        ..color = palette.mutedText
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
  }

  @override
  bool shouldRepaint(_PowerTrianglePainter old) =>
      old.pKw != pKw ||
      old.q1Kvar != q1Kvar ||
      old.q2Kvar != q2Kvar ||
      old.palette != palette;
}

/// Stacked daylight-factor component bar (Phase 13): sky + external +
/// internal segments against the target marker.
class _StackedDfBar extends StatelessWidget {
  final double sky;
  final double external;
  final double internal;
  final double total;
  final double target;
  final Color skyColor;
  final Color externalColor;
  final Color internalColor;
  final Color trackColor;
  final Color targetColor;

  const _StackedDfBar({
    required this.sky,
    required this.external,
    required this.internal,
    required this.total,
    required this.target,
    required this.skyColor,
    required this.externalColor,
    required this.internalColor,
    required this.trackColor,
    required this.targetColor,
  });

  @override
  Widget build(BuildContext context) {
    final scaleMax = max(total, target) * 1.15;
    final maxV = scaleMax <= 0 ? 1.0 : scaleMax;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: SizedBox(
        height: 44,
        child: CustomPaint(
          painter: _StackedDfPainter(
            sky: sky,
            external: external,
            internal: internal,
            total: total,
            target: target,
            maxV: maxV,
            skyColor: skyColor,
            externalColor: externalColor,
            internalColor: internalColor,
            trackColor: trackColor,
            targetColor: targetColor,
          ),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _StackedDfPainter extends CustomPainter {
  final double sky;
  final double external;
  final double internal;
  final double total;
  final double target;
  final double maxV;
  final Color skyColor;
  final Color externalColor;
  final Color internalColor;
  final Color trackColor;
  final Color targetColor;
  final VisualTextPainter _text = VisualTextPainter();

  _StackedDfPainter({
    required this.sky,
    required this.external,
    required this.internal,
    required this.total,
    required this.target,
    required this.maxV,
    required this.skyColor,
    required this.externalColor,
    required this.internalColor,
    required this.trackColor,
    required this.targetColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const left = 6.0;
    final plotW = size.width - left * 2;
    if (plotW <= 0) return;
    double px(double v) => left + (v / maxV).clamp(0.0, 1.0) * plotW;
    final barRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(left, 10, plotW, 16),
      const Radius.circular(4),
    );
    canvas.drawRRect(barRect, Paint()..color = trackColor);
    var acc = 0.0;
    for (final (value, color) in [
      (sky, skyColor),
      (external, externalColor),
      (internal, internalColor),
    ]) {
      if (value <= 0) continue;
      final x0 = px(acc);
      final x1 = px(acc + value);
      canvas.save();
      canvas.clipRRect(barRect);
      canvas.drawRect(
          Rect.fromLTRB(x0, 10, x1, 26), Paint()..color = color);
      canvas.restore();
      if (x1 - x0 > 34) {
        _text.draw(
          canvas,
          value.toStringAsFixed(1),
          Offset((x0 + x1) / 2, 18),
          color: Colors.white,
          fontSize: 10,
          fontWeight: FontWeight.w700,
          align: TextAlign.center,
          maxWidth: x1 - x0,
        );
      }
      acc += value;
    }
    final tx = px(target);
    canvas.drawLine(
      Offset(tx, 4),
      Offset(tx, 32),
      Paint()
        ..color = targetColor
        ..strokeWidth = 2,
    );
    _text.draw(
      canvas,
      "DF ${total.toStringAsFixed(2)}%",
      Offset(px(total), 38),
      color: targetColor,
      fontSize: 10,
      fontWeight: FontWeight.w700,
      align: TextAlign.center,
      maxWidth: 110,
    );
  }

  @override
  bool shouldRepaint(_StackedDfPainter old) =>
      old.sky != sky ||
      old.external != external ||
      old.internal != internal ||
      old.total != total ||
      old.target != target;
}

/// DXF bounds/rooms summary drawing (Phase 13): background segments in
/// grey, detected room rectangles outlined, bounds rectangle dashed.
class _DxfBoundsView extends StatelessWidget {
  final List<(double, double, double, double)> segments;
  final List<(double, double, double, double, String)> rooms;
  final double minX;
  final double minY;
  final double maxX;
  final double maxY;
  final VisualPalette palette;

  const _DxfBoundsView({
    required this.segments,
    required this.rooms,
    required this.minX,
    required this.minY,
    required this.maxX,
    required this.maxY,
    required this.palette,
  });

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: SizedBox(
        height: 190,
        child: CustomPaint(
          painter: _DxfBoundsPainter(
            segments: segments,
            rooms: rooms,
            minX: minX,
            minY: minY,
            maxX: maxX,
            maxY: maxY,
            palette: palette,
          ),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _DxfBoundsPainter extends CustomPainter {
  final List<(double, double, double, double)> segments;
  final List<(double, double, double, double, String)> rooms;
  final double minX;
  final double minY;
  final double maxX;
  final double maxY;
  final VisualPalette palette;
  final VisualTextPainter _text = VisualTextPainter();

  _DxfBoundsPainter({
    required this.segments,
    required this.rooms,
    required this.minX,
    required this.minY,
    required this.maxX,
    required this.maxY,
    required this.palette,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const pad = 26.0;
    final spanX = max(maxX - minX, 0.01);
    final spanY = max(maxY - minY, 0.01);
    final scale = min((size.width - pad * 2) / spanX, (size.height - pad * 2) / spanY);
    final wPx = spanX * scale;
    final hPx = spanY * scale;
    final ox = (size.width - wPx) / 2;
    final oy = (size.height - hPx) / 2;
    double px(double x) => ox + (x - minX) * scale;
    double py(double y) => oy + hPx - (y - minY) * scale;

    // Bounds rectangle (dashed).
    final boundsPaint = Paint()
      ..color = palette.outline.withValues(alpha: 0.6)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final bounds = Rect.fromLTRB(px(minX), py(maxY), px(maxX), py(minY));
    var dashX = bounds.left;
    while (dashX < bounds.right) {
      final end = min(dashX + 6, bounds.right);
      canvas.drawLine(Offset(dashX, bounds.top), Offset(end, bounds.top), boundsPaint);
      canvas.drawLine(Offset(dashX, bounds.bottom), Offset(end, bounds.bottom), boundsPaint);
      dashX += 10;
    }
    var dashY = bounds.top;
    while (dashY < bounds.bottom) {
      final end = min(dashY + 6, bounds.bottom);
      canvas.drawLine(Offset(bounds.left, dashY), Offset(bounds.left, end), boundsPaint);
      canvas.drawLine(Offset(bounds.right, dashY), Offset(bounds.right, end), boundsPaint);
      dashY += 10;
    }

    // Background segments (capped for paint cost).
    final segPaint = Paint()
      ..color = palette.mutedText.withValues(alpha: 0.65)
      ..strokeWidth = 1;
    final cap = min(segments.length, 800);
    for (var i = 0; i < cap; i++) {
      final (x1, y1, x2, y2) = segments[i];
      canvas.drawLine(Offset(px(x1), py(y1)), Offset(px(x2), py(y2)), segPaint);
    }

    // Detected rooms.
    final roomStroke = Paint()
      ..color = palette.primary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8;
    final roomFill = Paint()..color = palette.primary.withValues(alpha: 0.12);
    for (final (x, y, l, w, name) in rooms) {
      final rect = Rect.fromLTRB(px(x), py(y + w), px(x + l), py(y));
      canvas.drawRect(rect, roomFill);
      canvas.drawRect(rect, roomStroke);
      if (name.isNotEmpty && rect.width > 34 && rect.height > 14) {
        _text.draw(
          canvas,
          name,
          rect.center,
          color: palette.text,
          fontSize: 9.5,
          fontWeight: FontWeight.w600,
          align: TextAlign.center,
          maxWidth: rect.width - 4,
        );
      }
    }

    _text.draw(
      canvas,
      "${spanX.toStringAsFixed(1)} m",
      Offset(size.width / 2, bounds.bottom + 12),
      color: palette.mutedText,
      fontSize: 10,
      align: TextAlign.center,
      maxWidth: 120,
    );
    _text.draw(
      canvas,
      "${spanY.toStringAsFixed(1)} m",
      Offset(bounds.left - 12, size.height / 2),
      color: palette.mutedText,
      fontSize: 10,
      align: TextAlign.center,
      maxWidth: 60,
    );
  }

  @override
  bool shouldRepaint(_DxfBoundsPainter old) =>
      old.segments != segments ||
      old.rooms != rooms ||
      old.minX != minX ||
      old.minY != minY ||
      old.maxX != maxX ||
      old.maxY != maxY ||
      old.palette != palette;
}
