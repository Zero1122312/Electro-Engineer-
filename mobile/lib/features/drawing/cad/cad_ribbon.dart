/// Phase 14 CAD ribbon: File / Draw / Place / Modify / View groups
/// with icon + AR/EN label buttons.
library;

import "package:material_ui/material_ui.dart";

import "../../../core/l10n/app_strings.dart";
import "cad_tools.dart";

class CadRibbon extends StatelessWidget {
  final AppStrings strings;
  final CadTool tool;
  final bool canUndo;
  final bool canRedo;
  final bool snapEnabled;
  final double gridM;
  final bool heatmap;
  final bool isolux;
  final bool printFrame;
  final String dimKind; // aligned | linear-x | linear-y
  final void Function(CadTool) onTool;
  final VoidCallback onUndo;
  final VoidCallback onRedo;
  final void Function(String kind) onExport; // pdf | pdfA3 | dxf | svg
  final VoidCallback onAutoLayout;
  final VoidCallback onValidate;
  final VoidCallback onRoute;
  final VoidCallback onSaveToProject;
  final VoidCallback onDxfImport;

  /// Phase 16: two-point scale calibration mode toggle.
  final VoidCallback onCalibrate;
  final bool calibrating;
  final VoidCallback onAddRoom;
  final VoidCallback onAddPanel;
  final VoidCallback onAddCircuit;
  final VoidCallback onCatalog;
  final VoidCallback onModelCatalog;
  final void Function(String) onDimKind;
  final VoidCallback onToggleSnap;
  final void Function(double) onGrid;
  final VoidCallback onToggleHeatmap;
  final VoidCallback onToggleIsolux;
  final VoidCallback onTogglePrintFrame;
  final VoidCallback onZoomFit;
  final VoidCallback onOpen3d;

  const CadRibbon({
    super.key,
    required this.strings,
    required this.tool,
    required this.canUndo,
    required this.canRedo,
    required this.snapEnabled,
    required this.gridM,
    required this.heatmap,
    required this.isolux,
    required this.printFrame,
    required this.dimKind,
    required this.onTool,
    required this.onUndo,
    required this.onRedo,
    required this.onExport,
    required this.onAutoLayout,
    required this.onValidate,
    required this.onRoute,
    required this.onSaveToProject,
    required this.onDxfImport,
    required this.onCalibrate,
    this.calibrating = false,
    required this.onAddRoom,
    required this.onAddPanel,
    required this.onAddCircuit,
    required this.onCatalog,
    required this.onModelCatalog,
    required this.onDimKind,
    required this.onToggleSnap,
    required this.onGrid,
    required this.onToggleHeatmap,
    required this.onToggleIsolux,
    required this.onTogglePrintFrame,
    required this.onZoomFit,
    required this.onOpen3d,
  });

