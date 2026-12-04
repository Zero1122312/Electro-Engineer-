import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "../../../core/calc/calc_result.dart";
import "../../../core/l10n/app_strings.dart";
import "../../../core/storage/saved_results_provider.dart";
import "../../../core/visuals/result_visuals.dart";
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
  "circuits_failed": (
    "val_circuits_failed",
    "",
    0
  ), // Phase 5 — power distribution depth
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
  // Phase 6 — fire & ELV
  "area_m2": ("val_area", "m2", 1),
  "max_area_per_detector_m2": ("val_max_area_det", "m2", 0),
  "wall_distance_max_m": ("val_wall_max", "m", 2),
  "n_detectors": ("val_n_detectors", "", 0),
  "area_per_detector_m2": ("val_area_per_det", "m2", 1),
  "wall_distance_x_m": ("val_wall_x", "m", 2),
  "wall_distance_y_m": ("val_wall_y", "m", 2),
  "max_point_distance_m": ("val_max_point_dist", "m", 2),
  "coverage_ok": ("val_coverage_ok", "", 0),
  "height_ok": ("val_height_ok", "", 0),
  "corridor_applied": ("val_corridor_applied", "", 0),
  "total_devices": ("val_total_devices", "", 0),
  "loops_required": ("val_loops", "", 0),
  "devices_per_loop_used": ("val_devices_per_loop", "", 0),
  "sounders_per_loop": ("val_sounders_per_loop", "", 0),
  "isolators_per_loop": ("val_isolators_loop", "", 0),
  "isolators_total": ("val_isolators_total", "", 0),
  "quiescent_current_ma": ("val_quiescent_ma", "mA", 1),
  "alarm_current_ma": ("val_alarm_ma", "mA", 1),
  "loop_resistance_ohm": ("val_loop_r", "ohm", 2),
  "voltage_drop_break_v": ("val_vd_break", "V", 2),
  "voltage_drop_normal_v": ("val_vd_normal", "V", 2),
  "end_voltage_break_v": ("val_end_v_break", "V", 2),
  "end_voltage_normal_v": ("val_end_v_normal", "V", 2),
  "voltage_ok": ("val_voltage_ok", "", 0),
  "current_ok": ("val_current_ok", "", 0),
  "recommended_cable_mm2": ("val_recommended_cable", "mm2", 1),
  "standby_ah": ("val_standby_ah", "Ah", 2),
  "alarm_ah": ("val_alarm_ah", "Ah", 2),
  "required_ah": ("val_required_ah", "Ah", 2),
  "selected_ah": ("val_selected_ah", "Ah", 0),
  "strings": ("val_strings", "", 0),
  "achieved_standby_h": ("val_achieved_standby", "h", 1),
  "charger_required_a": ("val_charger_required", "A", 2),
  "charger_ok": ("val_charger_ok", "", 0),
  "required_dba": ("val_required_dba", "dB(A)", 0),
  "coverage_radius_m": ("val_coverage_radius", "m", 2),
  "area_per_sounder_m2": ("val_area_per_sounder", "m2", 1),
  "sounder_count": ("val_sounder_count", "", 0),
  "spacing_m": ("val_spacing", "m", 2),
  "min_spl_dba": ("val_min_spl", "dB(A)", 1),
  "beacons_recommended": ("val_beacons", "", 0),
  "total_cameras": ("val_total_cameras", "", 0),
  "poe_total_w": ("val_poe_total", "W", 1),
  "poe_utilization_pct": ("val_poe_utilization", "%", 1),
  "poe_ok": ("val_poe_ok", "", 0),
  "recommended_budget_w": ("val_recommended_budget", "W", 0),
  "nvr_channels_ok": ("val_nvr_ok", "", 0),
  "storage_gb_per_day": ("val_storage_gb_day", "GB", 1),
  "storage_tb": ("val_storage_tb", "TB", 2),
  "required_storage_tb": ("val_required_tb", "TB", 2),
  "disks_required": ("val_disks", "", 0),
  "total_load_w": ("val_total_load_w", "W", 1),
  "ups_required_va": ("val_ups_required_va", "VA", 0),
  "ups_selected_va": ("val_ups_selected_va", "VA", 0),
  "controllers_required": ("val_controllers", "", 0),
  "readers_total": ("val_readers", "", 0),
  "locks_total": ("val_locks", "", 0),
  "quiescent_current_a": ("val_quiescent_a", "A", 2),
  "peak_current_a": ("val_peak_a", "A", 2),
  "recommended_psu_a": ("val_recommended_psu", "A", 0),
  "psu_loading_pct": ("val_psu_loading", "%", 1),
  "psu_ok": ("val_psu_ok", "", 0),
  "battery_ah_required": ("val_battery_required", "Ah", 2),
  "battery_selected_ah": ("val_battery_selected", "Ah", 0),
  "channel_length_m": ("val_channel_length", "m", 0),
  "channel_ok": ("val_channel_ok", "", 0),
  "effective_resistance_ohm": ("val_r_eff", "ohm", 2),
  "pd_voltage_v": ("val_pd_voltage", "V", 2),
  "pd_current_a": ("val_pd_current", "A", 3),
  "cable_power_loss_w": ("val_cable_loss", "W", 2),
  "pse_power_w": ("val_pse_power", "W", 2),
  "voltage_limited_power_w": ("val_voltage_limited", "W", 1),
  "max_pd_power_w": ("val_max_pd_power", "W", 1),
  // Phase 7 — site & testing
  "min_required_mohm": ("val_min_mohm", "MOhm", 2),
  "recommended_test_voltage_v": ("val_test_voltage", "V", 0),
  "corrected_resistance_mohm": ("val_corrected_mohm", "MOhm", 3),
  "temperature_factor": ("val_temp_factor", "", 2),
  "margin_ratio": ("val_margin", "x", 2),
  "passed": ("val_passed", "", 0),
  "ia_a": ("val_ia", "A", 1),
  "zs_max_ohm": ("val_zs_max", "ohm", 3),
  "zs_80pct_limit_ohm": ("val_zs_80", "ohm", 3),
  "prospective_fault_current_a": ("val_pfc", "A", 1),
  "prospective_fault_current_ka": ("val_pfc_ka", "kA", 3),
  "required_disconnection_time_s": ("val_disc_time", "s", 2),
  "limit_1x_min_ms": ("val_limit_1x_min", "ms", 0),
  "limit_1x_max_ms": ("val_limit_1x_max", "ms", 0),
  "limit_5x_max_ms": ("val_limit_5x_max", "ms", 0),
  "ramp_min_ma": ("val_ramp_min", "mA", 0),
  "ramp_max_ma": ("val_ramp_max", "mA", 0),
  "trip_time_1x_ms": ("val_trip_1x", "ms", 0),
  "trip_time_5x_ms": ("val_trip_5x", "ms", 0),
  "passed_1x": ("val_passed_1x", "", 0),
  "passed_5x": ("val_passed_5x", "", 0),
  "ramp_trip_ma": ("val_ramp_trip", "mA", 0),
  "ramp_trip_factor": ("val_ramp_factor", "xIdn", 2),
  "passed_ramp": ("val_passed_ramp", "", 0),
  "target_ra_ohm": ("val_target_ra", "ohm", 1),
  "corrected_ra_ohm": ("val_corrected_ra", "ohm", 2),
  "touch_voltage_v": ("val_touch_v", "V", 2),
  "current_probe_distance_m": ("val_probe_current", "m", 1),
  "voltage_probe_distance_m": ("val_probe_voltage", "m", 1),
  "r1_ohm": ("val_r1", "ohm", 3),
  "r2_ohm": ("val_r2", "ohm", 3),
  "expected_r1r2_ohm": ("val_expected_r1r2", "ohm", 3),
  "expected_r1r2_hot_ohm": ("val_expected_hot", "ohm", 3),
  "resistivity_ohm_mm2_per_m": ("val_rho", "ohm.mm2/m", 5),
  "measured_ohm": ("val_measured", "ohm", 3),
  "deviation_pct": ("val_deviation", "%", 1),
  "passed_continuity": ("val_passed_cont", "", 0),
  "zs_estimated_ohm": ("val_zs_est", "ohm", 3),
  "passed_zs_estimate": ("val_passed_zs_est", "", 0),
  "total_records": ("val_total_records", "", 0),
  "passed_records": ("val_passed_records", "", 0),
  "failed_records": ("val_failed_records", "", 0),
  "pass_rate_pct": ("val_pass_rate", "%", 1),
  "visual_items": ("val_visual_items", "", 0),
  "test_items": ("val_test_items", "", 0),
  "total_items": ("val_total_items", "", 0),
  // Phase 8 — BOQ & reports
  "item_count": ("val_item_count", "", 0),
  "subtotal_egp": ("val_subtotal", "EGP", 2),
  "contingency_egp": ("val_contingency", "EGP", 2),
  "vat_egp": ("val_vat", "EGP", 2),
  "grand_total_egp": ("val_grand_total", "EGP", 2),
  "cable_count": ("val_cable_count", "", 0),
  "total_length_with_waste_m": ("val_total_length", "m", 1),
  "total_estimated_pages": ("val_pack_pages", "", 0),
  "calculations_passed": ("val_calcs_passed", "", 0),
  "calculations_failed": ("val_calcs_failed", "", 0),
  "boq_grand_total_egp": ("val_grand_total", "EGP", 2),
  // Phase 9 — Drawing Studio
  "luminaire_count": ("val_luminaire_count", "", 0),
  "detector_count": ("val_detector_count", "", 0),
  "detector_rows": ("val_detector_rows", "", 0),
  "detector_cols": ("val_detector_cols", "", 0),
  "detector_spacing_m": ("val_detector_spacing", "m", 2),
  "target_lux": ("val_target_lux", "lx", 0),
  "total_power_w": ("val_total_w", "W", 1),
  "device_count": ("val_device_count", "", 0),
  "circuit_count": ("val_circuit_count", "", 0),
  "total_length_m": ("val_total_length", "m", 2),
  "horizontal_m": ("val_horizontal", "m", 2),
  "vertical_m": ("val_vertical", "m", 2),
  "trunking_m": ("val_trunking", "m", 2),
  "total_bends": ("val_bends", "", 0),
  "junction_boxes": ("val_junction_boxes", "", 0),
  "unrouted_device_count": ("val_unrouted", "", 0),
  "route_height_m": ("val_route_height", "m", 2),
  "issue_count": ("val_issue_count", "", 0),
  "error_count": ("val_error_count", "", 0),
  "warning_count": ("val_warning_count", "", 0),
  "rooms_checked": ("val_rooms_checked", "", 0),
  "circuits_checked": ("val_circuits_checked", "", 0),
  "devices_checked": ("val_devices_checked", "", 0),
  "overloaded_circuits": ("val_overloaded", "", 0),
  "coverage_rooms_ok": ("val_coverage_rooms_ok", "", 0),
  "coverage_rooms_checked": ("val_coverage_checked", "", 0),
  "lux_rooms_ok": ("val_lux_ok", "", 0),
  "lux_rooms_checked": ("val_lux_checked", "", 0),
  "panel_checks_run": ("val_panel_checks", "", 0),
  "panel_checks_failed": ("val_panel_failed", "", 0),
  "total_routed_length_m": ("val_total_length", "m", 2),
  "room_count": ("val_room_count", "", 0),
  "panel_count": ("val_panel_count", "", 0),
  "dxf_entity_count": ("val_dxf_entities", "", 0),
  "layer_count": ("val_layer_count", "", 0),
  "svg_bytes": ("val_svg_bytes", "B", 0),
  "dxf_bytes": ("val_dxf_bytes", "B", 0),
};

String formatValue(double v, int decimals) => v.toStringAsFixed(decimals);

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
            ResultVisuals(result: result, strings: s),
            const SizedBox(height: 16),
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
                      label:
                          Text(ref_.refLabel, textDirection: TextDirection.ltr),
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
                          .map((e) => "${e.key}=${e.value.toStringAsFixed(2)}")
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
                    onPressed: () => exportResultPdf(context, result, title, s),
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
