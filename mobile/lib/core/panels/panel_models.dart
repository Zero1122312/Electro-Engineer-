/// Saved panel model (Phase 4). Stores the full panel definition
/// (panel config + supply source + circuits) so a panel can be reopened,
/// edited and recalculated; calculation results are saved into projects
/// through the Phase 2 SaveToProject flow.
library;

import "../calc/panel_design.dart";

class SavedPanel {
  final String id;
  final PanelConfig config;
  final String sourceType; // transformer | utility
  final double transformerKva;
  final double ukPct;
  final double xrRatio;
  final double utilityIkKa;
  final double feederLengthM;
  final double feederSizeMm2;
  final List<PanelCircuit> circuits;
  final DateTime updatedAt;

  const SavedPanel({
    required this.id,
    required this.config,
    this.sourceType = "transformer",
    this.transformerKva = 500,
    this.ukPct = 5,
    this.xrRatio = 5,
    this.utilityIkKa = 25,
    this.feederLengthM = 20,
    this.feederSizeMm2 = 240,
    this.circuits = const [],
    required this.updatedAt,
  });

  FaultOutcome computeFault() => computeFaultLevel(
        voltageV: config.voltageV,
        phases: config.phases,
        sourceType: sourceType,
        transformerKva: sourceType == "transformer" ? transformerKva : null,
        ukPct: sourceType == "transformer" ? ukPct : null,
        xrRatio: xrRatio,
        utilityIkKa: sourceType == "utility" ? utilityIkKa : null,
        cableChain: feederLengthM > 0
            ? [CableSegment(lengthM: feederLengthM, sizeMm2: feederSizeMm2)]
            : const [],
      );

  PanelOutcome calculate() =>
      designPanel(panel: config, circuits: circuits, fault: computeFault());

  SavedPanel copyWith({
    PanelConfig? config,
    String? sourceType,
    double? transformerKva,
    double? ukPct,
    double? xrRatio,
    double? utilityIkKa,
    double? feederLengthM,
    double? feederSizeMm2,
    List<PanelCircuit>? circuits,
  }) =>
      SavedPanel(
        id: id,
        config: config ?? this.config,
        sourceType: sourceType ?? this.sourceType,
        transformerKva: transformerKva ?? this.transformerKva,
        ukPct: ukPct ?? this.ukPct,
        xrRatio: xrRatio ?? this.xrRatio,
        utilityIkKa: utilityIkKa ?? this.utilityIkKa,
        feederLengthM: feederLengthM ?? this.feederLengthM,
        feederSizeMm2: feederSizeMm2 ?? this.feederSizeMm2,
        circuits: circuits ?? this.circuits,
        updatedAt: DateTime.now(),
      );

  Map<String, dynamic> toJson() => {
        "id": id,
        "updatedAt": updatedAt.toIso8601String(),
        "sourceType": sourceType,
        "transformerKva": transformerKva,
        "ukPct": ukPct,
        "xrRatio": xrRatio,
        "utilityIkKa": utilityIkKa,
        "feederLengthM": feederLengthM,
        "feederSizeMm2": feederSizeMm2,
        "panel": {
          "name": config.name,
          "phases": config.phases,
          "voltageV": config.voltageV,
          "earthing": config.earthing,
          "incomingInA": config.incomingInA,
          "incomingCurve": config.incomingCurve,
          "incomingSpareFactor": config.incomingSpareFactor,
          "busbarRatingA": config.busbarRatingA,
          "busbarDerating": config.busbarDerating,
          "diversity": config.diversity,
          "ambientC": config.ambientC,
          "groupedCircuits": config.groupedCircuits,
          "spareModulesPct": config.spareModulesPct,
          "modulesPerRow": config.modulesPerRow,
          "earthElectrodeOhm": config.earthElectrodeOhm,
        },
        "circuits": circuits.map(_circuitToJson).toList(),
      };

