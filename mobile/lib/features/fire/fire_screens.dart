import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";

import "../../core/calc/calc_result.dart";
import "../../core/calc/fire_elv.dart";
import "../../core/l10n/app_strings.dart";
import "../calculators/widgets/number_field.dart";
import "../calculators/widgets/result_view.dart";

/// Phase 6 calculator screens: loop design, fire-alarm battery,
/// sounder coverage, CCTV budget, access-control budget and
/// structured cabling / PoE. Each form validates, runs the Dart
/// mirror (fire_elv.dart) and shows the shared ResultView (values,
/// steps, warnings, clause refs, save-to-project, PDF export).

abstract class _FireFormState<T extends ConsumerStatefulWidget>
    extends ConsumerState<T> {
  final formKey = GlobalKey<FormState>();
  CalcResult? result;
  String? error;

  String get titleKey;
  List<Widget> fields(AppStrings s);
  CalcResult compute(AppStrings s);
  List<TextEditingController> get controllers;

  @override
  void dispose() {
    for (final c in controllers) {
      c.dispose();
    }
    super.dispose();
  }

  String? requiredNum(String? v, AppStrings s) {
    if (v == null || v.trim().isEmpty) return s.t("err_required");
    if (double.tryParse(v.trim()) == null) return s.t("err_number");
    return null;
  }

  String? optionalNum(String? v, AppStrings s) {
    if (v == null || v.trim().isEmpty) return null;
    if (double.tryParse(v.trim()) == null) return s.t("err_number");
    return null;
  }

  double? opt(TextEditingController c) => parseNum(c);
  double req(TextEditingController c) => parseNum(c) ?? 0;
  int reqInt(TextEditingController c) => (parseNum(c) ?? 0).round();
  int? optInt(TextEditingController c) => parseNum(c)?.round();

  void _calculate(AppStrings s) {
    if (!formKey.currentState!.validate()) return;
    try {
      setState(() {
        result = compute(s);
        error = null;
      });
    } on CalcValidationException catch (e) {
      setState(() {
        result = null;
        error = "${e.field}: ${e.message}";
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(s.t(titleKey))),
      body: Form(
        key: formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            ...fields(s),
            const SizedBox(height: 12),
            FilledButton.icon(
              icon: const Icon(Icons.calculate_outlined),
              label: Text(s.t("calculate")),
              onPressed: () => _calculate(s),
            ),
            if (error != null) ...[
              const SizedBox(height: 12),
              Card(
                color: Theme.of(context).colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(error!, textDirection: TextDirection.ltr),
                ),
              ),
            ],
            if (result != null) ...[
              const SizedBox(height: 16),
              ResultView(result: result!, title: s.t(titleKey)),
            ],
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Loop design
// ---------------------------------------------------------------------------

class FireLoopScreen extends ConsumerStatefulWidget {
  const FireLoopScreen({super.key});
  @override
  ConsumerState<FireLoopScreen> createState() => _FireLoopState();
}

class _FireLoopState extends _FireFormState<FireLoopScreen> {
  final _detectors = TextEditingController(text: "100");
  final _callPoints = TextEditingController(text: "20");
  final _sounders = TextEditingController(text: "10");
  final _ioModules = TextEditingController(text: "6");
  final _devicesPerLoop = TextEditingController(text: "126");
  final _isolatorEvery = TextEditingController(text: "32");
  final _loopLength = TextEditingController(text: "800");
  final _cableSize = TextEditingController(text: "1.5");
  final _supplyV = TextEditingController(text: "24");
  final _minDeviceV = TextEditingController(text: "17");
  final _quiescentMa = TextEditingController(text: "0.5");
  final _detectorAlarmMa = TextEditingController(text: "15");
  final _sounderAlarmMa = TextEditingController(text: "20");
  final _alarmDetectors = TextEditingController(text: "1");
  final _loopMaxCurrent = TextEditingController(text: "500");
  final _conductorTemp = TextEditingController(text: "20");

  @override
  String get titleKey => "fire_loop_t";

  @override
  List<TextEditingController> get controllers => [
        _detectors, _callPoints, _sounders, _ioModules, _devicesPerLoop,
        _isolatorEvery, _loopLength, _cableSize, _supplyV, _minDeviceV,
        _quiescentMa, _detectorAlarmMa, _sounderAlarmMa, _alarmDetectors,
        _loopMaxCurrent, _conductorTemp,
      ];

  @override
  List<Widget> fields(AppStrings s) => [
        NumberField(label: s.t("fe_detectors"), unit: "", controller: _detectors,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("fe_call_points"), unit: "", controller: _callPoints,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("fe_sounders"), unit: "", controller: _sounders,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("fe_io_modules"), unit: "", controller: _ioModules,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("fe_devices_per_loop"), unit: "", controller: _devicesPerLoop,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("fe_isolator_every"), unit: "", controller: _isolatorEvery,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("fe_loop_length"), unit: "m", controller: _loopLength,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("fe_cable_size"), unit: "mm2", controller: _cableSize,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("fe_supply_v"), unit: "V", controller: _supplyV,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("fe_min_device_v"), unit: "V", controller: _minDeviceV,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("fe_quiescent_ma"), unit: "mA", controller: _quiescentMa,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("fe_detector_alarm_ma"), unit: "mA", controller: _detectorAlarmMa,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("fe_sounder_alarm_ma"), unit: "mA", controller: _sounderAlarmMa,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("fe_alarm_detectors"), unit: "", controller: _alarmDetectors,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("fe_loop_max_current"), unit: "mA", controller: _loopMaxCurrent,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("fe_conductor_temp"), unit: "C", controller: _conductorTemp,
            validator: (v) => requiredNum(v, s)),
      ];

  @override
  CalcResult compute(AppStrings s) => calculateFireLoop(
        detectors: reqInt(_detectors),
        callPoints: reqInt(_callPoints),
        sounders: reqInt(_sounders),
        ioModules: reqInt(_ioModules),
        devicesPerLoop: reqInt(_devicesPerLoop),
        isolatorEvery: reqInt(_isolatorEvery),
        loopLengthM: req(_loopLength),
        cableSizeMm2: req(_cableSize),
        conductorTempC: req(_conductorTemp),
        supplyVoltageV: req(_supplyV),
        minDeviceVoltageV: req(_minDeviceV),
        quiescentMaPerDevice: req(_quiescentMa),
        detectorAlarmMa: req(_detectorAlarmMa),
        sounderAlarmMa: req(_sounderAlarmMa),
        alarmDetectors: reqInt(_alarmDetectors),
        loopMaxCurrentMa: req(_loopMaxCurrent),
      );
}

// ---------------------------------------------------------------------------
// Fire-alarm battery
// ---------------------------------------------------------------------------

class FireBatteryScreen extends ConsumerStatefulWidget {
  const FireBatteryScreen({super.key});
  @override
  ConsumerState<FireBatteryScreen> createState() => _FireBatteryState();
}

class _FireBatteryState extends _FireFormState<FireBatteryScreen> {
  final _quiescent = TextEditingController(text: "500");
  final _alarm = TextEditingController(text: "2000");
  final _standby = TextEditingController(text: "24");
  final _alarmMinutes = TextEditingController(text: "30");
  final _aging = TextEditingController(text: "1.25");
  final _batteryV = TextEditingController(text: "24");
  final _charger = TextEditingController();

  @override
  String get titleKey => "fire_battery_t";

  @override
  List<TextEditingController> get controllers =>
      [_quiescent, _alarm, _standby, _alarmMinutes, _aging, _batteryV, _charger];

  @override
  List<Widget> fields(AppStrings s) => [
        NumberField(label: s.t("fe_quiescent_current"), unit: "mA", controller: _quiescent,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("fe_alarm_current"), unit: "mA", controller: _alarm,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("fe_standby_hours"), unit: "h", controller: _standby,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("fe_alarm_minutes"), unit: "min", controller: _alarmMinutes,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("fe_aging_factor"), unit: "", controller: _aging,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("fe_battery_v"), unit: "V", controller: _batteryV,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("fe_charger_current"), unit: "A", controller: _charger,
            validator: (v) => optionalNum(v, s)),
      ];

  @override
  CalcResult compute(AppStrings s) => calculateFireBattery(
        quiescentCurrentMa: req(_quiescent),
        alarmCurrentMa: req(_alarm),
        standbyHours: req(_standby),
        alarmMinutes: req(_alarmMinutes),
        agingFactor: req(_aging),
        batteryVoltageV: req(_batteryV),
        chargerCurrentA: opt(_charger),
      );
}

// ---------------------------------------------------------------------------
// Sounder coverage
// ---------------------------------------------------------------------------

class SounderScreen extends ConsumerStatefulWidget {
  const SounderScreen({super.key});
  @override
  ConsumerState<SounderScreen> createState() => _SounderState();
}

class _SounderState extends _FireFormState<SounderScreen> {
  final _area = TextEditingController(text: "2000");
  final _ambient = TextEditingController(text: "70");
  final _output = TextEditingController(text: "100");
  final _roomLoss = TextEditingController(text: "6");
  final _enclosedRooms = TextEditingController(text: "0");
  final _required = TextEditingController();
  bool _sleeping = false;

  @override
  String get titleKey => "fire_sounder_t";

  @override
  List<TextEditingController> get controllers =>
      [_area, _ambient, _output, _roomLoss, _enclosedRooms, _required];

  @override
  List<Widget> fields(AppStrings s) => [
        NumberField(label: s.t("fe_area"), unit: "m2", controller: _area,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("fe_ambient_noise"), unit: "dB(A)", controller: _ambient,
            validator: (v) => requiredNum(v, s)),
        SwitchListTile(
          title: Text(s.t("fe_sleeping_area")),
          value: _sleeping,
          onChanged: (v) => setState(() => _sleeping = v),
        ),
        NumberField(label: s.t("fe_sounder_output"), unit: "dB(A)", controller: _output,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("fe_room_loss"), unit: "dB", controller: _roomLoss,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("fe_enclosed_rooms"), unit: "", controller: _enclosedRooms,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("fe_required_dba"), unit: "dB(A)", controller: _required,
            validator: (v) => optionalNum(v, s)),
      ];

  @override
  CalcResult compute(AppStrings s) => calculateSounderCoverage(
        areaM2: req(_area),
        ambientNoiseDba: req(_ambient),
        sleepingArea: _sleeping,
        sounderOutputDba: req(_output),
        roomLossDb: req(_roomLoss),
        enclosedRooms: reqInt(_enclosedRooms),
        requiredDba: opt(_required),
      );
}

// ---------------------------------------------------------------------------
// CCTV budget
// ---------------------------------------------------------------------------

class _CameraGroupControllers {
  final count = TextEditingController(text: "16");
  final watts = TextEditingController();
  final bitrate = TextEditingController(text: "4");
  final hours = TextEditingController(text: "24");
  final motion = TextEditingController(text: "100");
  String poeClass = "at";

  void dispose() {
    for (final c in [count, watts, bitrate, hours, motion]) {
      c.dispose();
    }
  }
}

class CctvScreen extends ConsumerStatefulWidget {
  const CctvScreen({super.key});
  @override
  ConsumerState<CctvScreen> createState() => _CctvState();
}

class _CctvState extends _FireFormState<CctvScreen> {
  final List<_CameraGroupControllers> _groups = [_CameraGroupControllers()];
  final _switchBudget = TextEditingController(text: "370");
  final _nvrChannels = TextEditingController(text: "32");
  final _days = TextEditingController(text: "30");
  final _overhead = TextEditingController(text: "10");
  final _diskSize = TextEditingController(text: "8");
  final _nvrWatts = TextEditingController(text: "50");
  final _switchWatts = TextEditingController(text: "30");
  final _autonomy = TextEditingController(text: "30");
  final _pf = TextEditingController(text: "0.9");

  @override
  String get titleKey => "fire_cctv";

  @override
  List<TextEditingController> get controllers => [
        for (final g in _groups) ...[g.count, g.watts, g.bitrate, g.hours, g.motion],
        _switchBudget, _nvrChannels, _days, _overhead, _diskSize,
        _nvrWatts, _switchWatts, _autonomy, _pf,
      ];

  Widget _groupFields(AppStrings s, int index) {
    final g = _groups[index];
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text("${s.t("fe_camera_group")} ${index + 1}",
                    style: Theme.of(context).textTheme.titleSmall),
                if (_groups.length > 1)
                  IconButton(
                    icon: const Icon(Icons.delete_outline),
                    tooltip: s.t("delete"),
                    onPressed: () => setState(() {
                      _groups.removeAt(index).dispose();
                    }),
                  ),
              ],
            ),
            NumberField(label: s.t("fe_count"), unit: "", controller: g.count,
                validator: (v) => requiredNum(v, s)),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: "af", label: Text("af")),
                  ButtonSegment(value: "at", label: Text("at")),
                  ButtonSegment(value: "bt3", label: Text("bt3")),
                  ButtonSegment(value: "bt4", label: Text("bt4")),
                ],
                selected: {g.poeClass},
                onSelectionChanged: (v) =>
                    setState(() => g.poeClass = v.first),
              ),
            ),
            NumberField(label: s.t("fe_watts_each"), unit: "W", controller: g.watts,
                validator: (v) => optionalNum(v, s)),
            NumberField(label: s.t("fe_bitrate"), unit: "Mbps", controller: g.bitrate,
                validator: (v) => requiredNum(v, s)),
            NumberField(label: s.t("fe_record_hours"), unit: "h", controller: g.hours,
                validator: (v) => requiredNum(v, s)),
            NumberField(label: s.t("fe_motion"), unit: "%", controller: g.motion,
                validator: (v) => requiredNum(v, s)),
          ],
        ),
      ),
    );
  }

  @override
  List<Widget> fields(AppStrings s) => [
        for (var i = 0; i < _groups.length; i++) _groupFields(s, i),
        OutlinedButton.icon(
          icon: const Icon(Icons.add),
          label: Text(s.t("fe_add_group")),
          onPressed: () => setState(() => _groups.add(_CameraGroupControllers())),
        ),
        NumberField(label: s.t("fe_switch_budget"), unit: "W", controller: _switchBudget,
            validator: (v) => optionalNum(v, s)),
        NumberField(label: s.t("fe_nvr_channels"), unit: "", controller: _nvrChannels,
            validator: (v) => optionalNum(v, s)),
        NumberField(label: s.t("fe_recording_days"), unit: "", controller: _days,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("fe_storage_overhead"), unit: "%", controller: _overhead,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("fe_disk_size"), unit: "TB", controller: _diskSize,
            validator: (v) => optionalNum(v, s)),
        NumberField(label: s.t("fe_nvr_watts"), unit: "W", controller: _nvrWatts,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("fe_switch_watts"), unit: "W", controller: _switchWatts,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("fe_ups_autonomy"), unit: "min", controller: _autonomy,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("pf"), unit: "", controller: _pf,
            validator: (v) => requiredNum(v, s)),
      ];

  @override
  CalcResult compute(AppStrings s) => calculateCctvBudget(
        cameras: [
          for (final g in _groups)
            CameraGroup(
              count: reqInt(g.count),
              wattsEach: opt(g.watts),
              poeClass: g.poeClass,
              bitrateMbpsEach: req(g.bitrate),
              recordHoursPerDay: req(g.hours),
              motionPct: req(g.motion),
            )
        ],
        switchPoeBudgetW: opt(_switchBudget),
        nvrChannels: optInt(_nvrChannels),
        recordingDays: req(_days),
        storageOverheadPct: req(_overhead),
        diskSizeTb: opt(_diskSize),
        nvrWatts: req(_nvrWatts),
        switchWatts: req(_switchWatts),
        upsAutonomyMin: req(_autonomy),
        loadPf: req(_pf),
      );
}

