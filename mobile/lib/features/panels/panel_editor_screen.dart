import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";

import "../../core/calc/calc_result.dart";
import "../../core/calc/panel_design.dart";
import "../../core/l10n/app_strings.dart";
import "../../core/panels/panel_models.dart";
import "../../core/panels/panel_repository.dart";
import "../../core/visuals/visual_style.dart";
import "../calculators/widgets/number_field.dart";
import "panel_results_screen.dart";
import "widgets/panel_front.dart";
import "widgets/panel_front_layout.dart";

/// Panel editor: panel + source settings and the circuit schedule.
/// Circuits reuse the Phase 1 cable-sizing rules inside designPanel.
class PanelEditorScreen extends ConsumerStatefulWidget {
  final SavedPanel panel;
  const PanelEditorScreen({super.key, required this.panel});

  @override
  ConsumerState<PanelEditorScreen> createState() => _PanelEditorScreenState();
}

class _PanelEditorScreenState extends ConsumerState<PanelEditorScreen> {
  late final TextEditingController _name;
  late final TextEditingController _voltage;
  late final TextEditingController _diversity;
  late final TextEditingController _incoming;
  late final TextEditingController _busbar;
  late final TextEditingController _ambient;
  late final TextEditingController _kva;
  late final TextEditingController _uk;
  late final TextEditingController _xr;
  late final TextEditingController _utilityIk;
  late final TextEditingController _feederLen;
  late final TextEditingController _feederSize;
  late int _phases;
  late String _earthing;
  late String _sourceType;
  late List<PanelCircuit> _circuits;

  @override
  void initState() {
    super.initState();
    final p = widget.panel;
    _name = TextEditingController(text: p.config.name);
    _voltage = TextEditingController(text: "${p.config.voltageV}");
    _diversity = TextEditingController(text: "${p.config.diversity}");
    _incoming = TextEditingController(
        text: p.config.incomingInA?.toString() ?? "");
    _busbar = TextEditingController(
        text: p.config.busbarRatingA?.toString() ?? "");
    _ambient = TextEditingController(text: "${p.config.ambientC}");
    _kva = TextEditingController(text: "${p.transformerKva}");
    _uk = TextEditingController(text: "${p.ukPct}");
    _xr = TextEditingController(text: "${p.xrRatio}");
    _utilityIk = TextEditingController(text: "${p.utilityIkKa}");
    _feederLen = TextEditingController(text: "${p.feederLengthM}");
    _feederSize = TextEditingController(text: "${p.feederSizeMm2}");
    _phases = p.config.phases;
    _earthing = p.config.earthing;
    _sourceType = p.sourceType;
    _circuits = List.of(p.circuits);
  }

