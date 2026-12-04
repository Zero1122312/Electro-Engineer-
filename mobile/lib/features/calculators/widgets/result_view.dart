import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "../../../core/calc/calc_result.dart";
import "../../../core/l10n/app_strings.dart";
import "../../../core/storage/saved_results_provider.dart";
import "../../codes/clause_detail_screen.dart";
import "../../projects/save_to_project_button.dart";
import "../pdf_export.dart";

/// Human labels + units for result value keys.
const Map<String, (String, String, int)> valueMeta = {
  "r_ohm_km": ("val_r", "ohm/km", 4),
  "vd_v": ("val_vd_v", "V", 3),
  "vd_percent": ("val_vd_pct", "%", 3),
  "ib_a": ("val_ib", "A", 2),
  "in_a": ("val_in", "A", 0),
  "it_a": ("val_it", "A", 2),
  "size_mm2": ("val_size", "mm2", 1),
  "iz_a": ("val_iz", "A", 2),
  "connected_w": ("val_connected", "W", 1),
  "demand_w": ("val_demand", "W", 1),
  "demand_kva": ("val_demand_kva", "kVA", 3),
  "l1_kva": ("val_phase_l1", "kVA", 3),
  "l2_kva": ("val_phase_l2", "kVA", 3),
  "l3_kva": ("val_phase_l3", "kVA", 3),
  "imbalance_percent": ("val_imbalance", "%", 2),
  "breaker_a": ("val_breaker", "A", 0),
  "transformer_kva": ("val_transformer", "kVA", 0),
  "n_required": ("val_n", "", 0),
  "achieved_lux": ("val_achieved", "lx", 1),
  "total_w": ("val_total_w", "W", 1),
  "lpd_w_m2": ("val_lpd", "W/m2", 2),
  "k": ("val_k", "", 3),
  "uf": ("val_uf", "", 3),
  // Phase 3 — lighting depth
  "e_avg_lux": ("val_e_avg", "lx", 1),
  "e_min_lux": ("val_e_min", "lx", 1),
  "e_max_lux": ("val_e_max", "lx", 1),
  "u0": ("val_u0", "", 3),
  "u1": ("val_u1", "", 3),
  "e_avg_direct_lux": ("val_e_direct", "lx", 1),
  "e_indirect_lux": ("val_e_indirect", "lx", 1),
  "uf_photometric": ("val_uf_photo", "", 3),
  "direct_ratio": ("val_direct_ratio", "", 3),
  "n_luminaires": ("val_n_luminaires", "", 0),
  "rows": ("val_rows", "", 0),
  "cols": ("val_cols", "", 0),
  "spacing_x_m": ("val_spacing_x", "m", 2),
  "spacing_y_m": ("val_spacing_y", "m", 2),
  "shr_x": ("val_shr_x", "", 2),
  "shr_y": ("val_shr_y", "", 2),
  "ratio_max_min": ("val_ratio", ":1", 1),
  "max_spacing_m": ("val_max_spacing", "m", 1),
  "battery_wh": ("val_battery_wh", "Wh", 1),
  "battery_ah": ("val_battery_ah", "Ah", 2),
  "iterations": ("val_iterations", "", 0),
  // Phase 4 — panel design
  "ik_ka": ("val_ik", "kA", 2),
  "ik_3ph_ka": ("val_ik", "kA", 2),
  "ip_ka": ("val_ip", "kA", 2),
  "kappa": ("val_kappa", "", 3),
  "source_ik_ka": ("val_source_ik", "kA", 2),
  "demand_current_a": ("val_demand_current", "A", 2),
  "phase_l1_a": ("val_phase_l1_a", "A", 2),
  "phase_l2_a": ("val_phase_l2_a", "A", 2),
  "phase_l3_a": ("val_phase_l3_a", "A", 2),
  "incoming_in_a": ("val_incoming", "A", 0),
  "busbar_suggested_a": ("val_busbar", "A", 0),
  "neutral_current_a": ("val_neutral", "A", 2),
  "modules_used": ("val_modules", "", 0),
  "modules_with_spare": ("val_modules_spare", "", 0),
  "enclosure_rows": ("val_rows_enclosure", "", 0),
  "circuits_passed": ("val_circuits_passed", "", 0),
  "circuits_failed": ("val_circuits_failed", "", 0),  // Phase 5 — power distribution depth
  "selected_kva": ("val_selected_kva", "kVA", 0),
  "loading_pct": ("val_loading", "%", 1),
  "loading_now_pct": ("val_loading_now", "%", 1),
  "rated_current_a": ("val_rated_current", "A", 1),
  "total_loss_w": ("val_total_loss", "W", 0),
  "efficiency_pct": ("val_efficiency", "%", 2),
  "annual_loss_kwh": ("val_annual_loss", "kWh", 0),
  "uk_pct_used": ("val_uk", "%", 1),
  "ik_terminal_ka": ("val_ik_terminal", "kA", 2),
  "running_kva": ("val_running_kva", "kVA", 1),
  "motor_kva": ("val_motor_kva", "kVA", 1),
  "starting_kva": ("val_starting_kva", "kVA", 1),
  "peak_kva": ("val_peak_kva", "kVA", 1),
  "step_kva": ("val_step_kva", "kVA", 1),
  "step_pct": ("val_step_pct", "%", 1),
  "voltage_dip_pct": ("val_dip", "%", 1),
  "fuel_lph": ("val_fuel", "L/h", 1),
  "runtime_h": ("val_runtime", "h", 1),
  "load_kva": ("val_load_kva", "kVA", 2),
  "required_kva": ("val_required_kva", "kVA", 1),
  "blocks_per_string": ("val_blocks", "", 0),
  "block_ah": ("val_block_ah", "Ah", 0),
  "total_blocks": ("val_total_blocks", "", 0),
  "q1_kvar": ("val_q1", "kvar", 2),
  "qc_required_kvar": ("val_qc", "kvar", 2),
  "bank_kvar": ("val_bank_kvar", "kvar", 1),
  "step_kvar": ("val_step_kvar_v", "kvar", 1),
  "steps_count": ("val_steps_count", "", 0),
  "achieved_pf": ("val_achieved_pf", "", 3),
  "capacitor_current_a": ("val_cap_current", "A", 1),
  "recommended_breaker_a": ("val_recommended_breaker", "A", 0),
  "current_reduction_pct": ("val_current_reduction", "%", 1),
  "resonance_order": ("val_resonance", "", 2),
  "r_single_rod_ohm": ("val_r_single", "ohm", 2),
  "utilization_factor": ("val_utilization", "", 2),
  "r_rods_ohm": ("val_r_rods", "ohm", 2),
  "r_plate_ohm": ("val_r_plate", "ohm", 2),
  "r_grid_ohm": ("val_r_grid", "ohm", 2),
  "required_rods": ("val_required_rods", "", 0),
  "max_ra_for_rcd_ohm": ("val_max_ra", "ohm", 0),
  "feeder_count": ("val_feeder_count", "", 0),
  "incoming_icu_ka": ("val_incoming_icu", "kA", 0),
};

