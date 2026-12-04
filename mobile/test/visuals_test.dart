import "package:electro_engineer/core/calc/cable_sizing.dart";
import "package:electro_engineer/core/calc/calc_result.dart";
import "package:electro_engineer/core/calc/fire_elv.dart";
import "package:electro_engineer/core/calc/lighting.dart";
import "package:electro_engineer/core/calc/load_schedule.dart";
import "package:electro_engineer/core/calc/panel_design.dart";
import "package:electro_engineer/core/calc/power_design.dart";
import "package:electro_engineer/core/calc/site_testing.dart";
import "package:electro_engineer/core/calc/voltage_drop.dart";
import "package:electro_engineer/core/l10n/app_strings.dart";
import "package:electro_engineer/core/lighting/lighting_design.dart";
import "package:electro_engineer/core/lighting/luminaire_seed.dart";
import "package:electro_engineer/core/panels/panel_models.dart";
import "package:electro_engineer/core/visuals/device_illustrations.dart";
import "package:electro_engineer/core/visuals/result_visuals.dart";
import "package:electro_engineer/core/visuals/visual_style.dart";
import "package:electro_engineer/features/calculators/pdf_visuals.dart";
import "package:electro_engineer/features/panels/widgets/panel_front.dart";
import "package:electro_engineer/features/panels/widgets/panel_front_layout.dart";
import "package:flutter/material.dart";
import "package:flutter/services.dart" show rootBundle;
import "package:flutter_test/flutter_test.dart";
import "package:pdf/pdf.dart";
import "package:pdf/widgets.dart" as pw;

/// Visual-upgrade smoke tests: every painter renders without error at
/// several sizes in light/dark themes and RTL/LTR, the panel-front slot
/// model is unit-tested, every calculator result gets at least one
/// diagram frame, and the PDF visual builders produce a valid document.

const _ar = AppStrings(AppStrings.ar);
const _en = AppStrings(AppStrings.en);

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  double width = 360,
  Brightness brightness = Brightness.light,
  TextDirection direction = TextDirection.rtl,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(brightness: brightness, useMaterial3: true),
      home: Directionality(
        textDirection: direction,
        child: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(width: width, child: child),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  expect(tester.takeException(), isNull);
}

SavedPanel _panel(List<PanelCircuit> circuits,
        {PanelConfig config = const PanelConfig(name: "DB-T")}) =>
    SavedPanel(
      id: "test-panel",
      config: config,
      circuits: circuits,
      updatedAt: DateTime(2026, 12, 4),
    );

PanelOutcome _db1Outcome() {
  final fault = computeFaultLevel(
    voltageV: 400,
    phases: 3,
    sourceType: "transformer",
    transformerKva: 500,
    ukPct: 5,
    xrRatio: 5,
    cableChain: const [CableSegment(lengthM: 20, sizeMm2: 240)],
  );
  return designPanel(
    panel: const PanelConfig(
        name: "DB-1", phases: 3, voltageV: 400, earthing: "TN", diversity: 0.9),
    circuits: const [
      PanelCircuit(
          name: "Lighting",
          loadKw: 2.3,
          pf: 0.95,
          phases: 1,
          phase: "L1",
          lengthM: 30,
          breakerCurve: "B",
          rcdMa: 30),
      PanelCircuit(
          name: "Sockets",
          loadKw: 3.68,
          pf: 0.9,
          phases: 1,
          phase: "L2",
          lengthM: 25,
          rcdMa: 30),
      PanelCircuit(name: "AC", loadKw: 7.5, pf: 0.85, phases: 3, lengthM: 20),
      PanelCircuit(
          name: "Water heater",
          loadKw: 2.3,
          pf: 1.0,
          phases: 1,
          lengthM: 15,
          rcdMa: 30),
    ],
    fault: fault,
  );
}

