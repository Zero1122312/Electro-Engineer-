/// Saved-panel persistence (Phase 4) — SharedPreferences JSON, mirroring
/// the Phase 2 project repository pattern.
library;

import "dart:convert";
import "dart:math";

import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:shared_preferences/shared_preferences.dart";

import "panel_models.dart";

abstract class PanelRepository {
  Future<List<SavedPanel>> loadAll();
  Future<void> saveAll(List<SavedPanel> panels);
}

class SharedPrefsPanelRepository implements PanelRepository {
  static const _key = "panels_v1";

  @override
  Future<List<SavedPanel>> loadAll() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .map((e) => SavedPanel.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<void> saveAll(List<SavedPanel> panels) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _key, jsonEncode(panels.map((p) => p.toJson()).toList()));
  }
}

class InMemoryPanelRepository implements PanelRepository {
  List<SavedPanel> _panels = const [];
  @override
  Future<List<SavedPanel>> loadAll() async => List.of(_panels);
  @override
  Future<void> saveAll(List<SavedPanel> panels) async {
    _panels = List.of(panels);
  }
}

String newPanelId() {
  final now = DateTime.now().microsecondsSinceEpoch;
  final rand = Random().nextInt(1 << 32).toRadixString(16);
  return "db${now.toRadixString(16)}$rand";
}

final panelRepositoryProvider =
    Provider<PanelRepository>((ref) => SharedPrefsPanelRepository());

class PanelsNotifier extends AsyncNotifier<List<SavedPanel>> {
  @override
  Future<List<SavedPanel>> build() =>
      ref.read(panelRepositoryProvider).loadAll();

  Future<void> _persist(List<SavedPanel> panels) async {
    state = AsyncData(panels);
    await ref.read(panelRepositoryProvider).saveAll(panels);
  }

  Future<void> upsert(SavedPanel panel) async {
    final current = state.value ?? const <SavedPanel>[];
    final next = [
      panel,
      ...current.where((p) => p.id != panel.id),
    ];
    await _persist(next);
  }

  Future<void> remove(String id) async {
    final current = state.value ?? const <SavedPanel>[];
    await _persist(current.where((p) => p.id != id).toList());
  }
}

final panelsProvider =
    AsyncNotifierProvider<PanelsNotifier, List<SavedPanel>>(PanelsNotifier.new);
