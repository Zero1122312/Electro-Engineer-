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
