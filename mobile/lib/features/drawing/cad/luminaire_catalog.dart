/// Phase 14 luminaire catalog sheet + array dialog.
library;

import "package:material_ui/material_ui.dart";

import "../../../core/calc/drawing.dart";
import "../../../core/l10n/app_strings.dart";
import "../../../core/lighting/luminaire_models.dart";
import "../../../core/visuals/device_illustrations.dart";

/// Catalog bottom sheet: every luminaire from allLuminairesProvider
/// with illustration, lm/W, distribution and a polar mini-preview.
/// Tap a card to pick it for placement.
Future<void> showLuminaireCatalogSheet(
  BuildContext context, {
  required AppStrings strings,
  required List<Luminaire> luminaires,
  required void Function(Luminaire luminaire) onPick,
}) {
  final s = strings;
  final isArabic = s.t("app_title").contains("المهندس");
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      final theme = Theme.of(ctx);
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
              const SizedBox(height: 8),
              Expanded(
                child: GridView.builder(
                  key: const Key("cad_catalog_grid"),
                  padding: const EdgeInsets.all(12),
                  gridDelegate:
                      const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 230,
                    mainAxisExtent: 250,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                  ),
                  itemCount: luminaires.length,
                  itemBuilder: (_, i) {
                    final lum = luminaires[i];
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
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  LuminaireIllustration.fromLuminaire(lum,
                                      size: 44),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      isArabic ? lum.nameAr : lum.nameEn,
                                      style: theme.textTheme.titleSmall,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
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
                                    : s.t("dist_${lum.distribution}"),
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