  @override
  void dispose() {
    for (final c in [
      _name, _voltage, _diversity, _incoming, _busbar, _ambient, _kva, _uk,
      _xr, _utilityIk, _feederLen, _feederSize
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  SavedPanel _collect() {
    final base = widget.panel;
    return base.copyWith(
      config: PanelConfig(
        name: _name.text.trim().isEmpty ? "DB" : _name.text.trim(),
        phases: _phases,
        voltageV: parseNum(_voltage) ?? (_phases == 3 ? 400 : 230),
        earthing: _earthing,
        incomingInA: parseNum(_incoming),
        busbarRatingA: parseNum(_busbar),
        diversity: parseNum(_diversity) ?? 1,
        ambientC: parseNum(_ambient) ?? 30,
        groupedCircuits: base.config.groupedCircuits,
        spareModulesPct: base.config.spareModulesPct,
        modulesPerRow: base.config.modulesPerRow,
        earthElectrodeOhm: base.config.earthElectrodeOhm,
      ),
      sourceType: _sourceType,
      transformerKva: parseNum(_kva) ?? 500,
      ukPct: parseNum(_uk) ?? 5,
      xrRatio: parseNum(_xr) ?? 5,
      utilityIkKa: parseNum(_utilityIk) ?? 25,
      feederLengthM: parseNum(_feederLen) ?? 0,
      feederSizeMm2: parseNum(_feederSize) ?? 240,
      circuits: _circuits,
    );
  }

  Future<void> _editCircuit(int? index) async {
    final s = ref.read(stringsProvider);
    final existing = index != null ? _circuits[index] : null;
    final name = TextEditingController(text: existing?.name ?? "");
    final loadKw = TextEditingController(text: existing?.loadKw?.toString() ?? "");
    final current = TextEditingController(text: existing?.currentA?.toString() ?? "");
    final pf = TextEditingController(text: "${existing?.pf ?? 0.9}");
    final length = TextEditingController(text: "${existing?.lengthM ?? 20}");
    final rcd = TextEditingController(text: "${existing?.rcdMa ?? 0}");
    var phases = existing?.phases ?? 1;
    var phase = existing?.phase ?? "auto";
    var curve = existing?.breakerCurve ?? "C";
    final saved = await showDialog<PanelCircuit>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(s.t(index == null ? "panel_add_circuit" : "panel_edit_circuit")),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  decoration: InputDecoration(
                      labelText: s.t("panel_circuit_name"),
                      border: const OutlineInputBorder()),
                ),
                NumberField(label: s.t("panel_load_kw"), unit: "kW", controller: loadKw),
                NumberField(label: s.t("panel_current_a"), unit: "A", controller: current),
                NumberField(label: "pf", unit: "", controller: pf),
                NumberField(label: s.t("panel_length"), unit: "m", controller: length),
                NumberField(label: s.t("panel_rcd"), unit: "mA", controller: rcd),
                DropdownButtonFormField<int>(
                  value: phases,
                  decoration: InputDecoration(
                      labelText: s.t("panel_system"), border: const OutlineInputBorder()),
                  items: [
                    DropdownMenuItem(value: 1, child: Text(s.t("panel_1ph"))),
                    DropdownMenuItem(value: 3, child: Text(s.t("panel_3ph"))),
                  ],
                  onChanged: (v) => setLocal(() => phases = v ?? 1),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: phase,
                  decoration: InputDecoration(
                      labelText: s.t("panel_phase"), border: const OutlineInputBorder()),
                  items: [
                    DropdownMenuItem(value: "auto", child: Text(s.t("panel_phase_auto"))),
                    const DropdownMenuItem(value: "L1", child: Text("L1")),
                    const DropdownMenuItem(value: "L2", child: Text("L2")),
                    const DropdownMenuItem(value: "L3", child: Text("L3")),
                  ],
                  onChanged: (v) => setLocal(() => phase = v ?? "auto"),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: curve,
                  decoration: InputDecoration(
                      labelText: s.t("panel_curve"), border: const OutlineInputBorder()),
                  items: const [
                    DropdownMenuItem(value: "B", child: Text("B")),
                    DropdownMenuItem(value: "C", child: Text("C")),
                    DropdownMenuItem(value: "D", child: Text("D")),
                  ],
                  onChanged: (v) => setLocal(() => curve = v ?? "C"),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(s.t("close"))),
            FilledButton(
              onPressed: () {
                final kw = parseNum(loadKw);
                final a = parseNum(current);
                Navigator.of(ctx).pop(PanelCircuit(
                  name: name.text.trim().isEmpty ? "Circuit" : name.text.trim(),
                  loadKw: kw,
                  currentA: kw == null ? a : null,
                  pf: parseNum(pf) ?? 0.9,
                  phases: phases,
                  phase: phases == 1 && phase != "auto" ? phase : null,
                  lengthM: parseNum(length) ?? 20,
                  breakerCurve: curve,
                  rcdMa: (parseNum(rcd) ?? 0) > 0 ? parseNum(rcd) : null,
                ));
              },
              child: Text(s.t("panel_save")),
            ),
          ],
        ),
      ),
    );
    if (saved != null) {
      setState(() {
        if (index == null) {
          _circuits.add(saved);
        } else {
          _circuits[index] = saved;
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.t("panel_title"))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _name,
            decoration: InputDecoration(
                labelText: s.t("panel_name"), border: const OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            value: _phases,
            decoration: InputDecoration(
                labelText: s.t("panel_system"), border: const OutlineInputBorder()),
            items: [
              DropdownMenuItem(value: 3, child: Text(s.t("panel_3ph"))),
              DropdownMenuItem(value: 1, child: Text(s.t("panel_1ph"))),
            ],
            onChanged: (v) => setState(() => _phases = v ?? 3),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: _earthing,
            decoration: InputDecoration(
                labelText: s.t("panel_earthing"), border: const OutlineInputBorder()),
            items: const [
              DropdownMenuItem(value: "TN", child: Text("TN")),
              DropdownMenuItem(value: "TT", child: Text("TT")),
              DropdownMenuItem(value: "IT", child: Text("IT")),
            ],
            onChanged: (v) => setState(() => _earthing = v ?? "TN"),
          ),
          NumberField(label: "V", unit: "V", controller: _voltage),
          NumberField(label: s.t("panel_diversity"), unit: "", controller: _diversity),
          NumberField(label: s.t("panel_incoming"), unit: "A", controller: _incoming),
          NumberField(label: s.t("panel_busbar"), unit: "A", controller: _busbar),
          NumberField(label: s.t("panel_ambient"), unit: "°C", controller: _ambient),
          const Divider(height: 32),
          Text(s.t("panel_source"), style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            value: _sourceType,
            decoration: InputDecoration(
                labelText: s.t("panel_source"), border: const OutlineInputBorder()),
            items: [
              DropdownMenuItem(
                  value: "transformer", child: Text(s.t("panel_source_transformer"))),
              DropdownMenuItem(
                  value: "utility", child: Text(s.t("panel_source_utility"))),
            ],
            onChanged: (v) => setState(() => _sourceType = v ?? "transformer"),
          ),
          if (_sourceType == "transformer") ...[
            NumberField(label: s.t("panel_transformer_kva"), unit: "kVA", controller: _kva),
            NumberField(label: s.t("panel_uk"), unit: "%", controller: _uk),
          ] else
            NumberField(label: s.t("panel_utility_ik"), unit: "kA", controller: _utilityIk),
          NumberField(label: s.t("panel_xr"), unit: "", controller: _xr),
          NumberField(label: s.t("panel_feeder_length"), unit: "m", controller: _feederLen),
          NumberField(label: s.t("panel_feeder_size"), unit: "mm²", controller: _feederSize),
          const Divider(height: 32),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(s.t("panel_circuits"), style: theme.textTheme.titleMedium),
              FilledButton.tonalIcon(
                icon: const Icon(Icons.add),
                label: Text(s.t("panel_add_circuit")),
                onPressed: () => _editCircuit(null),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ..._circuits.asMap().entries.map((e) => Card(
                child: ListTile(
                  leading: CircleAvatar(
                    child: Text(e.value.phases == 3 ? "3φ" : (e.value.phase ?? "•")),
                  ),
                  title: Text(e.value.name),
                  subtitle: Text(
                    e.value.loadKw != null
                        ? "${e.value.loadKw} kW, pf ${e.value.pf}, ${e.value.lengthM} m, ${e.value.breakerCurve}"
                        : "${e.value.currentA} A, ${e.value.lengthM} m, ${e.value.breakerCurve}",
                    textDirection: TextDirection.ltr,
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => setState(() => _circuits.removeAt(e.key)),
                  ),
                  onTap: () => _editCircuit(e.key),
                ),
              )),
          const SizedBox(height: 16),
          Builder(
            builder: (context) {
              final collected = _collect();
              PanelFrontLayout layout;
              try {
                layout = PanelFrontLayout.fromOutcome(
                    collected, collected.calculate());
              } catch (_) {
                layout = PanelFrontLayout.fromPanel(collected);
              }
              return VisualFrame(
                title: s.t("vis_panel_front"),
                caption: s.t("vis_panel_front_caption"),
                semanticsLabel: s.t("vis_panel_front"),
                child: PanelFront(
                  layout: layout,
                  strings: s,
                  onCircuitTap: (index) => _editCircuit(index),
                ),
              );
            },
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.save),
                  label: Text(s.t("panel_save")),
                  onPressed: () async {
                    await ref.read(panelsProvider.notifier).upsert(_collect());
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(s.t("panel_saved"))));
                    }
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  icon: const Icon(Icons.calculate),
                  label: Text(s.t("panel_calculate")),
                  onPressed: () async {
                    final panel = _collect();
                    try {
                      final outcome = panel.calculate();
                      await ref.read(panelsProvider.notifier).upsert(panel);
                      if (context.mounted) {
                        Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => PanelResultsScreen(
                              panel: panel, outcome: outcome),
                        ));
                      }
                    } on CalcValidationException catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text("${e.field}: ${e.message}")));
                      }
                    }
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