String formatValue(double v, int decimals) =>
    v.toStringAsFixed(decimals);

class ResultView extends ConsumerWidget {
  final CalcResult result;
  final String title;
  const ResultView({super.key, required this.result, required this.title});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  result.ok ? Icons.check_circle : Icons.warning_amber,
                  color: result.ok ? Colors.green : Colors.orange,
                ),
                const SizedBox(width: 8),
                Text(
                  result.ok ? s.t("status_ok") : s.t("status_check"),
                  style: theme.textTheme.titleMedium,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(s.t("results"), style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            ...result.values.entries.map((e) {
              final meta = valueMeta[e.key];
              final label = meta != null ? s.t(meta.$1) : e.key;
              final unit = meta?.$2 ?? "";
              final dec = meta?.$3 ?? 2;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(child: Text(label)),
                    Text(
                      "${formatValue(e.value, dec)} $unit".trim(),
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              );
            }),
            const Divider(height: 24),
            Text(s.t("steps"), style: theme.textTheme.titleMedium),
            ...result.steps.map((st) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(st, textDirection: TextDirection.ltr),
                )),
            const SizedBox(height: 12),
            Text(s.t("assumptions"), style: theme.textTheme.titleMedium),
            ...result.assumptions.map((a) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text("• $a"),
                )),
            const SizedBox(height: 12),
            Text(s.t("warnings"),
                style: theme.textTheme.titleMedium
                    ?.copyWith(color: Colors.orange.shade800)),
            if (result.warningKeys.isEmpty)
              Text(s.t("no_warnings"))
            else
              ...result.warningKeys.map((w) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.warning_amber,
                            size: 18, color: Colors.orange),
                        const SizedBox(width: 6),
                        Expanded(child: Text(s.t(w))),
                      ],
                    ),
                  )),
            const SizedBox(height: 12),
            Text(s.t("references"), style: theme.textTheme.titleMedium),
            ...result.references.map((r) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text("• $r"),
                )),
            // Phase 2: linked Codes Library clauses.
            if (result.clauseRefs.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(s.t("clause_refs"), style: theme.textTheme.titleMedium),
              const SizedBox(height: 4),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final ref_ in result.clauseRefs)
                    ActionChip(
                      avatar: const Icon(Icons.menu_book_outlined, size: 16),
                      label: Text(ref_.refLabel,
                          textDirection: TextDirection.ltr),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) =>
                              ClauseByIdScreen(clauseId: ref_.clauseId),
                        ),
                      ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            SaveToProjectButton(result: result, title: title),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.save),
                    label: Text(s.t("save_result")),
                    onPressed: () async {
                      final summary = result.values.entries
                          .take(3)
                          .map((e) =>
                              "${e.key}=${e.value.toStringAsFixed(2)}")
                          .join(", ");
                      await ref.read(savedResultsProvider.notifier).add(
                            SavedEntry(
                              title: title,
                              timestamp: DateTime.now(),
                              summary: summary,
                              result: result,
                            ),
                          );
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(s.t("saved_ok"))),
                        );
                      }
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    icon: const Icon(Icons.picture_as_pdf),
                    label: Text(s.t("export_pdf")),
                    onPressed: () =>
                        exportResultPdf(context, result, title, s),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
