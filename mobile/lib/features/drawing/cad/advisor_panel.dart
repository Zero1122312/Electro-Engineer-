/// Phase 16 lighting advisor panel: binds the selected room +
/// selected luminaire to lightingAdvisorCalc, shows the verdict,
/// margins, findings and computed fixes, and applies a fix layout
/// to the plan. Shared advisor helpers (alternatives ordering,
/// rows/cols derivation, room advisor run) also feed the rooms
/// list status chips.
library;

import "dart:async";

import "package:material_ui/material_ui.dart";

import "../../../core/calc/calc_result.dart";
import "../../../core/calc/drawing.dart";
import "../../../core/calc/lighting_advisor.dart";
import "../../../core/l10n/app_strings.dart";
import "../../../core/lighting/luminaire_models.dart";
import "../../../core/lighting/luminaire_repository.dart";
import "../../../core/lighting/luminaire_seed.dart";
import "lighting_report_pdf.dart";

/// Alternatives for the advisor: same-category Philips first, then
/// other Philips, then generic/imported; capped at 12, chosen
/// luminaire excluded. Stable within each group.
List<Luminaire> advisorAlternativesFor(
    Luminaire chosen, List<Luminaire> all) {
  int rank(Luminaire l) {
    if (l.brand == "philips" && l.luminaireType == chosen.luminaireType) {
      return 0;
    }
    if (l.brand == "philips") return 1;
    return 2;
  }

  final indexed = <(int, Luminaire)>[
    for (var i = 0; i < all.length; i++)
      if (all[i].id != chosen.id) (i, all[i])
  ]..sort((a, b) {
      final r = rank(a.$2).compareTo(rank(b.$2));
      return r != 0 ? r : a.$1.compareTo(b.$1);
    });
  return [for (final e in indexed.take(12)) e.$2];
}

/// Derive (rows, cols) of the chosen luminaire's placed devices in
/// a room by clustering coordinates (tolerance 0.05 m): rows =
/// distinct y clusters, cols = distinct x clusters. Null when the
/// room has no luminaire devices of the chosen model (the advisor
/// then starts from the lumen method).
(int, int)? deriveAdvisorRowsCols(
    List<PlanDevice> roomDevices, String luminaireId) {
  final devs = roomDevices
      .where((d) =>
          d.kind == "luminaire" &&
          (d.luminaire?.id ?? d.luminaireId ?? "") == luminaireId)
      .toList();
  if (devs.isEmpty) return null;
  int clusters(List<double> values) {
    final sorted = [...values]..sort();
    var count = 0;
    double? representative;
    for (final v in sorted) {
      if (representative == null || (v - representative).abs() > 0.05) {
        count++;
        representative = v;
      }
    }
    return count;
  }

  return (
    clusters([for (final d in devs) d.y]),
    clusters([for (final d in devs) d.x]),
  );
}

/// Run the advisor for one room + luminaire with the editor's
/// conventions: polygon rooms pass their traced points (absolute),
/// rect rooms pass length/width; the space type supplies UGR/Ra
/// requirements while the room's edited target lux / U0 win.
CalcResult runRoomAdvisor({
  required PlanRoom room,
  required Luminaire luminaire,
  required List<Luminaire> allLuminaires,
  required List<PlanDevice> devices,
  double maintenanceFactor = 0.8,
  String reflectanceSet = "70/50/20",
  int? rowsOverride,
  int? colsOverride,
  bool withAlternatives = true,
}) {
  final roomDevices =
      devices.where((d) => d.roomId == room.id).toList();
  final derived = deriveAdvisorRowsCols(roomDevices, luminaire.id);
  final spaceType = spaceTypes.any((s) => s.id == room.useType)
      ? room.useType
      : null;
  return lightingAdvisorCalc(
    lengthM: room.polygon == null ? room.lengthM : null,
    widthM: room.polygon == null ? room.widthM : null,
    points: room.polygon,
    ceilingHeightM: room.ceilingHeightM,
    workingPlaneHeightM: room.workingPlaneHeightM,
    luminaire: luminaire,
    alternatives:
        withAlternatives ? advisorAlternativesFor(luminaire, allLuminaires) : const [],
    spaceType: spaceType,
    targetLux: room.targetLux,
    u0Target: room.u0Target,
    rows: rowsOverride ?? derived?.$1,
    cols: colsOverride ?? derived?.$2,
    maintenanceFactor: maintenanceFactor,
    reflectanceSet: reflectanceSet,
  );
}

