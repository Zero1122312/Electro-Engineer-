import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";

import "../../core/calc/power_design.dart";
import "../../core/l10n/app_strings.dart";
import "../../core/panels/panel_models.dart";
import "../../core/panels/panel_repository.dart";
import "../calculators/widgets/result_view.dart";
import "power_pdf.dart";
import "sld_painter.dart";
import "../panels/widgets/panel_front.dart";
import "../panels/widgets/panel_front_layout.dart";

/// SLD screen (Phase 5): pick a saved Phase 4 panel, generate its
/// single-line diagram from the calculated schedule, view it (failed
/// feeders in red), save to a project and export a PDF sheet.
class SldScreen extends ConsumerStatefulWidget {
  const SldScreen({super.key});
  @override
  ConsumerState<SldScreen> createState() => _SldState();
}

class _SldState extends ConsumerState<SldScreen> {
  String? _panelId;
  SldOutcome? _sld;
  String? _error;

  void _generate(SavedPanel panel) {
    try {
      final outcome = panel.calculate();
      final v = outcome.result.values;
      final sourceLabel = panel.sourceType == "transformer"
          ? "Transformer ${panel.transformerKva.toStringAsFixed(0)} kVA"
          : "Utility supply";
      final sourceDetail = panel.sourceType == "transformer"
          ? "uk ${panel.ukPct.toStringAsFixed(1)}%"
          : "Ik ${panel.utilityIkKa.toStringAsFixed(1)} kA";
      final sld = generateSld(
        panelName: panel.config.name,
        voltageV: panel.config.voltageV,
        phases: panel.config.phases,
        earthing: panel.config.earthing,
        incomingInA: v["incoming_in_a"],
        incomingCurve: panel.config.incomingCurve,
        busbarA: v["busbar_suggested_a"],
        ikKa: v["ik_ka"],
        circuits: outcome.circuits
            .map((c) => SldFeederInput(
                  name: c.name,
                  phases: c.phases,
                  assignedPhase: c.assignedPhase,
                  breakerInA: c.breakerInA,
                  breakerCurve: c.breakerCurve,
                  cableSizeMm2: c.cableSizeMm2,
                  lengthM: panel.circuits
                      .firstWhere((pc) => pc.name == c.name,
                          orElse: () => panel.circuits.first)
                      .lengthM,
                  demandKw: c.demandKw,
                  rcdMa: c.rcdMa,
                  ok: c.ok,
                ))
            .toList(),
        sourceLabel: sourceLabel,
        sourceDetail: sourceDetail,
      );
      setState(() {
        _panelId = panel.id;
        _sld = sld;
        _error = null;
      });
    } catch (e) {
      setState(() => _error = "$e");
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final panels = ref.watch(panelsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(s.t("power_sld"))),
      body: panels.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text("$e")),
        data: (list) {
          if (list.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(s.t("pw_sld_no_panels"),
                    textAlign: TextAlign.center),
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(s.t("pw_sld_pick_panel"),
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              ...list.map((p) => Card(
                    child: ListTile(
                      leading: PanelFrontThumbnail(
                        layout: PanelFrontLayout.fromPanel(p),
                        strings: s,
                      ),
                      title: Text(p.config.name),
                      subtitle: Text(
                          "${p.circuits.length} ${s.t("panel_circuits")}"),
                      trailing: Icon(
                        _panelId == p.id
                            ? Icons.check_circle
                            : Icons.arrow_forward_ios,
                        size: 18,
                      ),
                      onTap: () => _generate(p),
                    ),
                  )),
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
              if (_sld != null) ...[
                const SizedBox(height: 16),
                SldView(sld: _sld!),
                const SizedBox(height: 12),
                FilledButton.icon(
                  icon: const Icon(Icons.picture_as_pdf),
                  label: Text(s.t("pw_sld_export_pdf")),
                  onPressed: () => exportSldPdf(context, _sld!, s),
                ),
                const SizedBox(height: 16),
                ResultView(result: _sld!.result, title: _sld!.panelName),
              ],
            ],
          );
        },
      ),
    );
  }
}
