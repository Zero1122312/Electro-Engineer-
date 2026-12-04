import "dart:math";

import "../../../core/calc/panel_design.dart";
import "../../../core/panels/panel_models.dart";

/// Pure layout model for the graphical panel front elevation.
///
/// The same slot computation feeds the Flutter panel front and the PDF
/// elevation, so the printed drawing matches the on-screen one.
/// Module widths follow the Phase 4 enclosure estimate: 1P MCB = 1,
/// 3P MCB = 3, RCBO/RCD-protected way = 2 (1P) or 4 (3P), MCCB = 4,
/// ACB = 8 DIN modules.
class PanelFrontDevice {
  final int? circuitIndex; // null for incomer / spare ways
  final String name;
  final String label; // e.g. C16, MCCB 250 A, SPARE
  final String family; // mcb | rcbo | rcd | mccb | acb | spare
  final int modules;
  final String phase; // L1 | L2 | L3 | 3φ | N
  final int phases;
  final bool ok;
  final bool estimated;
  final double? breakerInA;
  final String breakerCurve;
  final double? cableSizeMm2;
  final double? peSizeMm2;
  final double? ibA;
  final double? izA;
  final double? vdPct;
  final double? rcdMa;
  final int row;
  final int slotStart;

  const PanelFrontDevice({
    required this.circuitIndex,
    required this.name,
    required this.label,
    required this.family,
    required this.modules,
    required this.phase,
    required this.phases,
    required this.ok,
    required this.estimated,
    required this.breakerInA,
    required this.breakerCurve,
    required this.cableSizeMm2,
    required this.peSizeMm2,
    required this.ibA,
    required this.izA,
    required this.vdPct,
    required this.rcdMa,
    required this.row,
    required this.slotStart,
  });

  PanelFrontDevice placed(int row, int slotStart) => PanelFrontDevice(
        circuitIndex: circuitIndex,
        name: name,
        label: label,
        family: family,
        modules: modules,
        phase: phase,
        phases: phases,
        ok: ok,
        estimated: estimated,
        breakerInA: breakerInA,
        breakerCurve: breakerCurve,
        cableSizeMm2: cableSizeMm2,
        peSizeMm2: peSizeMm2,
        ibA: ibA,
        izA: izA,
        vdPct: vdPct,
        rcdMa: rcdMa,
        row: row,
        slotStart: slotStart,
      );

  bool get isSpare => family == "spare";
}

class PanelFrontLayout {
  final String panelName;
  final int modulesPerRow;
  final PanelFrontDevice incoming;
  final List<List<PanelFrontDevice>> rows;
  final int spareWays;
  final int modulesUsed;
  final int modulesWithSpare;
  final double? busbarA;
  final double? ikKa;

  const PanelFrontLayout({
    required this.panelName,
    required this.modulesPerRow,
    required this.incoming,
    required this.rows,
    required this.spareWays,
    required this.modulesUsed,
    required this.modulesWithSpare,
    required this.busbarA,
    required this.ikKa,
  });

  List<PanelFrontDevice> get devices => [
        for (final row in rows) ...row,
      ];

  factory PanelFrontLayout.fromOutcome(SavedPanel panel, PanelOutcome outcome) {
    final v = outcome.result.values;
    final incomingType =
        "${outcome.result.details["incoming_device_type"] ?? ""}".toLowerCase();
    final incomingRating = v["incoming_in_a"];
    final incoming = _incomingDevice(
      rating: incomingRating,
      curve: panel.config.incomingCurve,
      phases: panel.config.phases,
      deviceType: incomingType,
      ok: outcome.result.ok,
    );
    final rawDevices = <PanelFrontDevice>[
      for (var i = 0; i < outcome.circuits.length; i++)
        _deviceFromOutcome(i, outcome.circuits[i]),
    ];
    final modulesUsed = (v["modules_used"] ?? 0).round();
    final modulesWithSpare = (v["modules_with_spare"] ?? modulesUsed).round();
    final spareWays = max(0, modulesWithSpare - modulesUsed);
    return _assemble(
      panel: panel,
      incoming: incoming,
      devices: rawDevices,
      spareWays: spareWays,
      modulesUsed: modulesUsed,
      modulesWithSpare: modulesWithSpare,
      busbarA: v["busbar_suggested_a"],
      ikKa: v["ik_ka"],
    );
  }

