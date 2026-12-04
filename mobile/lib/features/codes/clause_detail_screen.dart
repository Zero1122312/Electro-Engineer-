import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";

import "../../core/codes/codes_repository.dart";
import "../../core/codes/standard_models.dart";
import "../../core/l10n/app_strings.dart";
import "../calculators/cable_sizing_screen.dart";
import "../calculators/lighting_screen.dart";
import "../calculators/load_schedule_screen.dart";
import "../calculators/voltage_drop_screen.dart";

String _verificationLabel(AppStrings s, String status) =>
    status == "bibliographic"
        ? s.t("codes_verified_biblio")
        : s.t("codes_needs_licensed");

/// Resolves a clause by id (used from calculation-result clause chips).
class ClauseByIdScreen extends ConsumerWidget {
  final String clauseId;
  const ClauseByIdScreen({super.key, required this.clauseId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final datasetAsync = ref.watch(codesDatasetProvider);
    return datasetAsync.when(
      loading: () => Scaffold(
        appBar: AppBar(title: Text(s.t("codes_title"))),
        body: const Center(child: CircularProgressIndicator()),
      ),
      error: (_, __) => Scaffold(
        appBar: AppBar(title: Text(s.t("codes_title"))),
        body: Center(child: Text(s.t("codes_load_error"))),
      ),
      data: (dataset) {
        final clause = dataset.clauseById(clauseId);
        if (clause == null) {
          return Scaffold(
            appBar: AppBar(title: Text(s.t("codes_title"))),
            body: Center(child: Text(s.t("codes_no_results"))),
          );
        }
        return ClauseDetailScreen(clause: clause);
      },
    );
  }
}

Widget _metaRow(String label, String value, {bool ltr = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
              width: 130,
              child: Text(label,
                  style: const TextStyle(fontWeight: FontWeight.bold))),
          Expanded(
            child: Text(value,
                textDirection: ltr ? TextDirection.ltr : null),
          ),
        ],
      ),
    );

Widget? _calculatorScreen(String calculatorId) {
  switch (calculatorId) {
    case "size_cable":
    case "cable_sizing":
      return const CableSizingScreen();
    case "voltage_drop":
      return const VoltageDropScreen();
    case "load_schedule":
      return const LoadScheduleScreen();
    case "lumen_method":
    case "lighting":
      return const LightingScreen();
  }
  return null;
}

/// Clause detail: summary, applicability, verification, linked calculators.
class ClauseDetailScreen extends ConsumerWidget {
  final Clause clause;
  const ClauseDetailScreen({super.key, required this.clause});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final locale = ref.watch(localeCodeProvider);
    final dataset = ref.watch(codesDatasetProvider).valueOrNull;
    final standard = dataset?.standardById(clause.standardId);
    return Scaffold(
      appBar: AppBar(title: Text(clause.refLabel)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(clause.title(locale),
              style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          Text(clause.summary(locale)),
          const SizedBox(height: 16),
          if (clause.applicability(locale).isNotEmpty) ...[
            Text(s.t("codes_applicability"),
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(clause.applicability(locale)),
            const SizedBox(height: 16),
          ],
          if (standard != null)
            _metaRow(s.t("codes_title"), standard.code, ltr: true),
          _metaRow(s.t("codes_verification"),
              _verificationLabel(s, clause.verificationStatus)),
          const SizedBox(height: 8),
          Text(s.t("codes_notice"),
              style: Theme.of(context).textTheme.bodySmall),
          if (clause.calculatorIds.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(s.t("codes_linked_calcs"),
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final id in clause.calculatorIds)
                  if (_calculatorScreen(id) != null)
                    ActionChip(
                      avatar: const Icon(Icons.calculate_outlined, size: 18),
                      label: Text(id, textDirection: TextDirection.ltr),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                            builder: (_) => _calculatorScreen(id)!),
                      ),
                    ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Standard detail: bibliographic data + its clauses.
class StandardDetailScreen extends ConsumerWidget {
  final Standard standard;
  const StandardDetailScreen({super.key, required this.standard});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final locale = ref.watch(localeCodeProvider);
    final dataset = ref.watch(codesDatasetProvider).valueOrNull;
    final clauses = dataset?.clausesForStandard(standard.id) ?? const [];
    return Scaffold(
      appBar: AppBar(title: Text(standard.code)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(standard.name(locale),
              style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          Text(standard.note(locale)),
          const SizedBox(height: 16),
          _metaRow(s.t("codes_edition"), standard.edition, ltr: true),
          _metaRow(s.t("codes_publisher"), standard.publisher(locale)),
          _metaRow(s.t("codes_status"), standard.status, ltr: true),
          _metaRow(s.t("codes_verification"),
              _verificationLabel(s, standard.verificationStatus)),
          const SizedBox(height: 16),
          Text(s.t("codes_clauses"),
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          if (clauses.isEmpty)
            Text(s.t("codes_no_results"))
          else
            ...clauses.map((c) => Card(
                  child: ListTile(
                    leading: const Icon(Icons.article_outlined),
                    title: Text(c.refLabel, textDirection: TextDirection.ltr),
                    subtitle: Text(c.title(locale)),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                          builder: (_) => ClauseDetailScreen(clause: c)),
                    ),
                  ),
                )),
        ],
      ),
    );
  }
}
