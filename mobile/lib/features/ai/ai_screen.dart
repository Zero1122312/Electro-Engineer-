import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";

import "../../core/calc/ai_engineer.dart";
import "../../core/calc/calc_result.dart";
import "../../core/calc/drawing.dart";
import "../../core/codes/codes_repository.dart";
import "../../core/drawing/plan_repository.dart";
import "../../core/l10n/app_strings.dart";
import "../../core/lighting/luminaire_seed.dart";
import "../../core/projects/project_models.dart";
import "../../core/projects/projects_provider.dart";
import "../../core/storage/saved_results_provider.dart";
import "../calculators/widgets/result_view.dart";
import "../drawing/drawing_editor_screen.dart";
import "../projects/projects_screen.dart";

/// AI Engineer chat (Phase 10): design requests, Codes Library Q&A
/// and project Q&A over the deterministic engine. Works fully
/// offline; every number traces to a calculator result.
class AiScreen extends ConsumerStatefulWidget {
  const AiScreen({super.key});

  @override
  ConsumerState<AiScreen> createState() => _AiScreenState();
}

class _Msg {
  final String? userText;
  final CalcResult? answer; // ai_answer result
  final CalcResult? package; // direct designPackage result (form)
  final String? errorText;
  const _Msg.user(this.userText)
      : answer = null,
        package = null,
        errorText = null;
  const _Msg.assistant(this.answer)
      : userText = null,
        package = null,
        errorText = null;
  const _Msg.design(this.package)
      : userText = null,
        answer = null,
        errorText = null;
  const _Msg.error(this.errorText)
      : userText = null,
        answer = null,
        package = null;
}

class _LoadRow {
  final name = TextEditingController();
  final qty = TextEditingController(text: "1");
  final watts = TextEditingController();
  final pf = TextEditingController(text: "0.9");
  final df = TextEditingController(text: "1.0");
  int phases = 1;
  void dispose() {
    name.dispose();
    qty.dispose();
    watts.dispose();
    pf.dispose();
    df.dispose();
  }
}

class _AiScreenState extends ConsumerState<AiScreen> {
  final _messages = <_Msg>[];
  final _input = TextEditingController();
  final _scroll = ScrollController();
  bool _busy = false;
  bool _showForm = false;
  String? _selectedProjectId; // null | "__last__" | project id
  CalcResult? _lastPackage;

