import "dart:math";

import "package:flutter/material.dart";

import "../../../core/l10n/app_strings.dart";
import "../../../core/visuals/device_illustrations.dart";
import "../../../core/visuals/visual_style.dart";
import "panel_front_layout.dart";

/// Graphical panel front elevation: enclosure, incomer, busbar, DIN
/// rows, breaker glyphs per circuit, phase colours and spare ways.
///
/// Tapping a breaker calls [onCircuitTap] with the circuit index: the
/// editor opens the circuit editor, the results screen opens the
/// circuit detail sheet.
class PanelFront extends StatelessWidget {
  final PanelFrontLayout layout;
  final AppStrings strings;
  final ValueChanged<int>? onCircuitTap;
  final bool compact;
  final bool showLegend;

  const PanelFront({
    super.key,
    required this.layout,
    required this.strings,
    this.onCircuitTap,
    this.compact = false,
    this.showLegend = true,
  });

  @override
  Widget build(BuildContext context) {
    final palette = VisualPalette.of(context);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final available = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : layout.modulesPerRow * 28.0;
          final minModule = compact ? 14.0 : 27.0;
          final moduleW = max(minModule, available / layout.modulesPerRow);
          final contentW = moduleW * layout.modulesPerRow;
          final moduleH = compact ? 32.0 : 62.0;
          final content = SizedBox(
            width: contentW,
            child: _PanelFrontContent(
              layout: layout,
              strings: strings,
              palette: palette,
              moduleW: moduleW,
              moduleH: moduleH,
              compact: compact,
              showLegend: showLegend,
              onCircuitTap: onCircuitTap,
            ),
          );
          if (contentW <= available + 1) return content;
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: content,
          );
        },
      ),
    );
  }
}

/// Small panel-front thumbnail for the saved-panels list.
class PanelFrontThumbnail extends StatelessWidget {
  final PanelFrontLayout layout;
  final AppStrings strings;
  final double width;
  final double height;

  const PanelFrontThumbnail({
    super.key,
    required this.layout,
    required this.strings,
    this.width = 76,
    this.height = 58,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: strings.t("vis_panel_front"),
      child: SizedBox(
        width: width,
        height: height,
        child: FittedBox(
          fit: BoxFit.contain,
          child: SizedBox(
            width: 280,
            child: PanelFront(
              layout: layout,
              strings: strings,
              compact: true,
              showLegend: false,
            ),
          ),
        ),
      ),
    );
  }
}

class _PanelFrontContent extends StatelessWidget {
  final PanelFrontLayout layout;
  final AppStrings strings;
  final VisualPalette palette;
  final double moduleW;
  final double moduleH;
  final bool compact;
  final bool showLegend;
  final ValueChanged<int>? onCircuitTap;