  /// Layout from raw editor circuits (before/without calculation).
  /// Breaker ratings are estimated from load current when the circuit
  /// does not carry an explicit rating yet.
  factory PanelFrontLayout.fromPanel(SavedPanel panel) {
    final incoming = _incomingDevice(
      rating: panel.config.incomingInA,
      curve: panel.config.incomingCurve,
      phases: panel.config.phases,
      deviceType: "",
      ok: true,
      estimated: panel.config.incomingInA == null,
    );
    final rawDevices = <PanelFrontDevice>[
      for (var i = 0; i < panel.circuits.length; i++)
        _deviceFromCircuit(i, panel.circuits[i], panel.config),
    ];
    final circuitModules = rawDevices.fold<int>(0, (sum, d) => sum + d.modules);
    final modulesUsed = circuitModules + incoming.modules;
    final modulesWithSpare =
        (modulesUsed * (1 + panel.config.spareModulesPct / 100)).ceil();
    return _assemble(
      panel: panel,
      incoming: incoming,
      devices: rawDevices,
      spareWays: max(0, modulesWithSpare - modulesUsed),
      modulesUsed: modulesUsed,
      modulesWithSpare: modulesWithSpare,
      busbarA: panel.config.busbarRatingA,
      ikKa: null,
    );
  }

  static PanelFrontLayout _assemble({
    required SavedPanel panel,
    required PanelFrontDevice incoming,
    required List<PanelFrontDevice> devices,
    required int spareWays,
    required int modulesUsed,
    required int modulesWithSpare,
    required double? busbarA,
    required double? ikKa,
  }) {
    final perRow = panel.config.modulesPerRow.clamp(6, 24).toInt();
    final rows = <List<PanelFrontDevice>>[];
    var current = <PanelFrontDevice>[];
    var slot = 0;

    void place(PanelFrontDevice device) {
      final width = device.modules.clamp(1, perRow).toInt();
      if (slot + width > perRow) {
        rows.add(current);
        current = <PanelFrontDevice>[];
        slot = 0;
      }
      current.add(device.placed(rows.length, slot));
      slot += width;
    }

    for (final d in devices) {
      place(d);
    }
    for (var i = 0; i < spareWays; i++) {
      place(_spareDevice());
    }
    if (current.isNotEmpty || rows.isEmpty) rows.add(current);

    return PanelFrontLayout(
      panelName: panel.config.name,
      modulesPerRow: perRow,
      incoming: incoming,
      rows: rows,
      spareWays: spareWays,
      modulesUsed: modulesUsed,
      modulesWithSpare: modulesWithSpare,
      busbarA: busbarA,
      ikKa: ikKa,
    );
  }

  static PanelFrontDevice _spareDevice() => const PanelFrontDevice(
        circuitIndex: null,
        name: "Spare way",
        label: "SPARE",
        family: "spare",
        modules: 1,
        phase: "N",
        phases: 1,
        ok: true,
        estimated: false,
        breakerInA: null,
        breakerCurve: "",
        cableSizeMm2: null,
        peSizeMm2: null,
        ibA: null,
        izA: null,
        vdPct: null,
        rcdMa: null,
        row: 0,
        slotStart: 0,
      );

  static String _familyFor({
    required double? rating,
    required int phases,
    required double? rcdMa,
    String deviceType = "",
  }) {
    final type = deviceType.toLowerCase();
    if (type.contains("acb")) return "acb";
    if (type.contains("mccb")) return "mccb";
    if (rating != null && rating > 630) return "acb";
    if (rating != null && rating > 125) return "mccb";
    if (rcdMa != null && rcdMa > 0) return "rcbo";
    return "mcb";
  }

  static int _modulesFor(String family, int phases) {
    return switch (family) {
      "acb" => 8,
      "mccb" => 4,
      "rcbo" || "rcd" => phases == 3 ? 4 : 2,
      _ => phases == 3 ? 3 : 1,
    };
  }