  // Brief form state
  String _spaceType = "office";
  final _lengthC = TextEditingController();
  final _widthC = TextEditingController();
  final _ceilingC = TextEditingController(text: "3");
  final _luxC = TextEditingController();
  final _socketsC = TextEditingController(text: "0");
  final _transformerC = TextEditingController();
  final _ukC = TextEditingController(text: "4");
  int _supplyPhases = 3;
  bool _detectors = true;
  String _detectorType = "smoke";
  final _loadRows = <_LoadRow>[_LoadRow()];

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    _lengthC.dispose();
    _widthC.dispose();
    _ceilingC.dispose();
    _luxC.dispose();
    _socketsC.dispose();
    _transformerC.dispose();
    _ukC.dispose();
    for (final r in _loadRows) {
      r.dispose();
    }
    super.dispose();
  }

  bool get _ar => ref.watch(localeCodeProvider) == "ar";

  List<AiProjectCalc>? _selectedCalcs() {
    if (_selectedProjectId == "__last__" && _lastPackage != null) {
      return aiCalcsFromPackage(_lastPackage!);
    }
    if (_selectedProjectId != null) {
      for (final p in ref.read(projectsProvider)) {
        if (p.id == _selectedProjectId) return aiCalcsFromProject(p);
      }
    }
    return null;
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      }
    });
  }

  Future<void> _send(String question) async {
    final q = question.trim();
    if (q.isEmpty || _busy) return;
    final s = ref.read(stringsProvider);
    setState(() {
      _messages.add(_Msg.user(q));
      _busy = true;
    });
    _scrollToBottom();
    try {
      final dataset = await ref.read(codesDatasetProvider.future);
      final result = aiAnswer(
        question: q,
        projectCalcs: _selectedCalcs(),
        dataset: dataset,
      );
      if (result.details["tool_calculator"] == "ai_design_package" &&
          result.ok) {
        _lastPackage = CalcResult.fromJson(
            Map<String, dynamic>.from(result.details["tool"] as Map));
        _selectedProjectId = "__last__";
      }
      if (!mounted) return;
      setState(() => _messages.add(_Msg.assistant(result)));
    } on CalcValidationException catch (e) {
      if (!mounted) return;
      setState(() => _messages.add(_Msg.error("${s.t("ai_error")}: ${e.message}")));
    } catch (e) {
      if (!mounted) return;
      setState(() => _messages.add(_Msg.error("${s.t("ai_error")}: $e")));
    } finally {
      if (mounted) setState(() => _busy = false);
      _scrollToBottom();
    }
  }

  Future<void> _designFromForm() async {
    if (_busy) return;
    final s = ref.read(stringsProvider);
    double? num(TextEditingController c) => double.tryParse(c.text.trim());
    final loads = <Map<String, dynamic>>[];
    for (final row in _loadRows) {
      final name = row.name.text.trim();
      final w = num(row.watts);
      if (name.isEmpty || w == null) continue;
      loads.add({
        "name": name,
        "quantity": int.tryParse(row.qty.text.trim()) ?? 1,
        "unit_power_w": w,
        "pf": num(row.pf) ?? 0.9,
        "demand_factor": num(row.df) ?? 1.0,
        "phases": row.phases,
      });
    }
    final brief = <String, dynamic>{
      "space_type": _spaceType,
      if (num(_lengthC) != null) "length_m": num(_lengthC),
      if (num(_widthC) != null) "width_m": num(_widthC),
      "ceiling_height_m": num(_ceilingC) ?? 3.0,
      if (num(_luxC) != null) "target_lux": num(_luxC),
      "supply_phases": _supplyPhases,
      "socket_count": int.tryParse(_socketsC.text.trim()) ?? 0,
      "include_detectors": _detectors,
      "detector_type": _detectorType,
      if (num(_transformerC) != null) "transformer_kva": num(_transformerC),
      if (num(_transformerC) != null) "transformer_uk_pct": num(_ukC) ?? 4.0,
      "loads": loads,
    };
    setState(() => _busy = true);
    try {
      await Future<void>.delayed(Duration.zero);
      final package = designPackage(brief: brief);
      if (package.ok) {
        _lastPackage = package;
        _selectedProjectId = "__last__";
      }
      if (!mounted) return;
      setState(() {
        _messages.add(_Msg.design(package));
        _showForm = false;
      });
    } on CalcValidationException catch (e) {
      if (!mounted) return;
      setState(() => _messages.add(_Msg.error("${s.t("ai_error")}: ${e.message}")));
    } finally {
      if (mounted) setState(() => _busy = false);
      _scrollToBottom();
    }
  }

  void _prefillForm(Map brief) {
    String fmt(dynamic v) => v is num ? fmtG(v.toDouble()) : "";
    setState(() {
      _showForm = true;
      if (brief["space_type"] is String) _spaceType = brief["space_type"] as String;
      if (brief["length_m"] != null) _lengthC.text = fmt(brief["length_m"]);
      if (brief["width_m"] != null) _widthC.text = fmt(brief["width_m"]);
      if (brief["ceiling_height_m"] != null) {
        _ceilingC.text = fmt(brief["ceiling_height_m"]);
      }
      if (brief["target_lux"] != null) _luxC.text = fmt(brief["target_lux"]);
      if (brief["socket_count"] != null) _socketsC.text = fmt(brief["socket_count"]);
      if (brief["supply_phases"] is num) {
        _supplyPhases = (brief["supply_phases"] as num).toInt();
      }
      if (brief["include_detectors"] is bool) {
        _detectors = brief["include_detectors"] as bool;
      }
      if (brief["detector_type"] is String) {
        _detectorType = brief["detector_type"] as String;
      }
      final loads = brief["loads"];
      if (loads is List && loads.isNotEmpty) {
        for (final r in _loadRows) {
          r.dispose();
        }
        _loadRows.clear();
        for (final raw in loads) {
          final l = Map<String, dynamic>.from(raw as Map);
          final row = _LoadRow();
          row.name.text = "${l["name"] ?? ""}";
          row.qty.text = fmt(l["quantity"]);
          row.watts.text = fmt(l["unit_power_w"]);
          row.pf.text = fmt(l["pf"]);
          row.df.text = fmt(l["demand_factor"]);
          row.phases = (l["phases"] as num?)?.toInt() ?? 1;
          _loadRows.add(row);
        }
      }
    });
  }

  Future<void> _saveDesign(CalcResult package) async {
    final s = ref.read(stringsProvider);
    final projects = ref.read(projectsProvider);
    final chosen = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(title: Text(s.t("choose_project"))),
            ...projects.map((p) => ListTile(
                  leading: const Icon(Icons.folder_outlined),
                  title: Text(p.name),
                  onTap: () => Navigator.of(ctx).pop(p.id),
                )),
            ListTile(
              leading: const Icon(Icons.add),
              title: Text(s.t("project_create")),
              onTap: () => Navigator.of(ctx).pop("__create__"),
            ),
          ],
        ),
      ),
    );
    if (chosen == null || !mounted) return;
    String? projectId = chosen;
    if (chosen == "__create__") {
      final created = await showProjectForm(context, ref);
      projectId = created?.id;
      if (projectId == null) return;
    }
    final notifier = ref.read(projectsProvider.notifier);
    final entries = (package.details["results"] as List? ?? const []);
    for (final e in entries) {
      final entry = Map<String, dynamic>.from(e as Map);
      await notifier.addCalculation(
          projectId, "${entry["result_id"]}", CalcResult.fromJson(entry));
    }
    await notifier.addCalculation(projectId, "AI design package", package);
    final briefMap = package.details["brief"] as Map? ?? const {};
    await ref.read(savedResultsProvider.notifier).add(SavedEntry(
          title: "${briefMap["name"] ?? "AI design"} — AI",
          timestamp: DateTime.now(),
          summary: "${package.details["summary_en"] ?? ""}",
          result: package,
        ));
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(s.t("ai_saved_design"))));
    }
  }

  Future<void> _openDrawing(CalcResult package) async {
    final planJson = package.details["plan"] as Map?;
    if (planJson == null) return;
    final plan = FloorPlan.fromJson(Map<String, dynamic>.from(planJson));
    final stored = await ref.read(plansProvider.notifier).create(plan);
    if (!mounted) return;
    Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => DrawingEditorScreen(stored: stored)));
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final projects = ref.watch(projectsProvider);
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(s.t("ai_title")),
            Text(s.t("ai_mode_subtitle"),
                style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
        actions: [
          IconButton(
            icon: Icon(_showForm ? Icons.chat_bubble_outline : Icons.edit_note),
            tooltip: _showForm ? s.t("ai_chat_mode") : s.t("ai_brief_form"),
            onPressed: () => setState(() => _showForm = !_showForm),
          ),
        ],
      ),
      body: Column(
        children: [
          _projectSelector(s, projects),
          Expanded(
            child: ListView(
              controller: _scroll,
              padding: const EdgeInsets.all(12),
              children: [
                _assistantBubble(Text(s.t("ai_welcome"))),
                const SizedBox(height: 8),
                _exampleChips(s),
                for (final m in _messages) _messageWidget(s, m),
                if (_busy)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(children: [
                      const SizedBox(
                          width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                      const SizedBox(width: 8),
                      Text(s.t("ai_thinking")),
                    ]),
                  ),
              ],
            ),
          ),
          if (_showForm) _briefForm(s),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
            child: Text(s.t("ai_offline_note"),
                style: Theme.of(context).textTheme.bodySmall),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _input,
                      minLines: 1,
                      maxLines: 3,
                      decoration: InputDecoration(
                        hintText: s.t("ai_hint"),
                        border: const OutlineInputBorder(),
                      ),
                      onSubmitted: (v) {
                        _input.clear();
                        _send(v);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _busy
                        ? null
                        : () {
                            final v = _input.text;
                            _input.clear();
                            _send(v);
                          },
                    child: Text(s.t("ai_send")),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _projectSelector(AppStrings s, List<Project> projects) {
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: Center(child: Text(s.t("ai_project_label"))),
          ),
          ChoiceChip(
            label: Text(s.t("ai_project_none")),
            selected: _selectedProjectId == null,
            onSelected: (_) => setState(() => _selectedProjectId = null),
          ),
          const SizedBox(width: 6),
          if (_lastPackage != null) ...[
            ChoiceChip(
              label: Text(s.t("ai_last_design")),
              selected: _selectedProjectId == "__last__",
              onSelected: (_) => setState(() => _selectedProjectId = "__last__"),
            ),
            const SizedBox(width: 6),
          ],
          for (final p in projects) ...[
            ChoiceChip(
              label: Text(p.name),
              selected: _selectedProjectId == p.id,
              onSelected: (_) => setState(() => _selectedProjectId = p.id),
            ),
            const SizedBox(width: 6),
          ],
        ],
      ),
    );
  }

  Widget _exampleChips(AppStrings s) {
    final examples = _ar
        ? const [
            "صمم مكتب 6×4 فيه 2 تكييف 1.5 حصان و6 برايز وسخان 2000 واط",
            "الكود بيقول إيه عن حماية التسرب؟",
            "إيه المطلوب لحماية الكابلات من الحمل الزائد؟",
          ]
        : const [
            "Design an office 6x4 with 2 AC units 1.5 hp, 6 sockets and a 2000 W heater",
            "What does the code say about RCD protection?",
            "What is required for cable overload protection?",
          ];
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final e in examples)
          ActionChip(label: Text(e), onPressed: () => _send(e)),
      ],
    );
  }

  Widget _assistantBubble(Widget child) {
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        constraints: const BoxConstraints(maxWidth: 640),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
        // ExpansionTiles inside need a Material ancestor for ink.
        child: Material(type: MaterialType.transparency, child: child),
      ),
    );
  }

  Widget _userBubble(String text) {
    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        constraints: const BoxConstraints(maxWidth: 640),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.primaryContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(text),
      ),
    );
  }

  Widget _messageWidget(AppStrings s, _Msg m) {
    if (m.userText != null) return _userBubble(m.userText!);
    if (m.errorText != null) {
      return _assistantBubble(Text(m.errorText!,
          style: TextStyle(color: Theme.of(context).colorScheme.error)));
    }
    if (m.package != null) return _packageMessage(s, m.package!);
    final answer = m.answer!;
    final tool = CalcResult.fromJson(
        Map<String, dynamic>.from(answer.details["tool"] as Map));
    if (answer.details["tool_calculator"] == "ai_design_package") {
      return _packageMessage(s, tool);
    }
    final text = (_ar
            ? answer.details["answer_ar"]
            : answer.details["answer_en"]) as String? ??
        "";
    return _assistantBubble(Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SelectableText(text),
        if (answer.details["tool_calculator"] == "ai_codes_qa")
          _citations(s, tool),
        if (answer.details["tool_calculator"] == "ai_project_qa")
          _sources(s, tool),
        ExpansionTile(
          title: Text(tool.calculator),
          tilePadding: EdgeInsets.zero,
          children: [ResultView(result: tool, title: tool.calculator)],
        ),
      ],
    ));
  }

  Widget _citations(AppStrings s, CalcResult tool) {
    final answers = (tool.details["answers"] as List? ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    if (answers.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final a in answers) Chip(label: Text("${a["citation"]}")),
        ],
      ),
    );
  }

  Widget _sources(AppStrings s, CalcResult tool) {
    final sources = (tool.details["sources"] as List? ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    if (sources.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(s.t("ai_sources"),
              style: Theme.of(context).textTheme.titleSmall),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final src in sources)
                Chip(label: Text("${src["title"]} · ${src["calculator"]}")),
            ],
          ),
        ],
      ),
    );
  }

  Widget _packageMessage(AppStrings s, CalcResult package) {
    if (package.details["complete"] != true) {
      final questions = package.details["questions"] as Map? ?? const {};
      final list = (( _ar ? questions["ar"] : questions["en"]) as List? ?? const [])
          .map((e) => "$e")
          .toList();
      return _assistantBubble(Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(s.t("ai_need_more"),
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          for (final q in list) Text("• $q"),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.edit_note),
            label: Text(s.t("ai_fill_form")),
            onPressed: () {
              final parse = package.details["parse"] as Map?;
              final brief = parse != null
                  ? ((parse["details"] as Map?) ?? const {})["brief"] as Map?
                  : package.details["brief"] as Map?;
              if (brief != null) _prefillForm(brief);
            },
          ),
        ],
      ));
    }
    return _assistantBubble(_DesignPackageView(
      package: package,
      ar: _ar,
      onSave: () => _saveDesign(package),
      onOpenDrawing: () => _openDrawing(package),
      onFollowUp: _send,
    ));
  }

  Widget _briefForm(AppStrings s) {
    final theme = Theme.of(context);
    InputDecoration dec(String label) =>
        InputDecoration(labelText: label, border: const OutlineInputBorder(), isDense: true);
    return Container(
      // Cap the form height relative to the screen so short screens
      // never overflow the body Column.
      constraints: BoxConstraints(
          maxHeight: (MediaQuery.sizeOf(context).height * 0.42)
              .clamp(200.0, 380.0)),
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 0),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      // Dropdown/ListTiles inside need a Material ancestor for ink.
      child: Material(
        type: MaterialType.transparency,
        child: ListView(
        shrinkWrap: true,
        children: [
          Text(s.t("ai_brief_form"), style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: _spaceType,
            decoration: dec(s.t("ai_space_type")),
            items: [
              for (final sp in spaceTypes)
                DropdownMenuItem(
                    value: sp.id, child: Text(_ar ? sp.nameAr : sp.nameEn)),
              DropdownMenuItem(value: "apartment", child: Text(s.t("ai_apartment"))),
            ],
            onChanged: (v) => setState(() => _spaceType = v ?? "office"),
          ),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: TextField(controller: _lengthC, keyboardType: TextInputType.number, decoration: dec(s.t("ai_length")))),
            const SizedBox(width: 8),
            Expanded(child: TextField(controller: _widthC, keyboardType: TextInputType.number, decoration: dec(s.t("ai_width")))),
            const SizedBox(width: 8),
            Expanded(child: TextField(controller: _ceilingC, keyboardType: TextInputType.number, decoration: dec(s.t("ai_ceiling")))),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: TextField(controller: _luxC, keyboardType: TextInputType.number, decoration: dec(s.t("ai_target_lux")))),
            const SizedBox(width: 8),
            Expanded(child: TextField(controller: _socketsC, keyboardType: TextInputType.number, decoration: dec(s.t("ai_sockets")))),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Text(s.t("ai_supply")),
            const SizedBox(width: 8),
            ChoiceChip(
              label: Text(s.t("ai_supply_3ph")),
              selected: _supplyPhases == 3,
              onSelected: (_) => setState(() => _supplyPhases = 3),
            ),
            const SizedBox(width: 6),
            ChoiceChip(
              label: Text(s.t("ai_supply_1ph")),
              selected: _supplyPhases == 1,
              onSelected: (_) => setState(() => _supplyPhases = 1),
            ),
          ]),
          Row(children: [
            Expanded(
              child: SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(s.t("ai_detectors")),
                value: _detectors,
                onChanged: (v) => setState(() => _detectors = v),
              ),
            ),
            if (_detectors) ...[
              ChoiceChip(
                label: Text(s.t("ai_detector_smoke")),
                selected: _detectorType == "smoke",
                onSelected: (_) => setState(() => _detectorType = "smoke"),
              ),
              const SizedBox(width: 6),
              ChoiceChip(
                label: Text(s.t("ai_detector_heat")),
                selected: _detectorType == "heat",
                onSelected: (_) => setState(() => _detectorType = "heat"),
              ),
            ],
          ]),
          Row(children: [
            Expanded(child: TextField(controller: _transformerC, keyboardType: TextInputType.number, decoration: dec(s.t("ai_transformer")))),
            const SizedBox(width: 8),
            Expanded(child: TextField(controller: _ukC, keyboardType: TextInputType.number, decoration: dec(s.t("ai_transformer_uk")))),
          ]),
          const SizedBox(height: 12),
          Text(s.t("ai_loads"), style: theme.textTheme.titleSmall),
          for (var i = 0; i < _loadRows.length; i++) _loadRowWidget(s, i),
          TextButton.icon(
            icon: const Icon(Icons.add),
            label: Text(s.t("ai_add_load")),
            onPressed: () => setState(() => _loadRows.add(_LoadRow())),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.auto_awesome),
            label: Text(s.t("ai_design_now")),
            onPressed: _busy ? null : _designFromForm,
          ),
        ],
        ),
      ),
    );
  }

  Widget _loadRowWidget(AppStrings s, int i) {
    final row = _loadRows[i];
    InputDecoration dec(String label) =>
        InputDecoration(labelText: label, border: const OutlineInputBorder(), isDense: true);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(children: [
        Row(children: [
          Expanded(flex: 3, child: TextField(controller: row.name, decoration: dec(s.t("ai_load_name")))),
          const SizedBox(width: 6),
          Expanded(child: TextField(controller: row.qty, keyboardType: TextInputType.number, decoration: dec(s.t("ai_load_qty")))),
          const SizedBox(width: 6),
          Expanded(flex: 2, child: TextField(controller: row.watts, keyboardType: TextInputType.number, decoration: dec(s.t("ai_load_w")))),
          IconButton(
            icon: const Icon(Icons.delete_outline),
            onPressed: _loadRows.length <= 1
                ? null
                : () => setState(() {
                      _loadRows.removeAt(i).dispose();
                    }),
          ),
        ]),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(child: TextField(controller: row.pf, keyboardType: TextInputType.number, decoration: dec(s.t("ai_load_pf")))),
          const SizedBox(width: 6),
          Expanded(child: TextField(controller: row.df, keyboardType: TextInputType.number, decoration: dec(s.t("ai_load_df")))),
          const SizedBox(width: 6),
          ChoiceChip(
            label: const Text("1"),
            selected: row.phases == 1,
            onSelected: (_) => setState(() => row.phases = 1),
          ),
          const SizedBox(width: 4),
          ChoiceChip(
            label: const Text("3"),
            selected: row.phases == 3,
            onSelected: (_) => setState(() => row.phases = 3),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 4),
            child: Text(s.t("ai_load_phases")),
          ),
        ]),
      ]),
    );
  }
}

