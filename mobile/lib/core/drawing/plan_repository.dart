/// Floor-plan persistence (Phase 9 Drawing Studio).
///
/// Mirrors the Phase 7 test-records pattern: a repository contract
/// with a SharedPreferences JSON implementation plus a Riverpod
/// notifier. Plans are stored standalone (keyed by plan id) and can
/// additionally be saved into a project as route/validation
/// CalcResults through the Phase 2 save-to-project flow, which is
/// how the Phase 8 BOQ takeoff consumes routed lengths.
library;

import "dart:convert";
import "dart:math";

import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:shared_preferences/shared_preferences.dart";

import "../calc/drawing.dart";

class StoredPlan {
  final String id;
  final FloorPlan plan;
  final DateTime updatedAt;
  const StoredPlan({required this.id, required this.plan, required this.updatedAt});

  Map<String, dynamic> toJson() => {
        "id": id,
        "plan": plan.toJson(),
        "updatedAt": updatedAt.toIso8601String(),
      };

  factory StoredPlan.fromJson(Map<String, dynamic> j) => StoredPlan(
        id: "${j["id"] ?? ""}",
        plan: FloorPlan.fromJson(
            Map<String, dynamic>.from(j["plan"] as Map? ?? const {})),
        updatedAt:
            DateTime.tryParse("${j["updatedAt"] ?? ""}") ?? DateTime.now(),
      );
}

abstract class PlanRepository {
  Future<List<StoredPlan>> loadAll();
  Future<void> saveAll(List<StoredPlan> plans);
}

class SharedPrefsPlanRepository implements PlanRepository {
  static const _key = "drawing_plans_v1";

  @override
  Future<List<StoredPlan>> loadAll() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .map((e) => StoredPlan.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<void> saveAll(List<StoredPlan> plans) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _key, jsonEncode(plans.map((p) => p.toJson()).toList()));
  }
}

/// In-memory repository for tests.
class InMemoryPlanRepository implements PlanRepository {
  List<StoredPlan> _plans = const [];

  @override
  Future<List<StoredPlan>> loadAll() async => List.of(_plans);

  @override
  Future<void> saveAll(List<StoredPlan> plans) async {
    _plans = List.of(plans);
  }
}

String newPlanId() {
  final now = DateTime.now().microsecondsSinceEpoch;
  final rand = Random().nextInt(1 << 32).toRadixString(16);
  return "p${now.toRadixString(16)}$rand";
}

final planRepositoryProvider =
    Provider<PlanRepository>((ref) => SharedPrefsPlanRepository());

class PlansNotifier extends StateNotifier<List<StoredPlan>> {
  final PlanRepository _repo;
  late final Future<void> _ready;

  PlansNotifier(this._repo) : super(const []) {
    _ready = _load();
  }

  Future<void> _load() async {
    final loaded = await _repo.loadAll();
    final createdDuringLoad =
        state.where((p) => !loaded.any((l) => l.id == p.id)).toList();
    state = [...createdDuringLoad, ...loaded];
  }

  Future<StoredPlan> create(FloorPlan plan) async {
    await _ready;
    final stored =
        StoredPlan(id: newPlanId(), plan: plan, updatedAt: DateTime.now());
    state = [stored, ...state];
    await _repo.saveAll(state);
    return stored;
  }

  Future<void> update(String id, FloorPlan plan) async {
    await _ready;
    state = [
      for (final p in state)
        if (p.id == id)
          StoredPlan(id: id, plan: plan, updatedAt: DateTime.now())
        else
          p
    ];
    await _repo.saveAll(state);
  }

  Future<void> delete(String id) async {
    await _ready;
    state = state.where((p) => p.id != id).toList();
    await _repo.saveAll(state);
  }
}

final plansProvider = StateNotifierProvider<PlansNotifier, List<StoredPlan>>(
    (ref) => PlansNotifier(ref.watch(planRepositoryProvider)));

/// Starter plan used by the "Sample plan" button: one office with a
/// panel, two circuits and a suggested device set ready to validate.
FloorPlan samplePlan() {
  const room = PlanRoom(
    id: "R1",
    name: "Office",
    lengthM: 6,
    widthM: 4,
    ceilingHeightM: 3.0,
    useType: "office",
    targetLux: 500,
    u0Target: 0.6,
  );
  final suggestion = suggestLayout(room: room);
  final suggested = (suggestion.details["devices"] as List)
      .map((e) => PlanDevice.fromJson(Map<String, dynamic>.from(e as Map)))
      .toList();
  return FloorPlan(
    name: "Sample office",
    rooms: const [room],
    panels: const [PlanPanel(id: "P1", name: "DB-1", x: 0.5, y: 0.5)],
    circuits: const [
      PlanCircuit(
          id: "C1", panelId: "P1", name: "Lighting R1", breakerInA: 10),
      PlanCircuit(
          id: "C2", panelId: "P1", name: "Sockets R1", breakerInA: 16),
    ],
    devices: [
      for (final d in suggested) d.copyWith(circuitId: "C1"),
      const PlanDevice(
          id: "S1", kind: "socket", roomId: "R1", circuitId: "C2", x: 5.5, y: 0.3),
      const PlanDevice(
          id: "S2", kind: "socket", roomId: "R1", circuitId: "C2", x: 0.3, y: 3.5),
      const PlanDevice(
          id: "SW1", kind: "switch", roomId: "R1", circuitId: "C1", x: 0.3, y: 1.2),
    ],
  );
}