  static PanelFrontDevice _incomingDevice({
    required double? rating,
    required String curve,
    required int phases,
    required String deviceType,
    required bool ok,
    bool estimated = false,
  }) {
    final family = _familyFor(
      rating: rating,
      phases: phases,
      rcdMa: null,
      deviceType: deviceType,
    );
    final modules = switch (family) {
      "acb" => 8,
      "mccb" => 4,
      _ => phases == 3 ? 3 : 2,
    };
    return PanelFrontDevice(
      circuitIndex: null,
      name: "Incoming",
      label: rating == null
          ? "MAIN"
          : family == "mcb"
              ? "$curve${rating.toStringAsFixed(0)}"
              : "${rating.toStringAsFixed(0)} A",
      family: family,
      modules: modules,
      phase: phases == 3 ? "3φ" : "L1",
      phases: phases,
      ok: ok,
      estimated: estimated,
      breakerInA: rating,
      breakerCurve: curve,
      cableSizeMm2: null,
      peSizeMm2: null,
      ibA: null,
      izA: null,
      vdPct: null,
      rcdMa: null,
      row: -1,
      slotStart: 0,
    );
  }

  static PanelFrontDevice _deviceFromOutcome(int index, CircuitOutcome c) {
    final family = _familyFor(
      rating: c.breakerInA,
      phases: c.phases,
      rcdMa: c.rcdMa,
    );
    return PanelFrontDevice(
      circuitIndex: index,
      name: c.name,
      label: c.breakerInA == null
          ? c.breakerCurve
          : "${c.breakerCurve}${c.breakerInA!.toStringAsFixed(0)}",
      family: family,
      modules: _modulesFor(family, c.phases),
      phase: c.phases == 3 ? "3φ" : c.assignedPhase,
      phases: c.phases,
      ok: c.ok,
      estimated: false,
      breakerInA: c.breakerInA,
      breakerCurve: c.breakerCurve,
      cableSizeMm2: c.cableSizeMm2,
      peSizeMm2: c.peSizeMm2,
      ibA: c.ibA,
      izA: c.izA,
      vdPct: c.vdPct,
      rcdMa: c.rcdMa,
      row: 0,
      slotStart: 0,
    );
  }

  static PanelFrontDevice _deviceFromCircuit(
    int index,
    PanelCircuit c,
    PanelConfig config,
  ) {
    final ib = c.currentA ??
        (c.loadKw == null
            ? null
            : c.phases == 3
                ? c.loadKw! * 1000 / (sqrt(3) * config.voltageV * c.pf)
                : c.loadKw! *
                    1000 /
                    ((config.phases == 3
                            ? config.voltageV / sqrt(3)
                            : config.voltageV) *
                        c.pf));
    final rating = c.breakerInA ?? (ib == null ? null : _nextBreaker(ib));
    final family = _familyFor(
      rating: rating,
      phases: c.phases,
      rcdMa: c.rcdMa,
    );
    return PanelFrontDevice(
      circuitIndex: index,
      name: c.name,
      label: rating == null
          ? c.breakerCurve
          : "${c.breakerCurve}${rating.toStringAsFixed(0)}",
      family: family,
      modules: _modulesFor(family, c.phases),
      phase: c.phases == 3 ? "3φ" : (c.phase ?? "L1"),
      phases: c.phases,
      ok: true,
      estimated: c.breakerInA == null,
      breakerInA: rating,
      breakerCurve: c.breakerCurve,
      cableSizeMm2: c.cableSizeMm2,
      peSizeMm2: c.peSizeMm2,
      ibA: ib,
      izA: null,
      vdPct: null,
      rcdMa: c.rcdMa,
      row: 0,
      slotStart: 0,
    );
  }

  static double _nextBreaker(double ib) {
    const series = [
      6.0,
      10.0,
      16.0,
      20.0,
      25.0,
      32.0,
      40.0,
      50.0,
      63.0,
      80.0,
      100.0,
      125.0,
      160.0,
      200.0,
      250.0,
      315.0,
      400.0,
      500.0,
      630.0,
    ];
    for (final s in series) {
      if (s >= ib) return s;
    }
    return series.last;
  }
}
