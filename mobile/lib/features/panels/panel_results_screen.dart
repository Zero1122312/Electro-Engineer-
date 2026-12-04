import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";

import "../../core/calc/panel_design.dart";
import "../../core/l10n/app_strings.dart";
import "../../core/panels/panel_models.dart";
import "../../core/visuals/device_illustrations.dart";
import "../../core/visuals/visual_style.dart";
import "../calculators/widgets/result_view.dart";
import "../projects/save_to_project_button.dart";
import "panel_pdf.dart";
import "widgets/panel_front.dart";
import "widgets/panel_front_layout.dart";

/// Panel results dashboard: fault level, phase balance chart, per-circuit
/// protection check badges, balance suggestion, save-to-project and the
/// Arabic panel-schedule PDF.
class PanelResultsScreen extends ConsumerWidget {
  final SavedPanel panel;
  final PanelOutcome outcome;
  const PanelResultsScreen(
      {super.key, required this.panel, required this.outcome});

  Color _phaseColor(String phase) => switch (phase) {
        "L1" => Colors.red.shade400,
        "L2" => Colors.amber.shade600,
        "L3" => Colors.blue.shade400,
        _ => Colors.grey,
      };

  Widget _checkChip(AppStrings s, String labelKey, bool ok) => Chip(
        avatar: Icon(ok ? Icons.check_circle : Icons.error,
            size: 16, color: ok ? Colors.green : Colors.red),
        label: Text("${s.t(labelKey)}: ${s.t(ok ? "panel_pass" : "panel_fail")}",
            style: const TextStyle(fontSize: 11)),
        visualDensity: VisualDensity.compact,
      );

