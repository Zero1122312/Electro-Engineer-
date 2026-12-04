import "package:flutter/material.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";

import "../../core/l10n/app_strings.dart";
import "../../core/lighting/luminaire_models.dart";
import "../../core/lighting/luminaire_repository.dart";
import "../../core/visuals/device_illustrations.dart";
import "../../core/visuals/visual_style.dart";
import "../calculators/widgets/number_field.dart";
import "widgets/room_fields.dart";

/// Add / edit a custom luminaire (Phase 3).
///
/// Photometry comes from a named analytic distribution or a manual
/// intensity table (cd/klm at 0..90 deg in 15 deg steps). Manual tables
/// are normalised by the engineer entering manufacturer data — the
/// values are stored as entered (cd/klm).
class LuminaireFormScreen extends ConsumerStatefulWidget {
  final Luminaire? existing;
  const LuminaireFormScreen({super.key, this.existing});

  @override
  ConsumerState<LuminaireFormScreen> createState() =>
      _LuminaireFormScreenState();
}

class _LuminaireFormScreenState extends ConsumerState<LuminaireFormScreen> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _nameEn;
  late final TextEditingController _nameAr;
  late final TextEditingController _lumens;
  late final TextEditingController _watts;
  late final TextEditingController _cct;
  late final TextEditingController _cri;
  late final TextEditingController _shr;
  late final List<TextEditingController> _tableFields;
  String _type = "custom";
  String _mounting = "surface";
  String _distribution = "cosine";
  bool _manualTable = false;
  String? _error;

  static const _tableAngles = [0, 15, 30, 45, 60, 75, 90];
  static const _types = [
    "panel", "downlight", "batten", "highbay", "street", "flood",
    "bulkhead", "emergency", "spot", "custom"
  ];
  static const _mountings = [
    "recessed", "surface", "suspended", "highbay", "wall", "pole"
  ];

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _nameEn = TextEditingController(text: e?.nameEn ?? "");
    _nameAr = TextEditingController(text: e?.nameAr ?? "");
    _lumens = TextEditingController(
        text: e != null ? e.lumens.toStringAsFixed(0) : "3000");
    _watts = TextEditingController(
        text: e != null ? e.watts.toStringAsFixed(0) : "30");
    _cct = TextEditingController(
        text: e != null ? e.cctK.toStringAsFixed(0) : "4000");
    _cri = TextEditingController(
        text: e != null ? e.cri.toStringAsFixed(0) : "80");
    _shr = TextEditingController(text: e?.shrMax.toString() ?? "1.5");
    _type = e?.luminaireType ?? "custom";
    _mounting = e?.mounting ?? "surface";
    _distribution = e?.distribution ?? "cosine";
    _manualTable = _distribution == "custom_table";
    _tableFields = [
      for (final angle in _tableAngles)
        TextEditingController(
          text: e != null
              ? e.intensityCdPerKlm(angle.toDouble()).toStringAsFixed(0)
              : "",
        )
    ];
  }

  @override
  void dispose() {
    for (final c in [
      _nameEn, _nameAr, _lumens, _watts, _cct, _cri, _shr, ..._tableFields
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save(AppStrings s) async {
    if (!_form.currentState!.validate()) return;
    final lumens = parseNum(_lumens) ?? 0;
    final watts = parseNum(_watts) ?? 0;
    if (lumens <= 0 || watts <= 0) {
      setState(() => _error = s.t("err_positive"));
      return;
    }
    final List<(double, double)> table;
    if (_manualTable) {
      table = [
        for (var i = 0; i < _tableAngles.length; i++)
          (
            _tableAngles[i].toDouble(),
            parseNum(_tableFields[i]) ?? 0,
          )
      ];
      if (table.every((e) => e.$2 == 0)) {
        setState(() => _error = s.t("err_positive"));
        return;
      }
    } else {
      table = tableForDistribution(_distribution);
    }
    final luminaire = Luminaire(
      id: widget.existing?.id ?? newCustomLuminaireId(),
      nameEn: _nameEn.text.trim(),
      nameAr: _nameAr.text.trim().isEmpty
          ? _nameEn.text.trim()
          : _nameAr.text.trim(),
      luminaireType: _type,
      lumens: lumens,
      watts: watts,
      cctK: parseNum(_cct) ?? 4000,
      cri: parseNum(_cri) ?? 80,
      distribution: _manualTable ? "custom_table" : _distribution,
      intensityTable: table,
      mounting: _mounting,
      shrMax: parseNum(_shr) ?? 1.5,
      verificationStatus: "user_defined",
      custom: true,
    );
    final notifier = ref.read(customLuminairesProvider.notifier);
    final saved = widget.existing == null
        ? await notifier.add(luminaire)
        : luminaire;
    if (widget.existing != null) await notifier.update(luminaire);
    if (mounted) Navigator.of(context).pop(saved);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.existing == null
            ? s.t("luminaire_add")
            : s.t("luminaire_edit")),
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _nameEn,
              decoration: InputDecoration(
                labelText: s.t("luminaire_name_en"),
                border: const OutlineInputBorder(),
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? s.t("err_required") : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _nameAr,
              decoration: InputDecoration(
                labelText: s.t("luminaire_name_ar"),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            VisualFrame(
              title: s.t("vis_luminaire_drawing"),
              semanticsLabel: s.t("vis_luminaire_drawing"),
              child: Center(
                child: LuminaireIllustration(
                  luminaireType: _type,
                  mounting: _mounting,
                  distribution: _manualTable ? "cosine" : _distribution,
                  cctK: parseNum(_cct) ?? 4000,
                  size: 150,
                  semanticsLabel: s.t("type_$_type"),
                ),
              ),
            ),
            const SizedBox(height: 6),
            DropdownButtonFormField<String>(
              value: _type,
              decoration: InputDecoration(
                labelText: s.t("luminaire_type"),
                border: const OutlineInputBorder(),
              ),
              items: [
                for (final type in _types)
                  DropdownMenuItem(value: type, child: Text(s.t("type_$type")))
              ],
              onChanged: (v) => setState(() => _type = v ?? "custom"),
            ),
            NumberField(
                label: s.t("lumens"),
                unit: "lm",
                controller: _lumens,
                validator: (v) => numValidator(v, s)),
            NumberField(
                label: s.t("lum_watts"),
                unit: "W",
                controller: _watts,
                validator: (v) => numValidator(v, s)),
            NumberField(
                label: s.t("luminaire_cct"),
                unit: "K",
                controller: _cct,
                validator: (v) => numValidator(v, s)),
            NumberField(
                label: s.t("luminaire_cri"),
                unit: "",
                controller: _cri,
                validator: (v) => numValidator(v, s)),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: DropdownButtonFormField<String>(
                value: _mounting,
                decoration: InputDecoration(
                  labelText: s.t("luminaire_mounting"),
                  border: const OutlineInputBorder(),
                ),
                items: [
                  for (final m in _mountings)
                    DropdownMenuItem(
                        value: m, child: Text(s.t("mount_$m")))
                ],
                onChanged: (v) => setState(() => _mounting = v ?? "surface"),
              ),
            ),
            NumberField(
                label: s.t("luminaire_shr"),
                unit: "",
                controller: _shr,
                validator: (v) => numValidator(v, s)),
            SwitchListTile(
              title: Text(s.t("luminaire_table_manual")),
              subtitle: Text(s.t("luminaire_table_hint")),
              value: _manualTable,
              onChanged: (v) => setState(() => _manualTable = v),
            ),
            if (!_manualTable)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: DropdownButtonFormField<String>(
                  value: _distribution == "custom_table"
                      ? "cosine"
                      : _distribution,
                  decoration: InputDecoration(
                    labelText: s.t("luminaire_distribution"),
                    border: const OutlineInputBorder(),
                  ),
                  items: [
                    for (final d in distributionIds.where(
                        (d) => d != "custom_table"))
                      DropdownMenuItem(value: d, child: Text(s.t("dist_$d")))
                  ],
                  onChanged: (v) =>
                      setState(() => _distribution = v ?? "cosine"),
                ),
              )
            else
              for (var i = 0; i < _tableAngles.length; i++)
                NumberField(
                  label: "I(${_tableAngles[i]}°)",
                  unit: "cd/klm",
                  controller: _tableFields[i],
                  validator: (v) => numValidator(v, s),
                ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_error!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => _save(s),
              child: Text(s.t("save")),
            ),
          ],
        ),
      ),
    );
  }
}
