/// Custom luminaire persistence + provider (Phase 3).
///
/// Mirrors the Phase 2 projects pattern: a storage contract with a
/// SharedPreferences JSON implementation for user-defined luminaires.
/// Seed luminaires ship in code (luminaire_seed.dart, generated from
/// the Python database) and are never persisted or edited.
library;

import "dart:convert";
import "dart:math";

import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:shared_preferences/shared_preferences.dart";

import "luminaire_models.dart";
import "luminaire_seed.dart";

abstract class LuminaireRepository {
  Future<List<Luminaire>> loadCustom();
  Future<void> saveCustom(List<Luminaire> luminaires);
}

class SharedPrefsLuminaireRepository implements LuminaireRepository {
  static const _key = "custom_luminaires_v1";

  @override
  Future<List<Luminaire>> loadCustom() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .map((e) => Luminaire.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<void> saveCustom(List<Luminaire> luminaires) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _key, jsonEncode(luminaires.map((l) => l.toJson()).toList()));
  }
}

/// In-memory repository for tests.
class InMemoryLuminaireRepository implements LuminaireRepository {
  List<Luminaire> stored = const [];

  @override
  Future<List<Luminaire>> loadCustom() async => stored;

  @override
  Future<void> saveCustom(List<Luminaire> luminaires) async {
    stored = luminaires;
  }
}

String newCustomLuminaireId() {
  final rand = Random();
  final suffix =
      List.generate(8, (_) => rand.nextInt(16).toRadixString(16)).join();
  return "custom-$suffix";
}

final luminaireRepositoryProvider = Provider<LuminaireRepository>(
    (ref) => SharedPrefsLuminaireRepository());

class CustomLuminairesNotifier extends StateNotifier<List<Luminaire>> {
  final LuminaireRepository _repo;
  late final Future<void> _ready;

  CustomLuminairesNotifier(this._repo) : super(const []) {
    _ready = _load();
  }

  Future<void> _load() async {
    final loaded = await _repo.loadCustom();
    final createdDuringLoad =
        state.where((l) => !loaded.any((x) => x.id == l.id)).toList();
    state = [...createdDuringLoad, ...loaded];
  }

  Future<Luminaire> add(Luminaire luminaire) async {
    await _ready;
    final entry = luminaire.copyWith(
      id: luminaire.id.isEmpty ? newCustomLuminaireId() : luminaire.id,
      custom: true,
      // Imported manufacturer photometry keeps its file status.
      verificationStatus: luminaire.verificationStatus == "manufacturer_file"
          ? "manufacturer_file"
          : "user_defined",
    );
    state = [entry, ...state.where((l) => l.id != entry.id)];
    await _repo.saveCustom(state);
    return entry;
  }

  Future<void> update(Luminaire luminaire) async {
    await _ready;
    state = [
      for (final l in state) if (l.id == luminaire.id) luminaire else l
    ];
    await _repo.saveCustom(state);
  }

  Future<void> delete(String luminaireId) async {
    await _ready;
    state = state.where((l) => l.id != luminaireId).toList();
    await _repo.saveCustom(state);
  }
}

final customLuminairesProvider =
    StateNotifierProvider<CustomLuminairesNotifier, List<Luminaire>>(
        (ref) => CustomLuminairesNotifier(ref.watch(luminaireRepositoryProvider)));

/// Seed + custom luminaires, seed first (stable order for pickers).
final allLuminairesProvider = Provider<List<Luminaire>>((ref) {
  final custom = ref.watch(customLuminairesProvider);
  return [...seedLuminaires, ...custom];
});

Luminaire? findLuminaire(List<Luminaire> all, String id) {
  for (final l in all) {
    if (l.id == id) return l;
  }
  return null;
}