  void _showCircuitDetail(BuildContext context, AppStrings s, int index) {
    if (index < 0 || index >= outcome.circuits.length) return;
    final c = outcome.circuits[index];
    final raw = index < panel.circuits.length ? panel.circuits[index] : null;
    final operatingMultiple = (c.faultCurrentEndA != null &&
            c.breakerInA != null &&
            c.breakerInA! > 0)
        ? c.faultCurrentEndA! / c.breakerInA!
        : null;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  BreakerGlyph(
                    family: c.rcdMa != null ? "rcbo" : "mcb",
                    label: "${c.breakerCurve}${c.breakerInA?.toStringAsFixed(0) ?? "-"}",
                    phase: c.phases == 3 ? "L1" : c.assignedPhase,
                    ok: c.ok,
                    width: 62,
                    height: 84,
                    semanticsLabel: s.t("vis_breaker_glyph"),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text("${s.t("vis_circuit_detail")} — ${c.name}",
                            style: Theme.of(ctx).textTheme.titleLarge),
                        Text(
                          "Ib ${c.ibA.toStringAsFixed(1)} A · ${c.breakerCurve}${c.breakerInA?.toStringAsFixed(0) ?? "-"} · ${c.cableSizeMm2 ?? "-"} mm² · ΔV ${c.vdPct?.toStringAsFixed(2) ?? "-"}%",
                          textDirection: TextDirection.ltr,
                        ),
                        Text(
                          "If ${c.faultCurrentEndA?.toStringAsFixed(0) ?? "-"} A / Ia ${c.iaA?.toStringAsFixed(0) ?? "-"} A · Icu≥${c.icuRequiredKa ?? "-"} kA",
                          textDirection: TextDirection.ltr,
                        ),
                      ],
                    ),
                  ),
                  Icon(c.ok ? Icons.check_circle : Icons.error,
                      color: c.ok ? Colors.green : Colors.red),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _checkChip(s, "panel_check_coordination", c.coordinationOk),
                  _checkChip(s, "panel_check_icu", c.icuOk),
                  _checkChip(s, "panel_check_disconnection", c.disconnectionOk),
                  _checkChip(s, "panel_check_vd", c.vdOk),
                  _checkChip(s, "panel_check_sc", c.scThermalOk),
                  _checkChip(s, "panel_check_rcd", c.rcdOk),
                ],
              ),
              const SizedBox(height: 12),
              if (c.cableSizeMm2 != null)
                VisualFrame(
                  title: s.t("vis_cable_section"),
                  semanticsLabel: s.t("vis_cable_section"),
                  child: CableCrossSection(
                    sizeMm2: c.cableSizeMm2!,
                    phases: c.phases,
                    material: raw?.material ?? "Cu",
                    insulation: raw?.insulation ?? "PVC",
                    peSizeMm2: c.peSizeMm2,
                    semanticsLabel: s.t("vis_cable_section"),
                  ),
                ),
              const SizedBox(height: 12),
              VisualFrame(
                title: s.t("vis_breaker_curve"),
                caption: s.t("vis_breaker_curve_caption"),
                semanticsLabel: s.t("vis_breaker_curve"),
                child: BreakerCurveChart(
                  selectedCurve: c.breakerCurve,
                  operatingMultiple: operatingMultiple,
                  semanticsLabel: s.t("vis_breaker_curve"),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final theme = Theme.of(context);
    final v = outcome.result.values;
    final currents = {
      "L1": v["phase_l1_a"] ?? 0,
      "L2": v["phase_l2_a"] ?? 0,
      "L3": v["phase_l3_a"] ?? 0,
    };
    final maxI = currents.values.reduce((a, b) => a > b ? a : b);
    return Scaffold(
      appBar: AppBar(title: Text("${s.t("panel_results")} — ${panel.config.name}")),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            color: theme.colorScheme.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        outcome.result.ok
                            ? Icons.check_circle
                            : Icons.warning_amber,
                        color:
                            outcome.result.ok ? Colors.green : Colors.orange,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        outcome.result.ok
                            ? s.t("status_ok")
                            : s.t("status_check"),
                        style: theme.textTheme.titleMedium,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    "Ik = ${v["ik_ka"]?.toStringAsFixed(2)} kA • "
                    "${s.t("val_demand_current")} = ${v["demand_current_a"]?.toStringAsFixed(1)} A • "
                    "${s.t("val_incoming")} = ${v["incoming_in_a"]?.toStringAsFixed(0)} A • "
                    "${s.t("val_busbar")} = ${v["busbar_suggested_a"]?.toStringAsFixed(0)} A",
                    textDirection: TextDirection.ltr,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          VisualFrame(
            title: s.t("vis_panel_front"),
            caption: s.t("vis_panel_front_caption"),
            semanticsLabel: s.t("vis_panel_front"),
            child: PanelFront(
              layout: PanelFrontLayout.fromOutcome(panel, outcome),
              strings: s,
              onCircuitTap: (index) => _showCircuitDetail(context, s, index),
            ),
          ),
          const SizedBox(height: 16),
          Text(s.t("panel_balance_title"), style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          HorizontalBarChart(
            bars: [
              for (final e in currents.entries)
                BarDatum(
                  label: e.key,
                  value: e.value,
                  display: "${e.value.toStringAsFixed(1)} A",
                  color: _phaseColor(e.key),
                  emphasized: e.value == maxI,
                ),
            ],
            markerValue: currents.values.reduce((a, b) => a + b) / 3,
            markerLabel: s.t("vis_average"),
            semanticsLabel: s.t("vis_phase_balance"),
          ),
          Text(
            "${s.t("val_imbalance")}: ${v["imbalance_percent"]?.toStringAsFixed(2)} %",
            textDirection: TextDirection.ltr,
          ),
          if (outcome.balanceChanges.isNotEmpty) ...[
            const SizedBox(height: 8),
            Card(
              child: ListTile(
                leading: const Icon(Icons.swap_horiz),
                title: Text(s.t("panel_balance_suggestion")),
                subtitle: Text(
                  outcome.balanceChanges.entries
                      .map((e) => "${e.key} → ${e.value}")
                      .join("\n"),
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          Text(s.t("panel_checks"), style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          ...outcome.circuits.map((c) => Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            backgroundColor: _phaseColor(c.assignedPhase),
                            child: Text(
                              c.phases == 3 ? "3φ" : c.assignedPhase,
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 11),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(child: Text(c.name, style: theme.textTheme.titleSmall)),
                          Icon(c.ok ? Icons.check_circle : Icons.error,
                              color: c.ok ? Colors.green : Colors.red),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        "Ib ${c.ibA.toStringAsFixed(1)} A • ${c.breakerCurve}${c.breakerInA?.toStringAsFixed(0) ?? "-"} • "
                        "${c.cableSizeMm2 ?? "-"} mm² • ΔV ${c.vdPct?.toStringAsFixed(2) ?? "-"}% • "
                        "If ${c.faultCurrentEndA?.toStringAsFixed(0) ?? "-"} A / Ia ${c.iaA?.toStringAsFixed(0) ?? "-"} A • "
                        "Icu≥${c.icuRequiredKa ?? "-"} kA",
                        textDirection: TextDirection.ltr,
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          _checkChip(s, "panel_check_coordination", c.coordinationOk),
                          _checkChip(s, "panel_check_icu", c.icuOk),
                          _checkChip(s, "panel_check_disconnection", c.disconnectionOk),
                          _checkChip(s, "panel_check_vd", c.vdOk),
                          _checkChip(s, "panel_check_sc", c.scThermalOk),
                          _checkChip(s, "panel_check_rcd", c.rcdOk),
                        ],
                      ),
                    ],
                  ),
                ),
              )),
          const SizedBox(height: 16),
          SaveToProjectButton(
              result: outcome.result, title: "${panel.config.name} — ${s.t("panel_title")}"),
          const SizedBox(height: 8),
          FilledButton.icon(
            icon: const Icon(Icons.picture_as_pdf),
            label: Text(s.t("panel_export_pdf")),
            onPressed: () => exportPanelPdf(context, panel, outcome, s),
          ),
          const SizedBox(height: 16),
          ResultView(result: outcome.result, title: panel.config.name),
        ],
      ),
    );
  }
}
