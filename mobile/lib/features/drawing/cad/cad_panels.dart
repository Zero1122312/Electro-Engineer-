/// Phase 14 CAD side panels: layers panel, object tree, status bar
/// and the live-calculation strip (Eavg/Emin/U0/UGR/LENI badges).
library;

import "package:material_ui/material_ui.dart";

import "../../../core/calc/calc_result.dart";
import "../../../core/calc/drawing.dart";
import "../../../core/calc/models3d.dart";
import "../../../core/calc/photometry.dart";
import "../../../core/l10n/app_strings.dart";
import "../../../core/lighting/luminaire_models.dart";
import "../../../core/lighting/luminaire_repository.dart";
import "../../../core/lighting/luminaire_seed.dart";
import "advisor_panel.dart";
import "cad_tools.dart";

// ---------------------------------------------------------------------------
// Layers panel
// ---------------------------------------------------------------------------

class CadLayersPanel extends StatelessWidget {
  final AppStrings strings;
  final CadState state;
  final String activeLayerId;
  final void Function(String layerId) onActiveLayer;
  final void Function(String layerId, bool visible) onToggleVisible;
  final void Function(String layerId, bool locked) onToggleLocked;

  const CadLayersPanel({
    super.key,
    required this.strings,
    required this.state,
    required this.activeLayerId,
    required this.onActiveLayer,
    required this.onToggleVisible,
    required this.onToggleLocked,
  });

  @override
  Widget build(BuildContext context) {
    final s = strings;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
          child: Text(s.t("cad_layers"), style: theme.textTheme.titleSmall),
        ),
        for (final layer in state.layers)
          ListTile(
            key: Key("cad_layer_${layer.id}"),
            dense: true,
            visualDensity: VisualDensity.compact,
            selected: layer.id == activeLayerId,
            leading: Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                color: Color(cadColorValue(layer.color)),
                border: Border.all(color: theme.dividerColor),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            title: Text(
              s.t("cad_layer_${layer.id}") == "cad_layer_${layer.id}"
                  ? layer.name
                  : s.t("cad_layer_${layer.id}"),
              style: theme.textTheme.bodySmall,
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Chip(
                  label: Text("${cadLayerObjectIds(state, layer.id).length}",
                      style: const TextStyle(fontSize: 10)),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                ),
                IconButton(
                  key: Key("cad_layer_eye_${layer.id}"),
                  icon: Icon(
                      layer.visible ? Icons.visibility : Icons.visibility_off,
                      size: 18),
                  tooltip: s.t("cad_layers"),
                  onPressed: () => onToggleVisible(layer.id, !layer.visible),
                ),
                IconButton(
                  key: Key("cad_layer_lock_${layer.id}"),
                  icon: Icon(layer.locked ? Icons.lock : Icons.lock_open,
                      size: 18),
                  tooltip: s.t("cad_layers"),
                  onPressed: () => onToggleLocked(layer.id, !layer.locked),
                ),
              ],
            ),
            onTap: () => onActiveLayer(layer.id),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Object tree
// ---------------------------------------------------------------------------

class CadObjectTree extends StatelessWidget {
  final AppStrings strings;
  final CadState state;
  final Set<String> selection;
  final void Function(String selKey) onSelect;

