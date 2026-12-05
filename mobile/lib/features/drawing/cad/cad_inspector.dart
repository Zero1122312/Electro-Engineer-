/// Phase 14 CAD properties inspector: live editing for devices,
/// panels, rooms, walls, dimensions and labels, plus multi-select
/// bulk operations.
library;

import "package:material_ui/material_ui.dart";

import "../../../core/calc/calc_result.dart";
import "../../../core/calc/drawing.dart";
import "../../../core/calc/lighting_advisor.dart";
import "../../../core/calc/models3d.dart";
import "../../../core/drawing/model3d_seed.dart";
import "../../../core/l10n/app_strings.dart";
import "../../../core/lighting/luminaire_models.dart";
import "../../../core/lighting/luminaire_seed.dart";
import "cad_tools.dart";

class CadInspector extends StatelessWidget {
  final AppStrings strings;
  final CadState state;
  final Set<String> selection;
  final List<Luminaire> luminaires;
  final void Function(PlanDevice device, CadXform xform) onDeviceChanged;
  final void Function(PlanPanel panel, CadXform xform) onPanelChanged;
  final void Function(PlanRoom room, double wallThicknessM) onRoomChanged;
  final void Function(CadWall wall) onWallChanged;
  final void Function(CadDimension dim) onDimChanged;
  final void Function(CadLabel label) onLabelChanged;
  final void Function(PlanDevice device, Luminaire luminaire)
      onDeviceLuminaire;
  final void Function(PlacedObject object) onPlacedObjectChanged;

  /// Phase 15B2: tap a collision finding to select the other object.
  final void Function(String objectId)? onSelectObject;
  final VoidCallback onBulkMove;
  final VoidCallback onBulkRotate;
  final VoidCallback onBulkMirror;
  final VoidCallback onBulkDelete;

  const CadInspector({
    super.key,
    required this.strings,
    required this.state,
    required this.selection,
    required this.luminaires,
    required this.onDeviceChanged,
    required this.onPanelChanged,
    required this.onRoomChanged,
    required this.onWallChanged,
    required this.onDimChanged,
    required this.onLabelChanged,
    required this.onDeviceLuminaire,
    required this.onPlacedObjectChanged,
    this.onSelectObject,
    required this.onBulkMove,
    required this.onBulkRotate,
    required this.onBulkMirror,
    required this.onBulkDelete,
  });