  const _PanelFrontContent({
    required this.layout,
    required this.strings,
    required this.palette,
    required this.moduleW,
    required this.moduleH,
    required this.compact,
    required this.showLegend,
    required this.onCircuitTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.surface,
        border: Border.all(color: palette.text, width: compact ? 1 : 1.6),
        borderRadius: BorderRadius.circular(compact ? 6 : 10),
      ),
      child: Padding(
        padding: EdgeInsets.all(compact ? 5 : 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    layout.panelName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      fontSize: compact ? 10 : null,
                    ),
                  ),
                ),
                if (!compact)
                  Text(
                    [
                      if (layout.ikKa != null)
                        "Ik ${layout.ikKa!.toStringAsFixed(1)} kA",
                      if (layout.busbarA != null)
                        "${layout.busbarA!.toStringAsFixed(0)} A",
                    ].join(" · "),
                    textDirection: TextDirection.ltr,
                    style: theme.textTheme.bodySmall,
                  ),
              ],
            ),
            SizedBox(height: compact ? 4 : 8),
            Center(
              child: Column(
                children: [
                  BreakerGlyph(
                    family: layout.incoming.family,
                    label: layout.incoming.label,
                    phase: layout.incoming.phases == 3 ? "L1" : "L1",
                    ok: layout.incoming.ok,
                    width: layout.incoming.modules * moduleW,
                    height: compact ? 30 : 56,
                    semanticsLabel: strings.t("vis_incomer"),
                  ),
                  if (!compact)
                    Text(
                      strings.t("vis_incomer"),
                      style: theme.textTheme.bodySmall,
                    ),
                ],
              ),
            ),
            SizedBox(height: compact ? 4 : 8),
            _Busbar(palette: palette, compact: compact),
            SizedBox(height: compact ? 4 : 8),
            for (var r = 0; r < layout.rows.length; r++) ...[
              _DinRow(
                rowIndex: r,
                devices: layout.rows[r],
                moduleW: moduleW,
                moduleH: moduleH,
                compact: compact,
                palette: palette,
                strings: strings,
                onCircuitTap: onCircuitTap,
              ),
              if (r < layout.rows.length - 1) SizedBox(height: compact ? 3 : 7),
            ],
            if (showLegend && !compact) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 10,
                runSpacing: 6,
                children: [
                  _LegendDot(label: "L1", color: palette.phase("L1")),
                  _LegendDot(label: "L2", color: palette.phase("L2")),
                  _LegendDot(label: "L3", color: palette.phase("L3")),
                  _LegendDot(label: "N", color: palette.phase("N")),
                  _LegendDot(label: "PE", color: palette.phase("PE")),
                  _LegendDot(
                      label: strings.t("vis_spare_way"),
                      color: palette.outline),
                  _LegendDot(
                      label: strings.t("vis_failed"), color: palette.error),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Busbar extends StatelessWidget {
  final VisualPalette palette;
  final bool compact;
  const _Busbar({required this.palette, required this.compact});

  @override
  Widget build(BuildContext context) {
    final phases = ["L1", "L2", "L3", "N", "PE"];
    return Row(
      children: [
        for (final phase in phases) ...[
          Expanded(
            child: Container(
              height: compact ? 5 : 8,
              decoration: BoxDecoration(
                color: palette.phase(phase),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          if (phase != "PE") const SizedBox(width: 3),
        ],
      ],
    );
  }
}

class _DinRow extends StatelessWidget {
  final int rowIndex;
  final List<PanelFrontDevice> devices;
  final double moduleW;
  final double moduleH;
  final bool compact;
  final VisualPalette palette;
  final AppStrings strings;
  final ValueChanged<int>? onCircuitTap;

  const _DinRow({
    required this.rowIndex,
    required this.devices,
    required this.moduleW,
    required this.moduleH,
    required this.compact,
    required this.palette,
    required this.strings,
    required this.onCircuitTap,
  });

  @override
  Widget build(BuildContext context) {
    final showNames = !compact;
    final rowH = moduleH + (showNames ? 18 : 4);
    return SizedBox(
      height: rowH,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: moduleH * 0.18,
            child: Container(
                height: 2, color: palette.outline.withValues(alpha: 0.55)),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: moduleH * 0.82,
            child: Container(
                height: 2, color: palette.outline.withValues(alpha: 0.55)),
          ),
          for (final device in devices)
            Positioned(
              left: device.slotStart * moduleW + 1,
              top: 0,
              width: device.modules * moduleW - 2,
              height: rowH,
              child: _PanelDevice(
                device: device,
                moduleH: moduleH,
                compact: compact,
                palette: palette,
                strings: strings,
                onTap: device.circuitIndex == null
                    ? null
                    : () => onCircuitTap?.call(device.circuitIndex!),
              ),
            ),
        ],
      ),
    );
  }
}

class _PanelDevice extends StatelessWidget {
  final PanelFrontDevice device;
  final double moduleH;
  final bool compact;
  final VisualPalette palette;
  final AppStrings strings;
  final VoidCallback? onTap;

  const _PanelDevice({
    required this.device,
    required this.moduleH,
    required this.compact,
    required this.palette,
    required this.strings,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    if (device.isSpare) {
      return Semantics(
        label: strings.t("vis_spare_way"),
        child: Container(
          height: moduleH,
          decoration: BoxDecoration(
            color: palette.surfaceMuted.withValues(alpha: 0.35),
            border: Border.all(color: palette.outline.withValues(alpha: 0.6)),
            borderRadius: BorderRadius.circular(3),
          ),
          child: Center(
            child: Text(
              compact ? "—" : strings.t("vis_spare_way"),
              maxLines: 1,
              overflow: TextOverflow.clip,
              style: TextStyle(
                  fontSize: compact ? 7 : 8, color: palette.mutedText),
            ),
          ),
        ),
      );
    }

    final glyph = Stack(
      children: [
        BreakerGlyph(
          family: device.family,
          label: device.label,
          phase: device.phases == 3 ? "L1" : device.phase,
          ok: device.ok,
          width: double.infinity,
          height: moduleH,
          semanticsLabel: "${device.name} ${device.label} ${device.phase}",
        ),
        if (device.phases == 3)
          Positioned(
            left: 2,
            right: 2,
            top: 2,
            child: Row(
              children: [
                Expanded(
                    child: Container(height: 4, color: palette.phase("L1"))),
                Expanded(
                    child: Container(height: 4, color: palette.phase("L2"))),
                Expanded(
                    child: Container(height: 4, color: palette.phase("L3"))),
              ],
            ),
          ),
      ],
    );

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: moduleH, child: glyph),
        if (!compact)
          SizedBox(
            height: 16,
            child: Text(
              device.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 8.5, color: palette.mutedText),
            ),
          ),
      ],
    );

    if (onTap == null) return content;
    return Semantics(
      button: true,
      label: "${device.name} ${device.label} ${device.phase}",
      child: Tooltip(
        message: "${device.name} · ${device.label}",
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(4),
          child: content,
        ),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  final String label;
  final Color color;
  const _LegendDot({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 4),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}
