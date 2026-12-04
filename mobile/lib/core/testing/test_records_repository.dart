/// Test-record persistence (Phase 7).
///
/// Mirrors the Phase 2 project persistence pattern: a repository
/// contract with a SharedPreferences JSON implementation, plus a
/// Riverpod notifier the Site & Testing screens use. Session
/// summaries are saved into projects through the Phase 2
/// save-to-project flow (the summary is a CalcResult).
library;

import "dart:convert";
import "dart:math";

import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:shared_preferences/shared_preferences.dart";

import "../calc/site_testing.dart";

abstract class TestRecordsRepository {
  Future<List<TestRecord>> loadAll();
  Future<void> saveAll(List<TestRecord> records);
}

class SharedPrefsTestRecordsRepository implements TestRecordsRepository {
  static const _key = "test_records_v1";

  @override
  Future<List<TestRecord>> loadAll() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .map((e) =>
              TestRecord.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<void> saveAll(List<TestRecord> records) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _key, jsonEncode(records.map((r) => r.toJson()).toList()));
  }
}

/// In-memory repository for tests.
class InMemoryTestRecordsRepository implements TestRecordsRepository {
  List<TestRecord> _records = const [];

  @override
  Future<List<TestRecord>> loadAll() async => List.of(_records);

  @override
  Future<void> saveAll(List<TestRecord> records) async {
    _records = List.of(records);
  }
}

String newTestRecordId() {
  final now = DateTime.now().microsecondsSinceEpoch;
  final rand = Random().nextInt(1 << 32).toRadixString(16);
  return "t${now.toRadixString(16)}$rand";
}

final testRecordsRepositoryProvider = Provider<TestRecordsRepository>(
    (ref) => SharedPrefsTestRecordsRepository());

class TestRecordsNotifier extends StateNotifier<List<TestRecord>> {
  final TestRecordsRepository _repo;
  TestRecordsNotifier(this._repo) : super(const []) {
    _load();
  }

  Future<void> _load() async {
    state = await _repo.loadAll();
  }

  Future<void> add(TestRecord record) async {
    state = [...state, record];
    await _repo.saveAll(state);
  }

  Future<void> remove(String id) async {
    state = state.where((r) => r.id != id).toList();
    await _repo.saveAll(state);
  }

  Future<void> clear() async {
    state = const [];
    await _repo.saveAll(state);
  }
}

final testRecordsProvider =
    StateNotifierProvider<TestRecordsNotifier, List<TestRecord>>((ref) {
  return TestRecordsNotifier(ref.watch(testRecordsRepositoryProvider));
});