  @override
  Widget build(BuildContext context) {
    final s = strings;
    final theme = Theme.of(context);
    return SingleChildScrollView(
      key: const Key("cad_inspector"),
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(s.t("cad_properties"), style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          if (selection.isEmpty)
            Text(s.t("cad_no_selection"), style: theme.textTheme.bodySmall)
          else if (selection.length > 1)
            _multi(context)
          else
            _single(context, selection.first),
        ],
      ),
    );
  }

  Widget _multi(BuildContext context) {
    final s = strings;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text("${selection.length} ${s.t("cad_multi_selected")}",
            style: theme.textTheme.titleMedium),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              key: const Key("cad_bulk_move"),
              icon: const Icon(Icons.open_with, size: 16),
              label: Text(s.t("cad_bulk_move")),
              onPressed: onBulkMove,
            ),
            OutlinedButton.icon(
              key: const Key("cad_bulk_rotate"),
              icon: const Icon(Icons.rotate_right, size: 16),
              label: Text(s.t("cad_bulk_rotate")),
              onPressed: onBulkRotate,
            ),
            OutlinedButton.icon(
              key: const Key("cad_bulk_mirror"),
              icon: const Icon(Icons.flip, size: 16),
              label: Text(s.t("cad_bulk_mirror")),
              onPressed: onBulkMirror,
            ),
            OutlinedButton.icon(
              key: const Key("cad_bulk_delete"),
              icon: const Icon(Icons.delete_outline, size: 16),
              label: Text(s.t("cad_bulk_delete")),
              onPressed: onBulkDelete,
            ),
          ],
        ),
      ],
    );
  }

  Widget _single(BuildContext context, String selKey) {
    final (kind, id) = parseSel(selKey);
    return switch (kind) {
      "device" => _device(context, id),
      "panel" => _panel(context, id),
      "room" => _room(context, id),
      "wall" => _wall(context, id),
      "dim" => _dim(context, id),
      "label" => _label(context, id),
      "object" => _placedObject(context, id),
      _ => const SizedBox.shrink(),
    };
  }

  /// Phase 15B placed-object editor: dimensions/params in metres
  /// with range validation (invalid input shows the range message
  /// and does not commit; the engine is the backstop).
  Widget _placedObject(BuildContext context, String id) {
    final s = strings;
    final theme = Theme.of(context);
    final obj = state.plan.placedObjects.where((e) => e.id == id).firstOrNull;
    if (obj == null) return const SizedBox.shrink();
    if (obj.raw != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _header(context, "${obj.id} · ${obj.modelId}"),
          Text(s.t("cad_model_unknown_note"), style: theme.textTheme.bodySmall),
        ],
      );
    }
    final def = model3dDefById(obj.modelId)!;
    final isArabic = s.t("app_title").contains("المهندس");
    final resolved = resolveModelParams(obj.modelId, obj.params);
    final geo = placedObjectGeometry(obj);
    final isRun = def.mount == "run";
    final boqCode = resolvedBoqCode(obj.modelId, resolved);
    // Phase 15B2 collision findings for this object (advisory only).
    final findings = collisionFindingsForPlan(state.plan)
        .where((f) => f.aId == obj.id || f.bId == obj.id)
        .toList();
    final hardCount = findings.where((f) => f.severity == "hard").length;

    void setParam(String key, double value) {
      final next = {...obj.params, key: value};
      // Drop overrides that equal the catalog default (keeps JSON small).
      final def0 = def.paramByKey(key);
      if (def0 != null && (value - def0.defaultValue).abs() <= 1e-9) {
        next.remove(key);
      }
      onPlacedObjectChanged(obj.copyWith(params: next));
    }

    Widget rangedNum(ModelParamDef p) {
      final value = resolved[p.key]!;
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: TextFormField(
          key: Key("cad_insp_model_${p.key}"),
          initialValue: value == value.roundToDouble()
              ? value.toInt().toString()
              : value.toString(),
          keyboardType: const TextInputType.numberWithOptions(
              decimal: true, signed: true),
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(
            labelText:
                "${isArabic ? p.labelAr : p.labelEn} (${s.t("cad_model_unit_m")})",
            helperText: "${p.min} – ${p.max}",
            border: const OutlineInputBorder(),
            isDense: true,
          ),
          onFieldSubmitted: (v) {
            final parsed = double.tryParse(v.trim());
            if (parsed == null) return;
            if (parsed < (p.min ?? double.negativeInfinity) ||
                parsed > (p.max ?? double.infinity)) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                  content: Text(
                      "${s.t("cad_model_range")}: ${p.min} – ${p.max}")));
              return;
            }
            setParam(p.key, parsed);
          },
        ),
      );
    }

    Widget enumDropdown(ModelParamDef p) {
      return DropdownButtonFormField<double>(
        key: Key("cad_insp_model_${p.key}"),
        initialValue: resolved[p.key],
        decoration: InputDecoration(
            labelText: isArabic ? p.labelAr : p.labelEn),
        items: [
          for (final c in p.choices)
            DropdownMenuItem(
                value: c,
                child: Text(c == c.roundToDouble()
                    ? c.toInt().toString()
                    : c.toString())),
        ],
        onChanged: (v) {
          if (v == null) return;
          // Changing a preset-driving enum (panel ways / AC hp)
          // clears the dimension overrides it presets, so the new
          // preset size applies immediately.
          final next = {...obj.params, p.key: v};
          if (p.key == "ways") {
            next.remove("width_m");
            next.remove("height_m");
          } else if (p.key == "hp") {
            next.remove("width_m");
            next.remove("load_w");
          } else if (p.key == "kva") {
            next.remove("width_m");
            next.remove("depth_m");
            next.remove("height_m");
          }
          final def0 = def.paramByKey(p.key);
          if (def0 != null && (v - def0.defaultValue).abs() <= 1e-9) {
            next.remove(p.key);
          }
          onPlacedObjectChanged(obj.copyWith(params: next));
        },
      );
    }

    Widget intDropdown(ModelParamDef p) {
      final lo = (p.min ?? 0).round();
      final hi = (p.max ?? 0).round();
      return DropdownButtonFormField<int>(
        key: Key("cad_insp_model_${p.key}"),
        initialValue: resolved[p.key]!.round(),
        decoration: InputDecoration(
            labelText: isArabic ? p.labelAr : p.labelEn),
        items: [
          for (var v = lo; v <= hi; v++)
            DropdownMenuItem(value: v, child: Text("$v")),
        ],
        onChanged: (v) {
          if (v != null) setParam(p.key, v.toDouble());
        },
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _header(
            context, "${obj.id} · ${isArabic ? def.nameAr : def.nameEn}"),
        Row(
          key: const Key("cad_insp_collision_badge"),
          children: [
            Icon(
              findings.isEmpty
                  ? Icons.check_circle
                  : hardCount > 0
                      ? Icons.error
                      : Icons.warning_amber,
              size: 16,
              color: findings.isEmpty
                  ? Colors.green
                  : hardCount > 0
                      ? Colors.red
                      : Colors.amber.shade800,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                findings.isEmpty
                    ? s.t("cad_collision_none")
                    : "${s.t("cad_collision_title")}: ${findings.length} · ${s.t("cad_collision_hard")}: $hardCount",
                style: theme.textTheme.bodySmall,
              ),
            ),
          ],
        ),
        for (var i = 0; i < findings.length; i++)
          ListTile(
            key: Key("cad_insp_collision_$i"),
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              findings[i].severity == "hard"
                  ? Icons.error_outline
                  : Icons.warning_amber_outlined,
              size: 18,
              color: findings[i].severity == "hard"
                  ? Colors.red
                  : Colors.amber.shade800,
            ),
            title: Text(s.t("cad_collision_${findings[i].kind}")),
            subtitle: Text([
              if (findings[i].overlapM2 != null)
                "${findings[i].overlapM2!.toStringAsFixed(3)} m²",
              if (findings[i].clearanceM != null)
                "${findings[i].clearanceM!.toStringAsFixed(3)} m",
              if ((findings[i].aId == obj.id
                      ? findings[i].bId
                      : findings[i].aId) !=
                  null)
                (findings[i].aId == obj.id
                    ? findings[i].bId!
                    : findings[i].aId),
            ].join(" · ")),
            trailing: Text(findings[i].severity == "hard"
                ? s.t("cad_collision_hard")
                : s.t("cad_collision_warning")),
            onTap: () {
              final other = findings[i].aId == obj.id
                  ? findings[i].bId
                  : findings[i].aId;
              if (other != null &&
                  state.plan.placedObjects.any((o) => o.id == other)) {
                onSelectObject?.call(other);
              }
            },
          ),
        const SizedBox(height: 4),
        _text(context, "cad_insp_model_label", s.t("cad_prop_name"),
            obj.label ?? "", (v) {
          onPlacedObjectChanged(
              obj.copyWith(label: v.trim().isEmpty ? null : v.trim()));
        }),
        if (isRun) ...[
          _readonly(context, s.t("cad_model_length"),
              "${(geo.lengthM ?? 0).toStringAsFixed(2)} m"),
          _readonly(context, s.t("cad_prop_x"),
              placedObjectCenter(obj).$1.toStringAsFixed(2)),
          _readonly(context, s.t("cad_prop_y"),
              placedObjectCenter(obj).$2.toStringAsFixed(2)),
        ] else ...[
          _num(context, "cad_insp_x", s.t("cad_prop_x"), obj.x,
              (v) => onPlacedObjectChanged(obj.copyWith(x: v))),
          _num(context, "cad_insp_y", s.t("cad_prop_y"), obj.y,
              (v) => onPlacedObjectChanged(obj.copyWith(y: v))),
          _num(context, "cad_insp_rotation", s.t("cad_prop_rotation"),
              obj.rotationDeg,
              (v) => onPlacedObjectChanged(
                  obj.copyWith(rotationDeg: v % 360.0))),
          Wrap(
            spacing: 6,
            children: [
              for (final angle in [0.0, 90.0, 180.0, 270.0])
                ChoiceChip(
                  key: Key("cad_insp_rot_${angle.toInt()}"),
                  label: Text("${angle.toInt()}°"),
                  selected: obj.rotationDeg == angle,
                  onSelected: (_) => onPlacedObjectChanged(
                      obj.copyWith(rotationDeg: angle)),
                ),
            ],
          ),
        ],
        const SizedBox(height: 8),
        if (def.mount == "wall" || isRun)
          _num(context, "cad_insp_mount", s.t("cad_prop_mount_height"),
              obj.mountHeightM, (v) {
            if (v >= 0) {
              onPlacedObjectChanged(obj.copyWith(mountHeightM: v));
            }
          }),
        for (final p in def.params)
          if (p.kind == "enum")
            enumDropdown(p)
          else if (p.kind == "int")
            intDropdown(p)
          else
            rangedNum(p),
        const SizedBox(height: 4),
        for (final slot in def.materials.keys)
          DropdownButtonFormField<String>(
            key: Key("cad_insp_mat_$slot"),
            initialValue: placedObjectMaterials(obj)[slot],
            decoration: InputDecoration(
                labelText: "${s.t("cad_model_material")} · $slot"),
            items: [
              for (final e in model3dPalette.entries)
                DropdownMenuItem(
                  value: e.key,
                  child: Row(
                    children: [
                      Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          color: Color(model3dPaletteArgb(e.key)),
                          border: Border.all(color: theme.dividerColor),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(e.key),
                    ],
                  ),
                ),
            ],
            onChanged: (v) {
              if (v == null) return;
              final next = {...obj.materialOverrides, slot: v};
              if (def.materials[slot] == v) next.remove(slot);
              onPlacedObjectChanged(obj.copyWith(materialOverrides: next));
            },
          ),
        if (def.id == "panel_surface" || def.id == "panel_recessed")
          DropdownButtonFormField<String?>(
            key: const Key("cad_insp_model_panel_link"),
            initialValue: obj.panelId,
            decoration:
                InputDecoration(labelText: s.t("cad_model_link_panel")),
            items: [
              DropdownMenuItem<String?>(
                  value: null, child: Text(s.t("drawing_no_circuit"))),
              for (final p in state.plan.panels)
                DropdownMenuItem<String?>(value: p.id, child: Text(p.name)),
            ],
            onChanged: (v) =>
                onPlacedObjectChanged(obj.copyWith(panelId: v)),
          ),
        if (resolved.containsKey("load_w"))
          DropdownButtonFormField<String?>(
            key: const Key("cad_insp_model_circuit_link"),
            initialValue: obj.circuitId,
            decoration:
                InputDecoration(labelText: s.t("cad_prop_circuit")),
            items: [
              DropdownMenuItem<String?>(
                  value: null, child: Text(s.t("drawing_no_circuit"))),
              for (final c in state.plan.circuits)
                DropdownMenuItem<String?>(value: c.id, child: Text(c.name)),
            ],
            onChanged: (v) =>
                onPlacedObjectChanged(obj.copyWith(circuitId: v)),
          ),
        if (resolved.containsKey("load_w")) ...[
          _readonly(context, s.t("cad_model_load_display"),
              "${resolved["load_w"]!.round()} W"),
          Text(s.t("cad_model_load_note"),
              style: theme.textTheme.bodySmall),
        ],
        if (boqCode != null)
          _readonly(context, s.t("cad_model_boq"), boqCode),
        _readonly(context, s.t("cad_model_footprint"),
            "${geo.footprintAreaM2.toStringAsFixed(2)} m²"),
        _readonly(context, s.t("cad_model_bbox"),
            "${geo.bboxWM.toStringAsFixed(2)}×${geo.bboxDM.toStringAsFixed(2)}×${geo.bboxHM.toStringAsFixed(2)} m"),
        const SizedBox(height: 4),
        Text(isArabic ? model3dCaveatAr : model3dCaveatEn,
            style: theme.textTheme.bodySmall),
      ],
    );
  }

  Widget _header(BuildContext context, String title) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(title,
          style: theme.textTheme.titleMedium,
          textDirection: TextDirection.ltr),
    );
  }

  Widget _device(BuildContext context, String id) {
    final s = strings;
    final d = state.plan.devices.where((e) => e.id == id).firstOrNull;
    if (d == null) return const SizedBox.shrink();
    final xf = state.xformOfDevice(id);
    PlanDevice patched(Map<String, dynamic> patch) =>
        PlanDevice.fromJson({...d.toJson(), ...patch});
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _header(context, "${d.id} · ${s.t("drawing_kind_${d.kind}")}"),
        _num(context, "cad_insp_x", s.t("cad_prop_x"), d.x,
            (v) => onDeviceChanged(patched({"x": v}), xf)),
        _num(context, "cad_insp_y", s.t("cad_prop_y"), d.y,
            (v) => onDeviceChanged(patched({"y": v}), xf)),
        _num(context, "cad_insp_rotation", s.t("cad_prop_rotation"),
            xf.rotationDeg,
            (v) => onDeviceChanged(
                d, (rotationDeg: v, scale: xf.scale))),
        _num(context, "cad_insp_scale", s.t("cad_prop_scale"), xf.scale,
            (v) {
          if (v > 0) {
            onDeviceChanged(d, (rotationDeg: xf.rotationDeg, scale: v));
          }
        }),
        DropdownButtonFormField<String?>(
          key: const Key("cad_insp_circuit"),
          initialValue: d.circuitId,
          decoration: InputDecoration(labelText: s.t("cad_prop_circuit")),
          items: [
            DropdownMenuItem<String?>(
                value: null, child: Text(s.t("drawing_no_circuit"))),
            for (final c in state.plan.circuits)
              DropdownMenuItem<String?>(value: c.id, child: Text(c.name)),
          ],
          onChanged: (v) => onDeviceChanged(patched({"circuit_id": v}), xf),
        ),
        _num(context, "cad_insp_mount", s.t("cad_prop_mount_height"),
            d.mountingHeightM ?? 0,
            (v) => onDeviceChanged(
                patched({"mounting_height_m": v <= 0 ? null : v}), xf)),
        // Phase 15B2 (plan §3.4): socket mounting-height presets
        // (general 0.30 / kitchen 1.10 / bathroom 1.20 m).
        if (d.kind == "socket") ...[
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            children: [
              for (final (key, h) in socketMountPresets)
                ChoiceChip(
                  key: Key("cad_insp_mount_$key"),
                  label: Text(s.t(key)),
                  selected: (d.mountingHeightM ?? socketMountGeneralM) == h,
                  onSelected: (_) => onDeviceChanged(
                      patched({"mounting_height_m": h}), xf),
                ),
            ],
          ),
        ],
        _num(context, "cad_insp_load", s.t("cad_prop_load"), d.loadW ?? 0,
            (v) => onDeviceChanged(patched({"load_w": v <= 0 ? null : v}), xf)),
        if (d.kind == "luminaire") ...[
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            key: const Key("cad_insp_luminaire"),
            initialValue: luminaires.any((l) => l.id == d.luminaireId)
                ? d.luminaireId
                : (luminaires.isEmpty ? null : luminaires.first.id),
            isExpanded: true,
            decoration: InputDecoration(labelText: s.t("cad_prop_luminaire")),
            items: [
              for (final l in luminaires)
                DropdownMenuItem(
                  value: l.id,
                  child: Text(
                      "${s.t("app_title").contains("المهندس") ? l.nameAr : l.nameEn} · ${l.lumens.toStringAsFixed(0)} lm",
                      overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) {
              final lum = luminaires.where((l) => l.id == v).firstOrNull;
              if (lum != null) onDeviceLuminaire(d, lum);
            },
          ),
          _readonly(context, s.t("cad_prop_flux"),
              "${(d.luminaire?.lumens ?? luminaires.where((l) => l.id == d.luminaireId).firstOrNull?.lumens ?? 0).toStringAsFixed(0)} lm"),
        ],
        if (d.kind == "detector")
          DropdownButtonFormField<String>(
            key: const Key("cad_insp_detector_type"),
            initialValue: d.detectorType ?? "smoke",
            decoration:
                InputDecoration(labelText: s.t("cad_prop_detector_type")),
            items: [
              DropdownMenuItem(value: "smoke", child: Text(s.t("drawing_smoke"))),
              DropdownMenuItem(value: "heat", child: Text(s.t("drawing_heat"))),
            ],
            onChanged: (v) =>
                onDeviceChanged(patched({"detector_type": v}), xf),
          ),
      ],
    );
  }

  Widget _panel(BuildContext context, String id) {
    final s = strings;
    final p = state.plan.panels.where((e) => e.id == id).firstOrNull;
    if (p == null) return const SizedBox.shrink();
    final xf = state.xformOfPanel(id);
    PlanPanel patched(Map<String, dynamic> patch) =>
        PlanPanel.fromJson({...p.toJson(), ...patch});
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _header(context, "${p.id} · ${p.name}"),
        _text(context, "cad_insp_name", s.t("cad_prop_name"), p.name,
            (v) => onPanelChanged(patched({"name": v}), xf)),
        _num(context, "cad_insp_x", s.t("cad_prop_x"), p.x,
            (v) => onPanelChanged(patched({"x": v}), xf)),
        _num(context, "cad_insp_y", s.t("cad_prop_y"), p.y,
            (v) => onPanelChanged(patched({"y": v}), xf)),
        _num(context, "cad_insp_rotation", s.t("cad_prop_rotation"),
            xf.rotationDeg,
            (v) => onPanelChanged(p, (rotationDeg: v, scale: xf.scale))),
        _num(context, "cad_insp_ik", s.t("cad_prop_ik"), p.ikKa,
            (v) => onPanelChanged(patched({"ik_ka": v}), xf)),
        DropdownButtonFormField<int>(
          key: const Key("cad_insp_phases"),
          initialValue: p.phases,
          decoration: InputDecoration(labelText: s.t("cad_prop_phases")),
          items: const [
            DropdownMenuItem(value: 1, child: Text("1")),
            DropdownMenuItem(value: 3, child: Text("3")),
          ],
          onChanged: (v) => onPanelChanged(patched({"phases": v}), xf),
        ),
      ],
    );
  }

  Widget _room(BuildContext context, String id) {
    final s = strings;
    final r = state.plan.rooms.where((e) => e.id == id).firstOrNull;
    if (r == null) return const SizedBox.shrink();
    final wt = state.wallThicknessOf(r);
    PlanRoom patched(Map<String, dynamic> patch) =>
        PlanRoom.fromJson({...r.toJson(), ...patch});
    final isArabic = s.t("app_title").contains("المهندس");
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _header(context, "${r.id} · ${r.name}"),
        _text(context, "cad_insp_name", s.t("cad_prop_name"), r.name,
            (v) => onRoomChanged(patched({"name": v}), wt)),
        DropdownButtonFormField<String>(
          key: const Key("cad_insp_use_type"),
          initialValue: r.useType,
          isExpanded: true,
          decoration: InputDecoration(labelText: s.t("cad_prop_use_type")),
          items: [
            for (final sp in spaceTypes)
              DropdownMenuItem(
                value: sp.id,
                child: Text(
                    "${isArabic ? sp.nameAr : sp.nameEn} · ${sp.targetLux.toStringAsFixed(0)} lx · UGR ${sp.ugrLimit.toStringAsFixed(0)}",
                    overflow: TextOverflow.ellipsis),
              ),
            DropdownMenuItem(value: "custom", child: Text(s.t("space_custom"))),
          ],
          onChanged: (v) {
            if (v == null) return;
            SpaceType? sp;
            for (final e in spaceTypes) {
              if (e.id == v) sp = e;
            }
            onRoomChanged(
              patched({
                "use_type": v,
                if (sp != null) "target_lux": sp.targetLux,
                if (sp != null) "u0_target": sp.u0Target,
              }),
              wt,
            );
          },
        ),
        _num(context, "cad_insp_target_lux", s.t("cad_prop_target_lux"),
            r.targetLux ?? 0,
            (v) => onRoomChanged(patched({"target_lux": v}), wt)),
        _num(context, "cad_insp_ceiling", s.t("cad_prop_ceiling"),
            r.ceilingHeightM,
            (v) => onRoomChanged(patched({"ceiling_height_m": v}), wt)),
        _num(context, "cad_insp_wall_thickness",
            s.t("cad_prop_wall_thickness"), wt,
            (v) {
          if (v > 0) onRoomChanged(r, v);
        }),
        if (r.polygon == null) ...[
          _num(context, "cad_insp_length", s.t("cad_prop_length"), r.lengthM,
              (v) {
            if (v > 0) onRoomChanged(patched({"length_m": v}), wt);
          }),
          _num(context, "cad_insp_width", s.t("cad_prop_width"), r.widthM,
              (v) {
            if (v > 0) onRoomChanged(patched({"width_m": v}), wt);
          }),
          _num(context, "cad_insp_x", s.t("cad_prop_x"), r.x,
              (v) => onRoomChanged(patched({"x": v}), wt)),
          _num(context, "cad_insp_y", s.t("cad_prop_y"), r.y,
              (v) => onRoomChanged(patched({"y": v}), wt)),
        ] else ...[
          _readonly(context, s.t("cad_prop_length"),
              "${r.lengthM.toStringAsFixed(2)} × ${r.widthM.toStringAsFixed(2)} m"),
          // Phase 16: traced-room geometry (area, perimeter, room
          // index K and per-wall lengths from roomGeometryCalc).
          ..._polygonGeometry(context, r),
        ],
      ],
    );
  }

  List<Widget> _polygonGeometry(BuildContext context, PlanRoom r) {
    final s = strings;
    CalcResult geo;
    try {
      geo = roomGeometryCalc(
        points: r.polygon!,
        ceilingHeightM: r.ceilingHeightM,
        workingPlaneHeightM: r.workingPlaneHeightM,
      );
    } on CalcValidationException catch (e) {
      return [
        _readonly(context, s.t("cad_insp_geometry"),
            "${s.t("cad_trace_invalid")}: ${e.message}"),
      ];
    }
    final walls = [
      for (final e in (geo.details["walls"] as List? ?? const []))
        Map<String, dynamic>.from(e as Map)
    ];
    return [
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(s.t("cad_insp_geometry"),
            key: const Key("cad_insp_geometry_title"),
            style: Theme.of(context).textTheme.titleSmall),
      ),
      _readonly(context, s.t("cad_insp_area"),
          "${geo.values["area_m2"]!.toStringAsFixed(2)} m²"),
      _readonly(context, s.t("cad_insp_perimeter"),
          "${geo.values["perimeter_m"]!.toStringAsFixed(2)} m"),
      _readonly(context, s.t("cad_insp_room_index"),
          geo.values["room_index_k"]!.toStringAsFixed(3)),
      _readonly(context, s.t("cad_insp_wall_lengths"),
          "${walls.length}"),
      for (final w in walls)
        _readonly(
            context,
            s.t("cad_insp_wall_n")
                .replaceAll("{n}", "${(w["index"] as num).round()}"),
            "${(w["length_m"] as num).toStringAsFixed(2)} m"),
    ];
  }

  Widget _wall(BuildContext context, String id) {
    final s = strings;
    final w = state.walls.where((e) => e.id == id).firstOrNull;
    if (w == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _header(context, w.id),
        _num(context, "cad_insp_thickness", s.t("cad_prop_wall_thickness"),
            w.thicknessM, (v) {
          if (v > 0) onWallChanged(w.copyWith(thicknessM: v));
        }),
        _num(context, "cad_insp_height", s.t("cad_prop_wall_height"), w.heightM,
            (v) {
          if (v > 0) onWallChanged(w.copyWith(heightM: v));
        }),
        _readonly(context, s.t("cad_prop_wall_length"),
            "${w.lengthM.toStringAsFixed(2)} m"),
        _layerDropdown(context, w.layer,
            (v) => onWallChanged(w.copyWith(layer: v))),
      ],
    );
  }

  Widget _dim(BuildContext context, String id) {
    final s = strings;
    final d = state.dimensions.where((e) => e.id == id).firstOrNull;
    if (d == null) return const SizedBox.shrink();
    final combined = d.kind == "linear" ? "linear-${d.axis}" : "aligned";
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _header(context, d.id),
        DropdownButtonFormField<String>(
          key: const Key("cad_insp_dim_kind"),
          initialValue: combined,
          decoration: InputDecoration(labelText: s.t("cad_prop_dim_kind")),
          items: [
            DropdownMenuItem(value: "aligned", child: Text(s.t("cad_dim_aligned"))),
            DropdownMenuItem(
                value: "linear-x", child: Text(s.t("cad_dim_linear_x"))),
            DropdownMenuItem(
                value: "linear-y", child: Text(s.t("cad_dim_linear_y"))),
          ],
          onChanged: (v) {
            if (v == null) return;
            if (v == "aligned") {
              onDimChanged(d.copyWith(kind: "aligned"));
            } else {
              onDimChanged(
                  d.copyWith(kind: "linear", axis: v == "linear-y" ? "y" : "x"));
            }
          },
        ),
        _readonly(context, s.t("cad_prop_dim_value"),
            "${cadDimensionValue(d).text} m"),
        _num(context, "cad_insp_offset", s.t("cad_prop_dim_offset"), d.offsetM,
            (v) => onDimChanged(d.copyWith(offsetM: v))),
        _layerDropdown(context, d.layer,
            (v) => onDimChanged(d.copyWith(layer: v))),
      ],
    );
  }

  Widget _label(BuildContext context, String id) {
    final s = strings;
    final l = state.labels.where((e) => e.id == id).firstOrNull;
    if (l == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _header(context, l.id),
        _text(context, "cad_insp_text", s.t("cad_prop_text"), l.text, (v) {
          if (v.trim().isNotEmpty) onLabelChanged(l.copyWith(text: v.trim()));
        }),
        _num(context, "cad_insp_x", s.t("cad_prop_x"), l.x,
            (v) => onLabelChanged(l.copyWith(x: v))),
        _num(context, "cad_insp_y", s.t("cad_prop_y"), l.y,
            (v) => onLabelChanged(l.copyWith(y: v))),
        _num(context, "cad_insp_rotation", s.t("cad_prop_rotation"),
            l.rotationDeg, (v) => onLabelChanged(l.copyWith(rotationDeg: v))),
        _layerDropdown(context, l.layer,
            (v) => onLabelChanged(l.copyWith(layer: v))),
      ],
    );
  }

  Widget _layerDropdown(
      BuildContext context, String value, void Function(String) onChanged) {
    final s = strings;
    return DropdownButtonFormField<String>(
      key: const Key("cad_insp_layer"),
      initialValue: state.layers.any((l) => l.id == value) ? value : "walls",
      decoration: InputDecoration(labelText: s.t("cad_prop_layer")),
      items: [
        for (final l in state.layers)
          DropdownMenuItem(
            value: l.id,
            child: Text(s.t("cad_layer_${l.id}") == "cad_layer_${l.id}"
                ? l.name
                : s.t("cad_layer_${l.id}")),
          ),
      ],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
  }

  Widget _num(BuildContext context, String keyName, String label, double value,
      void Function(double) onSubmit) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: TextFormField(
        key: Key(keyName),
        initialValue: value == value.roundToDouble()
            ? value.toInt().toString()
            : value.toString(),
        keyboardType: const TextInputType.numberWithOptions(
            decimal: true, signed: true),
        textDirection: TextDirection.ltr,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          isDense: true,
        ),
        onFieldSubmitted: (v) {
          final parsed = double.tryParse(v.trim());
          if (parsed != null) onSubmit(parsed);
        },
      ),
    );
  }

  Widget _text(BuildContext context, String keyName, String label, String value,
      void Function(String) onSubmit) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: TextFormField(
        key: Key(keyName),
        initialValue: value,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          isDense: true,
        ),
        onFieldSubmitted: onSubmit,
      ),
    );
  }

  Widget _readonly(BuildContext context, String label, String value) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(child: Text(label, style: theme.textTheme.bodySmall)),
          const SizedBox(width: 8),
          Flexible(
            child: Text(value,
                style: theme.textTheme.bodyMedium
                    ?.copyWith(fontWeight: FontWeight.bold),
                textDirection: TextDirection.ltr,
                textAlign: TextAlign.end,
                overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
    );
  }
}