// ---------------------------------------------------------------------------
// Access control
// ---------------------------------------------------------------------------

class AccessControlScreen extends ConsumerStatefulWidget {
  const AccessControlScreen({super.key});
  @override
  ConsumerState<AccessControlScreen> createState() => _AccessControlState();
}

class _AccessControlState extends _FireFormState<AccessControlScreen> {
  final _doors = TextEditingController(text: "8");
  final _readerMa = TextEditingController(text: "100");
  final _lockMa = TextEditingController();
  final _lockDuty = TextEditingController();
  final _doorsPerController = TextEditingController(text: "2");
  final _controllerMa = TextEditingController(text: "300");
  final _ancillaryMa = TextEditingController(text: "0");
  final _psuV = TextEditingController(text: "12");
  final _psuCurrent = TextEditingController();
  final _standby = TextEditingController(text: "4");
  final _alarmMinutes = TextEditingController(text: "30");
  final _aging = TextEditingController(text: "1.25");
  int _readersPerDoor = 1;
  String _lockType = "strike";

  @override
  String get titleKey => "fire_access";

  @override
  List<TextEditingController> get controllers => [
        _doors, _readerMa, _lockMa, _lockDuty, _doorsPerController,
        _controllerMa, _ancillaryMa, _psuV, _psuCurrent, _standby,
        _alarmMinutes, _aging,
      ];