  const CadObjectTree({
    super.key,
    required this.strings,
    required this.state,
    required this.selection,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final s = strings;
    final theme = Theme.of(context);
    final plan = state.plan;
    Widget tile(String key, IconData icon, String title,
        {bool indent = false}) {
      return ListTile(
        key: Key("cad_tree_$key"),
        dense: true,
        visualDensity: VisualDensity.compact,
        contentPadding: EdgeInsets.only(left: indent ? 36 : 12, right: 8),
        leading: Icon(icon, size: 16),
        title: Text(title, style: theme.textTheme.bodySmall),
        selected: selection.contains(key),
        onTap: () => onSelect(key),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
          child: Text(s.t("cad_objects"), style: theme.textTheme.titleSmall),
        ),
        for (final room in plan.rooms) ...[
          tile(selRoom(room.id), Icons.meeting_room_outlined,
              "${room.name} (${room.id})"),
          for (final d in plan.devices.where((d) => d.roomId == room.id))
            tile(selDevice(d.id), Icons.circle_outlined,
                "${d.id} · ${s.t("drawing_kind_${d.kind}")}",
                indent: true),
        ],
        for (final p in plan.panels)
          tile(selPanel(p.id), Icons.electrical_services, "${p.name} (${p.id})"),
        for (final w in state.walls)
          tile(selWall(w.id), Icons.fence,
              "${w.id} · ${w.lengthM.toStringAsFixed(2)} m"),
        for (final d in state.dimensions)
          tile(selDim(d.id), Icons.straighten,
              "${d.id} · ${cadDimensionValue(d).text} m"),
        for (final l in state.labels)
          tile(selLabel(l.id), Icons.text_fields, "${l.id} · ${l.text}"),
        for (final o in plan.placedObjects)
          tile(
              selObject(o.id),
              Icons.chair_outlined,
              "${o.id} · ${o.label ?? (s.t("app_title").contains("المهندس") ? (model3dDefById(o.modelId)?.nameAr ?? o.modelId) : (model3dDefById(o.modelId)?.nameEn ?? o.modelId))}"),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Rooms list (Phase 16): every room with area, room index K, target
// lux and the advisor status chip for the selected luminaire.
// ---------------------------------------------------------------------------

class CadRoomsPanel extends StatefulWidget {
  final AppStrings strings;
  final CadState state;
  final Set<String> selection;

  /// Currently selected luminaire for the advisor status chips.
  final Luminaire? luminaire;
  final List<Luminaire> luminaires;
  final void Function(String roomId) onSelectRoom;

  const CadRoomsPanel({
    super.key,
    required this.strings,
    required this.state,
    required this.selection,
    required this.luminaire,
    required this.luminaires,
    required this.onSelectRoom,
  });

  @override
  State<CadRoomsPanel> createState() => _CadRoomsPanelState();
}

class _CadRoomsPanelState extends State<CadRoomsPanel> {
  // Advisor results cached by room+device signature so hover
  // rebuilds do not re-run the advisor for every room.
  final Map<String, CalcResult?> _cache = {};

  String _signature(PlanRoom room, Luminaire lum) {
    final devs = widget.state.plan.devices
        .where((d) => d.roomId == room.id && d.kind == "luminaire")
        .map((d) =>
            "${d.id}:${d.x},${d.y}:${d.luminaire?.id ?? d.luminaireId ?? ""}")
        .toList()
      ..sort();
    final shape = room.polygon == null
        ? "${room.lengthM}x${room.widthM}"
        : room.polygon!.map((p) => "${p.$1},${p.$2}").join(";");
    return [
      room.id,
      shape,
      room.ceilingHeightM,
      room.workingPlaneHeightM,
      room.useType,
      room.targetLux,
      room.u0Target,
      lum.id,
      devs.join("|"),
    ].join("#");
  }

  CalcResult? _advisorFor(PlanRoom room) {
    final lum = widget.luminaire;
    if (lum == null) return null;
    final sig = _signature(room, lum);
    if (_cache.containsKey(sig)) return _cache[sig];
    CalcResult? result;
    try {
      result = runRoomAdvisor(
        room: room,
        luminaire: lum,
        allLuminaires: widget.luminaires,
        devices: widget.state.plan.devices,
      );
    } on CalcValidationException {
      result = null;
    }
    if (_cache.length > 64) _cache.clear();
    _cache[sig] = result;
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final theme = Theme.of(context);
    final rooms = widget.state.plan.rooms;
    return Column(
      key: const Key("cad_rooms_panel"),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
          child: Text(s.t("cad_rooms_title"),
              style: theme.textTheme.titleSmall),
        ),
        if (rooms.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(s.t("cad_rooms_empty"),
                style: theme.textTheme.bodySmall),
          ),
        for (final room in rooms)
          () {
            final advisor = _advisorFor(room);
            final verdict =
                advisor == null ? null : advisorVerdictOf(advisor);
            final k = advisor?.values["room_index_k"];
            return ListTile(
              key: Key("cad_room_tile_${room.id}"),
              dense: true,
              visualDensity: VisualDensity.compact,
              selected: widget.selection.contains(selRoom(room.id)),
              leading: const Icon(Icons.meeting_room_outlined, size: 18),
              title: Text(room.name, style: theme.textTheme.bodySmall),
              subtitle: Text(
                "${s.t("cad_rooms_area")} ${room.areaM2.toStringAsFixed(1)} m²"
                "${k == null ? "" : " · ${s.t("cad_rooms_k")} ${k.toStringAsFixed(2)}"}"
                "${room.targetLux == null ? "" : " · ${s.t("cad_rooms_target")} ${room.targetLux!.toStringAsFixed(0)} lx"}",
                style: theme.textTheme.bodySmall,
                textDirection: TextDirection.ltr,
              ),
              trailing: verdict == null
                  ? null
                  : Chip(
                      key: Key("cad_room_status_${room.id}"),
                      label: Text(
                        s.t("advisor_verdict_$verdict") ==
                                "advisor_verdict_$verdict"
                            ? verdict.toUpperCase()
                            : s.t("advisor_verdict_$verdict"),
                        style: TextStyle(
                            fontSize: 10,
                            color: advisorVerdictColor(verdict),
                            fontWeight: FontWeight.bold),
                      ),
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                    ),
              onTap: () => widget.onSelectRoom(room.id),
            );
          }(),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Status bar + command hint
// ---------------------------------------------------------------------------

class CadStatusBar extends StatelessWidget {
  final AppStrings strings;
  final Offset? coords;
  final CadSnap? snap;
  final bool snapEnabled;
  final double gridM;
  final double zoomScale;
  final String activeLayerId;
  final int objectCount;
  final String hintKey;
  final String? hintOverride;

  const CadStatusBar({
    super.key,
    required this.strings,
    required this.coords,
    required this.snap,
    required this.snapEnabled,
    required this.gridM,
    required this.zoomScale,
    required this.activeLayerId,
    required this.objectCount,
    required this.hintKey,
    this.hintOverride,
  });

  @override
  Widget build(BuildContext context) {
    final s = strings;
    final theme = Theme.of(context);
    final coordText = coords == null
        ? "—"
        : "X ${coords!.dx.toStringAsFixed(2)} · Y ${coords!.dy.toStringAsFixed(2)} m";
    final snapText = snapEnabled
        ? "${s.t("cad_snap_on")}${snap != null && snap!.snapped ? " (${snap!.snapType})" : ""} · $gridM m"
        : s.t("cad_snap_off");
    final layerName = s.t("cad_layer_$activeLayerId") == "cad_layer_$activeLayerId"
        ? activeLayerId
        : s.t("cad_layer_$activeLayerId");
    return Container(
      key: const Key("cad_status_bar"),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        border: Border(top: BorderSide(color: theme.dividerColor)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _item(context, Icons.my_location, coordText,
                    keyName: "cad_status_coords"),
                _item(context, Icons.gps_fixed, snapText),
                _item(context, Icons.zoom_in,
                    "${s.t("cad_zoom")} ${(zoomScale * 100).round()}%"),
                _item(context, Icons.layers, layerName),
                _item(context, Icons.category_outlined,
                    "$objectCount ${s.t("cad_object_count")}"),
              ],
            ),
          ),
          Text(
            hintOverride ?? s.t(hintKey),
            key: const Key("cad_hint_line"),
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.primary),
          ),
        ],
      ),
    );
  }

  Widget _item(BuildContext context, IconData icon, String text,
      {String? keyName}) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(right: 14),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: theme.colorScheme.primary),
          const SizedBox(width: 4),
          Text(text,
              key: keyName == null ? null : Key(keyName),
              style: theme.textTheme.bodySmall,
              textDirection: TextDirection.ltr),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Live calculation strip
// ---------------------------------------------------------------------------

class CadLiveCalc {
  final String roomId;
  final double? eAvg;
  final double? eMin;
  final double? u0;
  final double? ugr;
  final double? ugrLimit;
  final double? leni;
  final bool leniFd1;
  final double? targetLux;
  final double u0Target;
  final int luminaireCount;
  const CadLiveCalc({
    required this.roomId,
    this.eAvg,
    this.eMin,
    this.u0,
    this.ugr,
    this.ugrLimit,
    this.leni,
    this.leniFd1 = false,
    this.targetLux,
    this.u0Target = 0.6,
    this.luminaireCount = 0,
  });
}

/// Live strip numbers for one room: Eavg/Emin/U0 from roomLuxGrid,
/// UGR from calculateUgr with the majority luminaire type at its
/// placed positions, LENI from calculateDaylight when window
/// openings exist (window area = Σ width × 1.5 m); with no windows,
/// LENI comes from the installed power with the daylight factor
/// F_D = 1 path (EN 15193 simplified, documented in the strip).
CadLiveCalc computeCadLiveCalc(
    CadState st, PlanRoom room, List<Luminaire> allLuminaires) {
  final roomLuminaires = st.plan.devices
      .where((d) => d.roomId == room.id && d.kind == "luminaire")
      .toList();
  if (roomLuminaires.isEmpty) {
    return CadLiveCalc(
        roomId: room.id, targetLux: room.targetLux, u0Target: room.u0Target);
  }
  final outcome = roomLuxGrid(room, st.plan.devices);
  final eAvg = outcome?.result.values["e_avg_lux"];
  final eMin = outcome?.result.values["e_min_lux"];
  final u0 = outcome?.result.values["u0"];

  // Majority luminaire type + its placed positions.
  final byId = <String, List<PlanDevice>>{};
  for (final d in roomLuminaires) {
    byId.putIfAbsent(d.luminaire?.id ?? d.luminaireId ?? "", () => []).add(d);
  }
  final mainEntry =
      byId.entries.reduce((a, b) => b.value.length > a.value.length ? b : a);
  Luminaire? lum;
  for (final d in mainEntry.value) {
    if (d.luminaire != null) {
      lum = d.luminaire;
      break;
    }
  }
  lum ??= findLuminaire(allLuminaires, mainEntry.key);

  double? ugr;
  double? ugrLimit;
  SpaceType? space;
  for (final sp in spaceTypes) {
    if (sp.id == room.useType) space = sp;
  }
  ugrLimit = space?.ugrLimit ?? 19;
  if (lum != null) {
    try {
      final result = calculateUgr(
        lengthM: room.lengthM,
        widthM: room.widthM,
        ceilingM: room.ceilingHeightM,
        workplaneM: room.workingPlaneHeightM,
        luminaire: lum,
        positions: [
          for (final d in mainEntry.value)
            (
              (d.x - room.x).clamp(0.0, room.lengthM).toDouble(),
              (d.y - room.y).clamp(0.0, room.widthM).toDouble(),
            )
        ],
        spaceType: space?.id,
        ugrLimit: space == null ? 19 : null,
      );
      ugr = result.values["ugr_max"];
      ugrLimit = result.values["ugr_limit"] ?? ugrLimit;
    } on CalcValidationException {
      ugr = null;
    }
  }

  // Installed lighting power of the room (W).
  var installedW = 0.0;
  for (final d in roomLuminaires) {
    installedW +=
        d.luminaire?.watts ?? findLuminaire(allLuminaires, d.luminaireId ?? "")?.watts ?? 0;
  }
  final windowArea = room.openings
      .where((o) => o.kind == "window")
      .fold(0.0, (a, o) => a + o.widthM * 1.5);
  double? leni;
  var leniFd1 = false;
  if (installedW > 0 && room.areaM2 > 0) {
    if (windowArea > 0) {
      try {
        final daylight = calculateDaylight(
          lengthM: room.lengthM,
          widthM: room.widthM,
          ceilingM: room.ceilingHeightM,
          windowAreaM2: windowArea,
          installedPowerW: installedW,
        );
        leni = daylight.values["leni_kwh_m2_yr"];
      } on CalcValidationException {
        leni = null;
      }
    } else {
      // No windows: LENI from installed power with F_D = 1 (no
      // daylight credit), F_O = 0.9, 2500 h/yr — the EN 15193
      // simplified path used by calculateDaylight.
      leni = installedW * 2500 * 1.0 * 0.9 / 1000 / room.areaM2;
      leniFd1 = true;
    }
  }

  return CadLiveCalc(
    roomId: room.id,
    eAvg: eAvg,
    eMin: eMin,
    u0: u0,
    ugr: ugr,
    ugrLimit: ugrLimit,
    leni: leni,
    leniFd1: leniFd1,
    targetLux: room.targetLux,
    u0Target: room.u0Target,
    luminaireCount: roomLuminaires.length,
  );
}

class CadLiveCalcStrip extends StatelessWidget {
  final AppStrings strings;
  final CadLiveCalc? live;
  final String? roomName;