  static Map<String, dynamic> _circuitToJson(PanelCircuit c) => {
        "name": c.name,
        "loadKw": c.loadKw,
        "currentA": c.currentA,
        "pf": c.pf,
        "phases": c.phases,
        "phase": c.phase,
        "fixedPhase": c.fixedPhase,
        "demandFactor": c.demandFactor,
        "lengthM": c.lengthM,
        "material": c.material,
        "insulation": c.insulation,
        "ambientC": c.ambientC,
        "groupedCircuits": c.groupedCircuits,
        "vdLimitPct": c.vdLimitPct,
        "breakerInA": c.breakerInA,
        "breakerCurve": c.breakerCurve,
        "breakerIcuKa": c.breakerIcuKa,
        "cableSizeMm2": c.cableSizeMm2,
        "peSizeMm2": c.peSizeMm2,
        "circuitType": c.circuitType,
        "rcdMa": c.rcdMa,
      };

  factory SavedPanel.fromJson(Map<String, dynamic> j) {
    final p = Map<String, dynamic>.from(j["panel"] as Map? ?? {});
    double? d(Object? v) => (v as num?)?.toDouble();
    return SavedPanel(
      id: j["id"] as String? ?? "",
      updatedAt:
          DateTime.tryParse(j["updatedAt"] as String? ?? "") ?? DateTime.now(),
      sourceType: j["sourceType"] as String? ?? "transformer",
      transformerKva: d(j["transformerKva"]) ?? 500,
      ukPct: d(j["ukPct"]) ?? 5,
      xrRatio: d(j["xrRatio"]) ?? 5,
      utilityIkKa: d(j["utilityIkKa"]) ?? 25,
      feederLengthM: d(j["feederLengthM"]) ?? 20,
      feederSizeMm2: d(j["feederSizeMm2"]) ?? 240,
      config: PanelConfig(
        name: p["name"] as String? ?? "DB",
        phases: (p["phases"] as num?)?.toInt() ?? 3,
        voltageV: d(p["voltageV"]) ?? 400,
        earthing: p["earthing"] as String? ?? "TN",
        incomingInA: d(p["incomingInA"]),
        incomingCurve: p["incomingCurve"] as String? ?? "C",
        incomingSpareFactor: d(p["incomingSpareFactor"]) ?? 1.0,
        busbarRatingA: d(p["busbarRatingA"]),
        busbarDerating: d(p["busbarDerating"]) ?? 1.0,
        diversity: d(p["diversity"]) ?? 1.0,
        ambientC: d(p["ambientC"]) ?? 30,
        groupedCircuits: (p["groupedCircuits"] as num?)?.toInt() ?? 1,
        spareModulesPct: d(p["spareModulesPct"]) ?? 20,
        modulesPerRow: (p["modulesPerRow"] as num?)?.toInt() ?? 18,
        earthElectrodeOhm: d(p["earthElectrodeOhm"]),
      ),
      circuits: (j["circuits"] as List? ?? []).map((e) {
        final c = Map<String, dynamic>.from(e as Map);
        return PanelCircuit(
          name: c["name"] as String? ?? "",
          loadKw: d(c["loadKw"]),
          currentA: d(c["currentA"]),
          pf: d(c["pf"]) ?? 1.0,
          phases: (c["phases"] as num?)?.toInt() ?? 1,
          phase: c["phase"] as String?,
          fixedPhase: c["fixedPhase"] as bool? ?? false,
          demandFactor: d(c["demandFactor"]) ?? 1.0,
          lengthM: d(c["lengthM"]) ?? 10,
          material: c["material"] as String? ?? "Cu",
          insulation: c["insulation"] as String? ?? "PVC",
          ambientC: d(c["ambientC"]),
          groupedCircuits: (c["groupedCircuits"] as num?)?.toInt(),
          vdLimitPct: d(c["vdLimitPct"]) ?? 5,
          breakerInA: d(c["breakerInA"]),
          breakerCurve: c["breakerCurve"] as String? ?? "C",
          breakerIcuKa: d(c["breakerIcuKa"]),
          cableSizeMm2: d(c["cableSizeMm2"]),
          peSizeMm2: d(c["peSizeMm2"]),
          circuitType: c["circuitType"] as String? ?? "final",
          rcdMa: d(c["rcdMa"]),
        );
      }).toList(),
    );
  }
}
