import "dart:convert";

import "package:file_picker/file_picker.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:material_ui/material_ui.dart";

import "../../core/calc/calc_result.dart";
import "../../core/calc/photometry.dart";
import "../../core/l10n/app_strings.dart";
import "../../core/lighting/luminaire_models.dart";
import "../../core/lighting/luminaire_repository.dart";
import "../../core/visuals/visual_style.dart";
import "../calculators/widgets/number_field.dart";
import "widgets/polar_chart.dart";

/// Manufacturer photometry import (Phase 13): paste an IES/LDT file,
/// preview the parsed photometry, then save it as a custom luminaire
/// carrying the manufacturer data. Phase 16 adds a file picker
/// (.ies/.ldt) feeding the same import flow; paste text plus two
/// synthetic samples remain as fallback.
class PhotometryImportScreen extends ConsumerStatefulWidget {
  const PhotometryImportScreen({super.key});

  @override
  ConsumerState<PhotometryImportScreen> createState() =>
      _PhotometryImportScreenState();
}

class _PhotometryImportScreenState
    extends ConsumerState<PhotometryImportScreen> {
  final _text = TextEditingController();
  final _filename = TextEditingController();
  final _watts = TextEditingController();
  PhotometryData? _photo;
  CalcResult? _result;
  Luminaire? _previewLuminaire;
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _text.dispose();
    _filename.dispose();
    _watts.dispose();
    super.dispose();
  }

  void _loadSample(String text, String filename) {
    setState(() {
      _text.text = text;
      _filename.text = filename;
    });
    _parse();
  }

  /// Phase 16: pick an .ies/.ldt file and load its text into the
  /// same parse/import flow as pasted text.
  Future<void> _pickFile() async {
    final s = ref.read(stringsProvider);
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ["ies", "ldt"],
      );
      if (file == null || !mounted) return;
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      String text;
      try {
        text = utf8.decode(bytes);
      } on FormatException {
        text = latin1.decode(bytes);
      }
      setState(() {
        _text.text = text;
        _filename.text = file.name;
      });
      _parse();
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = s.t("file_pick_failed"));
    }
  }

  void _parse() {
    final s = ref.read(stringsProvider);
    try {
      final photo = parsePhotometry(_text.text, filename: _filename.text.trim());
      // The import calculation needs watts; when the file carries none
      // and no override is entered yet, still preview the photometry
      // (the watts field below completes the import).
      CalcResult? result;
      try {
        result = calculatePhotometryImport(
          text: _text.text,
          filename: _filename.text.trim(),
          wattsOverride: parseNum(_watts),
        );
      } on CalcValidationException {
        result = null;
      }
      Luminaire? preview;
      try {
        final override = parseNum(_watts);
        final previewPhoto = photo.inputWatts > 0
            ? photo
            : photo.copyWith(
                inputWatts: (override != null && override > 0) ? override : 1);
        preview = photometryToLuminaire(previewPhoto);
      } catch (_) {
        preview = null;
      }
      setState(() {
        _photo = photo;
        _result = result;
        _previewLuminaire = preview;
        _error = null;
      });
    } on CalcValidationException catch (e) {
      setState(() {
        _photo = null;
        _result = null;
        _previewLuminaire = null;
        _error = "${s.t(e.messageKey)} (${e.field}) — ${e.message}";
      });
    }
  }

  Future<void> _save() async {
    final s = ref.read(stringsProvider);
    final photo = _photo;
    if (photo == null) return;
    final override = parseNum(_watts);
    if (photo.inputWatts <= 0 && (override == null || override <= 0)) {
      setState(() => _error = s.t("photometry_watts_hint"));
      return;
    }
    setState(() => _saving = true);
    try {
      final result = calculatePhotometryImport(
        text: _text.text,
        filename: _filename.text.trim(),
        wattsOverride: override,
      );
      final raw = result.details["luminaire"];
      if (raw is! Map) {
        throw const CalcValidationException(
            "luminaire", "err_required", "Import produced no luminaire");
      }
      final luminaire =
          Luminaire.fromJson(Map<String, dynamic>.from(raw));
      final saved =
          await ref.read(customLuminairesProvider.notifier).add(luminaire);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.t("photometry_saved"))),
      );
      Navigator.of(context).pop(saved);
    } on CalcValidationException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = "${s.t(e.messageKey)} (${e.field}) — ${e.message}";
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final theme = Theme.of(context);
    final palette = VisualPalette.of(context);
    final photo = _photo;
    final result = _result;

    Widget row(String label, String value, {Key? key}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(child: Text(label)),
              Text(
                value,
                key: key,
                textDirection: TextDirection.ltr,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ],
          ),
        );

    return Scaffold(
      appBar: AppBar(title: Text(s.t("photometry_import"))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  key: const Key("photometry_sample_ies"),
                  onPressed: () =>
                      _loadSample(sampleIes, "synthetic_sample.ies"),
                  child: Text(s.t("photometry_load_ies")),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  key: const Key("photometry_sample_ldt"),
                  onPressed: () =>
                      _loadSample(sampleLdt, "synthetic_sample.ldt"),
                  child: Text(s.t("photometry_load_ldt")),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          FilledButton.tonalIcon(
            key: const Key("photometry_pick_file"),
            icon: const Icon(Icons.folder_open_outlined),
            label: Text(s.t("photometry_pick_file")),
            onPressed: _pickFile,
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _filename,
            decoration: InputDecoration(
              labelText: s.t("photometry_filename"),
              border: const OutlineInputBorder(),
            ),
            textDirection: TextDirection.ltr,
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key("photometry_text"),
            controller: _text,
            minLines: 6,
            maxLines: 12,
            decoration: InputDecoration(
              hintText: s.t("photometry_paste_hint"),
              border: const OutlineInputBorder(),
              alignLabelWithHint: true,
            ),
            textDirection: TextDirection.ltr,
            style: const TextStyle(fontFamily: "monospace", fontSize: 11),
          ),
          const SizedBox(height: 12),
          FilledButton(
            key: const Key("photometry_parse"),
            onPressed: _parse,
            child: Text(s.t("photometry_parse")),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                _error!,
                key: const Key("photometry_error"),
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          if (photo != null) ...[
            const SizedBox(height: 16),
            Card(
              key: const Key("photometry_preview"),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.t("photometry_preview"),
                        style: theme.textTheme.titleMedium),
                    const SizedBox(height: 8),
                    row(s.t("photometry_manufacturer"),
                        photo.manufacturer.isEmpty ? "—" : photo.manufacturer),
                    row(s.t("photometry_name"),
                        photo.name.isEmpty ? "—" : photo.name),
                    row(s.t("photometry_format"), photo.format),
                    row(s.t("photometry_symmetry"), photo.symmetry),
                    row(
                      s.t("photometry_planes"),
                      "${photo.horizontalAnglesDeg.length} × ${photo.verticalAnglesDeg.length}",
                    ),
                    row(
                      s.t("photometry_flux_total"),
                      "${photo.totalFluxLm.toStringAsFixed(0)} lm",
                      key: const Key("photometry_total_flux"),
                    ),
                    row(s.t("photometry_flux_down"),
                        "${photo.downwardFluxLm.toStringAsFixed(0)} lm"),
                    row(s.t("photometry_flux_up"),
                        "${photo.upwardFluxLm.toStringAsFixed(0)} lm"),
                    row(s.t("photometry_lamp_lumens"),
                        "${photo.lampLumens.toStringAsFixed(0)} lm"),
                    row(s.t("photometry_input_watts"),
                        "${photo.inputWatts.toStringAsFixed(1)} W"),
                    if (photo.lorlPct != null)
                      row(s.t("photometry_lorl"),
                          "${photo.lorlPct!.toStringAsFixed(1)} %"),
                    if (result?.values["i0_cd"] != null)
                      row(s.t("photometry_i0"),
                          "${result!.values["i0_cd"]!.toStringAsFixed(0)} cd"),
                    if (result?.values["efficacy_lm_per_w"] != null)
                      row(
                        s.t("luminaire_efficacy"),
                        "${result!.values["efficacy_lm_per_w"]!.toStringAsFixed(0)} lm/W",
                      ),
                    const SizedBox(height: 10),
                    Text(s.t("photometry_flux_split"),
                        style: theme.textTheme.titleSmall),
                    const SizedBox(height: 6),
                    _FluxSplitBar(
                      downLm: photo.downwardFluxLm,
                      upLm: photo.upwardFluxLm,
                      downLabel: s.t("photometry_flux_down"),
                      upLabel: s.t("photometry_flux_up"),
                      downColor: palette.primary,
                      upColor: palette.warning,
                    ),
                    for (final w in result?.warningKeys ?? const <String>[])
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(Icons.warning_amber,
                                size: 16, color: Colors.orange),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(s.t(w),
                                  style: theme.textTheme.bodySmall),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (_previewLuminaire != null) ...[
              const SizedBox(height: 12),
              Text(s.t("photometry_polar_c0"),
                  style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              PhotometryPolarChart(
                luminaire: _previewLuminaire!,
                semanticsLabel: s.t("photometry_polar_c0"),
              ),
              const SizedBox(height: 8),
              Text(s.t("photometry_intensity_chart"),
                  style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              EngineeringLineChart(
                series: [
                  LineSeries(
                    points: photometryIntensityPoints(_previewLuminaire!),
                    color: palette.primary,
                    fill: true,
                    label: "I",
                  ),
                ],
                xLabel: "γ°",
                yLabel: "cd",
                minX: 0,
                maxX: 180,
                semanticsLabel: s.t("photometry_intensity_chart"),
              ),
            ],
            const SizedBox(height: 12),
            if (photo.inputWatts <= 0)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.warning_amber,
                        size: 16, color: Colors.orange),
                    const SizedBox(width: 6),
                    Expanded(child: Text(s.t("photometry_watts_hint"))),
                  ],
                ),
              ),
            NumberField(
              label: s.t("photometry_watts_override"),
              unit: "W",
              controller: _watts,
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              key: const Key("photometry_save"),
              icon: const Icon(Icons.save),
              label: Text(s.t("photometry_save")),
              onPressed: _saving ? null : _save,
            ),
          ],
        ],
      ),
    );
  }
}

class _FluxSplitBar extends StatelessWidget {
  final double downLm;
  final double upLm;
  final String downLabel;
  final String upLabel;
  final Color downColor;
  final Color upColor;

  const _FluxSplitBar({
    required this.downLm,
    required this.upLm,
    required this.downLabel,
    required this.upLabel,
    required this.downColor,
    required this.upColor,
  });

  @override
  Widget build(BuildContext context) {
    final total = downLm + upLm;
    final downFrac = total > 0 ? (downLm / total).clamp(0.0, 1.0) : 0.5;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
            height: 18,
            child: Row(
              children: [
                Expanded(
                  flex: (downFrac * 1000).round().clamp(1, 999),
                  child: Container(color: downColor),
                ),
                Expanded(
                  flex: ((1 - downFrac) * 1000).round().clamp(1, 999),
                  child: Container(color: upColor),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              "$downLabel ${(downFrac * 100).toStringAsFixed(0)}%",
              style: theme.textTheme.bodySmall,
            ),
            Text(
              "$upLabel ${((1 - downFrac) * 100).toStringAsFixed(0)}%",
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ],
    );
  }
}