SavedPanel _db1Panel() => _panel(
      const [
        PanelCircuit(
            name: "Lighting",
            loadKw: 2.3,
            pf: 0.95,
            phases: 1,
            phase: "L1",
            lengthM: 30,
            breakerCurve: "B",
            rcdMa: 30),
        PanelCircuit(
            name: "Sockets",
            loadKw: 3.68,
            pf: 0.9,
            phases: 1,
            phase: "L2",
            lengthM: 25,
            rcdMa: 30),
        PanelCircuit(name: "AC", loadKw: 7.5, pf: 0.85, phases: 3, lengthM: 20),
        PanelCircuit(
            name: "Water heater",
            loadKw: 2.3,
            pf: 1.0,
            phases: 1,
            lengthM: 15,
            rcdMa: 30),
      ],
      config: const PanelConfig(
          name: "DB-1",
          phases: 3,
          voltageV: 400,
          earthing: "TN",
          diversity: 0.9),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group("visual palette", () {
    test("phase colors are distinct in both themes", () {
      for (final b in Brightness.values) {
        final colors = {
          phaseColor("L1", brightness: b),
          phaseColor("L2", brightness: b),
          phaseColor("L3", brightness: b),
          phaseColor("N", brightness: b),
          phaseColor("PE", brightness: b),
        };
        expect(colors.length, 5);
      }
    });
  });

  group("luminaire illustrations", () {
    const types = [
      "panel",
      "downlight",
      "batten",
      "highbay",
      "street",
      "flood",
      "bulkhead",
      "emergency",
      "spot",
      "custom",
    ];
    testWidgets("every type renders at three sizes, both themes",
        (tester) async {
      for (final brightness in Brightness.values) {
        for (final size in [24.0, 56.0, 190.0]) {
          await _pump(
            tester,
            Wrap(
              children: [
                for (final t in types)
                  LuminaireIllustration(
                      luminaireType: t, size: size, semanticsLabel: t),
              ],
            ),
            width: 720,
            brightness: brightness,
          );
          expect(
              find.byType(LuminaireIllustration), findsNWidgets(types.length));
        }
      }
    });

    testWidgets("every seed luminaire renders from its model", (tester) async {
      await _pump(
        tester,
        Wrap(
          children: [
            for (final l in seedLuminaires)
              LuminaireIllustration.fromLuminaire(l, size: 52),
          ],
        ),
        width: 720,
      );
      expect(find.byType(LuminaireIllustration),
          findsNWidgets(seedLuminaires.length));
    });

    testWidgets("polar chart renders for seed luminaires", (tester) async {
      for (final id in [
        "led_panel_600x600_36w",
        "led_street_80w",
        "led_emergency_3w",
        "led_spot_7w",
      ]) {
        await _pump(
          tester,
          LuminairePolarChart(luminaire: seedLuminaireById[id]!),
          width: 320,
        );
        expect(find.byType(LuminairePolarChart), findsOneWidget);
      }
    });

    testWidgets("room plan renders incl. corridor and empty cases",
        (tester) async {
      await _pump(
        tester,
        const RoomPlan(
          lengthM: 6,
          widthM: 4,
          wallMarginM: 0.5,
          positions: [(1.5, 1), (4.5, 1), (1.5, 3), (4.5, 3)],
        ),
      );
      await _pump(
        tester,
        const RoomPlan(
            lengthM: 30, widthM: 1.8, positions: [(7.5, 0.9), (22.5, 0.9)]),
        width: 720,
      );
      await _pump(
        tester,
        const RoomPlan(lengthM: 4, widthM: 4, positions: []),
        width: 180,
      );
      await _pump(
        tester,
        const RoomPlan(lengthM: 0, widthM: 4, positions: []),
        width: 180,
      );
    });
  });

  group("module illustrations", () {
    const kinds = [
      "codes",
      "lighting",
      "point",
      "layout",
      "emergency",
      "database",
      "lumen",
      "power",
      "transformer",
      "generator",
      "ups",
      "battery",
      "pf",
      "earthing",
      "cable",
      "vd",
      "panel",
      "tools",
      "load",
      "ai",
      "boq",
      "drawing",
      "sld",
      "fire",
      "detector",
      "loop",
      "sounder",
      "cctv",
      "access",
      "cabling",
      "site",
      "insulation",
      "loop_test",
      "rcd",
      "earth_test",
      "continuity",
      "records",
      "checklist",
      "project",
      "unknown-kind",
    ];
    testWidgets("every kind renders active and inactive", (tester) async {
      for (final active in [true, false]) {
        await _pump(
          tester,
          Wrap(
            children: [
              for (final k in kinds)
                ModuleIllustration(kind: k, size: 46, active: active),
            ],
          ),
          width: 720,
          brightness: active ? Brightness.light : Brightness.dark,
        );
        expect(find.byType(ModuleIllustration), findsNWidgets(kinds.length));
      }
    });
  });

  group("device illustrations and charts", () {
    testWidgets("breaker glyphs: families, phases, states, tiny width",
        (tester) async {
      await _pump(
        tester,
        const Wrap(
          children: [
            BreakerGlyph(family: "mcb", label: "C16", phase: "L1"),
            BreakerGlyph(family: "rcd", label: "40A", phase: "L2"),
            BreakerGlyph(family: "rcbo", label: "B16", phase: "L3"),
            BreakerGlyph(family: "mccb", label: "250A", phase: "3φ"),
            BreakerGlyph(family: "acb", label: "1600A", phase: "3φ"),
            BreakerGlyph(family: "mcb", label: "C6", ok: false),
            BreakerGlyph(family: "mcb", label: "C16", width: 14, height: 32),
            BreakerGlyph(family: "acb", label: "800A", width: 14, height: 32),
          ],
        ),
        width: 720,
      );
      expect(find.byType(BreakerGlyph), findsNWidgets(8));
    });

    testWidgets("breaker B/C/D curves with operating point", (tester) async {
      for (final curve in ["B", "C", "D"]) {
        for (final width in [180.0, 360.0, 720.0]) {
          await _pump(
            tester,
            BreakerCurveChart(selectedCurve: curve, operatingMultiple: 12),
            width: width,
          );
        }
      }
      await _pump(tester, const BreakerCurveChart(selectedCurve: "C"));
    });

    testWidgets("cable cross-sections", (tester) async {
      await _pump(
        tester,
        const Column(
          children: [
            CableCrossSection(sizeMm2: 10, phases: 3),
            CableCrossSection(
                sizeMm2: 240, phases: 3, material: "Al", peSizeMm2: 120),
            CableCrossSection(sizeMm2: 2.5, phases: 1, insulation: "XLPE"),
          ],
        ),
        width: 360,
      );
      expect(find.byType(CableCrossSection), findsNWidgets(3));
    });

    testWidgets("source, capacitor, earthing, battery visuals", (tester) async {
      await _pump(
        tester,
        const Column(
          children: [
            SourceLoadDiagram(
                kind: "transformer",
                loadFraction: 0.8,
                loadLabel: "400 kVA",
                ratingLabel: "500 kVA"),
            SourceLoadDiagram(
                kind: "generator",
                loadFraction: 1.1,
                loadLabel: "peak",
                ratingLabel: "400 kVA"),
            SourceLoadDiagram(
                kind: "ups",
                loadFraction: 0.5,
                loadLabel: "20 kVA",
                ratingLabel: "30 kVA"),
            CapacitorBankVisual(steps: 12, stepKvar: 5, bankKvar: 60),
            EarthingDiagram(rodCount: 1, rodLengthM: 3, actualOhm: 25),
            EarthingDiagram(
                rodCount: 8, rodLengthM: 2.4, actualOhm: 4.2, targetOhm: 10),
            BatteryBlocksVisual(
                blocksPerString: 16, strings: 2, label: "192 V"),
          ],
        ),
        width: 360,
      );
    });

    testWidgets("fire and ELV visuals", (tester) async {
      await _pump(
        tester,
        const Column(
          children: [
            FireLoopVisual(
                devices: 136,
                isolators: 6,
                endVoltageBreakV: 21.2,
                supplyVoltageV: 24),
            SounderCoverageVisual(radiusM: 8.9, spacingM: 12.6, count: 13),
            CctvVisual(cameras: 0),
            CctvVisual(cameras: 4),
            CctvVisual(cameras: 24),
            AccessControlVisual(doors: 8, readers: 8, locks: 8),
            StructuredCablingVisual(
                channelLengthM: 88, pdVoltageV: 44.3, pdPowerW: 20),
          ],
        ),
        width: 360,
      );
    });

    testWidgets("test instrument visuals, pass and fail", (tester) async {
      for (final kind in ["insulation", "loop", "rcd", "earth", "continuity"]) {
        await _pump(
          tester,
          Column(
            children: [
              TestInstrumentVisual(kind: kind, passed: true),
              TestInstrumentVisual(kind: kind, passed: false),
            ],
          ),
          width: 320,
        );
      }
    });

    testWidgets("bar and line charts incl. empty data", (tester) async {
      await _pump(
        tester,
        Column(
          children: [
            HorizontalBarChart(
              bars: const [
                BarDatum(
                    label: "Ib",
                    value: 25,
                    display: "25 A",
                    color: Colors.blue),
                BarDatum(
                    label: "In",
                    value: 32,
                    display: "32 A",
                    color: Colors.amber),
                BarDatum(
                    label: "Iz",
                    value: 43,
                    display: "43 A",
                    color: Colors.green),
              ],
              markerValue: 32,
              markerLabel: "In",
            ),
            const HorizontalBarChart(bars: []),
            EngineeringLineChart(
              series: [
                LineSeries(
                  points: const [Offset(0, 400), Offset(50, 393)],
                  color: Colors.teal,
                  fill: true,
                ),
              ],
              thresholdY: 380,
              thresholdLabel: "-5%",
              xLabel: "m",
              yLabel: "V",
            ),
            const EngineeringLineChart(series: []),
            const VisualLoadBar(label: "load", fraction: 0, display: "0%"),
            const VisualLoadBar(label: "load", fraction: 1.3, display: "130%"),
            const VisualLoadBar(
                label: "load", fraction: double.nan, display: "-"),
          ],
        ),
        width: 360,
      );
    });

    testWidgets("visual frame with legend and caption", (tester) async {
      await _pump(
        tester,
        VisualFrame(
          title: _ar.t("vis_diagram"),
          caption: _ar.t("vis_cable_caption"),
          legend: const [
            VisualLegendItem("L1", Colors.red),
            VisualLegendItem("PE", Colors.green),
          ],
          child: const CableCrossSection(sizeMm2: 16, phases: 3),
        ),
        width: 360,
      );
      expect(find.text(_ar.t("vis_diagram")), findsOneWidget);
    });
  });

  group("panel front layout model", () {
    test("device module widths by family and phases", () {
      final layout = PanelFrontLayout.fromPanel(_panel(const [
        PanelCircuit(name: "mcb1", currentA: 10, phases: 1, lengthM: 10),
        PanelCircuit(
            name: "rcbo1", currentA: 10, phases: 1, lengthM: 10, rcdMa: 30),
        PanelCircuit(name: "mcb3", currentA: 20, phases: 3, lengthM: 10),
        PanelCircuit(
            name: "rcbo3", currentA: 20, phases: 3, lengthM: 10, rcdMa: 30),
        PanelCircuit(name: "mccb", breakerInA: 250, phases: 3, lengthM: 10),
        PanelCircuit(name: "acb", breakerInA: 800, phases: 3, lengthM: 10),
      ]));
      final byName = {for (final d in layout.devices) d.name: d};
      expect(byName["mcb1"]!.family, "mcb");
      expect(byName["mcb1"]!.modules, 1);
      expect(byName["rcbo1"]!.family, "rcbo");
      expect(byName["rcbo1"]!.modules, 2);
      expect(byName["mcb3"]!.family, "mcb");
      expect(byName["mcb3"]!.modules, 3);
      expect(byName["rcbo3"]!.family, "rcbo");
      expect(byName["rcbo3"]!.modules, 4);
      expect(byName["mccb"]!.family, "mccb");
      expect(byName["mccb"]!.modules, 4);
      expect(byName["acb"]!.family, "acb");
      expect(byName["acb"]!.modules, 8);
    });

    test("editor fallback estimates rating from load current", () {
      final layout = PanelFrontLayout.fromPanel(_panel(const [
        PanelCircuit(name: "est", currentA: 20, phases: 1, lengthM: 10),
        PanelCircuit(name: "fixed", breakerInA: 16, phases: 1, lengthM: 10),
        PanelCircuit(name: "kw", loadKw: 2.3, pf: 1, phases: 1, lengthM: 10),
      ]));
      final byName = {for (final d in layout.devices) d.name: d};
      expect(byName["est"]!.breakerInA, 20);
      expect(byName["est"]!.estimated, isTrue);
      expect(byName["fixed"]!.breakerInA, 16);
      expect(byName["fixed"]!.estimated, isFalse);
      // 2.3 kW single-phase on a 400 V 3-phase panel: 2300/(400/sqrt3)
      // = 9.959 A -> next standard breaker is 10 A.
      expect(byName["kw"]!.ibA, closeTo(9.959, 0.01));
      expect(byName["kw"]!.breakerInA, 10);
    });

    test("spare ways and row wrapping", () {
      final layout = PanelFrontLayout.fromPanel(_panel(
        [
          for (var i = 0; i < 20; i++)
            PanelCircuit(name: "c$i", currentA: 10, phases: 1, lengthM: 5),
        ],
        config: const PanelConfig(
            name: "DB-W", modulesPerRow: 12, spareModulesPct: 25),
      ));
      // 20 circuits (20 modules) + incoming MCB 3 modules = 23 used;
      // +25% spare -> 29 with spare -> 6 spare ways.
      expect(layout.modulesUsed, 23);
      expect(layout.modulesWithSpare, 29);
      expect(layout.spareWays, 6);
      expect(layout.devices.length, 26);
      expect(layout.devices.where((d) => d.isSpare).length, 6);
      for (final row in layout.rows) {
        final used = row.fold<int>(0, (s, d) => s + d.modules);
        expect(used, lessThanOrEqualTo(layout.modulesPerRow));
        var slot = 0;
        for (final d in row) {
          expect(d.slotStart, slot);
          slot += d.modules;
        }
      }
    });

    test("fromOutcome mirrors the calculated schedule", () {
      final layout = PanelFrontLayout.fromOutcome(_db1Panel(), _db1Outcome());
      expect(layout.modulesUsed, 13);
      expect(layout.modulesWithSpare, 16);
      expect(layout.spareWays, 3);
      expect(layout.incoming.breakerInA, 32);
      expect(layout.incoming.family, "mcb");
      expect(layout.incoming.modules, 3);
      expect(layout.ikKa, closeTo(13.554, 0.01));
      final lighting = layout.devices.firstWhere((d) => d.name == "Lighting");
      expect(lighting.label, "B16");
      expect(lighting.family, "rcbo");
      expect(lighting.modules, 2);
      expect(lighting.phase, "L1");
      expect(lighting.ok, isTrue);
      final ac = layout.devices.firstWhere((d) => d.name == "AC");
      expect(ac.phases, 3);
      expect(ac.phase, "3φ");
      expect(ac.modules, 3);
    });

    testWidgets("panel front renders and breaker tap reports circuit",
        (tester) async {
      final semantics = tester.ensureSemantics();
      final layout = PanelFrontLayout.fromOutcome(_db1Panel(), _db1Outcome());
      int? tapped;
      await _pump(
        tester,
        PanelFront(
          layout: layout,
          strings: _ar,
          onCircuitTap: (i) => tapped = i,
        ),
        width: 720,
      );
      expect(find.byType(PanelFront), findsOneWidget);
      await tester.tap(find.byTooltip("Lighting · B16"));
      await tester.pump();
      expect(tapped, 0);
      semantics.dispose();
    });

    testWidgets("panel front at narrow width and thumbnail render",
        (tester) async {
      final layout = PanelFrontLayout.fromPanel(_db1Panel());
      await _pump(
        tester,
        PanelFront(layout: layout, strings: _en),
        width: 200,
        direction: TextDirection.ltr,
      );
      await _pump(
        tester,
        PanelFrontThumbnail(layout: layout, strings: _ar),
        width: 120,
      );
      expect(find.byType(PanelFrontThumbnail), findsOneWidget);
    });
  });

  group("result visuals dispatcher", () {
    CalcResult result(String id, Map<String, double> values,
            {Map<String, String> inputs = const {},
            Map<String, dynamic> details = const {},
            bool ok = true}) =>
        CalcResult(
          calculator: id,
          inputs: inputs,
          values: values,
          steps: const [],
          assumptions: const [],
          warningKeys: const [],
          references: const [],
          ok: ok,
          details: details,
        );

    Map<String, CalcResult> allResults() {
      final panelOutcome = _db1Outcome();
      final pointGrid = calculatePointGrid(
        lengthM: 4,
        widthM: 2,
        ceilingM: 2.8,
        workplaneM: 0.8,
        luminaire: seedLuminaireById["led_panel_600x600_36w"]!,
        rows: 1,
        cols: 2,
        maintenanceFactor: 1,
        includeIndirect: false,
        gridNx: 4,
        gridNy: 2,
        wallMarginM: 0,
      );
      final layout = calculateLayout(
        lengthM: 6,
        widthM: 4,
        ceilingM: 3.2,
        workplaneM: 0.8,
        luminaire: seedLuminaireById["led_panel_600x600_36w"]!,
        spaceTypeId: "office",
      );
      final sld = generateSld(
        panelName: "MDB-1",
        voltageV: 400,
        phases: 3,
        earthing: "TN",
        incomingInA: 250,
        incomingCurve: "C",
        busbarA: 250,
        ikKa: 18,
        circuits: const [
          SldFeederInput(
              name: "Lighting",
              phases: 1,
              assignedPhase: "L1",
              breakerInA: 16,
              breakerCurve: "B",
              cableSizeMm2: 2.5,
              lengthM: 30,
              demandKw: 2.3,
              rcdMa: 30,
              ok: true),
          SldFeederInput(
              name: "AC",
              phases: 3,
              breakerInA: 32,
              breakerCurve: "C",
              cableSizeMm2: 6,
              lengthM: 20,
              demandKw: 7.5,
              ok: false),
        ],
      );
      return {
        "cable_sizing": calculateCableSizing(
          powerKw: 15,
          phases: 3,
          voltageV: 400,
          pf: 0.85,
          material: "Cu",
          insulation: "PVC",
          ambientC: 40,
          groupedCircuits: 1,
          lengthM: 30,
          vdLimitPercent: 5,
          reference: "iec_typical",
        ),
        "voltage_drop": calculateVoltageDrop(
          currentA: 40,
          lengthM: 50,
          sizeMm2: 10,
          material: "Cu",
          phases: 3,
          voltageV: 400,
          pf: 0.9,
          conductorTempC: 70,
          reactanceOhmPerKm: 0.08,
        ),
        "load_schedule": calculateLoadSchedule(
          voltageV: 400,
          items: const [
            LoadItem(
                name: "Lighting",
                qty: 10,
                unitW: 36,
                pf: 0.95,
                demandFactor: 0.9,
                phases: 1),
            LoadItem(
                name: "AC",
                qty: 1,
                unitW: 3000,
                pf: 0.85,
                demandFactor: 1,
                phases: 3),
          ],
        ),
        "lighting": calculateLighting(
          lengthM: 6,
          widthM: 4,
          ceilingM: 3.2,
          workplaneM: 0.8,
          targetLux: 300,
          lumens: 3200,
          watts: 32,
          maintenanceFactor: 0.8,
          reflectanceSet: "70/50/20",
        ),
        "lighting_point_grid": pointGrid.result,
        "lighting_layout": layout.result,
        "emergency_lighting": calculateEmergency(
          routeLengthM: 10,
          routeWidthM: 1.8,
          mountingHeightM: 2.5,
          spacingM: 5,
          luminaire: seedLuminaireById["led_emergency_3w"]!,
          durationH: 1,
        ),
        "fault_level": calculateFaultLevel(
          voltageV: 400,
          phases: 3,
          sourceType: "utility",
          utilityIkKa: 25,
          xrRatio: 10,
          cableChain: const [
            CableSegment(lengthM: 50, sizeMm2: 95, parallelRuns: 2)
          ],
        ),
        "panel_design": panelOutcome.result,
        "transformer_sizing": calculateTransformerSizing(
            demandKva: 400, loadingTarget: 0.8, pf: 0.9, voltageV: 400),
        "generator_sizing": calculateGeneratorSizing(
          runningKw: 100,
          runningPf: 0.8,
          largestMotorKw: 30,
          motorPf: 0.85,
          motorEfficiency: 0.9,
          startMethod: "dol",
        ),
        "ups_sizing": calculateUpsSizing(
            loadKw: 18, loadPf: 0.9, autonomyMin: 15, batteryVoltageV: 192),
        "pf_correction": calculatePfCorrection(
          loadKw: 100,
          pfInitial: 0.75,
          pfTarget: 0.95,
          voltageV: 400,
          phases: 3,
          shortCircuitKva: 10000,
        ),
        "earthing": calculateEarthing(
          soilResistivityOhmM: 100,
          rodLengthM: 3,
          rodDiameterMm: 16,
          rodCount: 4,
          targetOhm: 10,
          earthingSystem: "TT",
          rcdMa: 30,
          plateAreaM2: 0.5,
        ),
        "sld_generation": sld.result,
        "detector_layout":
            calculateDetectorLayout(lengthM: 12, widthM: 8, ceilingHeightM: 3),
        "fire_loop": calculateFireLoop(
          detectors: 100,
          callPoints: 20,
          sounders: 10,
          ioModules: 6,
          loopLengthM: 800,
        ),
        "fire_battery":
            calculateFireBattery(quiescentCurrentMa: 500, alarmCurrentMa: 2000),
        "sounder_coverage":
            calculateSounderCoverage(areaM2: 2000, ambientNoiseDba: 70),
        "cctv_budget": calculateCctvBudget(
          cameras: const [
            CameraGroup(
                count: 16, wattsEach: 7, bitrateMbpsEach: 4, motionPct: 50),
            CameraGroup(count: 4, poeClass: "at", bitrateMbpsEach: 8),
          ],
          switchPoeBudgetW: 370,
          diskSizeTb: 8,
        ),
        "access_control": calculateAccessControl(
            doors: 8, lockType: "strike", psuCurrentA: 5),
        "structured_cabling": calculateStructuredCabling(
          horizontalLengthM: 80,
          patchCordM: 8,
          pdPowerW: 20,
        ),
        "insulation_test": calculateInsulationTest(
          measuredMohm: 2,
          circuitVoltageV: 400,
          testVoltageV: 500,
          ambientTempC: 30,
        ),
        "loop_impedance_test": calculateLoopImpedanceTest(
          measuredZsOhm: 0.8,
          u0V: 230,
          breakerInA: 16,
          breakerCurve: "C",
        ),
        "rcd_test": calculateRcdTest(
          idnMa: 30,
          tripTime1xMs: 180,
          tripTime5xMs: 25,
          rampTripMa: 22,
        ),
        "earth_electrode_test": calculateEarthElectrodeTest(
          measuredRaOhm: 18,
          idnMa: 30,
          electrodeLengthM: 3,
        ),
        "continuity_test": calculateContinuityR1R2(
          lengthM: 30,
          phaseSizeMm2: 2.5,
          cpcSizeMm2: 1.5,
          measuredOhm: 0.58,
          zeOhm: 0.35,
          breakerInA: 16,
          breakerCurve: "C",
        ),
        "test_session": calculateTestSession(records: const [
          TestRecord(id: "1", testType: "insulation", passed: true),
          TestRecord(id: "2", testType: "rcd", passed: false),
        ]),
        "commissioning_checklist": calculateCommissioningChecklist(
          panelType: "final",
          earthingSystem: "TN",
          hasRcd: true,
          phases: 3,
        ),
      };
    }

    testWidgets("every calculator result shows at least one diagram frame",
        (tester) async {
      for (final entry in allResults().entries) {
        await _pump(
          tester,
          ResultVisuals(result: entry.value, strings: _ar),
          width: 360,
        );
        expect(find.byType(VisualFrame), findsAtLeastNWidgets(1),
            reason: "${entry.key} should render a diagram");
      }
    });

    testWidgets("representative results render in dark theme and English",
        (tester) async {
      final results = allResults();
      for (final key in [
        "cable_sizing",
        "pf_correction",
        "earthing",
        "lighting_layout",
        "panel_design",
        "fire_loop",
        "loop_impedance_test",
      ]) {
        await _pump(
          tester,
          ResultVisuals(result: results[key]!, strings: _en),
          width: 320,
          brightness: Brightness.dark,
          direction: TextDirection.ltr,
        );
        expect(find.byType(VisualFrame), findsAtLeastNWidgets(1), reason: key);
      }
    });

    testWidgets("fallback visuals for unknown calculators", (tester) async {
      await _pump(
        tester,
        ResultVisuals(
          result: result("future_calc", {"a": 3, "b": 7.5}),
          strings: _ar,
        ),
        width: 360,
      );
      expect(find.byType(VisualFrame), findsAtLeastNWidgets(1));
    });

    testWidgets("failed results still render their diagrams", (tester) async {
      await _pump(
        tester,
        ResultVisuals(
          result: calculateInsulationTest(
            measuredMohm: 0.2,
            circuitVoltageV: 400,
            testVoltageV: 500,
            ambientTempC: 20,
          ),
          strings: _ar,
        ),
        width: 360,
      );
      expect(find.byType(VisualFrame), findsAtLeastNWidgets(1));
    });
  });

  group("PDF visuals", () {
    test("result, panel-front and room-plan PDFs build", () async {
      final font = pw.Font.ttf(
          await rootBundle.load("assets/fonts/NotoSansArabic-Regular.ttf"));
      final fontBold = pw.Font.ttf(
          await rootBundle.load("assets/fonts/NotoSansArabic-Bold.ttf"));
      const dir = pw.TextDirection.rtl;

      final cable = calculateCableSizing(
        powerKw: 15,
        phases: 3,
        voltageV: 400,
        pf: 0.85,
        material: "Cu",
        insulation: "PVC",
        ambientC: 40,
        groupedCircuits: 1,
        lengthM: 30,
        vdLimitPercent: 5,
        reference: "iec_typical",
      );
      final pf = calculatePfCorrection(
        loadKw: 100,
        pfInitial: 0.75,
        pfTarget: 0.95,
        voltageV: 400,
        phases: 3,
        shortCircuitKva: 10000,
      );
      final earthing = calculateEarthing(
        soilResistivityOhmM: 100,
        rodLengthM: 3,
        rodDiameterMm: 16,
        rodCount: 4,
        targetOhm: 10,
        earthingSystem: "TT",
        rcdMa: 30,
        plateAreaM2: 0.5,
      );
      final lighting = calculateLayout(
        lengthM: 6,
        widthM: 4,
        ceilingM: 3.2,
        workplaneM: 0.8,
        luminaire: seedLuminaireById["led_panel_600x600_36w"]!,
        spaceTypeId: "office",
      );
      final layout = PanelFrontLayout.fromOutcome(_db1Panel(), _db1Outcome());

      final doc = pw.Document();
      doc.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          build: (ctx) => [
            pdfResultVisuals(cable, _ar, font, fontBold, dir),
            pdfResultVisuals(pf, _ar, font, fontBold, dir),
            pdfResultVisuals(earthing, _ar, font, fontBold, dir),
            pdfResultVisuals(lighting.result, _ar, font, fontBold, dir),
            pdfPanelFront(layout, _ar, font, fontBold, dir),
            pdfRoomPlan(
              lengthM: lighting.lengthM,
              widthM: lighting.widthM,
              positions: lighting.positions,
              wallMarginM: lighting.wallMarginM,
              font: font,
              fontBold: fontBold,
            ),
          ],
        ),
      );
      final bytes = await doc.save();
      expect(bytes.length, greaterThan(2000));
      expect(String.fromCharCodes(bytes.take(4)), "%PDF");
    });
  });
}
