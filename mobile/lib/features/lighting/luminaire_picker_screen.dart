import "package:flutter/material.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";

import "../../core/l10n/app_strings.dart";
import "../../core/lighting/luminaire_models.dart";
import "../../core/lighting/luminaire_repository.dart";
import "../../core/visuals/device_illustrations.dart";
import "../drawing/cad/luminaire_catalog.dart"
    show catalogBrandFilters, catalogBrandMatches, showLuminaireDetailSheet;
import "luminaire_detail_screen.dart";
import "luminaire_form_screen.dart";
import "photometry_import_screen.dart";

/// Luminaire database browser / picker (Phase 3).
///
/// With [selectedId] set (picker mode) tapping a luminaire returns it;
/// the info button opens the detail screen either way. Custom
/// luminaires can be added, edited and deleted; seed entries are
/// read-only and flagged as typical photometry.
class LuminairePickerScreen extends ConsumerStatefulWidget {
  final String? selectedId;
  const LuminairePickerScreen({super.key, this.selectedId});

  @override
  ConsumerState<LuminairePickerScreen> createState() =>
      _LuminairePickerScreenState();
}

class _LuminairePickerScreenState
    extends ConsumerState<LuminairePickerScreen> {
  String _query = "";
  String? _typeFilter;
  String _brandFilter = "all";

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final isArabic = s.t("app_title").contains("المهندس");
    final all = ref.watch(allLuminairesProvider);
    final types = <String>{for (final l in all) l.luminaireType}.toList()
      ..sort();
    final filtered = all.where((l) {
      if (!catalogBrandMatches(l, _brandFilter)) return false;
      if (_typeFilter != null && l.luminaireType != _typeFilter) {
        return false;
      }
      if (_query.isEmpty) return true;
      final q = _query.toLowerCase();
      return l.nameEn.toLowerCase().contains(q) ||
          l.nameAr.contains(_query) ||
          l.luminaireType.contains(q) ||
          l.id.contains(q);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(s.t("lighting_database")),
        actions: [
          IconButton(
            key: const Key("luminaire_import_ies"),
            icon: const Icon(Icons.file_upload_outlined),
            tooltip: s.t("photometry_import"),
            onPressed: () async {
              final imported = await Navigator.of(context).push<Luminaire>(
                MaterialPageRoute(
                    builder: (_) => const PhotometryImportScreen()),
              );
              if (imported != null && context.mounted) {
                Navigator.of(context).pop(imported);
              }
            },
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: Text(s.t("luminaire_add")),
        onPressed: () async {
          final created = await Navigator.of(context).push<Luminaire>(
            MaterialPageRoute(builder: (_) => const LuminaireFormScreen()),
          );
          if (created != null && context.mounted) {
            Navigator.of(context).pop(created);
          }
        },
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              decoration: InputDecoration(
                hintText: s.t("luminaire_search_hint"),
                prefixIcon: const Icon(Icons.search),
                border: const OutlineInputBorder(),
              ),
              onChanged: (v) => setState(() => _query = v.trim()),
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (final f in catalogBrandFilters) ...[
                  ChoiceChip(
                    key: Key("picker_brand_$f"),
                    label: Text(s.t("cad_catalog_filter_$f")),
                    selected: _brandFilter == f,
                    onSelected: (_) => setState(() => _brandFilter = f),
                  ),
                  const SizedBox(width: 6),
                ],
              ],
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                ChoiceChip(
                  label: Text(s.t("codes_all")),
                  selected: _typeFilter == null,
                  onSelected: (_) => setState(() => _typeFilter = null),
                ),
                for (final type in types) ...[
                  const SizedBox(width: 6),
                  ChoiceChip(
                    label: Text(s.t("type_$type")),
                    selected: _typeFilter == type,
                    onSelected: (_) => setState(() => _typeFilter = type),
                  ),
                ],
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
                  child: Text(s.t("luminaire_typical_note"),
                      style: Theme.of(context).textTheme.bodySmall),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: filtered.length,
              itemBuilder: (ctx, i) {
                final lum = filtered[i];
                final selected = lum.id == widget.selectedId;
                return Card(
                  margin:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  child: ListTile(
                    leading: LuminaireIllustration.fromLuminaire(
                      lum,
                      size: 52,
                      semanticsLabel: s.t("type_${lum.luminaireType}"),
                    ),
                    title: Text(isArabic ? lum.nameAr : lum.nameEn),
                    subtitle: Text(
                      "${lum.lumens.toStringAsFixed(0)} lm • ${lum.watts.toStringAsFixed(0)} W • ${lum.efficacyLmPerW.toStringAsFixed(0)} lm/W • ${s.t("dist_${lum.distribution}")}",
                      textDirection: TextDirection.ltr,
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (lum.brand == "philips" && !lum.custom)
                          Chip(
                            label: const Text("Philips",
                                style: TextStyle(fontSize: 10)),
                            visualDensity: VisualDensity.compact,
                          ),
                        if (lum.photometry != null)
                          Chip(
                            label: Text(s.t("photometry_manufacturer_file"),
                                style: const TextStyle(fontSize: 10)),
                            visualDensity: VisualDensity.compact,
                          ),
                        if (lum.custom)
                          Chip(
                            label: Text(s.t("luminaire_custom"),
                                style: const TextStyle(fontSize: 10)),
                            visualDensity: VisualDensity.compact,
                          ),
                        if (selected)
                          const Icon(Icons.check_circle, color: Colors.green),
                        IconButton(
                          key: Key("picker_info_${lum.id}"),
                          icon: const Icon(Icons.info_outline),
                          tooltip: s.t("cad_catalog_info"),
                          onPressed: () => showLuminaireDetailSheet(
                            context,
                            strings: s,
                            luminaire: lum,
                            onUse: (picked) =>
                                Navigator.of(context).pop(picked),
                          ),
                        ),
                        if (lum.custom)
                          IconButton(
                            key: Key("picker_edit_${lum.id}"),
                            icon: const Icon(Icons.edit_outlined),
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) =>
                                    LuminaireDetailScreen(luminaire: lum),
                              ),
                            ),
                          ),
                      ],
                    ),
                    onTap: () => Navigator.of(context).pop(lum),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
