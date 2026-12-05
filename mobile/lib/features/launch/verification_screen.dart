/// Verification & sign-off status screen (Phase 12): the licensed-
/// table gate, transparent in-app. Data mirrors
/// calculation_engine/verification.py (docs/TABLE_VERIFICATION.md).
library;

import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";

import "../../core/calc/verification.dart";
import "../../core/calc/verification_data.dart";
import "../../core/l10n/app_strings.dart";

class VerificationScreen extends ConsumerWidget {
  const VerificationScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final isAr = ref.watch(localeCodeProvider) == "ar";
    final status = verificationStatus();
    final theme = Theme.of(context);

    String priorityLabel(String p) => switch (p) {
          "blocking" => s.t("ver_blocking"),
          "high" => s.t("ver_high"),
          _ => s.t("ver_normal"),
        };

    Color priorityColor(String p) => switch (p) {
          "blocking" => theme.colorScheme.error,
          "high" => Colors.orange,
          _ => theme.colorScheme.outline,
        };

    return Scaffold(
      appBar: AppBar(title: Text(s.t("ver_title"))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(s.t("ver_subtitle"), style: theme.textTheme.titleMedium),
          const SizedBox(height: 12),
          Builder(builder: (context) {
            final gate = releaseGate();
            return Card(
              color: gate.gateOpen
                  ? theme.colorScheme.primaryContainer
                  : theme.colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Icon(gate.gateOpen ? Icons.lock_open : Icons.lock,
                          color: gate.gateOpen
                              ? theme.colorScheme.primary
                              : theme.colorScheme.error),
                      const SizedBox(width: 8),
                      Text(s.t("gate_banner_title"),
                          style: theme.textTheme.titleMedium),
                    ]),
                    const SizedBox(height: 8),
                    Text(
                      gate.gateOpen ? s.t("gate_open") : s.t("gate_preliminary"),
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: 4),
                    Text(gate.gateOpen
                        ? s.t("gate_banner_open")
                        : "${s.t("gate_banner_closed")} (${gate.blockingOpen})"),
                  ],
                ),
              ),
            );
          }),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LinearProgressIndicator(
                    value: (status.values["signed_pct"] ?? 0) / 100,
                    minHeight: 10,
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Chip(
                          label: Text(
                              "${s.t("ver_signed")}: ${status.values["signed_rows"]!.toInt()}/${status.values["total_rows"]!.toInt()}")),
                      Chip(
                          label: Text(
                              "${s.t("ver_open")}: ${status.values["open_rows"]!.toInt()}")),
                      Chip(
                          label: Text(
                              "${s.t("ver_blocking")}: ${status.values["blocking_open"]!.toInt()}")),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(s.t("ver_gate_note")),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          for (final module in verificationModules) ...[
            Text(isAr ? module.labelAr : module.labelEn,
                style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            for (final row in verificationRows(module: module.id))
              Card(
                child: ExpansionTile(
                  leading: Icon(
                    row.signed
                        ? Icons.verified_outlined
                        : Icons.pending_outlined,
                    color: row.signed
                        ? theme.colorScheme.primary
                        : priorityColor(row.priority),
                  ),
                  title: Text(
                      "${s.t("ver_row")} ${row.row} — ${isAr ? row.titleAr : row.titleEn}"),
                  subtitle: Text(row.signed
                      ? "${s.t("ver_signed")} • ${s.t("ver_signed_on")} ${row.signedDate}"
                      : "${s.t("ver_open")} • ${priorityLabel(row.priority)}"
                          "${row.reviewBy.isNotEmpty ? " • ${s.t("ver_review_by")} ${row.reviewBy}" : ""}"),
                  children: [
                    ListTile(
                      title: Text(s.t("ver_check")),
                      subtitle: Text(row.checkEn),
                    ),
                    ListTile(
                      title: Text(s.t("ver_where")),
                      subtitle: Text(row.where,
                          textDirection: TextDirection.ltr),
                    ),
                    ListTile(
                      title: Text(s.t("ver_section")),
                      subtitle: Text("TABLE_VERIFICATION §${row.section}",
                          textDirection: TextDirection.ltr),
                    ),
                    if (row.reviewBy.isNotEmpty)
                      ListTile(
                        title: Text(s.t("ver_review_by")),
                        subtitle: Text(row.reviewBy,
                            textDirection: TextDirection.ltr),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 16),
          ],
        ],
      ),
    );
  }
}
