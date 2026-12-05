import "dart:async";
import "dart:convert";
import "dart:math";

import "package:material_ui/material_ui.dart";
import "package:flutter/gestures.dart"
    show
        PointerDownEvent,
        PointerEvent,
        PointerMoveEvent,
        kMiddleMouseButton,
        kSecondaryButton;
import "package:flutter/services.dart"
    show
        Clipboard,
        ClipboardData,
        HardwareKeyboard,
        KeyDownEvent,
        KeyEvent,
        KeyRepeatEvent,
        LogicalKeyboardKey;
import "package:file_picker/file_picker.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";

import "../../core/calc/calc_result.dart";
import "../../core/calc/drawing.dart";
import "../../core/calc/lighting_advisor.dart";
import "../../core/calc/models3d.dart";
import "../../core/drawing/plan_repository.dart";
import "../../core/l10n/app_strings.dart";
import "../../core/lighting/luminaire_models.dart";
import "../../core/lighting/luminaire_repository.dart";
import "../../core/lighting/luminaire_seed.dart";
import "../../core/projects/projects_provider.dart";
import "../../core/ui/responsive.dart";
import "../calculators/widgets/result_view.dart";
import "../lighting/photometry_import_screen.dart";
import "../lighting/widgets/room3d_view.dart";
import "cad/advisor_panel.dart";
import "cad/cad_canvas.dart";
import "cad/model_catalog.dart";
import "cad/cad_inspector.dart";
import "cad/cad_panels.dart";
import "cad/cad_ribbon.dart";
import "cad/cad_tools.dart";
import "cad/luminaire_catalog.dart";
import "drawing_pdf.dart";

/// Drawing Studio Pro (Phase 14): CAD-style workspace with ribbon
/// tools, layers + object tree, properties inspector, engine snap,
/// undo/redo, live lighting calculations and a 3D view — keeping
/// every Phase 9/13 capability (rooms/panels/circuits, auto-layout,
/// validate/route, heatmap/isolux, PDF/DXF/SVG export, save to
/// project, DXF background tracing).
class DrawingEditorScreen extends ConsumerStatefulWidget {
  final StoredPlan stored;
  const DrawingEditorScreen({super.key, required this.stored});

  @override
  ConsumerState<DrawingEditorScreen> createState() =>
      _DrawingEditorScreenState();
}

class _DrawingEditorScreenState extends ConsumerState<DrawingEditorScreen> {
  late CadState _st;
  final _transform = TransformationController();
  final _undo = UndoStack();
  final _editorFocusNode = FocusNode(debugLabel: "cad_editor");
  int? _mousePanPointer;
  Offset? _mousePanLast;
  CadTool _tool = CadTool.placeLuminaire;
  Set<String> _selection = {};
  String _activeLayer = "lighting";
  bool _snapEnabled = true;
  double _gridM = 0.25;
  bool _heatmap = false;
  bool _isolux = false;
  bool _printFrame = false;
  String _dimKind = "aligned";
  String _luminaireId = "led_panel_600x600_36w";
  String? _placementModelId;
  double _placementRotation = 0;
  List<(double, double)> _trayPoints = [];
  String? _ghostTintKey;
  Color? _ghostTintCache;
  String? _collisionKey;
  List<CollisionFinding> _collisionCache = const [];
  Offset? _coords;
  CadSnap? _snap;
  List<(double, double)> _wallPoints = [];
  (double, double)? _wallCursor;

  /// Phase 16 room-trace corners + scale-calibration mode.
  List<(double, double)> _tracePoints = [];
  bool _calibrating = false;
  List<(double, double)> _calibPoints = [];
  (double, double)? _dimStart;
  (double, double)? _dimCursor;
  (double, double, double, double)? _dragBox;
  (double, double, double, double)? _roomRect;
  CalcResult? _validation;
  CalcResult? _route;
  CadLiveCalc? _live;
  Timer? _liveTimer;
  int _counter = 100;
  bool _showLeftOverlay = false;
  bool _showInspectorOverlay = false;
  String? _hintOverride;
  Size? _canvasSize;

  // Drag session state.
  String? _dragMode; // move | rotate | scale | box | room | pan
  Offset? _dragStartPlan;
  CadState? _dragBase;
  String? _preDragSnapshot;
  double _dragStartAngle = 0;
  double _dragStartDist = 1;

  @override
  void initState() {
    super.initState();
    _st = CadState.fromPlan(widget.stored.plan);
    WidgetsBinding.instance.addPostFrameCallback((_) => _recomputeLive());
  }