  @override
  List<Widget> fields(AppStrings s) => [
        NumberField(label: s.t("fe_doors"), unit: "", controller: _doors,
            validator: (v) => requiredNum(v, s)),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 1, label: Text("1")),
              ButtonSegment(value: 2, label: Text("2")),
            ],
            selected: {_readersPerDoor},
            onSelectionChanged: (v) =>
                setState(() => _readersPerDoor = v.first),
          ),
        ),
        NumberField(label: s.t("fe_reader_ma"), unit: "mA", controller: _readerMa,
            validator: (v) => requiredNum(v, s)),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: SegmentedButton<String>(
            segments: [
              ButtonSegment(value: "maglock", label: Text(s.t("fe_maglock"))),
              ButtonSegment(value: "strike", label: Text(s.t("fe_strike"))),
            ],
            selected: {_lockType},
            onSelectionChanged: (v) => setState(() => _lockType = v.first),
          ),
        ),
        NumberField(label: s.t("fe_lock_ma"), unit: "mA", controller: _lockMa,
            validator: (v) => optionalNum(v, s)),
        NumberField(label: s.t("fe_lock_duty"), unit: "%", controller: _lockDuty,
            validator: (v) => optionalNum(v, s)),
        NumberField(label: s.t("fe_doors_per_controller"), unit: "", controller: _doorsPerController,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("fe_controller_ma"), unit: "mA", controller: _controllerMa,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("fe_ancillary_ma"), unit: "mA", controller: _ancillaryMa,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("fe_psu_v"), unit: "V", controller: _psuV,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("fe_psu_current"), unit: "A", controller: _psuCurrent,
            validator: (v) => optionalNum(v, s)),
        NumberField(label: s.t("fe_standby_hours"), unit: "h", controller: _standby,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("fe_alarm_minutes"), unit: "min", controller: _alarmMinutes,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("fe_aging_factor"), unit: "", controller: _aging,
            validator: (v) => requiredNum(v, s)),
      ];

  @override
  CalcResult compute(AppStrings s) => calculateAccessControl(
        doors: reqInt(_doors),
        readersPerDoor: _readersPerDoor,
        readerCurrentMa: req(_readerMa),
        lockType: _lockType,
        lockCurrentMa: opt(_lockMa),
        lockDutyPct: opt(_lockDuty),
        doorsPerController: reqInt(_doorsPerController),
        controllerCurrentMa: req(_controllerMa),
        ancillaryCurrentMa: req(_ancillaryMa),
        psuVoltageV: req(_psuV),
        psuCurrentA: opt(_psuCurrent),
        standbyHours: req(_standby),
        alarmMinutes: req(_alarmMinutes),
        agingFactor: req(_aging),
      );
}

