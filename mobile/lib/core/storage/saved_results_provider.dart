import "dart:convert";
import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:shared_preferences/shared_preferences.dart";
import "../calc/calc_result.dart";

class SavedEntry {
  final String title;
  final DateTime timestamp;
  final String summary;
  final CalcResult result;
  const SavedEntry({
    required this.title,
    required this.timestamp,
    required this.summary,
    required this.result,
  });

  Map<String, dynamic> toJson() => {
        "title": title,
        "timestamp": timestamp.toIso8601String(),
        "summary": summary,
        "result": result.toJson(),
      };

  factory SavedEntry.fromJson(Map<String, dynamic> j) => SavedEntry(
        title: j["title"] as String? ?? "",
        timestamp:
            DateTime.tryParse(j["timestamp"] as String? ?? "") ?? DateTime.now(),
        summary: j["summary"] as String? ?? "",
        result: CalcResult.fromJson(
            Map<String, dynamic>.from(j["result"] as Map? ?? {})),
      );
}

class SavedResultsNotifier extends StateNotifier<List<SavedEntry>> {
  SavedResultsNotifier() : super(const []) {
    _load();
  }
  static const _key = "saved_results_v1";

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) return;
    try {
      final list = jsonDecode(raw) as List;
      state = list
          .map((e) => SavedEntry.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      state = const [];
    }
  }

  Future<void> add(SavedEntry entry) async {
    state = [entry, ...state].take(50).toList();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _key, jsonEncode(state.map((e) => e.toJson()).toList()));
  }
}

final savedResultsProvider =
    StateNotifierProvider<SavedResultsNotifier, List<SavedEntry>>(
        (ref) => SavedResultsNotifier());

/// Settings: language + theme, persisted.
class SettingsState {
  final String localeCode; // ar | en
  final ThemeMode themeMode;
  const SettingsState({this.localeCode = "ar", this.themeMode = ThemeMode.system});
}

class SettingsNotifier extends StateNotifier<SettingsState> {
  SettingsNotifier() : super(const SettingsState()) {
    _load();
  }
  static const _locKey = "settings_locale";
  static const _themeKey = "settings_theme";

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final loc = prefs.getString(_locKey) ?? "ar";
    final th = prefs.getString(_themeKey) ?? "system";
    state = SettingsState(
      localeCode: loc == "en" ? "en" : "ar",
      themeMode: th == "light"
          ? ThemeMode.light
          : th == "dark"
              ? ThemeMode.dark
              : ThemeMode.system,
    );
  }

  Future<void> setLocale(String code) async {
    state = SettingsState(localeCode: code, themeMode: state.themeMode);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_locKey, code);
  }

  Future<void> setTheme(ThemeMode mode) async {
    state = SettingsState(localeCode: state.localeCode, themeMode: mode);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _themeKey,
        mode == ThemeMode.light
            ? "light"
            : mode == ThemeMode.dark
                ? "dark"
                : "system");
  }
}

final settingsProvider =
    StateNotifierProvider<SettingsNotifier, SettingsState>(
        (ref) => SettingsNotifier());
