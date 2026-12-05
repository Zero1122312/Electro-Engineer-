/// Phase 14 luminaire catalog sheet + array dialog. Phase 16 adds
/// brand filters (All / Philips / Generic seed / Imported), search
/// and a per-luminaire datasheet detail sheet.
library;

import "package:material_ui/material_ui.dart";

import "../../../core/calc/drawing.dart";
import "../../../core/l10n/app_strings.dart";
import "../../../core/lighting/luminaire_models.dart";
import "../../../core/visuals/device_illustrations.dart";

/// Brand filter ids for the catalog (Phase 16).
const List<String> catalogBrandFilters = [
  "all",
  "philips",
  "generic",
  "imported",
];

/// Whether [lum] belongs to brand filter [filterId]: Philips =
/// manufacturer seed (brand "philips"), Imported = custom/imported
/// entries, Generic = the remaining seed entries.
bool catalogBrandMatches(Luminaire lum, String filterId) => switch (filterId) {
      "philips" => lum.brand == "philips" && !lum.custom,
      "imported" => lum.custom,
      "generic" => !lum.custom && lum.brand != "philips",
      _ => true,
    };

/// Brand + search filtering for the catalog grid (Phase 16).
List<Luminaire> filterCatalogLuminaires(
    List<Luminaire> luminaires, String brandFilter, String query) {
  final q = query.trim().toLowerCase();
  return [
    for (final lum in luminaires)
      if (catalogBrandMatches(lum, brandFilter) &&
          (q.isEmpty ||
              lum.nameEn.toLowerCase().contains(q) ||
              lum.nameAr.contains(query.trim()) ||
              lum.id.toLowerCase().contains(q) ||
              lum.luminaireType.toLowerCase().contains(q)))
        lum
  ];
}

/// Localization key of the photometry-status label for [lum]
/// (manufacturer file / analytic from published specs / typical /
/// user-defined). Shared by the catalog, picker and report PDF.
String luminairePhotometryStatusKey(Luminaire lum) {
  if (lum.photometry != null ||
      lum.verificationStatus == "manufacturer_file") {
    return "catalog_photometry_manufacturer";
  }
  return switch (lum.verificationStatus) {
    "published_specs" => "catalog_photometry_published",
    "user_defined" => "catalog_photometry_user",
    _ => "catalog_photometry_typical",
  };
}

