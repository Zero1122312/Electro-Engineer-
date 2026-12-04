import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";

import "../../core/codes/codes_repository.dart";
import "../../core/codes/codes_search.dart";
import "../../core/codes/standard_models.dart";
import "../../core/l10n/app_strings.dart";
import "clause_detail_screen.dart";

/// Codes Library: AR/EN search + country/topic filters (Phase 2).
class CodesScreen extends ConsumerStatefulWidget {
  const CodesScreen({super.key});

  @override
  ConsumerState<CodesScreen> createState() => _CodesScreenState();
}

class _CodesScreenState extends ConsumerState<CodesScreen> {
  final _queryController = TextEditingController();
  String _query = "";
  String? _country;
  String? _topic;

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final locale = ref.watch(localeCodeProvider);
    final datasetAsync = ref.watch(codesDatasetProvider);
    return Scaffold(
      appBar: AppBar(title: Text(s.t("codes_title"))),
      body: datasetAsync.when(
        loading: () => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 12),
              Text(s.t("codes_loading")),
            ],
          ),
        ),
        error: (_, __) => Center(child: Text(s.t("codes_load_error"))),
        data: (dataset) {
          final hits = searchCodes(
            dataset,
            _query,
            filters: SearchFilters(country: _country, topic: _topic),
          );
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: TextField(
                  controller: _queryController,
                  decoration: InputDecoration(
                    hintText: s.t("codes_search_hint"),
                    prefixIcon: const Icon(Icons.search),
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    _countryChip(s, null, s.t("codes_all")),
                    _countryChip(s, "EG", s.t("codes_country_eg")),
                    _countryChip(s, "SA", s.t("codes_country_sa")),
                    _countryChip(s, "INT", s.t("codes_country_int")),
                    const SizedBox(width: 12),
                    DropdownButton<String?>(
                      value: _topic,
                      hint: Text(s.t("codes_clauses")),
                      items: [
                        DropdownMenuItem<String?>(
                            value: null, child: Text(s.t("codes_all"))),
                        ...dataset.topics.map((t) => DropdownMenuItem<String?>(
                            value: t, child: Text(t))),
                      ],
                      onChanged: (v) => setState(() => _topic = v),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Row(
                  children: [
                    const Icon(Icons.info_outline, size: 16),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(s.t("codes_notice"),
                          style: Theme.of(context).textTheme.bodySmall),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: hits.isEmpty
                    ? Center(child: Text(s.t("codes_no_results")))
                    : ListView.builder(
                        padding: const EdgeInsets.all(16),
                        itemCount: hits.length,
                        itemBuilder: (ctx, i) =>
                            _hitTile(context, s, locale, dataset, hits[i]),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _countryChip(AppStrings s, String? value, String label) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: _country == value,
        onSelected: (_) => setState(() => _country = value),
      ),
    );
  }

  Widget _hitTile(BuildContext context, AppStrings s, String locale,
      CodesDataset dataset, SearchHit hit) {
    if (hit.kind == "standard") {
      final standard = hit.standard!;
      return Card(
        child: ListTile(
          leading: const Icon(Icons.menu_book_outlined),
          title: Text(standard.code, textDirection: TextDirection.ltr),
          subtitle: Text(
              "${standard.name(locale)}\n${s.t("codes_edition")}: ${standard.edition}"),
          isThreeLine: true,
          trailing: _verificationIcon(standard.verificationStatus),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => StandardDetailScreen(standard: standard),
            ),
          ),
        ),
      );
    }
    final clause = hit.clause!;
    return Card(
      child: ListTile(
        leading: const Icon(Icons.article_outlined),
        title: Text(clause.refLabel, textDirection: TextDirection.ltr),
        subtitle: Text(clause.title(locale)),
        trailing: _verificationIcon(clause.verificationStatus),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => ClauseDetailScreen(clause: clause),
          ),
        ),
      ),
    );
  }

  Widget _verificationIcon(String status) {
    final verified = status == "bibliographic";
    return Icon(
      verified ? Icons.verified_outlined : Icons.warning_amber_outlined,
      color: verified ? Colors.green : Colors.orange,
      size: 20,
    );
  }
}
