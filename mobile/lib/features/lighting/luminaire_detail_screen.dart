import "dart:math";

import "package:flutter/material.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";

import "../../core/l10n/app_strings.dart";
import "../../core/lighting/luminaire_models.dart";
import "../../core/lighting/luminaire_repository.dart";
import "../../core/visuals/device_illustrations.dart";
import "../../core/visuals/visual_style.dart";
import "luminaire_form_screen.dart";
import "widgets/polar_chart.dart";

/// Luminaire detail: specifications, intensity distribution chart and
/// table. Custom luminaires can be edited/deleted from here.
class LuminaireDetailScreen extends ConsumerWidget {
  final Luminaire luminaire;
  const LuminaireDetailScreen({super.key, required this.luminaire});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final isArabic = s.t("app_title").contains("المهندس");
    final lum = luminaire;
    final theme = Theme.of(context);

    Widget row(String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(label),
              Text(value,
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(fontWeight: FontWeight.bold)),
            ],
          ),
        );

    return Scaffold(
      appBar: AppBar(
        title: Text(isArabic ? lum.nameAr : lum.nameEn),
        actions: [
          if (lum.custom) ...[
            IconButton(
              icon: const Icon(Icons.edit_outlined),
              onPressed: () async {
                final updated =
                    await Navigator.of(context).push<Luminaire>(
                  MaterialPageRoute(
                    builder: (_) => LuminaireFormScreen(existing: lum),
                  ),
                );
                if (updated != null && context.mounted) {
                  Navigator.of(context).pop();
                }
              },
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    content: Text(s.t("luminaire_delete_confirm")),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.of(ctx).pop(false),
                        child: Text(s.t("cancel")),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.of(ctx).pop(true),
                        child: Text(s.t("delete")),
                      ),
                    ],
                  ),
                );
                if (confirmed == true) {
                  await ref
                      .read(customLuminairesProvider.notifier)
                      .delete(lum.id);
                  if (context.mounted) Navigator.of(context).pop();
                }
              },
            ),
          ],
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          VisualFrame(
            title: s.t("vis_luminaire_drawing"),
            semanticsLabel: s.t("vis_luminaire_drawing"),
            child: Center(
              child: LuminaireIllustration.fromLuminaire(
                lum,
                size: 190,
                semanticsLabel: s.t("type_${lum.luminaireType}"),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  row(s.t("luminaire_type"), s.t("type_${lum.luminaireType}")),
                  row(s.t("lumens"), "${lum.lumens.toStringAsFixed(0)} lm"),
                  row(s.t("lum_watts"), "${lum.watts.toStringAsFixed(0)} W"),
                  row(s.t("luminaire_efficacy"),
                      "${lum.efficacyLmPerW.toStringAsFixed(0)} lm/W"),
                  row(s.t("luminaire_cct"), "${lum.cctK.toStringAsFixed(0)} K"),
                  row(s.t("luminaire_cri"), lum.cri.toStringAsFixed(0)),
                  row(s.t("luminaire_distribution"),
                      s.t("dist_${lum.distribution}")),
                  row(s.t("luminaire_mounting"), s.t("mount_${lum.mounting}")),
                  row(s.t("luminaire_shr"), lum.shrMax.toStringAsFixed(2)),
                  if (lum.lengthMm > 0)
                    row(
                        "L×W×H",
                        "${lum.lengthMm.toStringAsFixed(0)}×${lum.widthMm.toStringAsFixed(0)}×${lum.heightMm.toStringAsFixed(0)} mm"),
                  row("I(0°)", "${lum.intensityCd(0).toStringAsFixed(0)} cd"),
                ],
              ),
            ),
          ),
          if (lum.photometry != null) ...[
            const SizedBox(height: 12),
            Card(
              key: const Key("manufacturer_file_section"),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.verified_outlined, size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            s.t("photometry_manufacturer_file"),
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ..._manufacturerRows(s, lum, row),
                    const SizedBox(height: 8),
                    Text(s.t("warn_manufacturer_file"),
                        style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(s.t("photometry_polar_c0"),
                style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            PhotometryPolarChart(
              luminaire: lum,
              semanticsLabel: s.t("photometry_polar_c0"),
            ),
          ],
          const SizedBox(height: 12),
          Text(s.t("luminaire_distribution"),
              style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          SizedBox(
            height: 160,
            child: CustomPaint(
              painter: _IntensityPainter(
                luminaire: lum,
                color: theme.colorScheme.primary,
                axisColor: theme.colorScheme.outline,
              ),
              size: Size.infinite,
            ),
          ),
          const SizedBox(height: 4),
          Text("I(θ) cd/klm — θ: 0°…90°",
              textDirection: TextDirection.ltr,
              style: theme.textTheme.bodySmall),
          const SizedBox(height: 12),
          Text(s.t("vis_polar_chart"), style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          LuminairePolarChart(
            luminaire: lum,
            semanticsLabel: s.t("vis_polar_chart"),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (angle, value) in lum.intensityTable)
                Chip(
                  label: Text(
                      "${angle.toStringAsFixed(0)}°: ${value.toStringAsFixed(0)}",
                      textDirection: TextDirection.ltr),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.info_outline, size: 16),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  lum.custom
                      ? s.t("luminaire_custom")
                      : s.t("luminaire_typical_note"),
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ],
          ),
          if ((isArabic ? lum.noteAr : lum.noteEn).isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(isArabic ? lum.noteAr : lum.noteEn,
                style: theme.textTheme.bodySmall),
          ],
        ],
      ),
    );
  }

  List<Widget> _manufacturerRows(
    AppStrings s,
    Luminaire lum,
    Widget Function(String, String) row,
  ) {
    final p = lum.photometry!;
    final json = p.toJson();
    String textOf(List<String> keys) {
      for (final k in keys) {
        final v = json[k];
        if (v != null && "$v".isNotEmpty) return "$v";
      }
      return "—";
    }

    final sourceFile = p.sourceFile.isNotEmpty
        ? p.sourceFile
        : textOf(const ["source_file", "filename", "source"]);

    final total = p.totalFluxLm;
    String pct(double v) =>
        total > 0 ? " (${(v / total * 100).toStringAsFixed(0)}%)" : "";
    return [
      row(s.t("photometry_format"), p.format),
      row(s.t("photometry_source_file"), sourceFile),
      if (p.manufacturer.isNotEmpty)
        row(s.t("photometry_manufacturer"), p.manufacturer),
      row(s.t("photometry_symmetry"), p.symmetry),
      row(
        s.t("photometry_planes"),
        "${p.horizontalAnglesDeg.length} × ${p.verticalAnglesDeg.length}",
      ),
      row(s.t("photometry_flux_total"), "${total.toStringAsFixed(0)} lm"),
      row(
        s.t("photometry_flux_down"),
        "${p.downwardFluxLm.toStringAsFixed(0)} lm${pct(p.downwardFluxLm)}",
      ),
      row(
        s.t("photometry_flux_up"),
        "${p.upwardFluxLm.toStringAsFixed(0)} lm${pct(p.upwardFluxLm)}",
      ),
      row(s.t("photometry_lamp_lumens"),
          "${p.lampLumens.toStringAsFixed(0)} lm"),
      row(s.t("photometry_input_watts"),
          "${p.inputWatts.toStringAsFixed(1)} W"),
      if (p.lorlPct != null)
        row(s.t("photometry_lorl"), "${p.lorlPct!.toStringAsFixed(1)} %"),
      row(s.t("photometry_i0"),
          "${lum.intensityCdPhi(0, 0).toStringAsFixed(0)} cd"),
    ];
  }
}