/// Bbox-normalised luminaire positions of a suggestion layout:
/// re-runs the advisor with the suggestion's rows/cols + model so
/// details.positions describes exactly the layout to place
/// (polygon filtering included).
List<(double, double)> advisorSuggestionPositions({
  required PlanRoom room,
  required Luminaire luminaire,
  required List<Luminaire> allLuminaires,
  required List<PlanDevice> devices,
  required int rows,
  required int cols,
  double maintenanceFactor = 0.8,
  String reflectanceSet = "70/50/20",
}) {
  final result = runRoomAdvisor(
    room: room,
    luminaire: luminaire,
    allLuminaires: allLuminaires,
    devices: devices,
    maintenanceFactor: maintenanceFactor,
    reflectanceSet: reflectanceSet,
    rowsOverride: rows,
    colsOverride: cols,
    withAlternatives: false,
  );
  return [
    for (final p in (result.details["positions"] as List? ?? const []))
      (((p as List)[0] as num).toDouble(), (p[1] as num).toDouble())
  ];
}

String advisorVerdictOf(CalcResult result) =>
    "${result.details["verdict"] ?? "pass"}";

List<Map<String, dynamic>> advisorSuggestionsOf(CalcResult result) => [
      for (final e in (result.details["suggestions"] as List? ?? const []))
        Map<String, dynamic>.from(e as Map)
    ];

List<String> advisorFindingsOf(CalcResult result) => [
      for (final e in (result.details["findings"] as List? ?? const [])) "$e"
    ];

Color advisorVerdictColor(String verdict) => switch (verdict) {
      "pass" => Colors.green.shade700,
      "overlit" => Colors.amber.shade800,
      "need_more" => Colors.deepOrange.shade700,
      _ => Colors.red.shade700,
    };

/// Advisor panel bound to the editor's selected room + luminaire.
/// Recomputes (debounced ~300 ms) after room/model/device changes.
class AdvisorPanel extends StatefulWidget {
  final AppStrings strings;
  final PlanRoom? room;
  final Luminaire? luminaire;
  final List<Luminaire> luminaires;
  final List<PlanDevice> devices;

  /// Apply a suggestion layout: the editor removes the room's
  /// luminaire devices and places [positions] (bbox-normalised,
  /// offset by room.x/room.y there) with [luminaire].
  final void Function(
      PlanRoom room, Luminaire luminaire, List<(double, double)> positions)
      onApply;

  const AdvisorPanel({
    super.key,
    required this.strings,
    required this.room,
    required this.luminaire,
    required this.luminaires,
    required this.devices,
    required this.onApply,
  });

  @override
  State<AdvisorPanel> createState() => _AdvisorPanelState();
}

class _AdvisorPanelState extends State<AdvisorPanel> {
  final _mfController = TextEditingController(text: "0.8");
  double _mf = 0.8;
  String _reflectance = "70/50/20";

  /// Collapsible body: expanded by default on tall viewports,
  /// header-only on short (phone) viewports so the canvas keeps
  /// its height; the header toggle overrides either way.
  bool? _expandedOverride;

