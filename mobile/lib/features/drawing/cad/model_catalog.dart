/// Phase 15B parametric 3D library catalog sheet: category chips,
/// search, footprint-preview tiles (mirror of luminaire_catalog.dart).
/// Tap a tile to arm the placeModel tool with that model.
library;

import "package:material_ui/material_ui.dart";

import "../../../core/calc/models3d.dart";
import "../../../core/drawing/model3d_models.dart";
import "../../../core/drawing/model3d_seed.dart";
import "../../../core/l10n/app_strings.dart";

/// Mini 2D preview: footprint polygon + detail lines at true aspect.
class ModelFootprintPreview extends StatelessWidget {
  final Model3DDef def;
  final double height;
  const ModelFootprintPreview({super.key, required this.def, this.height = 64});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size(double.infinity, height),
      painter: _FootprintPainter(def),
    );
  }
}

class _FootprintPainter extends CustomPainter {
  final Model3DDef def;
  _FootprintPainter(this.def);

  @override
  void paint(Canvas canvas, Size size) {
    final params = resolveModelParams(def.id, const {});
    // Run models (cable tray) are placed by points; preview them on
    // a sample L-shaped run instead of throwing.
    final geo = modelGeometry(def.id, params, 0, 0, 0, 0,
        points: def.mount == "run"
            ? const [(-1.0, -0.5), (1.0, -0.5), (1.0, 0.5)]
            : null);
    final w = geo.bboxWM <= 0 ? 1.0 : geo.bboxWM;
    final d = geo.bboxDM <= 0 ? 1.0 : geo.bboxDM;
    final scale =
        (size.width / w < size.height / d ? size.width / w : size.height / d) *
            0.86;
    Offset at(double x, double y) => Offset(
          size.width / 2 + x * scale,
          size.height / 2 - y * scale,
        );
    final path = Path();
    for (var i = 0; i < geo.footprint.length; i++) {
      final o = at(geo.footprint[i].$1, geo.footprint[i].$2);
      if (i == 0) {
        path.moveTo(o.dx, o.dy);
      } else {
        path.lineTo(o.dx, o.dy);
      }
    }
    path.close();
    final body =
        Color(model3dPaletteArgb(def.materials["body"] ?? "grey_metal"));
    // Near-white bodies (AC unit) need a dark outline to stay visible
    // on the light card background.
    final stroke =
        body.computeLuminance() > 0.85 ? const Color(0xFF455A64) : body;
    canvas.drawPath(path, Paint()..color = body.withValues(alpha: 0.4));
    canvas.drawPath(
        path,
        Paint()
          ..color = stroke
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6);
    final detail = Paint()
      ..color = stroke.withValues(alpha: 0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    for (final (a, b) in geo.detailLines) {
      canvas.drawLine(at(a.$1, a.$2), at(b.$1, b.$2), detail);
    }
  }

  @override
  bool shouldRepaint(_FootprintPainter old) => old.def != def;
}

/// Catalog bottom sheet for the parametric 3D library.
///
/// Phase 15B2 (plan §3.4): the «نقاط كهربية» category lists linked
/// entries (luminaire / socket / switch) that create regular plan
/// devices through [onPickPoint] instead of placed objects, so
/// calculations keep a single source of truth.
Future<void> showModelCatalogSheet(
  BuildContext context, {
  required AppStrings strings,
  required void Function(Model3DDef def) onPick,
  void Function(String kind)? onPickPoint,
}) {
  final s = strings;
  final isArabic = s.t("app_title").contains("المهندس");
  var category = "all";
  var query = "";
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      final theme = Theme.of(ctx);
      return StatefulBuilder(
        builder: (ctx, setSheetState) {
          final filtered = [
            for (final m in model3dCatalog)
              if ((category == "all" || m.category == category) &&
                  (query.isEmpty ||
                      m.nameAr.contains(query) ||
                      m.nameEn.toLowerCase().contains(query.toLowerCase()) ||
                      m.id.contains(query.toLowerCase())))
                m
          ];
          return SafeArea(
            child: SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.78,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                    child: Text(s.t("cad_model_catalog_title"),
                        style: theme.textTheme.titleMedium),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text(s.t("cad_model_catalog_hint"),
                        style: theme.textTheme.bodySmall),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                    child: TextField(
                      key: const Key("cad_model_search"),
                      decoration: InputDecoration(
                        hintText: s.t("cad_model_search"),
                        prefixIcon: const Icon(Icons.search),
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (v) => setSheetState(() => query = v.trim()),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Wrap(
                      spacing: 8,
                      children: [
                        for (final (id, key) in [
                          ("all", "cad_model_cat_all"),
                          ("furniture", "cad_model_cat_furniture"),
                          ("equipment", "cad_model_cat_equipment"),
                          ("kitchen", "cad_model_cat_kitchen"),
                          ("bathroom", "cad_model_cat_bathroom"),
                          ("points", "cad_model_cat_points"),
                        ])
                          ChoiceChip(
                            key: Key("cad_model_chip_$id"),
                            label: Text(s.t(key)),
                            selected: category == id,
                            onSelected: (_) =>
                                setSheetState(() => category = id),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (category == "points")
                    Expanded(
                      child: ListView(
                        key: const Key("cad_point_list"),
                        padding: const EdgeInsets.all(12),
                        children: [
                          for (final (kind, nameKey, hintKey, icon) in [
                            ("luminaire", "cad_point_luminaire",
                                "cad_point_luminaire_hint", Icons.lightbulb),
                            ("socket", "cad_point_socket",
                                "cad_point_socket_hint", Icons.power),
                            ("switch", "cad_point_switch",
                                "cad_point_switch_hint", Icons.toggle_on),
                          ])
                            Card(
                              key: Key("cad_point_$kind"),
                              child: ListTile(
                                leading: Icon(icon),
                                title: Text(s.t(nameKey)),
                                subtitle: Text(s.t(hintKey)),
                                onTap: () {
                                  Navigator.pop(ctx);
                                  onPickPoint?.call(kind);
                                },
                              ),
                            ),
                        ],
                      ),
                    )
                  else
                    Expanded(
                    child: GridView.builder(
                      key: const Key("cad_model_grid"),
                      padding: const EdgeInsets.all(12),
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 230,
                        mainAxisExtent: 215,
                        crossAxisSpacing: 10,
                        mainAxisSpacing: 10,
                      ),
                      itemCount: filtered.length,
                      itemBuilder: (_, i) {
                        final def = filtered[i];
                        final params = resolveModelParams(def.id, const {});
                        // Run models preview on a sample run (see
                        // _FootprintPainter).
                        final geo = modelGeometry(def.id, params, 0, 0, 0, 0,
                            points: def.mount == "run"
                                ? const [(-1.0, -0.5), (1.0, -0.5), (1.0, 0.5)]
                                : null);
                        return Card(
                          key: Key("cad_model_${def.id}"),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () {
                              Navigator.pop(ctx);
                              onPick(def);
                            },
                            child: Padding(
                              padding: const EdgeInsets.all(10),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          isArabic ? def.nameAr : def.nameEn,
                                          style: theme.textTheme.titleSmall,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      if (def.boqCode != null) ...[
                                        const SizedBox(width: 6),
                                        Flexible(
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 7, vertical: 3),
                                            decoration: BoxDecoration(
                                              color: theme.colorScheme
                                                  .secondaryContainer,
                                              borderRadius:
                                                  BorderRadius.circular(999),
                                            ),
                                            child: Text(
                                              def.boqCode!,
                                              style: theme.textTheme.labelSmall,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  Text(
                                    "${geo.bboxWM.toStringAsFixed(2)}×${geo.bboxDM.toStringAsFixed(2)}×${geo.bboxHM.toStringAsFixed(2)} ${s.t("cad_model_unit_m")}",
                                    style: theme.textTheme.bodySmall,
                                    textDirection: TextDirection.ltr,
                                  ),
                                  Text(
                                    s.t(switch (def.category) {
                                      "kitchen" => "cad_model_cat_kitchen",
                                      "bathroom" => "cad_model_cat_bathroom",
                                      "equipment" =>
                                        "cad_model_cat_equipment",
                                      _ => "cad_model_cat_furniture",
                                    }),
                                    style: theme.textTheme.bodySmall,
                                  ),
                                  const SizedBox(height: 6),
                                  Expanded(
                                      child: ModelFootprintPreview(def: def)),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                    child: Text(
                      isArabic ? model3dCaveatAr : model3dCaveatEn,
                      key: const Key("cad_model_caveat"),
                      style: theme.textTheme.bodySmall,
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