  @override
  Widget build(BuildContext context) {
    final s = strings;
    final theme = Theme.of(context);
    return Container(
      key: const Key("cad_ribbon"),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _group(context, s.t("cad_group_file"), [
              _btn(context, Icons.undo, s.t("cad_undo"), onUndo,
                  enabled: canUndo,
                  keyName: "cad_undo_btn",
                  shortcut: "Ctrl+Z"),
              _btn(context, Icons.redo, s.t("cad_redo"), onRedo,
                  enabled: canRedo,
                  keyName: "cad_redo_btn",
                  shortcut: "Ctrl+Y"),
              _exportMenu(context),
              _btn(context, Icons.auto_fix_high, s.t("drawing_auto_layout"),
                  onAutoLayout),
              _btn(context, Icons.fact_check, s.t("drawing_validate"),
                  onValidate),
              _btn(context, Icons.route, s.t("drawing_route"), onRoute),
              _btn(context, Icons.save, s.t("drawing_save_project"),
                  onSaveToProject,
                  shortcut: "Ctrl+S"),
              _btn(context, Icons.file_upload_outlined, s.t("dxf_import"),
                  onDxfImport,
                  keyName: "drawing_dxf_import"),
              _btn(context, Icons.straighten, s.t("cad_calibrate"),
                  onCalibrate,
                  keyName: "cad_calibrate", selected: calibrating),
              _btn(context, Icons.cable, s.t("drawing_add_circuit"),
                  onAddCircuit),
            ]),
            _group(context, s.t("cad_group_draw"), [
              _toolBtn(
                  context, CadTool.wall, Icons.fence, s.t("cad_tool_wall")),
              _toolBtn(context, CadTool.room, Icons.crop_square,
                  s.t("cad_tool_room")),
              _btn(context, Icons.polyline_outlined,
                  s.t("cad_tool_trace_room"), () => onTool(CadTool.traceRoom),
                  keyName: "cad_tool_trace_room",
                  selected: tool == CadTool.traceRoom),
              _btn(context, Icons.meeting_room, s.t("drawing_add_room"),
                  onAddRoom),
              _toolBtn(context, CadTool.door, Icons.door_front_door_outlined,
                  s.t("cad_tool_door")),
              _toolBtn(context, CadTool.window, Icons.window_outlined,
                  s.t("cad_tool_window")),
              _toolBtn(context, CadTool.dimension, Icons.straighten,
                  s.t("cad_tool_dimension")),
              _dimKindMenu(context),
              _toolBtn(context, CadTool.label, Icons.text_fields,
                  s.t("cad_tool_label")),
            ]),
            _group(context, s.t("cad_group_place"), [
              _toolBtn(context, CadTool.placeLuminaire, Icons.lightbulb_outline,
                  s.t("drawing_kind_luminaire")),
              _btn(context, Icons.grid_view, s.t("cad_catalog"), onCatalog,
                  keyName: "cad_catalog_btn"),
              _toolBtn(context, CadTool.placeDetector, Icons.sensors_outlined,
                  s.t("drawing_kind_detector")),
              _toolBtn(context, CadTool.placeSounder, Icons.campaign_outlined,
                  s.t("drawing_kind_sounder")),
              _toolBtn(context, CadTool.placeSocket, Icons.power_outlined,
                  s.t("drawing_kind_socket")),
              _toolBtn(context, CadTool.placeSwitch, Icons.toggle_on_outlined,
                  s.t("drawing_kind_switch")),
              _toolBtn(context, CadTool.placeCamera, Icons.videocam_outlined,
                  s.t("drawing_kind_camera")),
              _toolBtn(context, CadTool.placePanel, Icons.electrical_services,
                  s.t("cad_tool_panel")),
              _btn(context, Icons.dashboard_customize_outlined,
                  s.t("drawing_add_panel"), onAddPanel),
              _toolBtn(
                  context, CadTool.array, Icons.apps, s.t("cad_tool_array")),
              _btn(context, Icons.chair_outlined, s.t("cad_model_catalog"),
                  onModelCatalog,
                  keyName: "cad_model_catalog_btn",
                  selected: tool == CadTool.placeModel),
            ]),
            _group(context, s.t("cad_group_modify"), [
              _toolBtn(context, CadTool.select, Icons.near_me_outlined,
                  s.t("cad_tool_select")),
              _toolBtn(
                  context, CadTool.move, Icons.open_with, s.t("cad_tool_move")),
              _toolBtn(context, CadTool.copy, Icons.content_copy,
                  s.t("cad_tool_copy"),
                  shortcut: "Ctrl+D"),
              _toolBtn(context, CadTool.rotate, Icons.rotate_right,
                  s.t("cad_tool_rotate")),
              _toolBtn(
                  context, CadTool.mirror, Icons.flip, s.t("cad_tool_mirror")),
              _toolBtn(context, CadTool.delete, Icons.delete_outline,
                  s.t("cad_tool_delete"),
                  shortcut: "Del"),
            ]),
            _group(context, s.t("cad_group_view"), [
              _btn(context, Icons.view_in_ar, s.t("cad_view_3d"), onOpen3d,
                  keyName: "cad_3d_btn"),
              _btn(context, Icons.thermostat, s.t("drawing_heatmap"),
                  onToggleHeatmap,
                  selected: heatmap),
              _btn(context, Icons.waves, s.t("drawing_isolux"), onToggleIsolux,
                  selected: isolux,
                  enabled: heatmap,
                  keyName: "drawing_isolux_switch"),
              _gridMenu(context),
              _btn(context, Icons.gps_fixed, s.t("cad_snap"), onToggleSnap,
                  selected: snapEnabled),
              _btn(context, Icons.crop_landscape, s.t("cad_print_frame"),
                  onTogglePrintFrame,
                  selected: printFrame),
              _btn(context, Icons.fit_screen, s.t("cad_zoom_fit"), onZoomFit,
                  shortcut: "F"),
            ]),
          ],
        ),
      ),
    );
  }

  Widget _group(BuildContext context, String label, List<Widget> children) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 3),
      padding: const EdgeInsets.fromLTRB(4, 2, 4, 4),
      decoration: BoxDecoration(
        border: Border.all(color: theme.dividerColor),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(mainAxisSize: MainAxisSize.min, children: children),
          Text(label,
              style: theme.textTheme.labelSmall
                  ?.copyWith(color: theme.colorScheme.primary)),
        ],
      ),
    );
  }

  Widget _btn(
      BuildContext context, IconData icon, String label, VoidCallback onPressed,
      {bool selected = false,
      bool enabled = true,
      String? keyName,
      String? shortcut}) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 1),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            key: keyName == null ? null : Key(keyName),
            icon: Icon(icon, size: 20),
            tooltip: shortcut == null ? label : "$label ($shortcut)",
            isSelected: selected,
            style: IconButton.styleFrom(
              backgroundColor: selected
                  ? theme.colorScheme.primaryContainer
                  : Colors.transparent,
              minimumSize: const Size(38, 34),
              padding: EdgeInsets.zero,
            ),
            onPressed: enabled ? onPressed : null,
          ),
          SizedBox(
            width: 52,
            child: Text(label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(fontSize: 9)),
          ),
        ],
      ),
    );
  }

  Widget _toolBtn(BuildContext context, CadTool t, IconData icon, String label,
      {String? shortcut}) {
    return _btn(context, icon, label, () => onTool(t),
        selected: tool == t, keyName: "cad_tool_${t.name}", shortcut: shortcut);
  }

  Widget _exportMenu(BuildContext context) {
    final s = strings;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 1),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          PopupMenuButton<String>(
            key: const Key("cad_export_menu"),
            tooltip: s.t("cad_export"),
            onSelected: onExport,
            itemBuilder: (_) => [
              PopupMenuItem(
                  value: "pdf", child: Text(s.t("drawing_export_pdf"))),
              PopupMenuItem(
                  value: "pdfA3",
                  child: Text("${s.t("drawing_export_pdf")} A3")),
              PopupMenuItem(
                  value: "dxf", child: Text(s.t("drawing_export_dxf"))),
              PopupMenuItem(
                  value: "svg", child: Text(s.t("drawing_export_svg"))),
            ],
            child: const SizedBox(
              width: 38,
              height: 34,
              child: Icon(Icons.ios_share, size: 20),
            ),
          ),
          SizedBox(
            width: 52,
            child: Text(s.t("cad_export"),
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(fontSize: 9)),
          ),
        ],
      ),
    );
  }

  Widget _dimKindMenu(BuildContext context) {
    final s = strings;
    final theme = Theme.of(context);
    final label = switch (dimKind) {
      "linear-x" => s.t("cad_dim_linear_x"),
      "linear-y" => s.t("cad_dim_linear_y"),
      _ => s.t("cad_dim_aligned"),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 1),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          PopupMenuButton<String>(
            key: const Key("cad_dim_kind_menu"),
            tooltip: s.t("cad_prop_dim_kind"),
            onSelected: onDimKind,
            itemBuilder: (_) => [
              PopupMenuItem(
                  value: "aligned", child: Text(s.t("cad_dim_aligned"))),
              PopupMenuItem(
                  value: "linear-x", child: Text(s.t("cad_dim_linear_x"))),
              PopupMenuItem(
                  value: "linear-y", child: Text(s.t("cad_dim_linear_y"))),
            ],
            child: SizedBox(
              width: 38,
              height: 34,
              child: Icon(Icons.swap_horiz,
                  size: 20, color: theme.colorScheme.primary),
            ),
          ),
          SizedBox(
            width: 52,
            child: Text(label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(fontSize: 9)),
          ),
        ],
      ),
    );
  }

  Widget _gridMenu(BuildContext context) {
    final s = strings;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 1),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          PopupMenuButton<double>(
            key: const Key("cad_grid_menu"),
            tooltip: s.t("cad_grid"),
            onSelected: onGrid,
            itemBuilder: (_) => [
              for (final g in [0.1, 0.25, 0.5, 1.0])
                PopupMenuItem(
                  value: g,
                  child: Text("$g m${g == gridM ? " ✓" : ""}",
                      textDirection: TextDirection.ltr),
                ),
            ],
            child: const SizedBox(
              width: 38,
              height: 34,
              child: Icon(Icons.grid_4x4, size: 20),
            ),
          ),
          SizedBox(
            width: 52,
            child: Text("${s.t("cad_grid")} $gridM",
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(fontSize: 9),
                textDirection: TextDirection.ltr),
          ),
        ],
      ),
    );
  }
}