  /// Phase 15B: show the layout-only photometrics caveat when the
  /// active room contains placed 3D-library objects.
  final bool hasPlacedObjects;
  const CadLiveCalcStrip({
    super.key,
    required this.strings,
    required this.live,
    required this.roomName,
    this.hasPlacedObjects = false,
  });

  @override
  Widget build(BuildContext context) {
    final s = strings;
    final theme = Theme.of(context);
    final l = live;
    return Container(
      key: const Key("cad_live_strip"),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        border: Border(top: BorderSide(color: theme.dividerColor)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            Icon(Icons.speed, size: 16, color: theme.colorScheme.primary),
            const SizedBox(width: 6),
            Text(
              "${s.t("cad_live_title")}${roomName == null ? "" : " · $roomName"}",
              style: theme.textTheme.labelLarge,
            ),
            const SizedBox(width: 10),
            if (l == null || l.luminaireCount == 0)
              Text(s.t("cad_live_no_luminaires"),
                  style: theme.textTheme.bodySmall)
            else ...[
              _badge(
                context,
                s.t("cad_live_eavg"),
                l.eAvg == null ? "—" : "${l.eAvg!.toStringAsFixed(0)} lx",
                pass: l.eAvg != null &&
                    l.targetLux != null &&
                    l.eAvg! >= l.targetLux!,
                sub: l.targetLux == null
                    ? null
                    : "${s.t("cad_live_target")} ${l.targetLux!.toStringAsFixed(0)}",
                keyName: "cad_live_eavg",
              ),
              _badge(
                context,
                s.t("cad_live_emin"),
                l.eMin == null ? "—" : "${l.eMin!.toStringAsFixed(0)} lx",
                pass: null,
              ),
              _badge(
                context,
                s.t("cad_live_u0"),
                l.u0 == null ? "—" : l.u0!.toStringAsFixed(2),
                pass: l.u0 != null && l.u0! >= l.u0Target,
                sub: "${s.t("cad_live_target")} ${l.u0Target.toStringAsFixed(2)}",
              ),
              _badge(
                context,
                s.t("cad_live_ugr"),
                l.ugr == null ? "—" : l.ugr!.toStringAsFixed(1),
                pass: l.ugr != null &&
                    l.ugrLimit != null &&
                    l.ugr! <= l.ugrLimit!,
                sub: l.ugrLimit == null
                    ? null
                    : "${s.t("cad_live_limit")} ${l.ugrLimit!.toStringAsFixed(0)}",
              ),
              _badge(
                context,
                s.t("cad_live_leni"),
                l.leni == null
                    ? "—"
                    : "${l.leni!.toStringAsFixed(2)} kWh/m²·yr",
                pass: null,
                sub: l.leniFd1 ? s.t("cad_leni_fd1_note") : null,
              ),
            ],
            if (hasPlacedObjects) ...[
              const SizedBox(width: 10),
              Tooltip(
                message: s.t("app_title").contains("المهندس")
                    ? model3dCaveatAr
                    : model3dCaveatEn,
                child: Text(
                  s.t("cad_model_caveat_short"),
                  key: const Key("cad_model_caveat_strip"),
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _badge(BuildContext context, String label, String value,
      {bool? pass, String? sub, String? keyName}) {
    final s = strings;
    final theme = Theme.of(context);
    final color = pass == null
        ? theme.colorScheme.outline
        : pass
            ? Colors.green
            : Colors.red;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Container(
        key: keyName == null ? null : Key(keyName),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          border: Border.all(color: color),
          borderRadius: BorderRadius.circular(8),
          color: color.withValues(alpha: 0.08),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text("$label ",
                    style: theme.textTheme.labelSmall,
                    textDirection: TextDirection.ltr),
                Text(value,
                    style: theme.textTheme.labelLarge
                        ?.copyWith(fontWeight: FontWeight.bold),
                    textDirection: TextDirection.ltr),
                if (pass != null) ...[
                  const SizedBox(width: 4),
                  Icon(pass ? Icons.check_circle : Icons.cancel,
                      size: 14, color: color),
                  Text(pass ? s.t("cad_live_pass") : s.t("cad_live_fail"),
                      style: theme.textTheme.labelSmall?.copyWith(color: color)),
                ],
              ],
            ),
            if (sub != null)
              Text(sub,
                  style: theme.textTheme.labelSmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}
