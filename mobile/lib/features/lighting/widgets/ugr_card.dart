import "package:flutter/material.dart";

import "../../../core/calc/calc_result.dart";
import "../../../core/calc/photometry.dart";
import "../../../core/l10n/app_strings.dart";
import "../../../core/lighting/luminaire_models.dart";
import "../../../core/visuals/visual_style.dart";

/// Run the UGR check for a calculated layout. Returns the result, or
/// an error message when the engine rejects the inputs (the main
/// lighting result stays visible either way).
(CalcResult?, String?) tryCalculateUgr(
  AppStrings s, {
  required double lengthM,
  required double widthM,
  required double ceilingM,
  required double workplaneM,
  required Luminaire luminaire,
  required List<(double, double)> positions,
  String? spaceType,
  double maintenanceFactor = 0.8,
  String reflectanceSet = "70/50/20",
}) {
  try {
    final result = calculateUgr(
      lengthM: lengthM,
      widthM: widthM,
      ceilingM: ceilingM,
      workplaneM: workplaneM,
      luminaire: luminaire,
      positions: positions,
      spaceType: spaceType,
      maintenanceFactor: maintenanceFactor,
      reflectanceSet: reflectanceSet,
    );
    return (result, null);
  } on CalcValidationException catch (e) {
    return (null, "${s.t("ugr_title")}: ${s.t(e.messageKey)} (${e.field})");
  }
}

/// One parsed UGR observer row (defensive against engine key variants).
class UgrObserverRow {
  final int index;
  final double? xM;
  final double? yM;
  final double? directionDeg;
  final double? ugr;

  const UgrObserverRow({
    required this.index,
    this.xM,
    this.yM,
    this.directionDeg,
    this.ugr,
  });
}

List<UgrObserverRow> parseUgrObservers(CalcResult result) {
  final raw = result.details["observers"];
  if (raw is! List) return const [];
  double? numOf(Map m, List<String> keys) {
    for (final k in keys) {
      final v = m[k];
      if (v is num) return v.toDouble();
    }
    return null;
  }

  final rows = <UgrObserverRow>[];
  for (var i = 0; i < raw.length; i++) {
    final e = raw[i];
    if (e is! Map) continue;
    final m = Map<String, dynamic>.from(e);
    double? x = numOf(m, const ["x_m", "x", "observer_x_m"]);
    double? y = numOf(m, const ["y_m", "y", "observer_y_m"]);
    final pos = m["position"] ?? m["observer_position"];
    if (pos is List && pos.length >= 2) {
      x ??= (pos[0] as num?)?.toDouble();
      y ??= (pos[1] as num?)?.toDouble();
    }
    rows.add(UgrObserverRow(
      index: i + 1,
      xM: x,
      yM: y,
      directionDeg: numOf(m, const [
        "view_direction_deg",
        "direction_deg",
        "view_deg",
        "azimuth_deg",
      ]),
      ugr: numOf(m, const ["ugr", "ugr_value", "value"]),
    ));
  }
  return rows;
}

/// UGR summary card (Phase 13): max UGR vs limit with pass/fail
/// colour, background luminance and the per-observer list.
class UgrCard extends StatelessWidget {
  final CalcResult result;
  final AppStrings strings;

  const UgrCard({super.key, required this.result, required this.strings});

  @override
  Widget build(BuildContext context) {
    final s = strings;
    final theme = Theme.of(context);
    final palette = VisualPalette.of(context);
    final ugrMax = result.values["ugr_max"];
    final limit = result.values["ugr_limit"];
    final lb = result.values["background_luminance_cd_m2"];
    final passed = limit == null || ugrMax == null
        ? result.ok
        : ugrMax <= limit;
    final statusColor = limit == null
        ? palette.mutedText
        : (passed ? palette.success : palette.error);
    final observers = parseUgrObservers(result);

    Widget row(String label, String value, {Color? color}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(child: Text(label)),
              Text(
                value,
                textDirection: TextDirection.ltr,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: color,
                ),
              ),
            ],
          ),
        );

    return Card(
      key: const Key("ugr_card"),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  limit == null
                      ? Icons.info_outline
                      : (passed ? Icons.check_circle : Icons.warning_amber),
                  color: statusColor,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(s.t("ugr_title"),
                      style: theme.textTheme.titleMedium),
                ),
                if (limit != null)
                  Chip(
                    label: Text(passed ? s.t("ugr_pass") : s.t("ugr_fail")),
                    backgroundColor: statusColor.withValues(alpha: 0.15),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (ugrMax != null)
              row(s.t("ugr_max"), ugrMax.toStringAsFixed(1),
                  color: statusColor),
            if (limit != null)
              row(s.t("ugr_limit"), limit.toStringAsFixed(0)),
            if (lb != null)
              row(s.t("ugr_background"), "${lb.toStringAsFixed(1)} cd/m²"),
            if (ugrMax != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: HorizontalBarChart(
                  bars: [
                    BarDatum(
                      label: "UGR",
                      value: ugrMax,
                      display: ugrMax.toStringAsFixed(1),
                      color: statusColor,
                      emphasized: true,
                    ),
                    for (final o in observers)
                      if (o.ugr != null)
                        BarDatum(
                          label: "O${o.index}",
                          value: o.ugr!,
                          display: o.ugr!.toStringAsFixed(1),
                          color: palette.primary,
                        ),
                  ],
                  maxValue: 30,
                  markerValue: limit,
                  markerLabel: limit == null ? null : s.t("ugr_limit"),
                  semanticsLabel: s.t("vis_ugr"),
                ),
              ),
            if (observers.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(s.t("ugr_observers"), style: theme.textTheme.titleSmall),
              for (final o in observers)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          "${s.t("ugr_observer")} ${o.index}"
                          "${o.xM != null && o.yM != null ? " (${o.xM!.toStringAsFixed(1)}, ${o.yM!.toStringAsFixed(1)})" : ""}"
                          "${o.directionDeg != null ? " · ${o.directionDeg!.toStringAsFixed(0)}°" : ""}",
                          textDirection: TextDirection.ltr,
                        ),
                      ),
                      if (o.ugr != null)
                        Text(
                          o.ugr!.toStringAsFixed(1),
                          textDirection: TextDirection.ltr,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: limit != null && o.ugr! > limit
                                ? palette.error
                                : null,
                          ),
                        ),
                    ],
                  ),
                ),
            ],
            for (final w in result.warningKeys)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.warning_amber,
                        size: 16, color: Colors.orange),
                    const SizedBox(width: 6),
                    Expanded(
                        child: Text(s.t(w), style: theme.textTheme.bodySmall)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