/// Design-package result view: summary, headline numbers, plan
/// preview, BOQ summary, fixes and per-calculator sections.
class _DesignPackageView extends ConsumerWidget {
  final CalcResult package;
  final bool ar;
  final VoidCallback onSave;
  final VoidCallback onOpenDrawing;
  final ValueChanged<String> onFollowUp;
  const _DesignPackageView({
    required this.package,
    required this.ar,
    required this.onSave,
    required this.onOpenDrawing,
    required this.onFollowUp,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final theme = Theme.of(context);
    final v = package.values;
    final summary =
        (ar ? package.details["summary_ar"] : package.details["summary_en"]) as String? ?? "";
    final entries = (package.details["results"] as List? ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final boqItems = (package.details["boq_items"] as List? ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final fixes = (package.details["fixes"] as List? ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final planJson = package.details["plan"] as Map?;
    final followUps = package.details["follow_up_questions"] as Map? ?? const {};
    final followList =
        ((ar ? followUps["ar"] : followUps["en"]) as List? ?? const [])
            .map((e) => "$e")
            .toList();

    Widget chip(String label, String value) => Chip(
          label: Text("$label: $value", textDirection: TextDirection.ltr),
          visualDensity: VisualDensity.compact,
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          Icon(package.ok ? Icons.check_circle : Icons.warning_amber,
              color: package.ok ? Colors.green : Colors.orange),
          const SizedBox(width: 8),
          Expanded(child: SelectableText(summary)),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          chip(s.t("val_luminaire_count"), "${v["luminaire_count"]?.round() ?? 0}"),
          chip("Eavg", "${v["e_avg_lux"]?.toStringAsFixed(0) ?? 0} lx"),
          chip(s.t("val_demand_kw"), "${v["demand_kw"]?.toStringAsFixed(2) ?? 0}"),
          chip(s.t("val_incoming"), "${v["incoming_in_a"]?.round() ?? 0} A"),
          chip(s.t("val_feeder_size"), "${fmtG(v["feeder_size_mm2"] ?? 0)} mm²"),
          chip(s.t("val_total_length"),
              "${v["total_routed_length_m"]?.toStringAsFixed(1) ?? 0} m"),
          chip(s.t("val_boq_total"),
              "${fmtMoney(v["boq_grand_total_egp"] ?? 0)} EGP"),
          chip(s.t("val_plan_errors"), "${v["plan_error_count"]?.round() ?? 0}"),
        ]),
        if (planJson != null) ...[
          const SizedBox(height: 12),
          Text(s.t("ai_plan_preview"), style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          AspectRatio(
            aspectRatio: 4 / 3,
            child: CustomPaint(
              painter: _PlanPreviewPainter(
                  FloorPlan.fromJson(Map<String, dynamic>.from(planJson))),
              size: Size.infinite,
            ),
          ),
        ],
        if (boqItems.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(s.t("ai_boq_summary"), style: theme.textTheme.titleSmall),
          for (final item in boqItems.take(8))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                      child: Text(
                          "${ar ? item["description_ar"] : item["description_en"]}")),
                  Text(
                    "${fmtG((item["qty"] as num).toDouble())} ${item["unit"]} · ${fmtMoney((item["total_egp"] as num).toDouble())}",
                    textDirection: TextDirection.ltr,
                  ),
                ],
              ),
            ),
          const Divider(),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(s.t("val_boq_total"),
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              Text("${fmtMoney(v["boq_grand_total_egp"] ?? 0)} EGP",
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(fontWeight: FontWeight.bold)),
            ],
          ),
        ],
        if (fixes.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(s.t("ai_fixes"), style: theme.textTheme.titleSmall),
          for (final f in fixes)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text("• ${ar ? f["fix_ar"] : f["fix_en"]}"),
            ),
        ],
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(
            icon: const Icon(Icons.folder_outlined),
            label: Text(s.t("ai_save_design")),
            onPressed: onSave,
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.architecture),
            label: Text(s.t("ai_open_drawing")),
            onPressed: onOpenDrawing,
          ),
        ]),
        const SizedBox(height: 12),
        Text(s.t("ai_design_sections"), style: theme.textTheme.titleSmall),
        for (final entry in entries)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text("${entry["result_id"]}"),
            subtitle: Text("${entry["calculator"]}"),
            trailing: Icon(
              entry["ok"] == true ? Icons.check_circle : Icons.warning_amber,
              color: entry["ok"] == true ? Colors.green : Colors.orange,
              size: 20,
            ),
            children: [
              ResultView(
                result: CalcResult.fromJson(entry),
                title: "${entry["result_id"]}",
              ),
            ],
          ),
        if (followList.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(s.t("ai_followups"), style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final q in followList)
              ActionChip(label: Text(q), onPressed: () => onFollowUp(q)),
          ]),
        ],
      ],
    );
  }
}

