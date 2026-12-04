/// Local error log + global error hooks (Phase 12).
///
/// No third-party crash SDK is bundled (Mohamed's choice pending —
/// options documented in RELEASE_CHECKLIST.md). Errors are captured
/// on-device only: Flutter framework errors, platform/async errors
/// and zone errors land in a bounded local log the user can view,
/// copy and clear from Profile. Nothing leaves the device.
library;

import "dart:convert";

import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:shared_preferences/shared_preferences.dart";

class ErrorLogEntry {
  final DateTime time;

  /// flutter | platform | zone | manual
  final String kind;
  final String message;
  final String stackExcerpt;
  final String context;

  const ErrorLogEntry({
    required this.time,
    required this.kind,
    required this.message,
    this.stackExcerpt = "",
    this.context = "",
  });

  Map<String, dynamic> toJson() => {
        "time": time.toIso8601String(),
        "kind": kind,
        "message": message,
        "stack": stackExcerpt,
        "context": context,
      };

  factory ErrorLogEntry.fromJson(Map<String, dynamic> j) => ErrorLogEntry(
        time: DateTime.tryParse(j["time"] as String? ?? "") ?? DateTime.now(),
        kind: j["kind"] as String? ?? "manual",
        message: j["message"] as String? ?? "",
        stackExcerpt: j["stack"] as String? ?? "",
        context: j["context"] as String? ?? "",
      );

  String format() {
    final b = StringBuffer()
      ..writeln("[${time.toIso8601String()}] ($kind) $message");
    if (context.isNotEmpty) b.writeln("context: $context");
    if (stackExcerpt.isNotEmpty) b.writeln(stackExcerpt);
    return b.toString().trimRight();
  }
}

/// Pure helpers (unit-tested without storage).
const int errorLogMaxEntries = 50;
const int errorStackMaxChars = 2000;

String truncateStack(String stack) =>
    stack.length <= errorStackMaxChars
        ? stack
        : "${stack.substring(0, errorStackMaxChars)}…";

List<ErrorLogEntry> appendEntry(
    List<ErrorLogEntry> entries, ErrorLogEntry entry) {
  return [entry, ...entries].take(errorLogMaxEntries).toList();
}

String encodeEntries(List<ErrorLogEntry> entries) =>
    jsonEncode(entries.map((e) => e.toJson()).toList());

List<ErrorLogEntry> decodeEntries(String? raw) {
  if (raw == null || raw.isEmpty) return const [];
  try {
    final list = jsonDecode(raw) as List;
    return list
        .map((e) => ErrorLogEntry.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  } catch (_) {
    return const [];
  }
}

String formatLogExport(List<ErrorLogEntry> entries,
    {required String appVersion, required String engineVersion}) {
  final b = StringBuffer()
    ..writeln("Electro Engineer error log")
    ..writeln("app: $appVersion  engine: $engineVersion")
    ..writeln("entries: ${entries.length}")
    ..writeln("---");
  for (final e in entries) {
    b
      ..writeln(e.format())
      ..writeln("---");
  }
  return b.toString();
}

class ErrorLogNotifier extends StateNotifier<List<ErrorLogEntry>> {
  ErrorLogNotifier() : super(const []) {
    _load();
  }

  static const key = "error_log_v1";

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    state = decodeEntries(prefs.getString(key));
  }

  Future<void> record({
    required String kind,
    required Object error,
    StackTrace? stack,
    String context = "",
  }) async {
    final entry = ErrorLogEntry(
      time: DateTime.now(),
      kind: kind,
      message: "$error",
      stackExcerpt: stack == null ? "" : truncateStack("$stack"),
      context: context,
    );
    state = appendEntry(state, entry);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, encodeEntries(state));
  }

  Future<void> clear() async {
    state = const [];
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(key);
  }
}

final errorLogProvider =
    StateNotifierProvider<ErrorLogNotifier, List<ErrorLogEntry>>(
        (ref) => ErrorLogNotifier());

/// Process-wide sink used by the global handlers in main.dart before
/// (and independently of) the widget tree. Entries recorded here are
/// merged into the provider log on first read via [drainPending].
final List<ErrorLogEntry> _pending = [];

void recordGlobalError({
  required String kind,
  required Object error,
  StackTrace? stack,
  String context = "",
}) {
  _pending.insert(
      0,
      ErrorLogEntry(
        time: DateTime.now(),
        kind: kind,
        message: "$error",
        stackExcerpt: stack == null ? "" : truncateStack("$stack"),
        context: context,
      ));
  if (_pending.length > errorLogMaxEntries) {
    _pending.removeRange(errorLogMaxEntries, _pending.length);
  }
}

List<ErrorLogEntry> drainPendingErrors() {
  final out = List<ErrorLogEntry>.of(_pending);
  _pending.clear();
  return out;
}
