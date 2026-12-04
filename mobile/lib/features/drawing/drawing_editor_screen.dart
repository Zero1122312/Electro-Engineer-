import "dart:math";

import "package:material_ui/material_ui.dart";
import "package:flutter/services.dart" show Clipboard, ClipboardData;
import "package:flutter_riverpod/flutter_riverpod.dart";

import "../../core/calc/calc_result.dart";
import "../../core/calc/drawing.dart";
import "../../core/calc/photometry.dart";
import "../../core/drawing/plan_repository.dart";
import "../../core/l10n/app_strings.dart";
import "../../core/lighting/luminaire_models.dart";
import "../../core/lighting/luminaire_repository.dart";
import "../../core/lighting/luminaire_seed.dart";
import "../../core/projects/projects_provider.dart";
import "../calculators/widgets/result_view.dart";
import "../lighting/photometry_import_screen.dart";
import "../lighting/widgets/heatmap.dart" show isoluxLevels;
import "drawing_pdf.dart";

/// 2D floor-plan editor (Phase 9): pan/zoom canvas with rooms,
/// device palette (tap to place, drag to move, 0.25 m snap), circuit
/// assignment, auto-layout, validation badges, routed-length overlay,
/// lux heatmap toggle and PDF/DXF/SVG export.
class DrawingEditorScreen extends ConsumerStatefulWidget {
  final StoredPlan stored;
  const DrawingEditorScreen({super.key, required this.stored});

  @override
  ConsumerState<DrawingEditorScreen> createState() =>
      _DrawingEditorScreenState();
}

class _DrawingEditorScreenState extends ConsumerState<DrawingEditorScreen> {
  late FloorPlan _plan;
  final _transform = TransformationController();
  String _paletteKind = "luminaire";
  String? _selectedDeviceId;
  String? _selectedPanelId;
  bool _heatmap = false;
  bool _isolux = false;
  String _luminaireId = "led_panel_600x600_36w";
  CalcResult? _validation;
  CalcResult? _route;
  int _counter = 100;

  @override
  void initState() {
    super.initState();
    _plan = widget.stored.plan;
  }

  Future<void> _persist() async {
    await ref.read(plansProvider.notifier).update(widget.stored.id, _plan);
  }

  void _setPlan(FloorPlan plan) {
    setState(() {
      _plan = plan;
      _validation = null;
      _route = null;
    });
    _persist();
  }

  /// Rebuild the plan through its JSON map so plan-level payloads the
  /// editor does not model directly (the DXF "background", Phase 13)
  /// survive every edit and the save/load round-trip.
  FloorPlan _rebuild({
    List<PlanRoom>? rooms,
    List<PlanPanel>? panels,
    List<PlanCircuit>? circuits,
    List<PlanDevice>? devices,
    Map<String, dynamic>? background,
  }) {
    final j = _plan.toJson();
    if (rooms != null) j["rooms"] = rooms.map((r) => r.toJson()).toList();
    if (panels != null) j["panels"] = panels.map((p) => p.toJson()).toList();
    if (circuits != null) {
      j["circuits"] = circuits.map((c) => c.toJson()).toList();
    }
    if (devices != null) {
      j["devices"] = devices.map((d) => d.toJson()).toList();
    }
    if (background != null) j["background"] = background;
    return FloorPlan.fromJson(j);
  }

  Map<String, dynamic>? get _background {
    final bg = _plan.toJson()["background"];
    return bg is Map ? Map<String, dynamic>.from(bg) : null;
  }

  Luminaire? get _placementLuminaire =>
      findLuminaire(ref.read(allLuminairesProvider), _luminaireId);

  /// Embed the full luminaire JSON for repository (custom/imported)
  /// luminaires so engine validation keeps their photometry for lux
  /// recomputation; seed luminaires travel by id only.
  PlanDevice _withLuminaireData(PlanDevice device, Luminaire? lum) {
    if (lum == null || (!lum.custom && lum.photometry == null)) return device;
    final j = device.toJson();
    j["luminaire"] = lum.toJson();
    return PlanDevice.fromJson(j);
  }

  PlanRoom? _roomAt(double x, double y) {
    for (final room in _plan.rooms) {
      if (pointInPolygon(x, y, room.points)) return room;
    }
    return null;
  }

  String _nextId(String prefix) {
    _counter++;
    return "$prefix$_counter";
  }

  void _placeDevice(Offset scene) {
    final x = snapToGrid(scene.dx, 0.25);
    final y = snapToGrid(scene.dy, 0.25);
    final room = _roomAt(x, y);
    if (room == null) return;
    final prefix = switch (_paletteKind) {
      "luminaire" => "L",
      "detector" => "D",
      "sounder" => "SN",
      "socket" => "S",
      "switch" => "SW",
      _ => "CAM",
    };
    final lum = _paletteKind == "luminaire" ? _placementLuminaire : null;
    final device = _withLuminaireData(
      PlanDevice(
        id: _nextId(prefix),
        kind: _paletteKind,
        roomId: room.id,
        circuitId: _plan.circuits.isEmpty ? null : _plan.circuits.first.id,
        x: x,
        y: y,
        luminaireId: _paletteKind == "luminaire" ? _luminaireId : null,
        detectorType: _paletteKind == "detector" ? "smoke" : null,
      ),
      lum,
    );
    _setPlan(_rebuild(devices: [..._plan.devices, device]));
    setState(() => _selectedDeviceId = device.id);
  }