  @override
  void dispose() {
    _liveTimer?.cancel();
    _transform.dispose();
    _editorFocusNode.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------
  // Plan mutation plumbing
  // ---------------------------------------------------------------------

  Future<void> _persist() async {
    await ref
        .read(plansProvider.notifier)
        .update(widget.stored.id, FloorPlan.fromJson(_st.mergedJson()));
  }

  void _mutate(void Function() fn) {
    _undo.push(_st.snapshot());
    setState(() {
      fn();
      // Re-derive the state through its merged JSON so every
      // mutation yields a fresh CadState identity (the canvas
      // painter keys repaints off it) with the DXF background and
      // Phase 14 extensions preserved.
      _st = CadState.fromJson(_st.mergedJson());
      _validation = null;
      _route = null;
      _hintOverride = null;
    });
    _persist();
    _scheduleLive();
  }

  String _nextId(String prefix) {
    final used = <String>{
      for (final r in _st.plan.rooms) r.id,
      for (final p in _st.plan.panels) p.id,
      for (final c in _st.plan.circuits) c.id,
      for (final d in _st.plan.devices) d.id,
      for (final w in _st.walls) w.id,
      for (final o in _st.plan.placedObjects) o.id,
      for (final d in _st.dimensions) d.id,
      for (final l in _st.labels) l.id,
    };
    String id;
    do {
      _counter++;
      id = "$prefix$_counter";
    } while (used.contains(id));
    return id;
  }

  PlanRoom? _roomAt(double x, double y) {
    for (final room in _st.plan.rooms) {
      if (pointInPolygon(x, y, room.points)) return room;
    }
    return null;
  }

  PlanRoom? get _activeRoom {
    if (_selection.length == 1) {
      final (kind, id) = parseSel(_selection.first);
      if (kind == "room") {
        return _st.plan.rooms.where((r) => r.id == id).firstOrNull;
      }
      if (kind == "device") {
        final d = _st.plan.devices.where((e) => e.id == id).firstOrNull;
        if (d != null) {
          return _st.plan.rooms.where((r) => r.id == d.roomId).firstOrNull;
        }
      }
    }
    if (_coords != null) {
      final r = _roomAt(_coords!.dx, _coords!.dy);
      if (r != null) return r;
    }
    return _st.plan.rooms.firstOrNull;
  }

  CadSnap _snapAt(Offset p) =>
      cadSnap(_st, p.dx, p.dy, gridM: _gridM, enabled: _snapEnabled);

  void _updateCoords(Offset p) {
    final snap = _snapAt(p);
    setState(() {
      _coords = Offset(snap.x, snap.y);
      _snap = snap;
    });
  }

  void _scheduleLive() {
    _liveTimer?.cancel();
    _liveTimer = Timer(const Duration(milliseconds: 300), _recomputeLive);
  }

  void _recomputeLive() {
    if (!mounted) return;
    final room = _activeRoom;
    setState(() {
      _live = room == null
          ? null
          : computeCadLiveCalc(_st, room, ref.read(allLuminairesProvider));
    });
  }

  // ---------------------------------------------------------------------
  // Undo / redo
  // ---------------------------------------------------------------------

  void _doUndo() {
    final prev = _undo.undo(_st.snapshot());
    if (prev == null) return;
    setState(() {
      _st = CadState.fromJson(jsonDecode(prev) as Map<String, dynamic>);
      _selection =
          _selection.where((k) => objectCenter(_st, k) != null).toSet();
      _validation = null;
      _route = null;
    });
    _persist();
    _scheduleLive();
  }

  void _doRedo() {
    final next = _undo.redo(_st.snapshot());
    if (next == null) return;
    setState(() {
      _st = CadState.fromJson(jsonDecode(next) as Map<String, dynamic>);
      _selection =
          _selection.where((k) => objectCenter(_st, k) != null).toSet();
      _validation = null;
      _route = null;
    });
    _persist();
    _scheduleLive();
  }

  // ---------------------------------------------------------------------
  // Desktop: keyboard shortcuts, mouse pan, zoom helpers
  // ---------------------------------------------------------------------

  bool get _textFieldFocused {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return false;
    if (ctx.widget is EditableText) return true;
    var found = false;
    ctx.visitAncestorElements((e) {
      if (e.widget is EditableText) found = true;
      return !found;
    });
    return found;
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    // Never steal keys from text entry (inspector fields, dialogs).
    if (_textFieldFocused) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final hw = HardwareKeyboard.instance;
    final ctrl = hw.isControlPressed || hw.isMetaPressed;
    final shift = hw.isShiftPressed;
    final isRepeat = event is KeyRepeatEvent;
    if (ctrl) {
      if (hw.isAltPressed || isRepeat) return KeyEventResult.ignored;
      if (key == LogicalKeyboardKey.keyZ) {
        if (shift) {
          _doRedo();
        } else {
          _doUndo();
        }
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyY) {
        _doRedo();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyS) {
        _saveToProject(ref.read(stringsProvider));
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyD) {
        _duplicateSelection();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (hw.isAltPressed) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.delete ||
        key == LogicalKeyboardKey.backspace) {
      if (isRepeat || _selection.isEmpty) return KeyEventResult.ignored;
      _deleteSelection();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      _cancelToolOrSelection();
      return KeyEventResult.handled;
    }
    final step = shift ? 1.0 : _gridM;
    if (key == LogicalKeyboardKey.arrowLeft) {
      if (_selection.isEmpty) return KeyEventResult.ignored;
      _nudgeSelection(-step, 0);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      if (_selection.isEmpty) return KeyEventResult.ignored;
      _nudgeSelection(step, 0);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      if (_selection.isEmpty) return KeyEventResult.ignored;
      _nudgeSelection(0, step);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      if (_selection.isEmpty) return KeyEventResult.ignored;
      _nudgeSelection(0, -step);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.equal ||
        key == LogicalKeyboardKey.numpadAdd) {
      _zoomBy(1.25);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.minus ||
        key == LogicalKeyboardKey.numpadSubtract) {
      _zoomBy(0.8);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyF) {
      if (isRepeat) return KeyEventResult.ignored;
      _zoomFit();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyR &&
        _tool == CadTool.placeModel) {
      if (isRepeat) return KeyEventResult.ignored;
      setState(() =>
          _placementRotation = (_placementRotation + 90) % 360.0);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _deleteSelection() {
    if (_selection.isEmpty) return;
    _mutate(() {
      for (final key in _selection.toList()) {
        _deleteObject(_st, key);
      }
      _selection = {};
    });
  }

  void _duplicateSelection() {
    if (_selection.isEmpty) return;
    _mutate(() {
      final copies = <String>{};
      for (final key in _selection) {
        final copy = _duplicateObject(_st, key);
        if (copy != null) copies.add(copy);
      }
      _selection = copies;
    });
  }

  void _nudgeSelection(double dx, double dy) {
    if (_selection.isEmpty) return;
    _mutate(() {
      for (final key in _selection) {
        _moveObject(_st, key, dx, dy);
      }
      // Keep device room assignment in sync, like drag-end does.
      _st.plan = _st.plan.copyWith(devices: [
        for (final d in _st.plan.devices)
          () {
            final room = _roomAt(d.x, d.y);
            return room == null || room.id == d.roomId
                ? d
                : d.copyWith(roomId: room.id);
          }()
      ]);
    });
  }

  void _cancelToolOrSelection() {
    _setTool(CadTool.select);
    setState(() {
      _selection = {};
      _dragBox = null;
      _roomRect = null;
      _hintOverride = null;
    });
  }

  void _zoomFit() {
    final size = _canvasSize;
    if (size != null) cadZoomFit(_transform, cadSceneFor(_st), size);
  }

  /// Zoom by [factor] around the viewport center, using the same
  /// public clamp helpers as the canvas (its transform math is
  /// untouched).
  void _zoomBy(double factor) {
    final size = _canvasSize;
    if (size == null || size.isEmpty) return;
    final scene = cadSceneFor(_st);
    final current = cadScaleOf(_transform.value);
    if (current <= 0) return;
    final target =
        (current * factor).clamp(cadMinScaleFor(scene, size), cadMaxZoom);
    final kd = target / current;
    final center = Offset(size.width / 2, size.height / 2);
    final m = Matrix4.identity()
      ..translateByDouble(center.dx, center.dy, 0, 1)
      ..scaleByDouble(kd, kd, 1, 1)
      ..translateByDouble(-center.dx, -center.dy, 0, 1);
    _transform.value = cadClampMatrix(m * _transform.value, scene, size);
  }

  void _onMousePanDown(PointerDownEvent e) {
    if ((e.buttons & (kSecondaryButton | kMiddleMouseButton)) == 0) return;
    _mousePanPointer = e.pointer;
    _mousePanLast = e.localPosition;
  }

  void _onMousePanMove(PointerMoveEvent e) {
    if (_mousePanPointer != e.pointer) return;
    if ((e.buttons & (kSecondaryButton | kMiddleMouseButton)) == 0) {
      _mousePanPointer = null;
      _mousePanLast = null;
      return;
    }
    final last = _mousePanLast;
    if (last == null) return;
    final delta = e.localPosition - last;
    _mousePanLast = e.localPosition;
    if (delta == Offset.zero) return;
    _transform.value = cadClampMatrix(
      Matrix4.translationValues(delta.dx, delta.dy, 0) * _transform.value,
      cadSceneFor(_st),
      _canvasSize ?? Size.zero,
    );
  }

  void _onMousePanEnd(PointerEvent e) {
    if (_mousePanPointer == e.pointer) {
      _mousePanPointer = null;
      _mousePanLast = null;
    }
  }

  Future<void> _showShortcutsDialog(AppStrings s) async {
    const rows = <(String, String)>[
      ("Ctrl+Z", "cad_sc_undo"),
      ("Ctrl+Y / Ctrl+Shift+Z", "cad_sc_redo"),
      ("Ctrl+S", "cad_sc_save"),
      ("Delete / Backspace", "cad_sc_delete"),
      ("Ctrl+D", "cad_sc_duplicate"),
      ("← ↑ ↓ →", "cad_sc_nudge"),
      ("Shift + ← ↑ ↓ →", "cad_sc_nudge_fast"),
      ("Esc", "cad_sc_escape"),
      ("+ / −", "cad_sc_zoom"),
      ("F", "cad_sc_fit"),
      ("Right / Middle drag", "cad_sc_pan"),
      ("Mouse wheel / Ctrl+wheel", "cad_sc_wheel"),
    ];
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t("cad_shortcuts_title")),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (keys, descKey) in rows)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 170,
                          child: Text(keys,
                              textDirection: TextDirection.ltr,
                              style: Theme.of(ctx)
                                  .textTheme
                                  .bodyMedium
                                  ?.copyWith(fontWeight: FontWeight.w600)),
                        ),
                        const SizedBox(width: 12),
                        Expanded(child: Text(s.t(descKey))),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: Text(s.t("close"))),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Object transforms (operate on a CadState)
  // ---------------------------------------------------------------------

  void _moveObject(CadState st, String key, double dx, double dy) {
    final (kind, id) = parseSel(key);
    switch (kind) {
      case "device":
        st.plan = st.plan.copyWith(devices: [
          for (final d in st.plan.devices)
            if (d.id == id) d.copyWith(x: d.x + dx, y: d.y + dy) else d
        ]);
      case "panel":
        st.plan = st.plan.copyWith(panels: [
          for (final p in st.plan.panels)
            if (p.id == id) p.copyWith(x: p.x + dx, y: p.y + dy) else p
        ]);
      case "room":
        st.plan = st.plan.copyWith(
          rooms: [
            for (final r in st.plan.rooms)
              if (r.id == id) _shiftRoom(r, dx, dy) else r
          ],
          devices: [
            for (final d in st.plan.devices)
              if (d.roomId == id) d.copyWith(x: d.x + dx, y: d.y + dy) else d
          ],
        );
        st.walls = [
          for (final w in st.walls)
            if (w.roomId == id)
              w.copyWith(
                  x1: w.x1 + dx, y1: w.y1 + dy, x2: w.x2 + dx, y2: w.y2 + dy)
            else
              w
        ];
      case "wall":
        st.walls = [
          for (final w in st.walls)
            if (w.id == id)
              w.copyWith(
                  x1: w.x1 + dx, y1: w.y1 + dy, x2: w.x2 + dx, y2: w.y2 + dy)
            else
              w
        ];
      case "dim":
        st.dimensions = [
          for (final d in st.dimensions)
            if (d.id == id)
              d.copyWith(
                  x1: d.x1 + dx, y1: d.y1 + dy, x2: d.x2 + dx, y2: d.y2 + dy)
            else
              d
        ];
      case "label":
        st.labels = [
          for (final l in st.labels)
            if (l.id == id) l.copyWith(x: l.x + dx, y: l.y + dy) else l
        ];
      case "object":
        st.plan = st.plan.copyWith(placedObjects: [
          for (final o in st.plan.placedObjects)
            if (o.id == id) _movePlacedObject(o, dx, dy) else o
        ]);
    }
  }

  PlacedObject _movePlacedObject(PlacedObject o, double dx, double dy) {
    if (o.raw == null) {
      return o.copyWith(
        x: o.x + dx,
        y: o.y + dy,
        points: o.points == null
            ? null
            : [for (final p in o.points!) (p.$1 + dx, p.$2 + dy)],
      );
    }
    final raw = Map<String, dynamic>.from(o.raw!);
    if (raw["x"] is num) raw["x"] = (raw["x"] as num).toDouble() + dx;
    if (raw["y"] is num) raw["y"] = (raw["y"] as num).toDouble() + dy;
    final pts = raw["points"];
    if (pts is List) {
      raw["points"] = [
        for (final p in pts)
          if (p is List && p.length >= 2 && p[0] is num && p[1] is num)
            [(p[0] as num).toDouble() + dx, (p[1] as num).toDouble() + dy]
          else
            p
      ];
    }
    return PlacedObject(
        id: o.id, modelId: o.modelId, source: o.source, raw: raw);
  }

  PlanRoom _shiftRoom(PlanRoom r, double dx, double dy) {
    final j = r.toJson();
    j["x"] = r.x + dx;
    j["y"] = r.y + dy;
    if (r.polygon != null) {
      j["polygon"] = [
        for (final p in r.polygon!) [p.$1 + dx, p.$2 + dy]
      ];
    }
    return PlanRoom.fromJson(j);
  }

  void _rotateObject(CadState st, String key, double deg) {
    final (kind, id) = parseSel(key);
    final center = objectCenter(st, key);
    if (center == null) return;
    switch (kind) {
      case "device":
        final xf = st.xformOfDevice(id);
        st.deviceXform[id] =
            (rotationDeg: xf.rotationDeg + deg, scale: xf.scale);
      case "panel":
        final xf = st.xformOfPanel(id);
        st.panelXform[id] =
            (rotationDeg: xf.rotationDeg + deg, scale: xf.scale);
      case "label":
        st.labels = [
          for (final l in st.labels)
            if (l.id == id) l.copyWith(rotationDeg: l.rotationDeg + deg) else l
        ];
      case "object":
        st.plan = st.plan.copyWith(placedObjects: [
          for (final o in st.plan.placedObjects)
            if (o.id == id) _rotatePlacedObject(o, deg) else o
        ]);
      case "wall":
        st.walls = [
          for (final w in st.walls)
            if (w.id == id)
              () {
                final a = cadRotatePoint(w.x1, w.y1, center.$1, center.$2, deg);
                final b = cadRotatePoint(w.x2, w.y2, center.$1, center.$2, deg);
                return w.copyWith(x1: a.$1, y1: a.$2, x2: b.$1, y2: b.$2);
              }()
            else
              w
        ];
      case "dim":
        st.dimensions = [
          for (final d in st.dimensions)
            if (d.id == id)
              () {
                final a = cadRotatePoint(d.x1, d.y1, center.$1, center.$2, deg);
                final b = cadRotatePoint(d.x2, d.y2, center.$1, center.$2, deg);
                return d.copyWith(x1: a.$1, y1: a.$2, x2: b.$1, y2: b.$2);
              }()
            else
              d
        ];
      case "room":
        final room = st.plan.rooms.where((r) => r.id == id).firstOrNull;
        if (room == null) return;
        final j = room.toJson();
        j["polygon"] = [
          for (final p in room.points)
            () {
              final q = cadRotatePoint(p.$1, p.$2, center.$1, center.$2, deg);
              return [q.$1, q.$2];
            }()
        ];
        st.plan = st.plan.copyWith(
          rooms: [
            for (final r in st.plan.rooms)
              if (r.id == id) PlanRoom.fromJson(j) else r
          ],
          devices: [
            for (final d in st.plan.devices)
              if (d.roomId == id)
                () {
                  final q = cadRotatePoint(d.x, d.y, center.$1, center.$2, deg);
                  return d.copyWith(x: q.$1, y: q.$2);
                }()
              else
                d
          ],
        );
        for (final d in st.plan.devices.where((d) => d.roomId == id)) {
          final xf = st.xformOfDevice(d.id);
          st.deviceXform[d.id] =
              (rotationDeg: xf.rotationDeg + deg, scale: xf.scale);
        }
    }
  }

  void _scaleObject(CadState st, String key, double factor) {
    final (kind, id) = parseSel(key);
    final center = objectCenter(st, key);
    if (center == null) return;
    (double, double) sc(double x, double y) => (
          center.$1 + (x - center.$1) * factor,
          center.$2 + (y - center.$2) * factor,
        );
    switch (kind) {
      case "device":
        final xf = st.xformOfDevice(id);
        st.deviceXform[id] = (
          rotationDeg: xf.rotationDeg,
          scale: (xf.scale * factor).clamp(0.2, 5.0).toDouble(),
        );
      case "panel":
        final xf = st.xformOfPanel(id);
        st.panelXform[id] = (
          rotationDeg: xf.rotationDeg,
          scale: (xf.scale * factor).clamp(0.2, 5.0).toDouble(),
        );
      case "wall":
        st.walls = [
          for (final w in st.walls)
            if (w.id == id)
              () {
                final a = sc(w.x1, w.y1);
                final b = sc(w.x2, w.y2);
                return w.copyWith(x1: a.$1, y1: a.$2, x2: b.$1, y2: b.$2);
              }()
            else
              w
        ];
      case "dim":
        st.dimensions = [
          for (final d in st.dimensions)
            if (d.id == id)
              () {
                final a = sc(d.x1, d.y1);
                final b = sc(d.x2, d.y2);
                return d.copyWith(x1: a.$1, y1: a.$2, x2: b.$1, y2: b.$2);
              }()
            else
              d
        ];
      case "room":
        final room = st.plan.rooms.where((r) => r.id == id).firstOrNull;
        if (room == null) return;
        final j = room.toJson();
        if (room.polygon != null) {
          j["polygon"] = [
            for (final p in room.points)
              () {
                final q = sc(p.$1, p.$2);
                return [q.$1, q.$2];
              }()
          ];
        } else {
          j["length_m"] = room.lengthM * factor;
          j["width_m"] = room.widthM * factor;
          j["x"] = center.$1 - room.lengthM * factor / 2;
          j["y"] = center.$2 - room.widthM * factor / 2;
        }
        st.plan = st.plan.copyWith(
          rooms: [
            for (final r in st.plan.rooms)
              if (r.id == id) PlanRoom.fromJson(j) else r
          ],
          devices: [
            for (final d in st.plan.devices)
              if (d.roomId == id)
                () {
                  final q = sc(d.x, d.y);
                  return d.copyWith(x: q.$1, y: q.$2);
                }()
              else
                d
          ],
        );
      case "label":
        break; // labels carry no scale field
      case "object":
        st.plan = st.plan.copyWith(placedObjects: [
          for (final o in st.plan.placedObjects)
            if (o.id == id) _scalePlacedObject(o, factor) else o
        ]);
    }
  }

  PlacedObject _mirrorPlacedObject(PlacedObject o, double axisX) {
    // Mirror across the vertical axis: θ → (180 − θ) mod 360.
    if (o.raw == null) {
      return o.copyWith(
        x: 2 * axisX - o.x,
        rotationDeg: (180.0 - o.rotationDeg) % 360.0,
        points: o.points == null
            ? null
            : [for (final p in o.points!) (2 * axisX - p.$1, p.$2)],
      );
    }
    final raw = Map<String, dynamic>.from(o.raw!);
    if (raw["x"] is num) raw["x"] = 2 * axisX - (raw["x"] as num).toDouble();
    final current = raw["rotation_deg"] is num
        ? (raw["rotation_deg"] as num).toDouble()
        : 0.0;
    raw["rotation_deg"] = (180.0 - current) % 360.0;
    final pts = raw["points"];
    if (pts is List) {
      raw["points"] = [
        for (final p in pts)
          if (p is List && p.length >= 2 && p[0] is num && p[1] is num)
            [2 * axisX - (p[0] as num).toDouble(), (p[1] as num).toDouble()]
          else
            p
      ];
    }
    return PlacedObject(
        id: o.id, modelId: o.modelId, source: o.source, raw: raw);
  }

  PlacedObject _rotatePlacedObject(PlacedObject o, double deg) {
    if (o.raw == null) {
      if (o.points != null) {
        // Run geometry ignores rotationDeg: rotate the points
        // around the footprint bbox centre instead.
        final c = placedObjectCenter(o);
        final theta = deg * pi / 180;
        final co = cos(theta), si = sin(theta);
        return o.copyWith(points: [
          for (final p in o.points!)
            (
              c.$1 + (p.$1 - c.$1) * co - (p.$2 - c.$2) * si,
              c.$2 + (p.$1 - c.$1) * si + (p.$2 - c.$2) * co,
            )
        ]);
      }
      return o.copyWith(rotationDeg: (o.rotationDeg + deg) % 360.0);
    }
    final raw = Map<String, dynamic>.from(o.raw!);
    final current = raw["rotation_deg"] is num
        ? (raw["rotation_deg"] as num).toDouble()
        : 0.0;
    raw["rotation_deg"] = (current + deg) % 360.0;
    return PlacedObject(
        id: o.id, modelId: o.modelId, source: o.source, raw: raw);
  }

  /// Scale a placed object by editing its width/depth overrides,
  /// clamped to the catalog ranges (real dimensions, not a visual
  /// multiplier). Height scales too when the model has height_m.
  PlacedObject _scalePlacedObject(PlacedObject o, double factor) {
    if (o.raw != null) return o;
    final def = model3dDefById(o.modelId);
    if (def == null) return o;
    final resolved = resolveModelParams(o.modelId, o.params);
    final next = {...o.params};
    for (final key in ["width_m", "depth_m", "height_m"]) {
      final p = def.paramByKey(key);
      if (p == null) continue;
      var v = resolved[key]! * factor;
      v = v.clamp(p.min ?? 0.0, p.max ?? double.infinity).toDouble();
      if ((v - p.defaultValue).abs() <= 1e-9) {
        next.remove(key);
      } else {
        next[key] = v;
      }
    }
    return o.copyWith(params: next);
  }

  void _mirrorObject(CadState st, String key, double axisX) {
    final (kind, id) = parseSel(key);
    switch (kind) {
      case "device":
        st.plan = st.plan.copyWith(devices: [
          for (final d in st.plan.devices)
            if (d.id == id) d.copyWith(x: 2 * axisX - d.x) else d
        ]);
        final xf = st.xformOfDevice(id);
        st.deviceXform[id] = (rotationDeg: -xf.rotationDeg, scale: xf.scale);
      case "panel":
        st.plan = st.plan.copyWith(panels: [
          for (final p in st.plan.panels)
            if (p.id == id) p.copyWith(x: 2 * axisX - p.x) else p
        ]);
        final xf = st.xformOfPanel(id);
        st.panelXform[id] = (rotationDeg: -xf.rotationDeg, scale: xf.scale);
      case "label":
        st.labels = [
          for (final l in st.labels)
            if (l.id == id)
              l.copyWith(x: 2 * axisX - l.x, rotationDeg: -l.rotationDeg)
            else
              l
        ];
      case "wall":
        st.walls = [
          for (final w in st.walls)
            if (w.id == id)
              w.copyWith(x1: 2 * axisX - w.x1, x2: 2 * axisX - w.x2)
            else
              w
        ];
      case "dim":
        st.dimensions = [
          for (final d in st.dimensions)
            if (d.id == id)
              d.copyWith(x1: 2 * axisX - d.x1, x2: 2 * axisX - d.x2)
            else
              d
        ];
      case "room":
        final room = st.plan.rooms.where((r) => r.id == id).firstOrNull;
        if (room == null) return;
        final j = room.toJson();
        if (room.polygon != null) {
          j["polygon"] = [
            for (final p in room.points) [2 * axisX - p.$1, p.$2]
          ];
        } else {
          j["x"] = 2 * axisX - (room.x + room.lengthM);
        }
        st.plan = st.plan.copyWith(
          rooms: [
            for (final r in st.plan.rooms)
              if (r.id == id) PlanRoom.fromJson(j) else r
          ],
          devices: [
            for (final d in st.plan.devices)
              if (d.roomId == id) d.copyWith(x: 2 * axisX - d.x) else d
          ],
        );
      case "object":
        st.plan = st.plan.copyWith(placedObjects: [
          for (final o in st.plan.placedObjects)
            if (o.id == id) _mirrorPlacedObject(o, axisX) else o
        ]);
    }
  }

  String? _duplicateObject(CadState st, String key) {
    final (kind, id) = parseSel(key);
    const off = 0.5;
    switch (kind) {
      case "device":
        final d = st.plan.devices.where((e) => e.id == id).firstOrNull;
        if (d == null) return null;
        final prefix = switch (d.kind) {
          "luminaire" => "L",
          "detector" => "D",
          "sounder" => "SN",
          "socket" => "S",
          "switch" => "SW",
          _ => "CAM",
        };
        final newId = _nextId(prefix);
        final copy = PlanDevice.fromJson(
            {...d.toJson(), "id": newId, "x": d.x + off, "y": d.y + off});
        st.plan = st.plan.copyWith(devices: [...st.plan.devices, copy]);
        st.deviceXform[newId] = st.xformOfDevice(id);
        return selDevice(newId);
      case "panel":
        final p = st.plan.panels.where((e) => e.id == id).firstOrNull;
        if (p == null) return null;
        final newId = _nextId("P");
        final copy = PlanPanel.fromJson({
          ...p.toJson(),
          "id": newId,
          "name": "${p.name} copy",
          "x": p.x + off,
          "y": p.y + off,
        });
        st.plan = st.plan.copyWith(panels: [...st.plan.panels, copy]);
        st.panelXform[newId] = st.xformOfPanel(id);
        return selPanel(newId);
      case "room":
        final r = st.plan.rooms.where((e) => e.id == id).firstOrNull;
        if (r == null) return null;
        final newId = _nextId("R");
        final shifted = _shiftRoom(r, off, off);
        final copy = PlanRoom.fromJson(
            {...shifted.toJson(), "id": newId, "name": "${r.name} copy"});
        st.plan = st.plan.copyWith(rooms: [...st.plan.rooms, copy]);
        st.roomWallThickness[newId] = st.wallThicknessOf(r);
        return selRoom(newId);
      case "wall":
        final w = st.walls.where((e) => e.id == id).firstOrNull;
        if (w == null) return null;
        final newId = _nextId("W");
        st.walls = [
          ...st.walls,
          CadWall(
            id: newId,
            x1: w.x1 + off,
            y1: w.y1 + off,
            x2: w.x2 + off,
            y2: w.y2 + off,
            thicknessM: w.thicknessM,
            heightM: w.heightM,
            layer: w.layer,
            roomId: w.roomId,
          )
        ];
        return selWall(newId);
      case "dim":
        final d = st.dimensions.where((e) => e.id == id).firstOrNull;
        if (d == null) return null;
        final newId = _nextId("DM");
        st.dimensions = [
          ...st.dimensions,
          CadDimension(
            id: newId,
            kind: d.kind,
            axis: d.axis,
            x1: d.x1 + off,
            y1: d.y1 + off,
            x2: d.x2 + off,
            y2: d.y2 + off,
            offsetM: d.offsetM,
            layer: d.layer,
          )
        ];
        return selDim(newId);
      case "label":
        final l = st.labels.where((e) => e.id == id).firstOrNull;
        if (l == null) return null;
        final newId = _nextId("T");
        st.labels = [
          ...st.labels,
          CadLabel(
            id: newId,
            x: l.x + off,
            y: l.y + off,
            text: l.text,
            rotationDeg: l.rotationDeg,
            layer: l.layer,
          )
        ];
        return selLabel(newId);
      case "object":
        final o = st.plan.placedObjects.where((e) => e.id == id).firstOrNull;
        if (o == null) return null;
        final newId = _nextId("OBJ");
        final PlacedObject copy;
        if (o.raw != null) {
          final raw = Map<String, dynamic>.from(o.raw!);
          raw["id"] = newId;
          if (raw["x"] is num) raw["x"] = (raw["x"] as num).toDouble() + off;
          if (raw["y"] is num) raw["y"] = (raw["y"] as num).toDouble() + off;
          copy = PlacedObject(
            id: newId,
            modelId: o.modelId,
            source: o.source,
            raw: raw,
          );
        } else {
          copy = PlacedObject(
            id: newId,
            modelId: o.modelId,
            x: o.x + off,
            y: o.y + off,
            rotationDeg: o.rotationDeg,
            mountHeightM: o.mountHeightM,
            params: {...o.params},
            materialOverrides: {...o.materialOverrides},
            label: o.label,
            panelId: o.panelId,
            circuitId: o.circuitId,
            points: o.points == null
                ? null
                : [for (final p in o.points!) (p.$1 + off, p.$2 + off)],
          );
        }
        st.plan =
            st.plan.copyWith(placedObjects: [...st.plan.placedObjects, copy]);
        return selObject(newId);
    }
    return null;
  }

  void _deleteObject(CadState st, String key) {
    final (kind, id) = parseSel(key);
    switch (kind) {
      case "device":
        st.plan = st.plan.copyWith(devices: [
          for (final d in st.plan.devices)
            if (d.id != id) d
        ]);
        st.deviceXform.remove(id);
      case "panel":
        final circuitIds = {
          for (final c in st.plan.circuits)
            if (c.panelId == id) c.id
        };
        st.plan = st.plan.copyWith(
          panels: [
            for (final p in st.plan.panels)
              if (p.id != id) p
          ],
          circuits: [
            for (final c in st.plan.circuits)
              if (c.panelId != id) c
          ],
          devices: [
            for (final d in st.plan.devices)
              if (circuitIds.contains(d.circuitId))
                PlanDevice.fromJson({...d.toJson(), "circuit_id": null})
              else
                d
          ],
        );
        st.panelXform.remove(id);
      case "room":
        st.plan = st.plan.copyWith(
          rooms: [
            for (final r in st.plan.rooms)
              if (r.id != id) r
          ],
          devices: [
            for (final d in st.plan.devices)
              if (d.roomId != id) d
          ],
        );
        st.walls = [
          for (final w in st.walls)
            if (w.roomId != id) w
        ];
        st.roomWallThickness.remove(id);
      case "wall":
        st.walls = [
          for (final w in st.walls)
            if (w.id != id) w
        ];
      case "dim":
        st.dimensions = [
          for (final d in st.dimensions)
            if (d.id != id) d
        ];
      case "label":
        st.labels = [
          for (final l in st.labels)
            if (l.id != id) l
        ];
      case "object":
        st.plan = st.plan.copyWith(placedObjects: [
          for (final o in st.plan.placedObjects)
            if (o.id != id) o
        ]);
    }
  }

  // ---------------------------------------------------------------------
  // Tap handling per tool
  // ---------------------------------------------------------------------

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  void _onTapPlan(Offset p) {
    _editorFocusNode.requestFocus();
    final s = ref.read(stringsProvider);
    final snap = _snapAt(p);
    setState(() {
      _coords = Offset(snap.x, snap.y);
      _snap = snap;
      _hintOverride = null;
    });
    final sp = Offset(snap.x, snap.y);
    if (_calibrating) {
      _tapCalibrate(p);
      _scheduleLive();
      return;
    }
    switch (_tool) {
      case CadTool.select || CadTool.move:
        _tapSelect(p, s);
      case CadTool.wall:
        _tapWall(sp);
      case CadTool.traceRoom:
        _tapTrace(p);
      case CadTool.room:
        break; // room is drag-drawn
      case CadTool.door:
        _tapOpening(sp, "door", s);
      case CadTool.window:
        _tapOpening(sp, "window", s);
      case CadTool.dimension:
        _tapDimension(sp);
      case CadTool.label:
        _labelDialog(s, sp);
      case CadTool.placePanel:
        _placePanel(sp);
      case CadTool.placeModel:
        _placeModel(sp);
      case CadTool.array:
        _arrayFlow(s, sp);
      case CadTool.copy:
        _tapCopy(p);
      case CadTool.rotate:
        _tapRotate(p);
      case CadTool.mirror:
        _tapMirror(p);
      case CadTool.delete:
        _tapDelete(p);
      default:
        final kind = _tool.deviceKind;
        if (kind != null) _placeDevice(sp, kind, s);
    }
    _scheduleLive();
  }

  /// Phase 15B placement + 15B2 snap (plan §5.3): wall models snap
  /// their back face to a nearby wall and auto-rotate; floor models
  /// flush-snap a parallel edge; cable-tray runs collect tap points
  /// until Finish. R rotates the ghost 0/90/180/270.
  void _placeModel(Offset sp) {
    final modelId = _placementModelId;
    final def = modelId == null ? null : model3dDefById(modelId);
    if (def == null) return;
    if (def.mount == "run") {
      final pt = (sp.dx, sp.dy);
      if (_trayPoints.isNotEmpty) {
        final last = _trayPoints.last;
        if ((pt.$1 - last.$1).abs() < 1e-9 &&
            (pt.$2 - last.$2).abs() < 1e-9) {
          return;
        }
      }
      setState(() => _trayPoints = [..._trayPoints, pt]);
      return;
    }
    final snapped = snapModelPlacement(
        _st.plan, def, (sp.dx, sp.dy), _placementRotation);
    final obj = PlacedObject(
      id: _nextId("OBJ"),
      modelId: def.id,
      x: snapped.center.$1,
      y: snapped.center.$2,
      rotationDeg: snapped.rotationDeg,
      mountHeightM: def.defaultMountHeightM,
    );
    _mutate(() {
      _st.plan = _st.plan.copyWith(
          placedObjects: [..._st.plan.placedObjects, obj]);
      _selection = {selObject(obj.id)};
    });
  }

  bool get _placingRun {
    if (_tool != CadTool.placeModel || _placementModelId == null) {
      return false;
    }
    return model3dDefById(_placementModelId!)?.mount == "run";
  }

  (double, double)? get _trayCursor {
    if (!_placingRun) return null;
    final at = _coords;
    if (at == null) return null;
    final pt = (at.dx, at.dy);
    if (_trayPoints.isNotEmpty && _trayPoints.last == pt) return null;
    return pt;
  }

  List<(double, double)> get _trayGhostPoints {
    final pts = [..._trayPoints];
    final cursor = _trayCursor;
    if (cursor != null) pts.add(cursor);
    return pts;
  }

  double get _trayLengthM {
    final pts = _trayGhostPoints;
    var total = 0.0;
    for (var i = 0; i + 1 < pts.length; i++) {
      total += sqrt(
          pow(pts[i + 1].$1 - pts[i].$1, 2) + pow(pts[i + 1].$2 - pts[i].$2, 2));
    }
    return total;
  }

  void _finishTray() {
    final s = ref.read(stringsProvider);
    final def = model3dDefById(_placementModelId ?? "");
    if (def == null) return;
    try {
      validateRunPoints(_trayPoints, "points");
    } on CalcValidationException {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(s.t("cad_tray_invalid"))));
      return;
    }
    final obj = PlacedObject(
      id: _nextId("OBJ"),
      modelId: def.id,
      mountHeightM: def.defaultMountHeightM,
      points: _trayPoints,
    );
    _mutate(() {
      _st.plan = _st.plan.copyWith(
          placedObjects: [..._st.plan.placedObjects, obj]);
      _selection = {selObject(obj.id)};
      _trayPoints = [];
    });
  }

  void _cancelTray() => setState(() => _trayPoints = []);

  // ---------------------------------------------------------------------
  // Phase 16: room tracing + scale calibration
  // ---------------------------------------------------------------------

  (double, double)? get _traceCursor {
    if (_tool != CadTool.traceRoom) return null;
    final at = _coords;
    if (at == null) return null;
    final pt = traceSnapPoint(_st, at.dx, at.dy,
        gridM: _gridM, snapEnabled: _snapEnabled);
    if (_tracePoints.isNotEmpty && _tracePoints.last == pt) return null;
    return pt;
  }

  void _tapTrace(Offset p) {
    final pt = traceSnapPoint(_st, p.dx, p.dy,
        gridM: _gridM, snapEnabled: _snapEnabled);
    if (_tracePoints.isNotEmpty && _tracePoints.last == pt) return;
    setState(() => _tracePoints = [..._tracePoints, pt]);
  }

  void _cancelTrace() => setState(() => _tracePoints = []);

  Future<void> _finishTrace() async {
    final s = ref.read(stringsProvider);
    if (_tracePoints.length < 3) return;
    try {
      // Validate the outline before asking for room data.
      roomGeometryCalc(
          points: _tracePoints,
          ceilingHeightM: 3.0,
          workingPlaneHeightM: 0.75);
    } on CalcValidationException catch (e) {
      _snack("${s.t("cad_trace_invalid")}: ${e.message}");
      return;
    }
    await _traceRoomDialog(s);
  }

  Future<void> _traceRoomDialog(AppStrings s) async {
    final points = _tracePoints;
    final nameC =
        TextEditingController(text: "Room ${_st.plan.rooms.length + 1}");
    final ceilC = TextEditingController(text: "3.0");
    final workC = TextEditingController(text: "0.75");
    var spaceId = "office";
    String? dialogError;
    final isArabic = s.t("app_title").contains("المهندس");

    SpaceType space() =>
        spaceTypes.firstWhere((e) => e.id == spaceId, orElse: () => spaceTypes.first);

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          CalcResult? geo;
          try {
            geo = roomGeometryCalc(
              points: points,
              ceilingHeightM: double.tryParse(ceilC.text) ?? 3.0,
              workingPlaneHeightM: double.tryParse(workC.text) ?? 0.75,
            );
          } on CalcValidationException {
            geo = null;
          }
          final sp = space();
          return AlertDialog(
            key: const Key("cad_trace_dialog"),
            title: Text(s.t("cad_trace_title")),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    key: const Key("cad_trace_name"),
                    controller: nameC,
                    decoration:
                        InputDecoration(labelText: s.t("drawing_room_name")),
                  ),
                  DropdownButtonFormField<String>(
                    key: const Key("cad_trace_space_type"),
                    initialValue: spaceId,
                    isExpanded: true,
                    decoration:
                        InputDecoration(labelText: s.t("cad_trace_space_type")),
                    items: [
                      for (final e in spaceTypes)
                        DropdownMenuItem(
                          value: e.id,
                          child: Text(
                            "${isArabic ? e.nameAr : e.nameEn} · ${e.targetLux.toStringAsFixed(0)} lx · U0 ${e.u0Target.toStringAsFixed(2)} · UGR ${e.ugrLimit.toStringAsFixed(0)} · Ra ${e.raMin.toStringAsFixed(0)}",
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) => setLocal(() => spaceId = v ?? spaceId),
                  ),
                  TextField(
                    key: const Key("cad_trace_ceiling"),
                    controller: ceilC,
                    keyboardType: const TextInputType.numberWithOptions(
                        decimal: true),
                    textDirection: TextDirection.ltr,
                    decoration:
                        InputDecoration(labelText: s.t("drawing_ceiling")),
                    onChanged: (_) => setLocal(() {}),
                  ),
                  TextField(
                    key: const Key("cad_trace_workplane"),
                    controller: workC,
                    keyboardType: const TextInputType.numberWithOptions(
                        decimal: true),
                    textDirection: TextDirection.ltr,
                    decoration: InputDecoration(
                        labelText: s.t("cad_trace_workplane")),
                    onChanged: (_) => setLocal(() {}),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    geo == null
                        ? s.t("cad_trace_invalid")
                        : "${s.t("cad_trace_geometry")}: ${geo.values["area_m2"]!.toStringAsFixed(2)} m² · K ${geo.values["room_index_k"]!.toStringAsFixed(3)} · ${sp.targetLux.toStringAsFixed(0)} lx",
                    key: const Key("cad_trace_geometry_text"),
                    style: Theme.of(ctx).textTheme.bodySmall,
                    textDirection: TextDirection.ltr,
                  ),
                  if (dialogError != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(dialogError!,
                          style: TextStyle(
                              color: Theme.of(ctx).colorScheme.error)),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: Text(s.t("close"))),
              FilledButton(
                key: const Key("cad_trace_create"),
                onPressed: () {
                  final ceiling = double.tryParse(ceilC.text.trim());
                  final workplane = double.tryParse(workC.text.trim());
                  if (ceiling == null || workplane == null) {
                    setLocal(() => dialogError = s.t("cad_trace_invalid"));
                    return;
                  }
                  try {
                    roomGeometryCalc(
                        points: points,
                        ceilingHeightM: ceiling,
                        workingPlaneHeightM: workplane);
                  } on CalcValidationException catch (e) {
                    setLocal(() =>
                        dialogError = "${s.t("cad_trace_invalid")}: ${e.message}");
                    return;
                  }
                  Navigator.pop(ctx, true);
                },
                child: Text(s.t("cad_trace_create")),
              ),
            ],
          );
        },
      ),
    );
    if (ok != true || !mounted) return;
    final sp = space();
    var minX = points.first.$1, minY = points.first.$2;
    var maxX = minX, maxY = minY;
    for (final p in points) {
      minX = min(minX, p.$1);
      minY = min(minY, p.$2);
      maxX = max(maxX, p.$1);
      maxY = max(maxY, p.$2);
    }
    final room = PlanRoom(
      id: _nextId("R"),
      name: nameC.text.trim().isEmpty
          ? "Room ${_st.plan.rooms.length + 1}"
          : nameC.text.trim(),
      x: minX,
      y: minY,
      lengthM: maxX - minX,
      widthM: maxY - minY,
      ceilingHeightM: double.tryParse(ceilC.text.trim()) ?? 3.0,
      workingPlaneHeightM: double.tryParse(workC.text.trim()) ?? 0.75,
      useType: sp.id,
      targetLux: sp.targetLux,
      u0Target: sp.u0Target,
      polygon: points,
    );
    _mutate(() {
      _st.plan = _st.plan.copyWith(rooms: [..._st.plan.rooms, room]);
      _selection = {selRoom(room.id)};
      _tracePoints = [];
    });
    _snack(s.t("cad_room_created"));
  }

  void _toggleCalibrate() {
    final s = ref.read(stringsProvider);
    setState(() {
      _calibrating = !_calibrating;
      _calibPoints = [];
      _hintOverride =
          _calibrating ? s.t("cad_hint_calibrate_first") : null;
    });
  }

  void _cancelCalibrate() => setState(() {
        _calibrating = false;
        _calibPoints = [];
        _hintOverride = null;
      });

  void _tapCalibrate(Offset p) {
    final s = ref.read(stringsProvider);
    final pt = traceSnapPoint(_st, p.dx, p.dy,
        gridM: _gridM, snapEnabled: _snapEnabled);
    if (_calibPoints.isNotEmpty && _calibPoints.last == pt) return;
    final next = [..._calibPoints, pt];
    setState(() {
      _calibPoints = next;
      _hintOverride = s.t("cad_hint_calibrate_second");
    });
    if (next.length == 2) _calibrateDialog(s, next);
  }

  Future<void> _calibrateDialog(
      AppStrings s, List<(double, double)> pts) async {
    final current = sqrt(
        pow(pts[1].$1 - pts[0].$1, 2) + pow(pts[1].$2 - pts[0].$2, 2));
    final distC = TextEditingController(text: current.toStringAsFixed(2));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key("cad_calibrate_dialog"),
        title: Text(s.t("cad_calibrate_title")),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              "${s.t("cad_calibrate_current")}: ${current.toStringAsFixed(3)} m",
              textDirection: TextDirection.ltr,
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key("cad_calibrate_distance"),
              controller: distC,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              textDirection: TextDirection.ltr,
              decoration:
                  InputDecoration(labelText: s.t("cad_calibrate_distance")),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(s.t("close"))),
          FilledButton(
            key: const Key("cad_calibrate_apply"),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(s.t("cad_calibrate_apply")),
          ),
        ],
      ),
    );
    _cancelCalibrate();
    if (ok != true || !mounted) return;
    final real = double.tryParse(distC.text.trim());
    if (real == null || real <= 0 || current <= 0) {
      _snack(s.t("cad_calibrate_invalid"));
      return;
    }
    final factor = real / current;
    _mutate(() => rescaleCadState(_st, factor));
    _snack(s
        .t("cad_calibrate_done")
        .replaceAll("{factor}", factor.toStringAsFixed(3)));
  }

  /// Advisor Apply: replace the room's luminaire devices with the
  /// suggestion layout and select the suggestion model.
  void _applyAdvisorSuggestion(PlanRoom room, Luminaire luminaire,
      List<(double, double)> positions) {
    final s = ref.read(stringsProvider);
    _mutate(() {
      _luminaireId = luminaire.id;
      final kept = _st.plan.devices
          .where((d) => !(d.roomId == room.id && d.kind == "luminaire"))
          .toList();
      final created = [
        for (final (px, py) in positions)
          _makeDevice("luminaire", room, room.x + px, room.y + py)
      ];
      _st.plan = _st.plan.copyWith(devices: [...kept, ...created]);
      _selection = {selRoom(room.id)};
    });
    _snack(s.t("advisor_applied"));
  }

  PlacedObject? get _modelGhost {
    if (_tool != CadTool.placeModel || _placementModelId == null) {
      return null;
    }
    final def = model3dDefById(_placementModelId!);
    if (def == null) return null;
    if (def.mount == "run") {
      final pts = _trayGhostPoints;
      if (pts.length < 2) return null;
      try {
        validateRunPoints(pts, "points");
      } on CalcValidationException {
        return null;
      }
      return PlacedObject(
        id: "__ghost",
        modelId: def.id,
        mountHeightM: def.defaultMountHeightM,
        points: pts,
      );
    }
    final at = _coords;
    if (at == null) return null;
    final snapped = snapModelPlacement(
        _st.plan, def, (at.dx, at.dy), _placementRotation);
    return PlacedObject(
      id: "__ghost",
      modelId: def.id,
      x: snapped.center.$1,
      y: snapped.center.$2,
      rotationDeg: snapped.rotationDeg,
      mountHeightM: def.defaultMountHeightM,
    );
  }

  /// Ghost tint (plan §5.3): green clean, amber warning, red hard.
  Color? get _modelGhostTint {
    final ghost = _modelGhost;
    if (ghost == null) return null;
    final key =
        "${identityHashCode(_st.plan)}|${_st.plan.placedObjects.length}|${ghost.modelId}|${ghost.x}|${ghost.y}|${ghost.rotationDeg}|${ghost.mountHeightM}|${ghost.points}";
    if (_ghostTintKey == key) return _ghostTintCache;
    final severity = ghostCollisionSeverity(_st.plan, ghost);
    final tint = switch (severity) {
      2 => const Color(0xFFC62828),
      1 => const Color(0xFFF9A825),
      _ => const Color(0xFF2E7D32),
    };
    _ghostTintKey = key;
    _ghostTintCache = tint;
    return tint;
  }

  /// Current-plan collision findings (cached by plan identity).
  List<CollisionFinding> get _collisions {
    final key =
        "${identityHashCode(_st.plan)}|${_st.plan.placedObjects.length}";
    if (_collisionKey == key) return _collisionCache;
    final findings = _st.plan.placedObjects.isEmpty
        ? const <CollisionFinding>[]
        : collisionFindingsForPlan(_st.plan);
    _collisionKey = key;
    _collisionCache = findings;
    return findings;
  }

  void _tapSelect(Offset p, AppStrings s) {
    final hit = cadHitTest(_st, p.dx, p.dy);
    if (hit != null) {
      setState(() => _selection = {hit});
      return;
    }
    final lockedHit = cadHitTest(_st, p.dx, p.dy, includeLocked: true);
    setState(() {
      _selection = {};
      if (lockedHit != null) _hintOverride = s.t("cad_hint_locked");
    });
  }

  void _tapWall(Offset sp) {
    var pt = (sp.dx, sp.dy);
    // Snap back onto the first point to close the loop.
    if (_wallPoints.length >= 2) {
      final first = _wallPoints.first;
      if (sqrt(pow(pt.$1 - first.$1, 2) + pow(pt.$2 - first.$2, 2)) < 0.35) {
        pt = first;
      }
    }
    if (_wallPoints.isNotEmpty && _wallPoints.last == pt) return;
    setState(() => _wallPoints = [..._wallPoints, pt]);
  }

  void _finishWall() {
    final s = ref.read(stringsProvider);
    if (_wallPoints.length < 2) return;
    final pts = _wallPoints;
    final closedLoop = pts.length >= 4 && pts.first == pts.last;
    final segments = <CadWall>[];
    final segCount = closedLoop ? pts.length - 1 : pts.length - 1;
    for (var i = 0; i < segCount; i++) {
      segments.add(CadWall(
        id: _nextId("W"),
        x1: pts[i].$1,
        y1: pts[i].$2,
        x2: pts[i + 1].$1,
        y2: pts[i + 1].$2,
        layer: _activeLayer,
      ));
    }
    final closure = cadCloseWalls(segments);
    _mutate(() {
      if (closure.closed && closure.points.length >= 3) {
        final roomId = _nextId("R");
        final room = PlanRoom.fromJson({
          "id": roomId,
          "name": "Room ${_st.plan.rooms.length + 1}",
          "x": 0,
          "y": 0,
          "length_m": 1,
          "width_m": 1,
          "ceiling_height_m": 3.0,
          "use_type": "office",
          "target_lux": 500,
          "u0_target": 0.6,
          "polygon": [
            for (final p in closure.points) [p.$1, p.$2]
          ],
          "openings": [],
        });
        _st.plan = _st.plan.copyWith(rooms: [..._st.plan.rooms, room]);
        _st.walls = [
          ..._st.walls,
          for (final w in segments) w.copyWith(roomId: roomId),
        ];
        _selection = {selRoom(roomId)};
      } else {
        _st.walls = [..._st.walls, ...segments];
        if (segments.isNotEmpty) _selection = {selWall(segments.last.id)};
      }
      _wallPoints = [];
      _wallCursor = null;
    });
    _snack(s.t(closure.closed ? "cad_wall_room_created" : "cad_wall_created"));
  }

  void _tapOpening(Offset sp, String kind, AppStrings s) {
    // Polygon rooms cannot take edge openings (rectangular only).
    PlanRoom? bestRoom;
    (String, double, double)? bestEdge;
    for (final room in _st.plan.rooms) {
      final edge = nearestRectEdge(room, sp.dx, sp.dy);
      if (edge == null) continue;
      if (bestEdge == null || edge.$3 < bestEdge.$3) {
        bestEdge = edge;
        bestRoom = room;
      }
    }
    if (bestRoom == null || bestEdge == null || bestEdge.$3 > 0.6) {
      final insidePolygon = _st.plan.rooms.any(
          (r) => r.polygon != null && pointInPolygon(sp.dx, sp.dy, r.points));
      _snack(s.t(insidePolygon
          ? "cad_hint_opening_rect_only"
          : "cad_hint_opening_edge"));
      return;
    }
    final room = bestRoom;
    final (wallName, rawOffset, _) = bestEdge;
    final width = kind == "door" ? 0.9 : 1.2;
    final edgeLen = (wallName == "south" || wallName == "north")
        ? room.lengthM
        : room.widthM;
    if (edgeLen < width) {
      _snack(s.t("cad_hint_opening_edge"));
      return;
    }
    final offset =
        snapToGrid(rawOffset, _gridM).clamp(0.0, edgeLen - width).toDouble();
    _mutate(() {
      final j = room.toJson();
      final openings = [
        for (final o in room.openings) o.toJson(),
        {
          "wall": wallName,
          "offset_m": offset,
          "width_m": width,
          "kind": kind,
          "hinge": "start",
          "swing_deg": 90,
        }
      ];
      j["openings"] = openings;
      final updated = PlanRoom.fromJson(j);
      _st.plan = _st.plan.copyWith(rooms: [
        for (final r in _st.plan.rooms)
          if (r.id == room.id) updated else r
      ]);
      _st.openingExtras["${room.id}#${openings.length - 1}"] =
          (hinge: "start", swingDeg: 90);
      _selection = {selRoom(room.id)};
    });
  }

  void _tapDimension(Offset sp) {
    if (_dimStart == null) {
      setState(() => _dimStart = (sp.dx, sp.dy));
      return;
    }
    final start = _dimStart!;
    final dim = CadDimension(
      id: _nextId("DM"),
      kind: _dimKind == "aligned" ? "aligned" : "linear",
      axis: _dimKind == "linear-y" ? "y" : "x",
      x1: start.$1,
      y1: start.$2,
      x2: sp.dx,
      y2: sp.dy,
      offsetM: 0.6,
      layer: _activeLayer,
    );
    _mutate(() {
      _st.dimensions = [..._st.dimensions, dim];
      _selection = {selDim(dim.id)};
      _dimStart = null;
      _dimCursor = null;
    });
  }

  Future<void> _labelDialog(AppStrings s, Offset sp) async {
    final textC = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t("cad_label_dialog_title")),
        content: TextField(
          key: const Key("cad_label_text_field"),
          controller: textC,
          autofocus: true,
          decoration: InputDecoration(labelText: s.t("cad_label_text")),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(s.t("close"))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(s.t("save"))),
        ],
      ),
    );
    if (ok != true || textC.text.trim().isEmpty || !mounted) return;
    final label = CadLabel(
      id: _nextId("T"),
      x: sp.dx,
      y: sp.dy,
      text: textC.text.trim(),
      layer: _activeLayer,
    );
    _mutate(() {
      _st.labels = [..._st.labels, label];
      _selection = {selLabel(label.id)};
    });
  }

  Luminaire? get _placementLuminaire =>
      findLuminaire(ref.read(allLuminairesProvider), _luminaireId);

  PlanDevice _withLuminaireData(PlanDevice device, Luminaire? lum) {
    if (lum == null || (!lum.custom && lum.photometry == null)) return device;
    final j = device.toJson();
    j["luminaire"] = lum.toJson();
    return PlanDevice.fromJson(j);
  }

  PlanDevice _makeDevice(String kind, PlanRoom room, double x, double y) {
    final prefix = switch (kind) {
      "luminaire" => "L",
      "detector" => "D",
      "sounder" => "SN",
      "socket" => "S",
      "switch" => "SW",
      _ => "CAM",
    };
    return _withLuminaireData(
      PlanDevice(
        id: _nextId(prefix),
        kind: kind,
        roomId: room.id,
        circuitId:
            _st.plan.circuits.isEmpty ? null : _st.plan.circuits.first.id,
        x: x,
        y: y,
        luminaireId: kind == "luminaire" ? _luminaireId : null,
        detectorType: kind == "detector" ? "smoke" : null,
      ),
      kind == "luminaire" ? _placementLuminaire : null,
    );
  }

  void _placeDevice(Offset sp, String kind, AppStrings s) {
    final room = _roomAt(sp.dx, sp.dy);
    if (room == null) {
      _snack(s.t("cad_hint_place_outside"));
      return;
    }
    final device = _makeDevice(kind, room, sp.dx, sp.dy);
    _mutate(() {
      _st.plan = _st.plan.copyWith(devices: [..._st.plan.devices, device]);
      _selection = {selDevice(device.id)};
    });
  }

  void _placePanel(Offset sp) {
    final panel = PlanPanel(
      id: _nextId("P"),
      name: "DB-${_st.plan.panels.length + 1}",
      x: sp.dx,
      y: sp.dy,
    );
    _mutate(() {
      _st.plan = _st.plan.copyWith(panels: [..._st.plan.panels, panel]);
      _selection = {selPanel(panel.id)};
    });
  }

  Future<void> _arrayFlow(AppStrings s, Offset sp) async {
    final room = _roomAt(sp.dx, sp.dy) ?? _activeRoom;
    final spec = await showArrayDialog(
      context,
      strings: s,
      rooms: _st.plan.rooms,
      initialRoomId: room?.id,
    );
    if (spec == null || !mounted) return;
    final target = _st.plan.rooms.where((r) => r.id == spec.roomId).firstOrNull;
    if (target == null) return;
    final startX = max(target.x + 0.25,
        target.x + (target.lengthM - (spec.cols - 1) * spec.dxM) / 2);
    final startY = max(target.y + 0.25,
        target.y + (target.widthM - (spec.rows - 1) * spec.dyM) / 2);
    final positions = cadArrayPositions(
        startX, startY, spec.rows, spec.cols, spec.dxM, spec.dyM);
    _mutate(() {
      final created = <PlanDevice>[];
      for (final (x, y) in positions) {
        final sx = snapToGrid(x, _gridM);
        final sy = snapToGrid(y, _gridM);
        created.add(_makeDevice("luminaire", target, sx, sy));
      }
      _st.plan = _st.plan.copyWith(devices: [..._st.plan.devices, ...created]);
      _selection = {for (final d in created) selDevice(d.id)};
    });
  }

  Set<String> _tapTargets(Offset p) {
    final hit = cadHitTest(_st, p.dx, p.dy);
    if (hit == null) return {};
    if (_selection.contains(hit) && _selection.length > 1) return _selection;
    return {hit};
  }

  void _tapCopy(Offset p) {
    final targets = _tapTargets(p);
    if (targets.isEmpty) return;
    _mutate(() {
      final copies = <String>{};
      for (final key in targets) {
        final copy = _duplicateObject(_st, key);
        if (copy != null) copies.add(copy);
      }
      _selection = copies;
    });
  }

  void _tapRotate(Offset p) {
    final targets = _tapTargets(p);
    if (targets.isEmpty) return;
    _mutate(() {
      for (final key in targets) {
        _rotateObject(_st, key, 15);
      }
      _selection = targets;
    });
  }

  void _tapMirror(Offset p) {
    final targets = _tapTargets(p);
    if (targets.isEmpty) return;
    _mutate(() {
      _mirrorSelection(_st, targets);
      _selection = targets;
    });
  }

  void _mirrorSelection(CadState st, Set<String> targets) {
    double axisX;
    if (targets.length == 1) {
      axisX = objectCenter(st, targets.first)?.$1 ?? 0;
    } else {
      var minX = double.infinity, maxX = double.negativeInfinity;
      for (final key in targets) {
        final bbox = objectBBox(st, key);
        if (bbox == null) continue;
        minX = min(minX, bbox.$1);
        maxX = max(maxX, bbox.$3);
      }
      axisX = (minX + maxX) / 2;
    }
    for (final key in targets) {
      _mirrorObject(st, key, axisX);
    }
  }

  void _tapDelete(Offset p) {
    final targets = _tapTargets(p);
    if (targets.isEmpty) return;
    _mutate(() {
      for (final key in targets) {
        _deleteObject(_st, key);
      }
      _selection = {};
    });
  }

  // ---------------------------------------------------------------------
  // Drag handling
  // ---------------------------------------------------------------------

  void _onDragStart(Offset p) {
    // A right/middle mouse drag is handled by the pan Listener;
    // the viewer's scale recognizer also reports it, so ignore
    // the editor drag path to avoid double-handling.
    if (_mousePanPointer != null) {
      _dragMode = null;
      return;
    }
    _editorFocusNode.requestFocus();
    _updateCoords(p);
    _preDragSnapshot = _st.snapshot();
    _dragBase = CadState.fromJson(
        jsonDecode(_preDragSnapshot!) as Map<String, dynamic>);
    _dragStartPlan = p;
    final snap = _snapAt(p);
    if (_tool == CadTool.room) {
      _dragMode = "room";
      _roomRect = (snap.x, snap.y, snap.x, snap.y);
      return;
    }
    // Selection handles (single selection).
    if (_selection.length == 1 &&
        (_tool == CadTool.select || _tool == CadTool.move)) {
      final key = _selection.first;
      final bbox = objectBBox(_st, key);
      final center = objectCenter(_st, key);
      if (bbox != null && center != null) {
        final handles = cadHandlesFor(bbox);
        double dist((double, double) h) =>
            sqrt(pow(h.$1 - p.dx, 2) + pow(h.$2 - p.dy, 2));
        if (dist(handles.rotate) < 0.4) {
          _dragMode = "rotate";
          _dragStartAngle = atan2(p.dy - center.$2, p.dx - center.$1);
          return;
        }
        if (dist(handles.scale) < 0.4 && parseSel(key).$1 != "label") {
          _dragMode = "scale";
          _dragStartDist = max(
              0.1, sqrt(pow(p.dx - center.$1, 2) + pow(p.dy - center.$2, 2)));
          return;
        }
        if (dist(handles.move) < 0.4) {
          _dragMode = "move";
          return;
        }
      }
    }
    final hit = cadHitTest(_st, p.dx, p.dy);
    if (hit != null && (_tool == CadTool.select || _tool == CadTool.move)) {
      if (!_selection.contains(hit)) {
        setState(() => _selection = {hit});
      }
      _dragMode = "move";
      return;
    }
    if (_tool == CadTool.select) {
      _dragMode = "box";
      _dragBox = (p.dx, p.dy, p.dx, p.dy);
    } else {
      _dragMode = "pan";
    }
  }

  void _onDragUpdate(Offset p, Offset viewportDelta) {
    if (_mousePanPointer != null) return;
    _updateCoords(p);
    final snap = _snapAt(p);
    if (_tool == CadTool.wall) {
      setState(() => _wallCursor = (snap.x, snap.y));
    }
    if (_tool == CadTool.dimension && _dimStart != null) {
      setState(() => _dimCursor = (snap.x, snap.y));
    }
    final mode = _dragMode;
    final start = _dragStartPlan;
    if (mode == null || start == null) return;
    switch (mode) {
      case "room":
        setState(() {
          _roomRect = (
            min(start.dx, snap.x),
            min(start.dy, snap.y),
            max(start.dx, snap.x),
            max(start.dy, snap.y),
          );
        });
      case "box":
        setState(() {
          _dragBox = (
            min(start.dx, p.dx),
            min(start.dy, p.dy),
            max(start.dx, p.dx),
            max(start.dy, p.dy),
          );
        });
      case "pan":
        // Pan 1:1 with the finger in viewport pixels, clamped so
        // the workspace can never be pushed completely off-screen.
        _transform.value = cadClampMatrix(
          Matrix4.translationValues(viewportDelta.dx, viewportDelta.dy, 0) *
              _transform.value,
          cadSceneFor(_st),
          _canvasSize ?? Size.zero,
        );
        _dragStartPlan = p;
      case "move":
        final base = _dragBase;
        if (base == null || _selection.isEmpty) return;
        var dx = p.dx - start.dx;
        var dy = p.dy - start.dy;
        // Snap the primary object's target center.
        final primary = _selection.first;
        final baseCenter = objectCenter(base, primary);
        if (baseCenter != null && _snapEnabled) {
          final snapped = cadSnap(base, baseCenter.$1 + dx, baseCenter.$2 + dy,
              gridM: _gridM);
          dx = snapped.x - baseCenter.$1;
          dy = snapped.y - baseCenter.$2;
        }
        final next = CadState.fromJson(
            jsonDecode(base.snapshot()) as Map<String, dynamic>);
        for (final key in _selection) {
          _moveObject(next, key, dx, dy);
        }
        setState(() => _st = next);
      case "rotate":
        final base = _dragBase;
        if (base == null || _selection.length != 1) return;
        final key = _selection.first;
        final center = objectCenter(base, key);
        if (center == null) return;
        final angle = atan2(p.dy - center.$2, p.dx - center.$1);
        final deg = (angle - _dragStartAngle) * 180 / pi;
        final next = CadState.fromJson(
            jsonDecode(base.snapshot()) as Map<String, dynamic>);
        _rotateObject(next, key, deg);
        setState(() => _st = next);
      case "scale":
        final base = _dragBase;
        if (base == null || _selection.length != 1) return;
        final key = _selection.first;
        final center = objectCenter(base, key);
        if (center == null) return;
        final dist = sqrt(pow(p.dx - center.$1, 2) + pow(p.dy - center.$2, 2));
        final factor = (dist / _dragStartDist).clamp(0.2, 5.0).toDouble();
        final next = CadState.fromJson(
            jsonDecode(base.snapshot()) as Map<String, dynamic>);
        _scaleObject(next, key, factor);
        setState(() => _st = next);
    }
  }

  void _onDragEnd() {
    final mode = _dragMode;
    _dragMode = null;
    if (mode == "box" && _dragBox != null) {
      final box = _dragBox!;
      final picked = <String>{};
      void consider(String key) {
        final c = objectCenter(_st, key);
        if (c == null) return;
        if (c.$1 >= box.$1 &&
            c.$1 <= box.$3 &&
            c.$2 >= box.$2 &&
            c.$2 <= box.$4) {
          if (_st.isVisible(effectiveLayerOfSel(_st, key)) &&
              !_st.isLocked(effectiveLayerOfSel(_st, key))) {
            picked.add(key);
          }
        }
      }

      for (final d in _st.plan.devices) {
        consider(selDevice(d.id));
      }
      for (final p in _st.plan.panels) {
        consider(selPanel(p.id));
      }
      for (final r in _st.plan.rooms) {
        consider(selRoom(r.id));
      }
      for (final w in _st.walls) {
        consider(selWall(w.id));
      }
      for (final d in _st.dimensions) {
        consider(selDim(d.id));
      }
      for (final l in _st.labels) {
        consider(selLabel(l.id));
      }
      setState(() {
        _selection = picked;
        _dragBox = null;
      });
      _scheduleLive();
      return;
    }
    if (mode == "room" && _roomRect != null) {
      final rect = _roomRect!;
      setState(() => _roomRect = null);
      if (rect.$3 - rect.$1 >= 0.5 && rect.$4 - rect.$2 >= 0.5) {
        _addRoomDialog(ref.read(stringsProvider), prefill: rect);
      }
      return;
    }
    if (mode == "move" || mode == "rotate" || mode == "scale") {
      // Reassign moved devices to the room under their center.
      final devices = [
        for (final d in _st.plan.devices)
          () {
            final room = _roomAt(d.x, d.y);
            return room == null || room.id == d.roomId
                ? d
                : d.copyWith(roomId: room.id);
          }()
      ];
      _st.plan = _st.plan.copyWith(devices: devices);
      _st = CadState.fromJson(_st.mergedJson());
      final before = _preDragSnapshot;
      if (before != null && before != _st.snapshot()) {
        _undo.push(before);
        _persist();
      }
      setState(() {
        _validation = null;
        _route = null;
      });
      _scheduleLive();
    }
    _dragBase = null;
    _preDragSnapshot = null;
  }

  // ---------------------------------------------------------------------
  // Dialogs (add room / panel / circuit / auto-layout / DXF import)
  // ---------------------------------------------------------------------

  Future<void> _addRoomDialog(AppStrings s,
      {(double, double, double, double)? prefill}) async {
    final nameC =
        TextEditingController(text: "Room ${_st.plan.rooms.length + 1}");
    final lenC = TextEditingController(
        text: prefill == null
            ? "6"
            : (prefill.$3 - prefill.$1).toStringAsFixed(2));
    final widC = TextEditingController(
        text: prefill == null
            ? "4"
            : (prefill.$4 - prefill.$2).toStringAsFixed(2));
    final ceilC = TextEditingController(text: "3.0");
    final targetC = TextEditingController(text: "500");
    var useType = "office";
    var templateId = "custom";
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t("drawing_add_room")),
        content: StatefulBuilder(
          builder: (ctx, setLocal) => SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  key: const Key("cad_room_template"),
                  initialValue: templateId,
                  decoration: InputDecoration(labelText: s.t("cad_template")),
                  items: [
                    DropdownMenuItem(
                        value: "custom",
                        child: Text(s.t("cad_template_custom"))),
                    for (final t in cadRoomTemplates)
                      DropdownMenuItem(
                          value: t.id, child: Text(s.t(t.labelKey))),
                  ],
                  onChanged: (v) => setLocal(() {
                    templateId = v ?? "custom";
                    for (final t in cadRoomTemplates) {
                      if (t.id == templateId) {
                        lenC.text = t.lengthM.toStringAsFixed(1);
                        widC.text = t.widthM.toStringAsFixed(1);
                        useType = t.useType;
                        targetC.text = t.targetLux.toStringAsFixed(0);
                      }
                    }
                  }),
                ),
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
                  onChanged: (v) => setLocal(() {
                    useType = v ?? "office";
                    final t = _spaceTarget(useType);
                    if (t != null) targetC.text = t.toStringAsFixed(0);
                  }),
                ),
                TextField(
                    controller: targetC,
                    keyboardType: TextInputType.number,
                    decoration:
                        InputDecoration(labelText: s.t("cad_prop_target_lux"))),
              ],
            ),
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
    if (ok != true || !mounted) return;
    final length = double.tryParse(lenC.text) ?? 6;
    final width = double.tryParse(widC.text) ?? 4;
    final ceiling = double.tryParse(ceilC.text) ?? 3.0;
    final target = double.tryParse(targetC.text) ?? _spaceTarget(useType);
    double ox, oy;
    if (prefill != null) {
      ox = prefill.$1;
      oy = prefill.$2;
    } else {
      ox = 0;
      oy = 0;
      for (final r in _st.plan.rooms) {
        ox = max(ox, r.x + r.lengthM + 0.5);
      }
    }
    final room = PlanRoom(
      id: _nextId("R"),
      name: nameC.text.trim().isEmpty ? "Room" : nameC.text.trim(),
      x: ox,
      y: oy,
      lengthM: length,
      widthM: width,
      ceilingHeightM: ceiling,
      useType: useType,
      targetLux: target,
      u0Target: _spaceU0(useType),
    );
    _mutate(() {
      _st.plan = _st.plan.copyWith(rooms: [..._st.plan.rooms, room]);
      _selection = {selRoom(room.id)};
    });
    _snack(s.t("cad_room_created"));
  }

  Future<void> _addPanelDialog(AppStrings s) async {
    final nameC =
        TextEditingController(text: "DB-${_st.plan.panels.length + 1}");
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t("drawing_add_panel")),
        content: TextField(
            controller: nameC,
            decoration: InputDecoration(labelText: s.t("drawing_panel_name"))),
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
    if (ok != true || !mounted || _st.plan.rooms.isEmpty) return;
    final room = _st.plan.rooms.first;
    final panel = PlanPanel(
      id: _nextId("P"),
      name: nameC.text.trim().isEmpty ? "DB" : nameC.text.trim(),
      x: room.x + 0.5,
      y: room.y + 0.5,
    );
    _mutate(() {
      _st.plan = _st.plan.copyWith(panels: [..._st.plan.panels, panel]);
      _selection = {selPanel(panel.id)};
    });
  }

  Future<void> _addCircuitDialog(AppStrings s) async {
    if (_st.plan.panels.isEmpty) return;
    final nameC =
        TextEditingController(text: "Circuit ${_st.plan.circuits.length + 1}");
    final breakerC = TextEditingController(text: "16");
    var panelId = _st.plan.panels.first.id;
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
                  decoration:
                      InputDecoration(labelText: s.t("drawing_circuit_name"))),
              TextField(
                  controller: breakerC,
                  keyboardType: TextInputType.number,
                  decoration:
                      InputDecoration(labelText: s.t("drawing_breaker"))),
              DropdownButtonFormField<String>(
                initialValue: panelId,
                decoration: InputDecoration(labelText: s.t("drawing_panels")),
                items: [
                  for (final p in _st.plan.panels)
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
    if (ok != true || !mounted) return;
    final circuit = PlanCircuit(
      id: _nextId("C"),
      panelId: panelId,
      name: nameC.text.trim().isEmpty ? "Circuit" : nameC.text.trim(),
      breakerInA: double.tryParse(breakerC.text) ?? 16,
    );
    _mutate(() {
      _st.plan = _st.plan.copyWith(circuits: [..._st.plan.circuits, circuit]);
    });
  }

  Future<void> _autoLayoutDialog(AppStrings s) async {
    if (_st.plan.rooms.isEmpty) return;
    var roomId = _activeRoom?.id ?? _st.plan.rooms.first.id;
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
                  for (final r in _st.plan.rooms)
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
                decoration:
                    InputDecoration(labelText: s.t("drawing_detector_type")),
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
    final room = _st.plan.rooms.firstWhere((r) => r.id == roomId);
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
                  circuitId: _st.plan.circuits.isEmpty
                      ? null
                      : _st.plan.circuits.first.id,
                  x: d.x,
                  y: d.y,
                  luminaireId: d.luminaireId,
                  detectorType: d.detectorType,
                ),
                d.kind == "luminaire" ? chosenLum : null,
              ))
          .toList();
      _mutate(() {
        _st.plan =
            _st.plan.copyWith(devices: [..._st.plan.devices, ...suggested]);
      });
      _snack(s.t("drawing_layout_done"));
    } on CalcValidationException catch (e) {
      _snack(e.message);
    }
  }

  /// DXF import (Phase 13/14): paste ASCII DXF, choose the scale
  /// mode, apply the background under the rooms and offer detected
  /// rooms/walls/dimensions.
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
                    decoration: InputDecoration(labelText: s.t("dxf_filename")),
                    textDirection: TextDirection.ltr,
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    key: const Key("dxf_pick_file"),
                    icon: const Icon(Icons.folder_open_outlined),
                    label: Text(s.t("dxf_pick_file")),
                    onPressed: () async {
                      try {
                        final file = await FilePicker.pickFile(
                          type: FileType.custom,
                          allowedExtensions: ["dxf", "dwg"],
                        );
                        if (file == null || !ctx.mounted) return;
                        final bytes = await file.readAsBytes();
                        if (!ctx.mounted) return;
                        final dwg = dwgVersionLabel(bytes);
                        setLocal(() {
                          filenameC.text = file.name;
                          if (dwg != null) {
                            dialogError =
                                "${s.t("dwg_detected")}: $dwg\n${s.t("dwg_needs_converter")}";
                          } else {
                            textC.text =
                                utf8.decode(bytes, allowMalformed: true);
                            dialogError = null;
                          }
                        });
                      } catch (_) {
                        if (!ctx.mounted) return;
                        setLocal(
                            () => dialogError = s.t("file_pick_failed"));
                      }
                    },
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
                    onChanged: (v) => setLocal(() => scaleMode = v ?? "header"),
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
                        style:
                            TextStyle(color: Theme.of(ctx).colorScheme.error),
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx), child: Text(s.t("close"))),
            FilledButton(
              key: const Key("dxf_import_btn"),
              onPressed: () {
                double? parse(TextEditingController c) =>
                    double.tryParse(c.text.trim());
                // DWG bytes pasted as text: same converter guidance,
                // paste route stays open in this dialog.
                final dwg = dwgVersionLabel(textC.text.codeUnits);
                if (dwg != null) {
                  setLocal(() => dialogError =
                      "${s.t("dwg_detected")}: $dwg\n${s.t("dwg_needs_converter")}");
                  return;
                }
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
    final background = bgRaw is Map ? Map<String, dynamic>.from(bgRaw) : null;
    if (background != null) {
      _mutate(() {
        _st.plan =
            _st.plan.copyWith(background: PlanBackground.fromJson(background));
      });
    }
    // Phase 14 CAD reconstruction (walls / dimensions) when present.
    final importedWalls = <CadWall>[
      for (final e in (result.details["walls"] as List? ?? const []))
        CadWall.fromJson(Map<String, dynamic>.from(e as Map))
    ];
    final importedDims = <CadDimension>[
      for (final e in (result.details["dimensions"] as List? ?? const []))
        CadDimension.fromJson(Map<String, dynamic>.from(e as Map))
    ];
    if (importedWalls.isNotEmpty || importedDims.isNotEmpty) {
      _mutate(() {
        _st.walls = [..._st.walls, ...importedWalls];
        _st.dimensions = [..._st.dimensions, ...importedDims];
      });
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
    final segments = _st.plan.background?.segments ?? const [];
    var minX = double.infinity, minY = double.infinity;
    var maxX = double.negativeInfinity, maxY = double.negativeInfinity;
    for (final seg in segments) {
      minX = min(minX, min(seg.x1, seg.x2));
      minY = min(minY, min(seg.y1, seg.y2));
      maxX = max(maxX, max(seg.x1, seg.x2));
      maxY = max(maxY, max(seg.y1, seg.y2));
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
    _mutate(() {
      final usedIds = {for (final r in _st.plan.rooms) r.id};
      final toAdd = <PlanRoom>[];
      for (final room in detectedRooms) {
        var id = room.id;
        if (id.isEmpty || usedIds.contains(id)) {
          id = _nextId("R");
        }
        usedIds.add(id);
        toAdd.add(PlanRoom.fromJson({...room.toJson(), "id": id}));
      }
      _st.plan = _st.plan.copyWith(rooms: [..._st.plan.rooms, ...toAdd]);
    });
    _snack(s.t("dxf_rooms_added"));
  }

  // ---------------------------------------------------------------------
  // Validate / route / save / export / 3D
  // ---------------------------------------------------------------------

  void _runValidate() {
    try {
      setState(() => _validation = validatePlanCalc(_st.plan));
    } on CalcValidationException catch (e) {
      _snack(e.message);
    }
  }

  void _runRoute() {
    try {
      setState(() => _route = routeCables(_st.plan));
    } on CalcValidationException catch (e) {
      _snack(e.message);
    }
  }

  Future<void> _saveToProject(AppStrings s) async {
    final projects = ref.read(projectsProvider);
    if (projects.isEmpty) {
      _snack(s.t("boq_no_projects"));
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
    try {
      final route = _route ?? routeCables(_st.plan);
      final validation = _validation ?? validatePlanCalc(_st.plan);
      final notifier = ref.read(projectsProvider.notifier);
      await notifier.addCalculation(
          projectId, "${_st.plan.name} — ${s.t("drawing_route")}", route);
      await notifier.addCalculation(projectId,
          "${_st.plan.name} — ${s.t("drawing_validate")}", validation);
      if (!mounted) return;
      setState(() {
        _route = route;
        _validation = validation;
      });
      _snack(s.t("drawing_saved"));
    } on CalcValidationException catch (e) {
      _snack(e.message);
    }
  }

  Future<void> _export(AppStrings s, String kind) async {
    switch (kind) {
      case "pdf" || "pdfA3":
        // Phase 15B2 (plan §5.6): furniture toggle, default ON for
        // client presentation, OFF for pure electrical submission.
        var showFurniture = true;
        if (_st.plan.placedObjects.isNotEmpty) {
          final picked = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Text(s.t("drawing_export_pdf")),
              content: Text(s.t("cad_pdf_furniture_q")),
              actions: [
                TextButton(
                  key: const Key("cad_pdf_no_furniture"),
                  onPressed: () => Navigator.pop(ctx, false),
                  child: Text(s.t("cad_pdf_furniture_off")),
                ),
                FilledButton(
                  key: const Key("cad_pdf_with_furniture"),
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(s.t("cad_pdf_furniture_on")),
                ),
              ],
            ),
          );
          if (picked == null) return;
          showFurniture = picked;
        }
        await sharePlanPdf(_st.plan, s,
            validation: _validation,
            route: _route,
            a3: kind == "pdfA3",
            heatmap: _heatmap,
            showFurniture: showFurniture);
      case "dxf":
        await Clipboard.setData(ClipboardData(text: planToDxf(_st.plan)));
        _snack(s.t("drawing_copied"));
      case "svg":
        await Clipboard.setData(ClipboardData(text: planToSvg(_st.plan)));
        _snack(s.t("drawing_copied"));
    }
  }

  void _open3d(AppStrings s) {
    final room = _activeRoom;
    if (room == null) return;
    final outcome = roomLuxGrid(room, _st.plan.devices);
    if (outcome == null) {
      _snack(s.t("cad_3d_no_luminaires"));
      return;
    }
    final luminaires = ref.read(allLuminairesProvider);
    final roomLums = _st.plan.devices
        .where((d) => d.roomId == room.id && d.kind == "luminaire")
        .toList();
    Luminaire? lum;
    for (final d in roomLums) {
      if (d.luminaire != null) {
        lum = d.luminaire;
        break;
      }
    }
    lum ??= roomLums.isEmpty
        ? null
        : findLuminaire(luminaires, roomLums.first.luminaireId ?? "");
    if (lum == null) {
      _snack(s.t("cad_3d_no_luminaires"));
      return;
    }
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => Scaffold(
        appBar: AppBar(title: Text("${s.t("room3d_title")} · ${room.name}")),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: Room3DView(
            outcome: outcome,
            luminaire: lum!,
            ceilingM: room.ceilingHeightM,
            strings: s,
            workplaneM: room.workingPlaneHeightM,
            initialMode: Room3DMode.falseColour,
            placedObjects: [
              for (final o in _st.plan.placedObjects)
                if (pointInPolygon(o.x, o.y, room.points))
                  o.copyWith(x: o.x - room.x, y: o.y - room.y),
            ],
            platePoints: room3dPlatePoints(_st.plan.devices, room),
          ),
        ),
      ),
    ));
  }

  void _setTool(CadTool tool) {
    setState(() {
      _tool = tool;
      _hintOverride = null;
      if (tool != CadTool.wall) {
        _wallPoints = [];
        _wallCursor = null;
      }
      if (tool != CadTool.dimension) {
        _dimStart = null;
        _dimCursor = null;
      }
      if (tool != CadTool.placeModel) {
        _trayPoints = [];
      }
      if (tool != CadTool.traceRoom) {
        _tracePoints = [];
      }
      _calibrating = false;
      _calibPoints = [];
      _activeLayer = switch (tool) {
        CadTool.wall || CadTool.room || CadTool.traceRoom => "walls",
        CadTool.door || CadTool.window => "openings",
        CadTool.dimension => "dimensions",
        CadTool.label => "labels",
        CadTool.placeLuminaire || CadTool.array => "lighting",
        CadTool.placeDetector || CadTool.placeSounder => "fire",
        CadTool.placeSocket ||
        CadTool.placeSwitch ||
        CadTool.placePanel =>
          "power",
        CadTool.placeCamera => "elv",
        CadTool.placeModel =>
          model3dDefById(_placementModelId ?? "")?.category == "equipment"
              ? "equipment"
              : "furniture",
        _ => _activeLayer,
      };
    });
  }

  String get _hintKey {
    if (_tool == CadTool.wall && _wallPoints.isNotEmpty) {
      return "cad_hint_wall_started";
    }
    if (_tool == CadTool.dimension && _dimStart != null) {
      return "cad_hint_dimension_second";
    }
    if (_placingRun) return "cad_hint_place_tray";
    return _tool.hintKey;
  }

  // ---------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final theme = Theme.of(context);
    final scene = cadSceneFor(_st);
    final allLuminaires = ref.watch(allLuminairesProvider);
    final advisorLuminaire =
        findLuminaire(allLuminaires, _luminaireId) ??
            allLuminaires.firstOrNull;
    final issues = _validation == null
        ? const <Map<String, dynamic>>[]
        : ((_validation!.details["issues"] as List?) ?? const [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();

    final leftPanel = SingleChildScrollView(
      child: Column(
        children: [
          CadLayersPanel(
            strings: s,
            state: _st,
            activeLayerId: _activeLayer,
            onActiveLayer: (id) => setState(() => _activeLayer = id),
            onToggleVisible: (id, visible) => _mutate(() {
              _st.layers = [
                for (final l in _st.layers)
                  if (l.id == id) l.copyWith(visible: visible) else l
              ];
            }),
            onToggleLocked: (id, locked) => _mutate(() {
              _st.layers = [
                for (final l in _st.layers)
                  if (l.id == id) l.copyWith(locked: locked) else l
              ];
              if (locked) {
                _selection = _selection
                    .where((k) => effectiveLayerOfSel(_st, k) != id)
                    .toSet();
              }
            }),
          ),
          const Divider(),
          CadObjectTree(
            strings: s,
            state: _st,
            selection: _selection,
            onSelect: (key) {
              if (_st.isLocked(effectiveLayerOfSel(_st, key))) {
                setState(() => _hintOverride = s.t("cad_hint_locked"));
                return;
              }
              setState(() => _selection = {key});
              _scheduleLive();
            },
          ),
          const Divider(),
          CadRoomsPanel(
            strings: s,
            state: _st,
            selection: _selection,
            luminaire: advisorLuminaire,
            luminaires: allLuminaires,
            onSelectRoom: (roomId) {
              setState(() => _selection = {selRoom(roomId)});
              _scheduleLive();
            },
          ),
        ],
      ),
    );

    final inspector = CadInspector(
      strings: s,
      state: _st,
      selection: _selection,
      luminaires: ref.watch(allLuminairesProvider),
      onDeviceChanged: (device, xf) => _mutate(() {
        final room = _roomAt(device.x, device.y);
        final fixed = room == null ? device : device.copyWith(roomId: room.id);
        _st.plan = _st.plan.copyWith(devices: [
          for (final d in _st.plan.devices)
            if (d.id == device.id) fixed else d
        ]);
        _st.deviceXform[device.id] = xf;
      }),
      onPanelChanged: (panel, xf) => _mutate(() {
        _st.plan = _st.plan.copyWith(panels: [
          for (final p in _st.plan.panels)
            if (p.id == panel.id) panel else p
        ]);
        _st.panelXform[panel.id] = xf;
      }),
      onRoomChanged: (room, wt) => _mutate(() {
        _st.plan = _st.plan.copyWith(rooms: [
          for (final r in _st.plan.rooms)
            if (r.id == room.id) room else r
        ]);
        _st.roomWallThickness[room.id] = wt;
      }),
      onWallChanged: (wall) => _mutate(() {
        _st.walls = [
          for (final w in _st.walls)
            if (w.id == wall.id) wall else w
        ];
      }),
      onDimChanged: (dim) => _mutate(() {
        _st.dimensions = [
          for (final d in _st.dimensions)
            if (d.id == dim.id) dim else d
        ];
      }),
      onLabelChanged: (label) => _mutate(() {
        _st.labels = [
          for (final l in _st.labels)
            if (l.id == label.id) label else l
        ];
      }),
      onDeviceLuminaire: (device, lum) => _mutate(() {
        final patched =
            PlanDevice.fromJson({...device.toJson(), "luminaire_id": lum.id});
        final withData = _withLuminaireData(patched, lum);
        _st.plan = _st.plan.copyWith(devices: [
          for (final d in _st.plan.devices)
            if (d.id == device.id) withData else d
        ]);
        _luminaireId = lum.id;
      }),
      onPlacedObjectChanged: (object) => _mutate(() {
        _st.plan = _st.plan.copyWith(placedObjects: [
          for (final o in _st.plan.placedObjects)
            if (o.id == object.id) object else o
        ]);
      }),
      onSelectObject: (id) => setState(() => _selection = {selObject(id)}),
      onBulkMove: () => _mutate(() {
        for (final key in _selection) {
          _moveObject(_st, key, 0.5, 0.5);
        }
      }),
      onBulkRotate: () => _mutate(() {
        for (final key in _selection) {
          _rotateObject(_st, key, 15);
        }
      }),
      onBulkMirror: () => _mutate(() => _mirrorSelection(_st, _selection)),
      onBulkDelete: () => _mutate(() {
        for (final key in _selection.toList()) {
          _deleteObject(_st, key);
        }
        _selection = {};
      }),
    );

    final canvas = LayoutBuilder(
      builder: (ctx, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        _canvasSize = size;
        return Container(
          decoration: BoxDecoration(
            border: Border.all(color: theme.dividerColor),
          ),
          child: Listener(
            onPointerDown: _onMousePanDown,
            onPointerMove: _onMousePanMove,
            onPointerUp: _onMousePanEnd,
            onPointerCancel: _onMousePanEnd,
            child: CadCanvas(
              state: _st,
              scene: scene,
              controller: _transform,
              selection: _selection,
              snap: _snap,
              wallPoints: _wallPoints,
              wallCursor: _wallCursor,
              dimStart: _dimStart,
              dimCursor: _dimCursor,
              dragBox: _dragBox,
              roomRect: _roomRect,
              modelGhost: _modelGhost,
              modelGhostTint: _modelGhostTint,
              trayPoints: _placingRun ? _trayPoints : const [],
              trayCursor: _trayCursor,
              tracePoints:
                  _tool == CadTool.traceRoom ? _tracePoints : const [],
              traceCursor: _traceCursor,
              calibPoints: _calibrating ? _calibPoints : const [],
              heatmap: _heatmap,
              isolux: _isolux,
              printFrame: _printFrame,
              route: _route,
              gridM: _gridM,
              strings: s,
              onTapPlan: _onTapPlan,
              onDragStartPlan: _onDragStart,
              onDragUpdatePlan: _onDragUpdate,
              onDragEndPlan: _onDragEnd,
              onHoverPlan: _updateCoords,
              overlay: _calibrating
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Chip(
                          key: const Key("cad_calibrate_chip"),
                          label: Text(
                              "${s.t("cad_calibrate")}: ${_calibPoints.length}/2"),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton(
                          key: const Key("cad_cancel_calibrate"),
                          onPressed: _cancelCalibrate,
                          child: Text(s.t("cad_cancel_calibrate")),
                        ),
                      ],
                    )
                  : _tool == CadTool.traceRoom && _tracePoints.isNotEmpty
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Chip(
                              key: const Key("cad_trace_count_chip"),
                              label: Text(
                                  "${s.t("cad_trace_points")}: ${_tracePoints.length}"),
                            ),
                            if (_tracePoints.length >= 3) ...[
                              const SizedBox(width: 8),
                              FilledButton.icon(
                                key: const Key("cad_finish_trace"),
                                icon: const Icon(Icons.check, size: 16),
                                label: Text(s.t("cad_finish_trace")),
                                onPressed: _finishTrace,
                              ),
                              const SizedBox(width: 8),
                              OutlinedButton(
                                key: const Key("cad_cancel_trace"),
                                onPressed: _cancelTrace,
                                child: Text(s.t("cad_cancel_trace")),
                              ),
                            ],
                          ],
                        )
                      : _placingRun && _trayPoints.isNotEmpty
                          ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Chip(
                          key: const Key("cad_tray_length_chip"),
                          label: Text(
                              "${s.t("cad_tray_length")}: ${_trayLengthM.toStringAsFixed(2)} m"),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.icon(
                          key: const Key("cad_finish_tray"),
                          icon: const Icon(Icons.check, size: 16),
                          label: Text(s.t("cad_finish_tray")),
                          onPressed:
                              _trayPoints.length >= 2 ? _finishTray : null,
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton(
                          key: const Key("cad_cancel_tray"),
                          onPressed: _cancelTray,
                          child: Text(s.t("cad_cancel_tray")),
                        ),
                      ],
                    )
                  : _wallPoints.length >= 2
                      ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        FilledButton.icon(
                          key: const Key("cad_finish_wall"),
                          icon: const Icon(Icons.check, size: 16),
                          label: Text(s.t("cad_finish_wall")),
                          onPressed: _finishWall,
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton(
                          onPressed: () => setState(() {
                            _wallPoints = [];
                            _wallCursor = null;
                          }),
                          child: Text(s.t("cad_cancel_wall")),
                        ),
                      ],
                    )
                  : null,
            ),
          ),
        );
      },
    );

    final centerColumn = Column(
      children: [
        Expanded(child: canvas),
        CadLiveCalcStrip(
          strings: s,
          live: _live,
          roomName: _activeRoom?.name,
          hasPlacedObjects: _activeRoom != null &&
              _st.plan.placedObjects.any((o) =>
                  pointInPolygon(placedObjectCenter(o).$1,
                      placedObjectCenter(o).$2, _activeRoom!.points)),
        ),
        AdvisorPanel(
          strings: s,
          room: _activeRoom,
          luminaire: advisorLuminaire,
          luminaires: allLuminaires,
          devices: _st.plan.devices,
          onApply: _applyAdvisorSuggestion,
        ),
        if (_st.plan.placedObjects.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Chip(
                key: const Key("cad_collision_status"),
                avatar: Icon(
                  _collisions.isEmpty
                      ? Icons.check_circle
                      : _collisions.any((f) => f.severity == "hard")
                          ? Icons.error
                          : Icons.warning_amber,
                  size: 16,
                  color: _collisions.isEmpty
                      ? Colors.green
                      : _collisions.any((f) => f.severity == "hard")
                          ? Colors.red
                          : Colors.amber.shade800,
                ),
                label: Text(_collisions.isEmpty
                    ? s.t("cad_collision_none")
                    : "${s.t("cad_collision_title")}: ${_collisions.length} · ${s.t("cad_collision_hard")}: ${_collisions.where((f) => f.severity == "hard").length}"),
              ),
            ),
          ),
        if (_validation != null || _route != null)
          Container(
            constraints: const BoxConstraints(maxHeight: 240),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: theme.dividerColor)),
            ),
            child: ListView(
              padding: const EdgeInsets.all(8),
              children: [
                Row(children: [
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
                  if (_route != null) ...[
                    const SizedBox(width: 8),
                    Chip(
                      avatar: const Icon(Icons.cable, size: 16),
                      label: Text(
                          "${s.t("drawing_routed_total")}: ${_route!.values["total_length_m"]!.toStringAsFixed(2)} m"),
                    ),
                  ],
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () => setState(() {
                      _validation = null;
                      _route = null;
                    }),
                  ),
                ]),
                if (_validation != null) ...[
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
                      title: "${_st.plan.name} — ${s.t("drawing_validate")}"),
                ],
                if (_route != null)
                  ResultView(
                      result: _route!,
                      title: "${_st.plan.name} — ${s.t("drawing_route")}"),
              ],
            ),
          ),
      ],
    );

    return Focus(
      focusNode: _editorFocusNode,
      autofocus: true,
      onKeyEvent: _handleKeyEvent,
      child: Scaffold(
        appBar: AppBar(
          title: Text(_st.plan.name),
          actions: [
            IconButton(
              key: const Key("cad_shortcuts_btn"),
              icon: const Icon(Icons.keyboard_outlined),
              tooltip: s.t("cad_shortcuts"),
              onPressed: () => _showShortcutsDialog(s),
            ),
            IconButton(
              icon: const Icon(Icons.picture_as_pdf),
              tooltip: s.t("drawing_export_pdf"),
              onPressed: () => _export(s, "pdf"),
            ),
          ],
        ),
        body: Column(
          children: [
            CadRibbon(
              strings: s,
              tool: _tool,
              canUndo: _undo.canUndo,
              canRedo: _undo.canRedo,
              snapEnabled: _snapEnabled,
              gridM: _gridM,
              heatmap: _heatmap,
              isolux: _isolux,
              printFrame: _printFrame,
              dimKind: _dimKind,
              onTool: _setTool,
              onUndo: _doUndo,
              onRedo: _doRedo,
              onExport: (kind) => _export(s, kind),
              onAutoLayout: () => _autoLayoutDialog(s),
              onValidate: _runValidate,
              onRoute: _runRoute,
              onSaveToProject: () => _saveToProject(s),
              onDxfImport: () => _dxfImportDialog(s),
              onCalibrate: _toggleCalibrate,
              calibrating: _calibrating,
              onAddRoom: () => _addRoomDialog(s),
              onAddPanel: () => _addPanelDialog(s),
              onAddCircuit: () => _addCircuitDialog(s),
              onCatalog: () => showLuminaireCatalogSheet(
                context,
                strings: s,
                luminaires: ref.read(allLuminairesProvider),
                onPick: (lum) {
                  setState(() => _luminaireId = lum.id);
                  _setTool(CadTool.placeLuminaire);
                },
              ),
              onModelCatalog: () => showModelCatalogSheet(
                context,
                strings: s,
                onPick: (def) {
                  setState(() {
                    _placementModelId = def.id;
                    _placementRotation = 0;
                    _trayPoints = [];
                  });
                  _setTool(CadTool.placeModel);
                },
                // Phase 15B2 linked entries (plan §3.4): electrical
                // points create plan devices, not placed objects.
                onPickPoint: (kind) {
                  switch (kind) {
                    case "luminaire":
                      showLuminaireCatalogSheet(
                        context,
                        strings: s,
                        luminaires: ref.read(allLuminairesProvider),
                        onPick: (lum) {
                          setState(() => _luminaireId = lum.id);
                          _setTool(CadTool.placeLuminaire);
                        },
                      );
                    case "socket":
                      _setTool(CadTool.placeSocket);
                    case "switch":
                      _setTool(CadTool.placeSwitch);
                  }
                },
              ),
              onDimKind: (k) => setState(() => _dimKind = k),
              onToggleSnap: () => setState(() => _snapEnabled = !_snapEnabled),
              onGrid: (g) => setState(() => _gridM = g),
              onToggleHeatmap: () => setState(() => _heatmap = !_heatmap),
              onToggleIsolux: () => setState(() => _isolux = !_isolux),
              onTogglePrintFrame: () =>
                  setState(() => _printFrame = !_printFrame),
              onZoomFit: _zoomFit,
              onOpen3d: () => _open3d(s),
            ),
            if (_tool == CadTool.placeLuminaire)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Builder(builder: (context) {
                        final luminaires = ref.watch(allLuminairesProvider);
                        final isArabic = s.t("app_title").contains("المهندس");
                        final value = luminaires
                                .any((l) => l.id == _luminaireId)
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
            Expanded(
              child: LayoutBuilder(
                builder: (ctx, constraints) {
                  final width = constraints.maxWidth;
                  if (Responsive.isWideWidth(width)) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          key: const Key("cad_left_pane"),
                          width: 250,
                          child: Container(
                            decoration: BoxDecoration(
                              border: Border(
                                  right: BorderSide(color: theme.dividerColor)),
                            ),
                            child: leftPanel,
                          ),
                        ),
                        Expanded(child: centerColumn),
                        SizedBox(
                          key: const Key("cad_inspector_pane"),
                          width: 280,
                          child: Container(
                            decoration: BoxDecoration(
                              border: Border(
                                  left: BorderSide(color: theme.dividerColor)),
                            ),
                            child: inspector,
                          ),
                        ),
                      ],
                    );
                  }
                  if (Responsive.isMediumWidth(width)) {
                    return Stack(
                      children: [
                        Positioned.fill(child: centerColumn),
                        Positioned(
                          top: 8,
                          left: 30,
                          child: Row(children: [
                            FilledButton.tonalIcon(
                              key: const Key("cad_left_toggle"),
                              icon: const Icon(Icons.layers, size: 16),
                              label: Text(s.t("cad_panels_toggle")),
                              onPressed: () => setState(
                                  () => _showLeftOverlay = !_showLeftOverlay),
                            ),
                            const SizedBox(width: 8),
                            FilledButton.tonalIcon(
                              key: const Key("cad_inspector_toggle"),
                              icon: const Icon(Icons.tune, size: 16),
                              label: Text(s.t("cad_inspector_toggle")),
                              onPressed: () => setState(() =>
                                  _showInspectorOverlay =
                                      !_showInspectorOverlay),
                            ),
                          ]),
                        ),
                        if (_showLeftOverlay)
                          Positioned(
                            top: 0,
                            bottom: 0,
                            left: 0,
                            width: 270,
                            child: Material(
                              elevation: 8,
                              color: theme.colorScheme.surface,
                              child: leftPanel,
                            ),
                          ),
                        if (_showInspectorOverlay)
                          Positioned(
                            top: 0,
                            bottom: 0,
                            right: 0,
                            width: 290,
                            child: Material(
                              elevation: 8,
                              color: theme.colorScheme.surface,
                              child: inspector,
                            ),
                          ),
                      ],
                    );
                  }
                  return Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        child: Row(children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              key: const Key("cad_left_toggle"),
                              icon: const Icon(Icons.layers, size: 16),
                              label: Text(s.t("cad_panels_toggle")),
                              onPressed: () => showModalBottomSheet<void>(
                                context: context,
                                isScrollControlled: true,
                                builder: (_) => SafeArea(
                                  child: SizedBox(
                                    height: MediaQuery.of(context).size.height *
                                        0.7,
                                    child: leftPanel,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              key: const Key("cad_inspector_toggle"),
                              icon: const Icon(Icons.tune, size: 16),
                              label: Text(s.t("cad_inspector_toggle")),
                              onPressed: () => showModalBottomSheet<void>(
                                context: context,
                                isScrollControlled: true,
                                builder: (_) => SafeArea(
                                  child: SizedBox(
                                    height: MediaQuery.of(context).size.height *
                                        0.7,
                                    child: inspector,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ]),
                      ),
                      Expanded(child: centerColumn),
                    ],
                  );
                },
              ),
            ),
            AnimatedBuilder(
              animation: _transform,
              builder: (context, child) => CadStatusBar(
                strings: s,
                coords: _coords,
                snap: _snap,
                snapEnabled: _snapEnabled,
                gridM: _gridM,
                zoomScale: cadScaleOf(_transform.value),
                activeLayerId: _activeLayer,
                objectCount: _st.objectCount,
                hintKey: _hintKey,
                hintOverride: _hintOverride,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

final List<String> _spaceTypeIds = [
  for (final sp in spaceTypes) sp.id,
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