// ---------------------------------------------------------------------------
// Structured cabling & PoE
// ---------------------------------------------------------------------------

class CablingScreen extends ConsumerStatefulWidget {
  const CablingScreen({super.key});
  @override
  ConsumerState<CablingScreen> createState() => _CablingState();
}

class _CablingState extends _FireFormState<CablingScreen> {
  final _horizontal = TextEditingController(text: "80");
  final _patch = TextEditingController(text: "8");
  final _pseVoltage = TextEditingController(text: "48");
  final _pdPower = TextEditingController(text: "20");
  final _conductorTemp = TextEditingController(text: "20");
  String _category = "cat6";
  String _poeStandard = "at";

  @override
  String get titleKey => "fire_cabling";

  @override
  List<TextEditingController> get controllers =>
      [_horizontal, _patch, _pseVoltage, _pdPower, _conductorTemp];

  @override
  List<Widget> fields(AppStrings s) => [
        NumberField(label: s.t("fe_horizontal_length"), unit: "m", controller: _horizontal,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("fe_patch_cord"), unit: "m", controller: _patch,
            validator: (v) => requiredNum(v, s)),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: "cat5e", label: Text("Cat5e")),
              ButtonSegment(value: "cat6", label: Text("Cat6")),
              ButtonSegment(value: "cat6a", label: Text("Cat6A")),
            ],
            selected: {_category},
            onSelectionChanged: (v) => setState(() => _category = v.first),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: "af", label: Text("af")),
              ButtonSegment(value: "at", label: Text("at")),
              ButtonSegment(value: "bt3", label: Text("bt3")),
              ButtonSegment(value: "bt4", label: Text("bt4")),
            ],
            selected: {_poeStandard},
            onSelectionChanged: (v) => setState(() => _poeStandard = v.first),
          ),
        ),
        NumberField(label: s.t("fe_pse_voltage"), unit: "V", controller: _pseVoltage,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("fe_pd_power"), unit: "W", controller: _pdPower,
            validator: (v) => requiredNum(v, s)),
        NumberField(label: s.t("fe_conductor_temp"), unit: "C", controller: _conductorTemp,
            validator: (v) => requiredNum(v, s)),
      ];

  @override
  CalcResult compute(AppStrings s) => calculateStructuredCabling(
        horizontalLengthM: req(_horizontal),
        patchCordM: req(_patch),
        category: _category,
        poeStandard: _poeStandard,
        pseVoltageV: req(_pseVoltage),
        pdPowerW: req(_pdPower),
        conductorTempC: req(_conductorTemp),
      );
}