/// Mini plan preview: rooms, panel and devices (Phase 9 plan model).
class _PlanPreviewPainter extends CustomPainter {
  final FloorPlan plan;
  const _PlanPreviewPainter(this.plan);

  Color _kindColor(String kind) {
    final hex = kindColors[kind] ?? "#888888";
    return Color(0xFF000000 | int.parse(hex.substring(1), radix: 16));
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (plan.rooms.isEmpty) return;
    var minX = double.infinity, minY = double.infinity;
    var maxX = -double.infinity, maxY = -double.infinity;
    void add(double x, double y) {
      if (x < minX) minX = x;
      if (y < minY) minY = y;
      if (x > maxX) maxX = x;
      if (y > maxY) maxY = y;
    }

    for (final room in plan.rooms) {
      for (final p in room.points) {
        add(p.$1, p.$2);
      }
    }
    for (final d in plan.devices) {
      add(d.x, d.y);
    }
    for (final p in plan.panels) {
      add(p.x, p.y);
    }
    const pad = 0.6;
    final w = (maxX - minX) + 2 * pad;
    final h = (maxY - minY) + 2 * pad;
    final scale = (size.width / w) < (size.height / h)
        ? size.width / w
        : size.height / h;
    Offset map(double x, double y) => Offset(
          (x - minX + pad) * scale,
          size.height - (y - minY + pad) * scale,
        );

    final roomPaint = Paint()
      ..color = const Color(0xFF90A4AE)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final roomFill = Paint()..color = const Color(0x1A607D8B);
    for (final room in plan.rooms) {
      final path = Path();
      final pts = room.points;
      for (var i = 0; i < pts.length; i++) {
        final o = map(pts[i].$1, pts[i].$2);
        if (i == 0) {
          path.moveTo(o.dx, o.dy);
        } else {
          path.lineTo(o.dx, o.dy);
        }
      }
      path.close();
      canvas.drawPath(path, roomFill);
      canvas.drawPath(path, roomPaint);
    }
    for (final panel in plan.panels) {
      final o = map(panel.x, panel.y);
      canvas.drawRect(
        Rect.fromCenter(center: o, width: 14, height: 14),
        Paint()..color = const Color(0xFF1565C0),
      );
    }
    for (final d in plan.devices) {
      canvas.drawCircle(map(d.x, d.y), 4.5, Paint()..color = _kindColor(d.kind));
    }
  }

  @override
  bool shouldRepaint(_PlanPreviewPainter old) => old.plan != plan;
}