class _IntensityPainter extends CustomPainter {
  final Luminaire luminaire;
  final Color color;
  final Color axisColor;

  _IntensityPainter({
    required this.luminaire,
    required this.color,
    required this.axisColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 30.0;
    const bottomPad = 16.0;
    final plotW = size.width - leftPad - 6;
    final plotH = size.height - bottomPad - 6;
    if (plotW <= 0 || plotH <= 0) return;
    final table = luminaire.intensityTable;
    final maxI = table.map((e) => e.$2).reduce(max);
    double px(double angle) => leftPad + angle / 90 * plotW;
    double py(double v) => 6 + plotH - v / maxI * plotH;

    final axis = Paint()
      ..color = axisColor
      ..strokeWidth = 1;
    canvas.drawLine(
        const Offset(leftPad, 6), Offset(leftPad, 6 + plotH), axis);
    canvas.drawLine(Offset(leftPad, 6 + plotH),
        Offset(leftPad + plotW, 6 + plotH), axis);

    final path = Path();
    for (var i = 0; i < table.length; i++) {
      final p = Offset(px(table[i].$1), py(table[i].$2));
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    final fill = Path.from(path)
      ..lineTo(px(table.last.$1), 6 + plotH)
      ..lineTo(px(table.first.$1), 6 + plotH)
      ..close();
    canvas.drawPath(fill, Paint()..color = color.withValues(alpha: 0.18));
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_IntensityPainter old) => old.luminaire != luminaire;
}