  void _moveDevice(String id, Offset scene) {
    final x = snapToGrid(scene.dx, 0.25);
    final y = snapToGrid(scene.dy, 0.25);
    final room = _roomAt(x, y);
    _setPlan(_rebuild(devices: [
      for (final d in _plan.devices)
        if (d.id == id) d.copyWith(x: x, y: y, roomId: room?.id ?? d.roomId) else d
    ]));
  }

  PlanDevice? get _selectedDevice {
    for (final d in _plan.devices) {
      if (d.id == _selectedDeviceId) return d;
    }
    return null;
  }

  Future<void> _addRoomDialog(AppStrings s) async {
    final nameC = TextEditingController(text: "Room ${_plan.rooms.length + 1}");
    final lenC = TextEditingController(text: "5");
    final widC = TextEditingController(text: "4");
    final ceilC = TextEditingController(text: "3.0");
    var useType = "office";
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t("drawing_add_room")),
        content: StatefulBuilder(
          builder: (ctx, setLocal) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                  controller: nameC,
                  decoration:
                      InputDecoration(labelText: s.t("drawing_room_name"))),
              TextField(
                  controller: lenC,
                  keyboardType: TextInputType.number,
                  decoration:
                      InputDecoration(labelText: s.t("drawing_length"))),
              TextField(
                  controller: widC,
                  keyboardType: TextInputType.number,
                  decoration:
                      InputDecoration(labelText: s.t("drawing_width"))),
              TextField(
                  controller: ceilC,
                  keyboardType: TextInputType.number,
                  decoration:
                      InputDecoration(labelText: s.t("drawing_ceiling"))),
              DropdownButtonFormField<String>(
                initialValue: useType,
                decoration:
                    InputDecoration(labelText: s.t("drawing_use_type")),
                items: [
                  for (final st in _spaceTypeIds)
                    DropdownMenuItem(value: st, child: Text(st)),
                ],
                onChanged: (v) => setLocal(() => useType = v ?? "office"),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(s.t("close"))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(s.t("drawing_add_room"))),
        ],
      ),
    );
    if (ok != true) return;
    final length = double.tryParse(lenC.text) ?? 5;
    final width = double.tryParse(widC.text) ?? 4;
    final ceiling = double.tryParse(ceilC.text) ?? 3.0;
    var offsetX = 0.0;
    for (final r in _plan.rooms) {
      offsetX = max(offsetX, r.x + r.lengthM + 0.5);
    }
    final room = PlanRoom(
      id: _nextId("R"),
      name: nameC.text.trim().isEmpty ? "Room" : nameC.text.trim(),
      x: offsetX,
      y: 0,
      lengthM: length,
      widthM: width,
      ceilingHeightM: ceiling,
      useType: useType,
      targetLux: _spaceTarget(useType),
      u0Target: _spaceU0(useType),
    );
    _setPlan(_rebuild(rooms: [..._plan.rooms, room]));
  }

  Future<void> _addPanelDialog(AppStrings s) async {
    final nameC =
        TextEditingController(text: "DB-${_plan.panels.length + 1}");
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t("drawing_add_panel")),
        content: TextField(
            controller: nameC,
            decoration:
                InputDecoration(labelText: s.t("drawing_panel_name"))),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(s.t("close"))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(s.t("drawing_add_panel"))),
        ],
      ),
    );
    if (ok != true) return;
    final room = _plan.rooms.first;
    final panel = PlanPanel(
      id: _nextId("P"),
      name: nameC.text.trim().isEmpty ? "DB" : nameC.text.trim(),
      x: room.x + 0.5,
      y: room.y + 0.5,
    );
    _setPlan(_rebuild(panels: [..._plan.panels, panel]));
  }

  Future<void> _addCircuitDialog(AppStrings s) async {
    if (_plan.panels.isEmpty) return;
    final nameC = TextEditingController(
        text: "Circuit ${_plan.circuits.length + 1}");
    final breakerC = TextEditingController(text: "16");
    var panelId = _plan.panels.first.id;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t("drawing_add_circuit")),
        content: StatefulBuilder(
          builder: (ctx, setLocal) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                  controller: nameC,
                  decoration: InputDecoration(
                      labelText: s.t("drawing_circuit_name"))),
              TextField(
                  controller: breakerC,
                  keyboardType: TextInputType.number,
                  decoration:
                      InputDecoration(labelText: s.t("drawing_breaker"))),
              DropdownButtonFormField<String>(
                initialValue: panelId,
                decoration: InputDecoration(labelText: s.t("drawing_panels")),
                items: [
                  for (final p in _plan.panels)
                    DropdownMenuItem(value: p.id, child: Text(p.name)),
                ],
                onChanged: (v) => setLocal(() => panelId = v ?? panelId),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(s.t("close"))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(s.t("drawing_add_circuit"))),
        ],
      ),
    );
    if (ok != true) return;
    final circuit = PlanCircuit(
      id: _nextId("C"),
      panelId: panelId,
      name: nameC.text.trim().isEmpty ? "Circuit" : nameC.text.trim(),
      breakerInA: double.tryParse(breakerC.text) ?? 16,
    );
    _setPlan(_rebuild(circuits: [..._plan.circuits, circuit]));
  }

  Future<void> _autoLayoutDialog(AppStrings s) async {
    var roomId = _plan.rooms.first.id;
    var luminaireId = _luminaireId;
    var detectorType = "smoke";
    final luminaires = ref.read(allLuminairesProvider);
    final isArabic = s.t("app_title").contains("المهندس");
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t("drawing_auto_layout")),
        content: StatefulBuilder(
          builder: (ctx, setLocal) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: roomId,
                decoration: InputDecoration(labelText: s.t("drawing_room")),
                items: [
                  for (final r in _plan.rooms)
                    DropdownMenuItem(value: r.id, child: Text(r.name)),
                ],
                onChanged: (v) => setLocal(() => roomId = v ?? roomId),
              ),
              DropdownButtonFormField<String>(
                initialValue: luminaireId,
                isExpanded: true,
                decoration:
                    InputDecoration(labelText: s.t("drawing_luminaire")),
                items: [
                  for (final l in luminaires)
                    DropdownMenuItem(
                        value: l.id,
                        child: Text(
                            "${isArabic ? l.nameAr : l.nameEn}${l.photometry != null ? " · ${s.t("photometry_manufacturer_file")}" : ""}")),
                ],
                onChanged: (v) =>
                    setLocal(() => luminaireId = v ?? luminaireId),
              ),
              DropdownButtonFormField<String>(
                initialValue: detectorType,
                decoration: InputDecoration(
                    labelText: s.t("drawing_detector_type")),
                items: [
                  DropdownMenuItem(
                      value: "smoke", child: Text(s.t("drawing_smoke"))),
                  DropdownMenuItem(
                      value: "heat", child: Text(s.t("drawing_heat"))),
                ],
                onChanged: (v) =>
                    setLocal(() => detectorType = v ?? detectorType),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(s.t("close"))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(s.t("drawing_apply_layout"))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final room = _plan.rooms.firstWhere((r) => r.id == roomId);
    try {
      final chosenLum = findLuminaire(luminaires, luminaireId);
      final suggestion = suggestLayout(
          room: room,
          luminaire: chosenLum,
          luminaireId: luminaireId,
          detectorType: detectorType);
      final suggested = (suggestion.details["devices"] as List)
          .map((e) => PlanDevice.fromJson(Map<String, dynamic>.from(e as Map)))
          .map((d) => _withLuminaireData(
                PlanDevice(
                  id: _nextId(d.kind == "luminaire" ? "L" : "D"),
                  kind: d.kind,
                  roomId: d.roomId,
                  circuitId:
                      _plan.circuits.isEmpty ? null : _plan.circuits.first.id,
                  x: d.x,
                  y: d.y,
                  luminaireId: d.luminaireId,
                  detectorType: d.detectorType,
                ),
                d.kind == "luminaire" ? chosenLum : null,
              ))
          .toList();
      _setPlan(_rebuild(devices: [..._plan.devices, ...suggested]));
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(s.t("drawing_layout_done"))));
    } on CalcValidationException catch (e) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  void _runValidate() {
    try {
      setState(() => _validation = validatePlanCalc(_plan));
    } on CalcValidationException catch (e) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  void _runRoute() {
    try {
      setState(() => _route = routeCables(_plan));
    } on CalcValidationException catch (e) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _saveToProject(AppStrings s) async {
    final projects = ref.read(projectsProvider);
    if (projects.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(s.t("boq_no_projects"))));
      return;
    }
    var projectId = projects.first.id;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t("drawing_save_project")),
        content: StatefulBuilder(
          builder: (ctx, setLocal) => DropdownButtonFormField<String>(
            initialValue: projectId,
            decoration: InputDecoration(labelText: s.t("boq_pick_project")),
            items: [
              for (final p in projects)
                DropdownMenuItem(value: p.id, child: Text(p.name)),
            ],
            onChanged: (v) => setLocal(() => projectId = v ?? projectId),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(s.t("close"))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(s.t("drawing_save_project"))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final route = _route ?? routeCables(_plan);
    final validation = _validation ?? validatePlanCalc(_plan);
    final notifier = ref.read(projectsProvider.notifier);
    await notifier.addCalculation(
        projectId, "${_plan.name} — ${s.t("drawing_route")}", route);
    await notifier.addCalculation(
        projectId, "${_plan.name} — ${s.t("drawing_validate")}", validation);
    if (!mounted) return;
    setState(() {
      _route = route;
      _validation = validation;
    });
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(s.t("drawing_saved"))));
  }

  Future<void> _copyExport(AppStrings s, String kind) async {
    final text = kind == "dxf" ? planToDxf(_plan) : planToSvg(_plan);
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(s.t("drawing_copied"))));
  }

  /// DXF import (Phase 13): paste ASCII DXF, choose the scale mode,
  /// then apply the returned background under the rooms and offer the
  /// detected rooms.
  Future<void> _dxfImportDialog(AppStrings s) async {
    final textC = TextEditingController();
    final filenameC = TextEditingController(text: "plan.dxf");
    final factorC = TextEditingController(text: "1");
    final p1xC = TextEditingController(text: "0");
    final p1yC = TextEditingController(text: "0");
    final p2xC = TextEditingController(text: "100");
    final p2yC = TextEditingController(text: "0");
    final distC = TextEditingController(text: "5");
    var scaleMode = "header";
    String? dialogError;
    CalcResult? imported;

    Widget numField(TextEditingController c, String label) => TextField(
          controller: c,
          keyboardType: const TextInputType.numberWithOptions(
              decimal: true, signed: true),
          decoration: InputDecoration(labelText: label),
          textDirection: TextDirection.ltr,
        );

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(s.t("dxf_import")),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: filenameC,
                    decoration:
                        InputDecoration(labelText: s.t("dxf_filename")),
                    textDirection: TextDirection.ltr,
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    key: const Key("dxf_text"),
                    controller: textC,
                    minLines: 5,
                    maxLines: 9,
                    decoration: InputDecoration(
                      hintText: s.t("dxf_paste_hint"),
                      border: const OutlineInputBorder(),
                    ),
                    textDirection: TextDirection.ltr,
                    style:
                        const TextStyle(fontFamily: "monospace", fontSize: 11),
                  ),
                  const SizedBox(height: 8),
                  Text(s.t("dxf_scale_mode"),
                      style: Theme.of(ctx).textTheme.titleSmall),
                  RadioGroup<String>(
                    groupValue: scaleMode,
                    onChanged: (v) =>
                        setLocal(() => scaleMode = v ?? "header"),
                    child: Column(
                      children: [
                        RadioListTile<String>(
                          value: "header",
                          dense: true,
                          title: Text(s.t("dxf_scale_header")),
                        ),
                        RadioListTile<String>(
                          value: "factor",
                          dense: true,
                          title: Text(s.t("dxf_scale_factor")),
                        ),
                        RadioListTile<String>(
                          value: "calibration",
                          dense: true,
                          title: Text(s.t("dxf_scale_calibration")),
                        ),
                      ],
                    ),
                  ),
                  if (scaleMode == "factor")
                    numField(factorC, s.t("dxf_scale_factor")),
                  if (scaleMode == "calibration") ...[
                    Row(children: [
                      Expanded(child: numField(p1xC, "P1 x")),
                      const SizedBox(width: 8),
                      Expanded(child: numField(p1yC, "P1 y")),
                    ]),
                    Row(children: [
                      Expanded(child: numField(p2xC, "P2 x")),
                      const SizedBox(width: 8),
                      Expanded(child: numField(p2yC, "P2 y")),
                    ]),
                    numField(distC, s.t("dxf_distance")),
                  ],
                  if (dialogError != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        dialogError!,
                        style: TextStyle(
                            color: Theme.of(ctx).colorScheme.error),
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(s.t("close"))),
            FilledButton(
              key: const Key("dxf_import_btn"),
            onPressed: () {
              double? parse(TextEditingController c) =>
                  double.tryParse(c.text.trim());
              try {
                Map<String, dynamic>? calibration;
                double? scaleFactor;
                if (scaleMode == "factor") {
                  scaleFactor = parse(factorC);
                } else if (scaleMode == "calibration") {
                  final x1 = parse(p1xC) ?? 0;
                  final y1 = parse(p1yC) ?? 0;
                  final x2 = parse(p2xC) ?? 0;
                  final y2 = parse(p2yC) ?? 0;
                  final dist = parse(distC) ?? 0;
                  calibration = {
                    "p1": [x1, y1],
                    "p2": [x2, y2],
                    "x1": x1,
                    "y1": y1,
                    "x2": x2,
                    "y2": y2,
                    "distance_m": dist,
                    "distance": dist,
                    "real_distance_m": dist,
                  };
                }
                imported = calculateDxfImport(
                  dxfText: textC.text,
                  filename: filenameC.text.trim(),
                  scaleFactor: scaleFactor,
                  calibration: calibration,
                );
                Navigator.pop(ctx);
              } on CalcValidationException catch (e) {
                setLocal(() => dialogError =
                    "${s.t(e.messageKey)} (${e.field}) — ${e.message}");
              }
            },
              child: Text(s.t("dxf_import_btn")),
            ),
          ],
        ),
      ),
    );

    final result = imported;
    if (result == null || !mounted) return;
    final bgRaw = result.details["background"];
    final background =
        bgRaw is Map ? Map<String, dynamic>.from(bgRaw) : null;
    if (background != null) {
      _setPlan(_rebuild(background: background));
    }
    final detectedRooms = <PlanRoom>[
      for (final e in (result.details["rooms"] as List? ?? const []))
        PlanRoom.fromJson(Map<String, dynamic>.from(e as Map))
    ];
    if (!mounted) return;
    await _dxfSummaryDialog(s, result, background, detectedRooms);
  }

  Future<void> _dxfSummaryDialog(
    AppStrings s,
    CalcResult result,
    Map<String, dynamic>? background,
    List<PlanRoom> detectedRooms,
  ) async {
    final segments = _backgroundSegments(background);
    var minX = double.infinity, minY = double.infinity;
    var maxX = double.negativeInfinity, maxY = double.negativeInfinity;
    for (final (x1, y1, x2, y2) in segments) {
      minX = min(minX, min(x1, x2));
      minY = min(minY, min(y1, y2));
      maxX = max(maxX, max(x1, x2));
      maxY = max(maxY, max(y1, y2));
    }
    final hasBounds = minX.isFinite;
    final scale = background?["scale"];
    final source = background?["source"];

    Widget row(String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(child: Text(label)),
              Text(value,
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(fontWeight: FontWeight.bold)),
            ],
          ),
        );

    final addRooms = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t("dxf_summary")),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              row(s.t("dxf_segments"), "${segments.length}"),
              row(s.t("dxf_rooms_found"), "${detectedRooms.length}"),
              if (hasBounds)
                row(
                  s.t("dxf_bounds"),
                  "${(maxX - minX).toStringAsFixed(1)} × ${(maxY - minY).toStringAsFixed(1)} m",
                ),
              if (scale != null) row(s.t("dxf_scale"), "$scale"),
              if (source != null) row(s.t("dxf_source"), "$source"),
              for (final e in result.values.entries)
                row(e.key, e.value.toStringAsFixed(3)),
              for (final w in result.warningKeys)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.warning_amber,
                          size: 16, color: Colors.orange),
                      const SizedBox(width: 6),
                      Expanded(child: Text(s.t(w))),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              Text(s.t("dxf_applied")),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(s.t("close"))),
          if (detectedRooms.isNotEmpty)
            FilledButton(
              key: const Key("dxf_add_rooms"),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(s.t("dxf_add_rooms")),
            ),
        ],
      ),
    );
    if (addRooms != true || !mounted) return;
    final usedIds = {for (final r in _plan.rooms) r.id};
    final toAdd = <PlanRoom>[];
    for (final room in detectedRooms) {
      var id = room.id;
      if (id.isEmpty || usedIds.contains(id)) {
        id = _nextId("R");
      }
      usedIds.add(id);
      toAdd.add(PlanRoom.fromJson({...room.toJson(), "id": id}));
    }
    _setPlan(_rebuild(rooms: [..._plan.rooms, ...toAdd]));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(s.t("dxf_rooms_added"))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final theme = Theme.of(context);
    final selected = _selectedDevice;
    final issues = _validation == null
        ? const <Map<String, dynamic>>[]
        : (_validation!.details["issues"] as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(_plan.name),
        actions: [
          IconButton(
            icon: const Icon(Icons.picture_as_pdf),
            tooltip: s.t("drawing_export_pdf"),
            onPressed: () => sharePlanPdf(_plan, s,
                validation: _validation, route: _route, heatmap: _heatmap),
          ),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == "dxf" || v == "svg") _copyExport(s, v);
              if (v == "a3") {
                sharePlanPdf(_plan, s,
                    validation: _validation,
                    route: _route,
                    a3: true,
                    heatmap: _heatmap);
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: "dxf", child: Text(s.t("drawing_export_dxf"))),
              PopupMenuItem(value: "svg", child: Text(s.t("drawing_export_svg"))),
              PopupMenuItem(value: "a3", child: Text("${s.t("drawing_export_pdf")} A3")),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          // Palette + plan actions
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(children: [
              for (final kind in deviceKinds)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    avatar: Icon(Icons.circle,
                        size: 14, color: kindMaterialColor(kind)),
                    label: Text(s.t("drawing_kind_$kind")),
                    selected: _paletteKind == kind,
                    onSelected: (_) => setState(() => _paletteKind = kind),
                  ),
                ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                icon: const Icon(Icons.meeting_room, size: 16),
                label: Text(s.t("drawing_add_room")),
                onPressed: () => _addRoomDialog(s),
              ),
              const SizedBox(width: 6),
              OutlinedButton.icon(
                icon: const Icon(Icons.electrical_services, size: 16),
                label: Text(s.t("drawing_add_panel")),
                onPressed: () => _addPanelDialog(s),
              ),
              const SizedBox(width: 6),
              OutlinedButton.icon(
                icon: const Icon(Icons.cable, size: 16),
                label: Text(s.t("drawing_add_circuit")),
                onPressed: _plan.panels.isEmpty
                    ? null
                    : () => _addCircuitDialog(s),
              ),
              const SizedBox(width: 6),
              FilledButton.icon(
                icon: const Icon(Icons.auto_fix_high, size: 16),
                label: Text(s.t("drawing_auto_layout")),
                onPressed: () => _autoLayoutDialog(s),
              ),
              const SizedBox(width: 6),
              OutlinedButton.icon(
                key: const Key("drawing_dxf_import"),
                icon: const Icon(Icons.file_upload_outlined, size: 16),
                label: Text(s.t("dxf_import")),
                onPressed: () => _dxfImportDialog(s),
              ),
            ]),
          ),
          // Placement luminaire (repository: seed + custom/imported).
          if (_paletteKind == "luminaire")
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Builder(builder: (context) {
                      final luminaires = ref.watch(allLuminairesProvider);
                      final isArabic = s.t("app_title").contains("المهندس");
                      final value = luminaires.any((l) => l.id == _luminaireId)
                          ? _luminaireId
                          : (luminaires.isEmpty ? null : luminaires.first.id);
                      return DropdownButtonFormField<String>(
                        key: const Key("drawing_luminaire_pick"),
                        initialValue: value,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: s.t("drawing_luminaire_pick"),
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: [
                          for (final l in luminaires)
                            DropdownMenuItem(
                              value: l.id,
                              child: Text(
                                "${isArabic ? l.nameAr : l.nameEn}${l.photometry != null ? " · ${s.t("photometry_manufacturer_file")}" : ""}",
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (v) =>
                            setState(() => _luminaireId = v ?? _luminaireId),
                      );
                    }),
                  ),
                  IconButton(
                    icon: const Icon(Icons.file_upload_outlined),
                    tooltip: s.t("photometry_import"),
                    onPressed: () async {
                      final imported =
                          await Navigator.of(context).push<Luminaire>(
                        MaterialPageRoute(
                            builder: (_) => const PhotometryImportScreen()),
                      );
                      if (imported != null && mounted) {
                        setState(() => _luminaireId = imported.id);
                      }
                    },
                  ),
                ],
              ),
            ),
          // Canvas
          Expanded(
            flex: 3,
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                border: Border.all(color: theme.dividerColor),
                borderRadius: BorderRadius.circular(8),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: InteractiveViewer(
                  transformationController: _transform,
                  minScale: 0.4,
                  maxScale: 6,
                  child: GestureDetector(
                    onTapUp: (details) {
                      final scene = _toPlan(
                          _transform.toScene(details.localPosition),
                          _planBounds(_plan, _background));
                      // Select nearest device within 0.4 m, else place.
                      PlanDevice? nearest;
                      var best = 0.4;
                      for (final d in _plan.devices) {
                        final dist =
                            (Offset(d.x, d.y) - scene).distance;
                        if (dist < best) {
                          best = dist;
                          nearest = d;
                        }
                      }
                      if (nearest != null) {
                        setState(() => _selectedDeviceId = nearest!.id);
                      } else {
                        _placeDevice(scene);
                      }
                    },
                    onPanUpdate: (details) {
                      final id = _selectedDeviceId;
                      if (id == null) return;
                      final scene = _toPlan(
                          _transform.toScene(details.localPosition),
                          _planBounds(_plan, _background));
                      _moveDevice(id, scene);
                    },
                    child: CustomPaint(
                      size: const Size(1600, 1200),
                      painter: _PlanPainter(
                        plan: _plan,
                        background: _background,
                        bounds: _planBounds(_plan, _background),
                        selectedDeviceId: _selectedDeviceId,
                        selectedPanelId: _selectedPanelId,
                        heatmap: _heatmap,
                        isolux: _isolux,
                        route: _route,
                        textColor: theme.colorScheme.onSurface,
                        gridColor: theme.dividerColor,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
            child: Row(children: [
              Expanded(
                child: Text(s.t("drawing_tap_hint"),
                    style: theme.textTheme.bodySmall),
              ),
              Text(s.t("drawing_heatmap")),
              Switch(
                value: _heatmap,
                onChanged: (v) => setState(() => _heatmap = v),
              ),
              Text(s.t("drawing_isolux")),
              Switch(
                key: const Key("drawing_isolux_switch"),
                value: _isolux,
                onChanged: _heatmap
                    ? (v) => setState(() => _isolux = v)
                    : null,
              ),
            ]),
          ),
          // Selected device panel
          if (selected != null)
            Card(
              margin: const EdgeInsets.all(8),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Row(children: [
                  Icon(Icons.circle,
                      color: kindMaterialColor(selected.kind), size: 18),
                  const SizedBox(width: 8),
                  Text("${selected.id} · ${s.t("drawing_kind_${selected.kind}")}",
                      style: theme.textTheme.titleSmall),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<String?>(
                      initialValue: selected.circuitId,
                      decoration:
                          InputDecoration(labelText: s.t("drawing_circuit")),
                      items: [
                        DropdownMenuItem<String?>(
                            value: null,
                            child: Text(s.t("drawing_no_circuit"))),
                        for (final c in _plan.circuits)
                          DropdownMenuItem<String?>(
                              value: c.id, child: Text(c.name)),
                      ],
                      onChanged: (v) {
                        _setPlan(_rebuild(devices: [
                          for (final d in _plan.devices)
                            if (d.id == selected.id)
                              PlanDevice.fromJson(
                                  {...d.toJson(), "circuit_id": v})
                            else
                              d
                        ]));
                      },
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline),
                    tooltip: s.t("drawing_delete"),
                    onPressed: () {
                      _setPlan(_rebuild(devices: [
                        for (final d in _plan.devices)
                          if (d.id != selected.id) d
                      ]));
                      setState(() => _selectedDeviceId = null);
                    },
                  ),
                ]),
              ),
            ),
          // Actions + results
          Expanded(
            flex: 2,
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              children: [
                Wrap(spacing: 8, runSpacing: 6, children: [
                  FilledButton.icon(
                    icon: const Icon(Icons.fact_check, size: 16),
                    label: Text(s.t("drawing_validate")),
                    onPressed: _runValidate,
                  ),
                  FilledButton.icon(
                    icon: const Icon(Icons.route, size: 16),
                    label: Text(s.t("drawing_route")),
                    onPressed: _runRoute,
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.save, size: 16),
                    label: Text(s.t("drawing_save_project")),
                    onPressed: () => _saveToProject(s),
                  ),
                  if (_validation != null)
                    Chip(
                      avatar: Icon(
                        _validation!.ok ? Icons.check_circle : Icons.error,
                        size: 16,
                        color: _validation!.ok ? Colors.green : Colors.red,
                      ),
                      label: Text(
                          "${s.t("drawing_errors")}: ${_validation!.values["error_count"]!.round()} · ${s.t("drawing_warnings")}: ${_validation!.values["warning_count"]!.round()}"),
                    ),
                  if (_route != null)
                    Chip(
                      avatar: const Icon(Icons.cable, size: 16),
                      label: Text(
                          "${s.t("drawing_routed_total")}: ${_route!.values["total_length_m"]!.toStringAsFixed(2)} m"),
                    ),
                ]),
                if (_validation != null) ...[
                  const SizedBox(height: 8),
                  Text(s.t("drawing_issues"),
                      style: theme.textTheme.titleSmall),
                  if (issues.isEmpty)
                    ListTile(
                      leading:
                          const Icon(Icons.check_circle, color: Colors.green),
                      title: Text(s.t("drawing_no_issues")),
                    )
                  else
                    for (final i in issues)
                      ListTile(
                        dense: true,
                        leading: Icon(
                          i["severity"] == "error"
                              ? Icons.error
                              : Icons.warning_amber,
                          color: i["severity"] == "error"
                              ? Colors.red
                              : Colors.orange,
                          size: 18,
                        ),
                        title: Text("${i["message"]}",
                            style: theme.textTheme.bodySmall),
                      ),
                  ResultView(
                      result: _validation!,
                      title: "${_plan.name} — ${s.t("drawing_validate")}"),
                ],
                if (_route != null) ...[
                  const SizedBox(height: 8),
                  ResultView(
                      result: _route!,
                      title: "${_plan.name} — ${s.t("drawing_route")}"),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

const List<String> _spaceTypeIds = [
  "office",
  "classroom",
  "lecture_hall",
  "corridor",
  "stairs",
  "warehouse",
  "retail",
  "workshop",
  "parking_indoor",
  "hospital_ward",
  "custom",
];

double? _spaceTarget(String useType) {
  for (final st in spaceTypes) {
    if (st.id == useType) return st.targetLux;
  }
  return null;
}

double _spaceU0(String useType) {
  for (final st in spaceTypes) {
    if (st.id == useType) return st.u0Target;
  }
  return 0.6;
}

/// Scene-space constants shared by the painter and gesture handling
/// (canvas pixels; plan metres map through [_toPlan]).
const double _sceneScale = 60;
const double _sceneOrigin = 40;

/// Background segments parsed from a plan background map:
/// [[x1, y1, x2, y2, layer], ...] in plan metres.
List<(double, double, double, double)> _backgroundSegments(
    Map<String, dynamic>? background) {
  final raw = background?["segments"];
  if (raw is! List) return const [];
  return [
    for (final e in raw)
      if (e is List && e.length >= 4)
        (
          (e[0] as num).toDouble(),
          (e[1] as num).toDouble(),
          (e[2] as num).toDouble(),
          (e[3] as num).toDouble(),
        )
  ];
}

/// Plan bounds (minX, minY, maxX, maxY) covering rooms and the DXF
/// background, so imported drawings outside the room area stay visible.
(double, double, double, double) _planBounds(
    FloorPlan plan, Map<String, dynamic>? background) {
  var minX = 0.0, minY = 0.0, maxX = 0.0, maxY = 0.0;
  var seen = false;
  void include(double x, double y) {
    if (!seen) {
      minX = x;
      minY = y;
      maxX = x;
      maxY = y;
      seen = true;
      return;
    }
    minX = min(minX, x);
    minY = min(minY, y);
    maxX = max(maxX, x);
    maxY = max(maxY, y);
  }

  for (final room in plan.rooms) {
    for (final pt in room.points) {
      include(pt.$1, pt.$2);
    }
  }
  for (final (x1, y1, x2, y2) in _backgroundSegments(background)) {
    include(x1, y1);
    include(x2, y2);
  }
  if (!seen) return (0, 0, 1, 1);
  return (minX, minY, maxX, maxY);
}

Offset _toPlan(Offset scene, (double, double, double, double) bounds) =>
    Offset(
      bounds.$1 + (scene.dx - _sceneOrigin) / _sceneScale,
      bounds.$4 - (scene.dy - _sceneOrigin) / _sceneScale,
    );

class _PlanPainter extends CustomPainter {
  final FloorPlan plan;
  final Map<String, dynamic>? background;
  final (double, double, double, double) bounds;
  final String? selectedDeviceId;
  final String? selectedPanelId;
  final bool heatmap;
  final bool isolux;
  final CalcResult? route;
  final Color textColor;
  final Color gridColor;

  const _PlanPainter({
    required this.plan,
    required this.background,
    required this.bounds,
    required this.selectedDeviceId,
    required this.selectedPanelId,
    required this.heatmap,
    required this.isolux,
    required this.route,
    required this.textColor,
    required this.gridColor,
  });

  static const double _scale = _sceneScale; // px per metre in scene space
  static const double _origin = _sceneOrigin;

  Offset _toScene(double x, double y, double maxY) => Offset(
      _origin + (x - bounds.$1) * _scale, _origin + (maxY - y) * _scale);

  @override
  void paint(Canvas canvas, Size size) {
    final minX = bounds.$1;
    final minY = bounds.$2;
    final maxX = bounds.$3;
    final maxY = bounds.$4;
    // Grid (0.5 m).
    final gridPaint = Paint()
      ..color = gridColor.withValues(alpha: 0.35)
      ..strokeWidth = 0.6;
    for (var gx = minX; gx <= maxX + 1; gx += 0.5) {
      final a = _toScene(gx, minY, maxY);
      final b = _toScene(gx, maxY + 1, maxY);
      canvas.drawLine(a, b, gridPaint);
    }
    for (var gy = minY; gy <= maxY + 1; gy += 0.5) {
      final a = _toScene(minX, gy, maxY);
      final b = _toScene(maxX + 1, gy, maxY);
      canvas.drawLine(a, b, gridPaint);
    }
    // DXF background (grey, under rooms).
    final bgPaint = Paint()
      ..color = const Color(0xFF9E9E9E).withValues(alpha: 0.75)
      ..strokeWidth = 1.1;
    for (final (x1, y1, x2, y2) in _backgroundSegments(background)) {
      canvas.drawLine(_toScene(x1, y1, maxY), _toScene(x2, y2, maxY), bgPaint);
    }
    // Heatmap.
    if (heatmap) {
      for (final room in plan.rooms) {
        final outcome = roomLuxGrid(room, plan.devices);
        if (outcome == null || outcome.grid.isEmpty) continue;
        final flat = outcome.grid.expand((r) => r).toList();
        final lo = flat.reduce(min);
        final hi = flat.reduce(max);
        final cellW = room.lengthM / outcome.gridX.length * _scale;
        final cellH = room.widthM / outcome.gridY.length * _scale;
        for (var j = 0; j < outcome.grid.length; j++) {
          for (var i = 0; i < outcome.grid[j].length; i++) {
            final t = hi > lo ? (outcome.grid[j][i] - lo) / (hi - lo) : 0.5;
            final c = _toScene(
                room.x + outcome.gridX[i], room.y + outcome.gridY[j], maxY);
            canvas.drawRect(
              Rect.fromCenter(center: c, width: cellW, height: cellH),
              Paint()..color = _heat(t).withValues(alpha: 0.55),
            );
          }
        }
        // Isolux contours over the room heatmap (Phase 13).
        if (isolux) {
          final contours = isoluxSegments(
              outcome.grid, outcome.gridX, outcome.gridY, isoluxLevels(lo, hi));
          final under = Paint()
            ..color = Colors.black.withValues(alpha: 0.35)
            ..strokeWidth = 2.4
            ..strokeCap = StrokeCap.round;
          final line = Paint()
            ..color = Colors.white
            ..strokeWidth = 1.4
            ..strokeCap = StrokeCap.round;
          for (final contour in contours) {
            (double, double, double, double)? longest;
            var longestLen = -1.0;
            for (final seg in contour.segments) {
              final a = _toScene(room.x + seg.$1, room.y + seg.$2, maxY);
              final b = _toScene(room.x + seg.$3, room.y + seg.$4, maxY);
              canvas.drawLine(a, b, under);
              canvas.drawLine(a, b, line);
              final len = (b - a).distance;
              if (len > longestLen) {
                longestLen = len;
                longest = seg;
              }
            }
            if (longest != null) {
              _drawText(
                canvas,
                contour.level.toStringAsFixed(0),
                _toScene(
                  room.x + (longest.$1 + longest.$3) / 2,
                  room.y + (longest.$2 + longest.$4) / 2,
                  maxY,
                ),
                size: 10,
                color: Colors.white,
                bold: true,
              );
            }
          }
        }
      }
    }
    // Rooms.
    final roomFill = Paint()..color = const Color(0xFFF4F6F8);
    final roomStroke = Paint()
      ..color = textColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (final room in plan.rooms) {
      final path = Path();
      final pts = room.points;
      final first = _toScene(pts.first.$1, pts.first.$2, maxY);
      path.moveTo(first.dx, first.dy);
      for (final pt in pts.skip(1)) {
        final o = _toScene(pt.$1, pt.$2, maxY);
        path.lineTo(o.dx, o.dy);
      }
      path.close();
      if (!heatmap) canvas.drawPath(path, roomFill);
      canvas.drawPath(path, roomStroke);
      _drawText(
        canvas,
        room.name,
        _toScene(room.x + room.lengthM / 2, room.y + room.widthM / 2, maxY),
        bold: true,
        size: 15,
      );
      _drawText(
        canvas,
        "${room.lengthM.toStringAsFixed(1)} x ${room.widthM.toStringAsFixed(1)} m",
        _toScene(room.x + room.lengthM / 2,
            room.y + room.widthM / 2 - 0.45, maxY),
        size: 11,
      );
    }
    // Routed segments.
    if (route != null) {
      final circuits = (route!.details["circuits"] as List? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      final palette = [
        Colors.blue, Colors.red, Colors.green, Colors.purple,
        Colors.orange, Colors.teal,
      ];
      for (var ci = 0; ci < circuits.length; ci++) {
        final paint = Paint()
          ..color = palette[ci % palette.length].withValues(alpha: 0.8)
          ..strokeWidth = 2.2;
        for (final seg in (circuits[ci]["segments"] as List? ?? [])) {
          final m = Map<String, dynamic>.from(seg as Map);
          final a = _toScene((m["from_x"] as num).toDouble(),
              (m["from_y"] as num).toDouble(), maxY);
          final b = _toScene(
              (m["to_x"] as num).toDouble(), (m["to_y"] as num).toDouble(), maxY);
          // Manhattan elbow.
          final elbow = Offset(b.dx, a.dy);
          canvas.drawLine(a, elbow, paint);
          canvas.drawLine(elbow, b, paint);
        }
      }
    }
    // Panels.
    for (final panel in plan.panels) {
      final c = _toScene(panel.x, panel.y, maxY);
      canvas.drawRect(
        Rect.fromCenter(center: c, width: 22, height: 22),
        Paint()..color = textColor,
      );
      _drawText(canvas, panel.name, c + const Offset(16, -6),
          bold: true, size: 13, alignLeft: true);
    }
    // Devices.
    final circuits = {for (final c in plan.circuits) c.id: c};
    for (final d in plan.devices) {
      final c = _toScene(d.x, d.y, maxY);
      final color = kindMaterialColor(d.kind);
      canvas.drawCircle(c, 11, Paint()..color = color.withValues(alpha: 0.25));
      canvas.drawCircle(
          c,
          11,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = d.id == selectedDeviceId ? 3.2 : 1.8);
      _drawText(canvas, kindSymbol[d.kind]!, c + const Offset(0, -6),
          size: 9, color: color, bold: true);
      final circuitName =
          d.circuitId != null ? circuits[d.circuitId]?.name : null;
      _drawText(
          canvas,
          circuitName == null ? d.id : "${d.id} · $circuitName",
          c + const Offset(14, -5),
          size: 10,
          alignLeft: true);
    }
  }

  Color _heat(double t) {
    final tt = t.clamp(0.0, 1.0);
    if (tt < 0.33) {
      return Color.lerp(Colors.blue, Colors.green, tt / 0.33)!;
    }
    if (tt < 0.66) {
      return Color.lerp(Colors.green, Colors.yellow, (tt - 0.33) / 0.33)!;
    }
    return Color.lerp(Colors.yellow, Colors.red, (tt - 0.66) / 0.34)!;
  }

  void _drawText(Canvas canvas, String text, Offset center,
      {bool bold = false,
      double size = 12,
      Color? color,
      bool alignLeft = false}) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color ?? textColor,
          fontSize: size,
          fontWeight: bold ? FontWeight.bold : FontWeight.normal,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final offset = alignLeft
        ? center
        : Offset(center.dx - painter.width / 2, center.dy - painter.height / 2);
    painter.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(_PlanPainter old) =>
      old.plan != plan ||
      old.background != background ||
      old.bounds != bounds ||
      old.selectedDeviceId != selectedDeviceId ||
      old.heatmap != heatmap ||
      old.isolux != isolux ||
      old.route != route;
}