  bool _expanded(BuildContext context) =>
      _expandedOverride ?? MediaQuery.sizeOf(context).height >= 880;
  CalcResult? _result;
  String? _errorText;
  String _computedSignature = "";
  bool _scheduled = false;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    _mfController.dispose();
    super.dispose();
  }

  String get _signature {
    final room = widget.room;
    final lum = widget.luminaire;
    if (room == null || lum == null) return "none";
    final devs = widget.devices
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
      _mf,
      _reflectance,
    ].join("#");
  }

  void _ensureComputed() {
    final sig = _signature;
    if (sig == _computedSignature || _scheduled) return;
    _scheduled = true;
    if (_result == null && _errorText == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _compute(sig));
    } else {
      _timer?.cancel();
      _timer = Timer(const Duration(milliseconds: 300), () => _compute(sig));
    }
  }

  void _compute(String sig) {
    _scheduled = false;
    if (!mounted) return;
    final room = widget.room;
    final lum = widget.luminaire;
    if (room == null || lum == null) {
      setState(() {
        _result = null;
        _errorText = null;
        _computedSignature = sig;
      });
      return;
    }
    try {
      final result = runRoomAdvisor(
        room: room,
        luminaire: lum,
        allLuminaires: widget.luminaires,
        devices: widget.devices,
        maintenanceFactor: _mf,
        reflectanceSet: _reflectance,
      );
      setState(() {
        _result = result;
        _errorText = null;
        _computedSignature = sig;
      });
    } on CalcValidationException catch (e) {
      setState(() {
        _result = null;
        _errorText = e.field == "target_lux"
            ? widget.strings.t("advisor_no_target")
            : "${widget.strings.t("advisor_error")}: ${e.message}";
        _computedSignature = sig;
      });
    }
  }

  void _apply(Map<String, dynamic> suggestion) {
    final room = widget.room;
    final chosen = widget.luminaire;
    if (room == null || chosen == null) return;
    final sugLum =
        findLuminaire(widget.luminaires, "${suggestion["luminaire_id"]}") ??
            chosen;
    final rows = (suggestion["rows"] as num?)?.toInt() ?? 1;
    final cols = (suggestion["cols"] as num?)?.toInt() ?? 1;
    try {
      final positions = advisorSuggestionPositions(
        room: room,
        luminaire: sugLum,
        allLuminaires: widget.luminaires,
        devices: widget.devices,
        rows: rows,
        cols: cols,
        maintenanceFactor: _mf,
        reflectanceSet: _reflectance,
      );
      widget.onApply(room, sugLum, positions);
    } on CalcValidationException catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("${widget.strings.t("advisor_error")}: ${e.message}")));
    }
  }

  Future<void> _report() async {
    final room = widget.room;
    final lum = widget.luminaire;
    final result = _result;
    if (room == null || lum == null || result == null) return;
    try {
      await shareLightingReportPdf(
        room: room,
        luminaire: lum,
        advisor: result,
        strings: widget.strings,
        alternatives: advisorAlternativesFor(lum, widget.luminaires),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(widget.strings.t("advisor_error"))));
    }
  }

  @override
  Widget build(BuildContext context) {
    _ensureComputed();
    final s = widget.strings;
    final theme = Theme.of(context);
    final room = widget.room;
    final lum = widget.luminaire;
    final result = _result;
    final isArabic = s.t("app_title").contains("المهندس");

    Widget metric(String label, String value,
        {String? sub, bool? pass, String? margin}) {
      final color = pass == null
          ? theme.colorScheme.outline
          : pass
              ? Colors.green.shade700
              : Colors.red.shade700;
      return Container(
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
            Row(mainAxisSize: MainAxisSize.min, children: [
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
              ],
            ]),
            if (sub != null)
              Text(sub,
                  style: theme.textTheme.labelSmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            if (margin != null)
              Text("${s.t("advisor_margin")}: $margin",
                  style: theme.textTheme.labelSmall
                      ?.copyWith(color: color),
                  textDirection: TextDirection.ltr),
          ],
        ),
      );
    }

    final verdict = result == null ? null : advisorVerdictOf(result);
    final v = result?.values ?? const <String, double>{};
    double val(String key) => v[key] ?? 0;

    final expanded = _expanded(context);
    final viewportH = MediaQuery.sizeOf(context).height;
    return Container(
      key: const Key("advisor_panel"),
      constraints: BoxConstraints(
          maxHeight: expanded ? (viewportH * 0.25).clamp(160.0, 300.0) : 64),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        border: Border(top: BorderSide(color: theme.dividerColor)),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(Icons.psychology_outlined,
                  size: 18, color: theme.colorScheme.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  "${s.t("advisor_title")}${room == null ? "" : " · ${room.name}"}${lum == null ? "" : " · ${isArabic ? lum.nameAr : lum.nameEn}"}",
                  style: theme.textTheme.labelLarge,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (verdict != null)
                Chip(
                  key: const Key("advisor_verdict"),
                  avatar: Icon(
                    verdict == "pass" ? Icons.check_circle : Icons.warning_amber,
                    size: 16,
                    color: advisorVerdictColor(verdict),
                  ),
                  label: Text(
                    s.t("advisor_verdict_$verdict") ==
                            "advisor_verdict_$verdict"
                        ? verdict.toUpperCase()
                        : s.t("advisor_verdict_$verdict"),
                    style: TextStyle(
                        color: advisorVerdictColor(verdict),
                        fontWeight: FontWeight.bold),
                  ),
                  visualDensity: VisualDensity.compact,
                ),
              IconButton(
                key: const Key("advisor_report"),
                icon: const Icon(Icons.picture_as_pdf_outlined, size: 20),
                tooltip: s.t("advisor_report"),
                onPressed: result == null ? null : _report,
              ),
              IconButton(
                key: const Key("advisor_toggle"),
                icon: Icon(
                    expanded ? Icons.expand_less : Icons.expand_more,
                    size: 20),
                tooltip: s.t("advisor_title"),
                onPressed: () =>
                    setState(() => _expandedOverride = !expanded),
              ),
            ]),
            if (expanded) ...[
            const SizedBox(height: 4),
            Row(children: [
              SizedBox(
                width: 110,
                child: TextField(
                  key: const Key("advisor_mf"),
                  controller: _mfController,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(
                    labelText: s.t("advisor_mf"),
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (text) {
                    final parsed = double.tryParse(text.trim());
                    if (parsed != null && parsed > 0 && parsed <= 1) {
                      setState(() => _mf = parsed);
                    }
                  },
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 190,
                child: DropdownButtonFormField<String>(
                  key: const Key("advisor_reflectance"),
                  initialValue: _reflectance,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: s.t("advisor_reflectance"),
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    for (final r in const ["70/50/20", "50/30/20", "30/10/10"])
                      DropdownMenuItem(value: r, child: Text(r)),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => _reflectance = value);
                  },
                ),
              ),
              if (result != null) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    "${s.t("advisor_current")}: ${val("cols").round()} × ${val("rows").round()} = ${val("n_installed").round()} ${s.t("advisor_units")} · ${val("total_power_w").toStringAsFixed(0)} W",
                    style: theme.textTheme.bodySmall,
                    textDirection: TextDirection.ltr,
                  ),
                ),
              ],
            ]),
            const SizedBox(height: 6),
            if (room == null || lum == null)
              Text(s.t("advisor_no_room"), style: theme.textTheme.bodySmall)
            else if (_errorText != null)
              Text(_errorText!,
                  key: const Key("advisor_error_text"),
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.error))
            else if (result != null) ...[
              Wrap(spacing: 8, runSpacing: 6, children: [
                metric(
                  s.t("advisor_eavg"),
                  "${val("e_avg_lux").toStringAsFixed(0)} lx",
                  sub:
                      "${s.t("advisor_target")} ${val("target_lux").toStringAsFixed(0)} lx",
                  pass: val("pass_eavg") == 1,
                  margin:
                      "${val("e_margin_pct") >= 0 ? "+" : ""}${val("e_margin_pct").toStringAsFixed(0)}%",
                ),
                metric(s.t("advisor_emin"),
                    "${val("e_min_lux").toStringAsFixed(0)} lx"),
                metric(
                  s.t("advisor_u0"),
                  val("u0").toStringAsFixed(2),
                  sub:
                      "${s.t("advisor_required")} ${val("u0_required").toStringAsFixed(2)}",
                  pass: val("pass_u0") == 1,
                  margin:
                      "${val("u0_margin") >= 0 ? "+" : ""}${val("u0_margin").toStringAsFixed(2)}",
                ),
                metric(
                  s.t("advisor_ugr"),
                  val("ugr") > 0 ? val("ugr").toStringAsFixed(1) : "—",
                  sub: val("ugr_limit") > 0
                      ? "${s.t("advisor_limit")} ${val("ugr_limit").toStringAsFixed(0)}"
                      : null,
                  pass: val("pass_ugr") == 1,
                  margin: val("ugr_limit") > 0 && val("ugr") > 0
                      ? val("ugr_margin").toStringAsFixed(1)
                      : null,
                ),
                metric(
                  s.t("advisor_ra"),
                  val("ra_luminaire").toStringAsFixed(0),
                  sub: val("ra_required") > 0
                      ? "${s.t("advisor_required")} ${val("ra_required").toStringAsFixed(0)}"
                      : null,
                  pass: val("pass_ra") == 1,
                ),
                metric(s.t("advisor_leni"),
                    "${val("leni_kwh_m2_year").toStringAsFixed(2)} kWh/m²·yr"),
                metric(s.t("advisor_power"),
                    "${val("total_power_w").toStringAsFixed(0)} W"),
                metric(s.t("advisor_lpd"),
                    "${val("lpd_w_per_m2").toStringAsFixed(2)} W/m²"),
              ]),
              if (advisorFindingsOf(result).isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(s.t("advisor_findings"),
                    style: theme.textTheme.titleSmall),
                for (final f in advisorFindingsOf(result))
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                            f == "efficacy_tip"
                                ? Icons.lightbulb_outline
                                : Icons.warning_amber,
                            size: 15,
                            color: f == "efficacy_tip"
                                ? Colors.green.shade700
                                : Colors.amber.shade800),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            s.t("advisor_finding_$f") == "advisor_finding_$f"
                                ? f
                                : s.t("advisor_finding_$f"),
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
              if (advisorSuggestionsOf(result).isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(s.t("advisor_suggestions"),
                    style: theme.textTheme.titleSmall),
                for (final suggestion in advisorSuggestionsOf(result))
                  _suggestionCard(context, suggestion, isArabic),
              ],
            ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _suggestionCard(
      BuildContext context, Map<String, dynamic> suggestion, bool isArabic) {
    final s = widget.strings;
    final theme = Theme.of(context);
    final kind = "${suggestion["kind"]}";
    final lum = findLuminaire(widget.luminaires, "${suggestion["luminaire_id"]}");
    final lumName = lum == null
        ? "${suggestion["luminaire_id"]}"
        : (isArabic ? lum.nameAr : lum.nameEn);
    double num_(String key) => (suggestion[key] as num?)?.toDouble() ?? 0;
    final ugr = suggestion["ugr"] as num?;
    final saving = num_("saving_w");
    return Card(
      key: Key("advisor_suggestion_$kind"),
      margin: const EdgeInsets.only(top: 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "${s.t("advisor_suggestion_kind_$kind") == "advisor_suggestion_kind_$kind" ? kind : s.t("advisor_suggestion_kind_$kind")} · $lumName",
                    style: theme.textTheme.titleSmall,
                  ),
                  Text(
                    "${num_("cols").round()} × ${num_("rows").round()} = ${num_("count").round()} ${s.t("advisor_units")} · Eavg ${num_("e_avg_lux").toStringAsFixed(0)} lx · U0 ${num_("u0").toStringAsFixed(2)}${ugr == null ? "" : " · UGR ${ugr.toStringAsFixed(1)}"} · ${num_("total_power_w").toStringAsFixed(0)} W · LENI ${num_("leni_kwh_m2_year").toStringAsFixed(2)}",
                    style: theme.textTheme.bodySmall,
                    textDirection: TextDirection.ltr,
                  ),
                  if (saving > 0.5)
                    Text(
                      "${s.t("advisor_saving")}: ${saving.toStringAsFixed(0)} W",
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: Colors.green.shade700),
                      textDirection: TextDirection.ltr,
                    ),
                ],
              ),
            ),
            FilledButton(
              key: Key("advisor_apply_$kind"),
              onPressed: () => _apply(suggestion),
              child: Text(s.t("advisor_apply")),
            ),
          ],
        ),
      ),
    );
  }
}