/// Datasheet detail sheet for one luminaire (Phase 16): published
/// values, photometry status, source URL, polar curve and a
/// "Use in design" action.
Future<void> showLuminaireDetailSheet(
  BuildContext context, {
  required AppStrings strings,
  required Luminaire luminaire,
  required void Function(Luminaire luminaire) onUse,
}) {
  final s = strings;
  final lum = luminaire;
  final isArabic = s.t("app_title").contains("المهندس");
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      final theme = Theme.of(ctx);
      Widget row(String label, String value, {bool ltr = true}) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                    child: Text(label, style: theme.textTheme.bodyMedium)),
                const SizedBox(width: 12),
                Flexible(
                  child: Text(
                    value,
                    textDirection:
                        ltr ? TextDirection.ltr : TextDirection.rtl,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          );
      final brandLabel = lum.custom
          ? s.t("cad_catalog_filter_imported")
          : lum.brand == "philips"
              ? "Philips"
              : s.t("cad_catalog_filter_generic");
      final dims = [
        if (lum.lengthMm > 0) lum.lengthMm.toStringAsFixed(0),
        if (lum.widthMm > 0) lum.widthMm.toStringAsFixed(0),
        if (lum.heightMm > 0) lum.heightMm.toStringAsFixed(0),
      ].join(" × ");
      return SafeArea(
        child: SizedBox(
          key: const Key("cad_catalog_detail"),
          height: MediaQuery.of(ctx).size.height * 0.8,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    LuminaireIllustration.fromLuminaire(lum, size: 52),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        isArabic ? lum.nameAr : lum.nameEn,
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(s.t("cad_catalog_details"),
                    style: theme.textTheme.titleSmall
                        ?.copyWith(color: theme.colorScheme.primary)),
                const SizedBox(height: 6),
                row(s.t("cad_catalog_brand"), brandLabel, ltr: false),
                row(s.t("cad_catalog_lumens"),
                    "${lum.lumens.toStringAsFixed(0)} lm"),
                row(s.t("cad_catalog_power"),
                    "${lum.watts.toStringAsFixed(0)} W"),
                row(s.t("cad_catalog_efficacy"),
                    "${lum.efficacyLmPerW.toStringAsFixed(0)} lm/W"),
                row(s.t("cad_catalog_cct"), "${lum.cctK.toStringAsFixed(0)} K"),
                if (lum.cctOptionsK.isNotEmpty)
                  row(
                      s.t("cad_catalog_cct_options"),
                      lum.cctOptionsK
                          .map((v) => "${v.toStringAsFixed(0)} K")
                          .join(" · ")),
                row(s.t("cad_catalog_cri"), lum.cri.toStringAsFixed(0)),
                if (lum.beamAngleDeg > 0)
                  row(s.t("cad_catalog_beam"),
                      "${lum.beamAngleDeg.toStringAsFixed(0)}°"),
                if (lum.ipRating.isNotEmpty)
                  row(s.t("cad_catalog_ip"), lum.ipRating),
                if (dims.isNotEmpty)
                  row(s.t("cad_catalog_dimensions"), dims),
                row(s.t("cad_catalog_mounting"), lum.mounting, ltr: false),
                row(s.t("cad_catalog_shr"), lum.shrMax.toStringAsFixed(2)),
                if (lum.ugrRating > 0)
                  row(s.t("cad_catalog_ugr_rating"),
                      lum.ugrRating.toStringAsFixed(0)),
                row(s.t("cad_catalog_photometry"),
                    s.t(luminairePhotometryStatusKey(lum)),
                    ltr: false),
                if (lum.sourceUrl.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(s.t("cad_catalog_source"),
                      style: theme.textTheme.titleSmall),
                  SelectableText(
                    lum.sourceUrl,
                    key: const Key("cad_catalog_source_url"),
                    textDirection: TextDirection.ltr,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.primary),
                  ),
                ],
                const SizedBox(height: 10),
                LuminairePolarChart(luminaire: lum, height: 180),
                const SizedBox(height: 12),
                FilledButton.icon(
                  key: const Key("cad_catalog_use"),
                  icon: const Icon(Icons.lightbulb_outline),
                  label: Text(s.t("cad_catalog_use")),
                  onPressed: () {
                    Navigator.pop(ctx);
                    onUse(lum);
                  },
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// Catalog bottom sheet: every luminaire from allLuminairesProvider
/// with illustration, lm/W, distribution and a polar mini-preview.
/// Tap a card to pick it for placement; the info action opens the
/// datasheet detail sheet. Phase 16: brand filter chips + search.
Future<void> showLuminaireCatalogSheet(
  BuildContext context, {
  required AppStrings strings,
  required List<Luminaire> luminaires,
  required void Function(Luminaire luminaire) onPick,
}) {
  final s = strings;
  final isArabic = s.t("app_title").contains("المهندس");
  var brandFilter = "all";
  var query = "";
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      final theme = Theme.of(ctx);
      return StatefulBuilder(
        builder: (ctx, setLocal) {
          final filtered =
              filterCatalogLuminaires(luminaires, brandFilter, query);
          return SafeArea(
            child: SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.75,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                    child: Text(s.t("cad_catalog_title"),
                        style: theme.textTheme.titleMedium),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text(s.t("cad_catalog_place_hint"),
                        style: theme.textTheme.bodySmall),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                    child: TextField(
                      key: const Key("cad_catalog_search"),
                      decoration: InputDecoration(
                        hintText: s.t("cad_catalog_search"),
                        prefixIcon: const Icon(Icons.search),
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (v) => setLocal(() => query = v),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                    child: Wrap(
                      spacing: 6,
                      children: [
                        for (final f in catalogBrandFilters)
                          ChoiceChip(
                            key: Key("cad_catalog_filter_$f"),
                            label: Text(s.t("cad_catalog_filter_$f")),
                            selected: brandFilter == f,
                            onSelected: (_) =>
                                setLocal(() => brandFilter = f),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: filtered.isEmpty
                        ? Center(
                            child: Text(s.t("cad_catalog_no_results"),
                                key: const Key("cad_catalog_empty")))
                        : GridView.builder(
                            key: const Key("cad_catalog_grid"),
                            padding: const EdgeInsets.all(12),
                            gridDelegate:
                                const SliverGridDelegateWithMaxCrossAxisExtent(
                              maxCrossAxisExtent: 230,
                              mainAxisExtent: 250,
                              crossAxisSpacing: 10,
                              mainAxisSpacing: 10,
                            ),
                            itemCount: filtered.length,
                            itemBuilder: (_, i) {
                              final lum = filtered[i];
                              return Card(
                                key: Key("cad_catalog_${lum.id}"),
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  onTap: () {
                                    Navigator.pop(ctx);
                                    onPick(lum);
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.all(10),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            LuminaireIllustration.fromLuminaire(
                                                lum,
                                                size: 44),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Text(
                                                isArabic
                                                    ? lum.nameAr
                                                    : lum.nameEn,
                                                style:
                                                    theme.textTheme.titleSmall,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            IconButton(
                                              key: Key(
                                                  "cad_catalog_info_${lum.id}"),
                                              icon: const Icon(
                                                  Icons.info_outline,
                                                  size: 20),
                                              tooltip:
                                                  s.t("cad_catalog_info"),
                                              visualDensity:
                                                  VisualDensity.compact,
                                              onPressed: () =>
                                                  showLuminaireDetailSheet(
                                                ctx,
                                                strings: s,
                                                luminaire: lum,
                                                onUse: (picked) {
                                                  Navigator.pop(ctx);
                                                  onPick(picked);
                                                },
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          "${lum.lumens.toStringAsFixed(0)} lm · ${lum.watts.toStringAsFixed(0)} W · ${lum.efficacyLmPerW.toStringAsFixed(0)} ${s.t("cad_catalog_efficacy")}",
                                          style: theme.textTheme.bodySmall,
                                          textDirection: TextDirection.ltr,
                                        ),
                                        Text(
                                          s.t("dist_${lum.distribution}") ==
                                                  "dist_${lum.distribution}"
                                              ? lum.distribution
                                              : s.t(
                                                  "dist_${lum.distribution}"),
                                          style: theme.textTheme.bodySmall,
                                        ),
                                        const SizedBox(height: 4),
                                        Expanded(
                                          child: LuminairePolarChart(
                                            luminaire: lum,
                                            height: 90,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

/// Array dialog result.
typedef CadArraySpec = ({
  String roomId,
  int rows,
  int cols,
  double dxM,
  double dyM,
});

/// Array dialog: rows/cols with spacing auto-filled from the room
/// (even grid with wall margin), editable before applying.
Future<CadArraySpec?> showArrayDialog(
  BuildContext context, {
  required AppStrings strings,
  required List<PlanRoom> rooms,
  String? initialRoomId,
}) async {
  final s = strings;
  if (rooms.isEmpty) return null;
  var roomId = initialRoomId ?? rooms.first.id;
  PlanRoom room() => rooms.firstWhere((r) => r.id == roomId);
  var rows = 2;
  var cols = 3;
  double autoDx() => room().lengthM / cols;
  double autoDy() => room().widthM / rows;
  final rowsC = TextEditingController(text: "$rows");
  final colsC = TextEditingController(text: "$cols");
  final dxC = TextEditingController(text: autoDx().toStringAsFixed(2));
  final dyC = TextEditingController(text: autoDy().toStringAsFixed(2));

  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) {
        void refreshAuto() {
          rows = int.tryParse(rowsC.text) ?? rows;
          cols = int.tryParse(colsC.text) ?? cols;
          if (rows < 1) rows = 1;
          if (cols < 1) cols = 1;
          dxC.text = autoDx().toStringAsFixed(2);
          dyC.text = autoDy().toStringAsFixed(2);
        }

        Widget numField(TextEditingController c, String label,
            {bool integer = false, VoidCallback? onDone}) {
          return TextField(
            controller: c,
            keyboardType: TextInputType.numberWithOptions(
                decimal: !integer, signed: false),
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(labelText: label),
            onSubmitted: (_) => onDone?.call(),
          );
        }

        return AlertDialog(
          title: Text(s.t("cad_array_title")),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                key: const Key("cad_array_room"),
                initialValue: roomId,
                decoration: InputDecoration(labelText: s.t("cad_array_room")),
                items: [
                  for (final r in rooms)
                    DropdownMenuItem(value: r.id, child: Text(r.name)),
                ],
                onChanged: (v) => setLocal(() {
                  roomId = v ?? roomId;
                  refreshAuto();
                }),
              ),
              Row(children: [
                Expanded(
                    child: numField(rowsC, s.t("cad_array_rows"),
                        integer: true,
                        onDone: () => setLocal(refreshAuto))),
                const SizedBox(width: 8),
                Expanded(
                    child: numField(colsC, s.t("cad_array_cols"),
                        integer: true,
                        onDone: () => setLocal(refreshAuto))),
              ]),
              Row(children: [
                Expanded(child: numField(dxC, s.t("cad_array_dx"))),
                const SizedBox(width: 8),
                Expanded(child: numField(dyC, s.t("cad_array_dy"))),
              ]),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(s.t("close"))),
            FilledButton(
              key: const Key("cad_array_apply"),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(s.t("cad_array_apply")),
            ),
          ],
        );
      },
    ),
  );
  if (ok != true) return null;
  return (
    roomId: roomId,
    rows: (int.tryParse(rowsC.text) ?? 1).clamp(1, 50),
    cols: (int.tryParse(colsC.text) ?? 1).clamp(1, 50),
    dxM: double.tryParse(dxC.text) ?? autoDx(),
    dyM: double.tryParse(dyC.text) ?? autoDy(),
  );
}
