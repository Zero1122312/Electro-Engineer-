/// First-run onboarding state (Phase 12).
///
/// Persisted in SharedPreferences under `onboarding_seen_v1`.
/// State is `null` while loading, then true/false.
library;

import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:shared_preferences/shared_preferences.dart";

class OnboardingNotifier extends StateNotifier<bool?> {
  OnboardingNotifier() : super(null) {
    _load();
  }

  static const key = "onboarding_seen_v1";

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    state = prefs.getBool(key) ?? false;
  }

  Future<void> markSeen() async {
    state = true;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, true);
  }

  /// Replay support (Profile → Replay the tour).
  Future<void> reset() async {
    state = false;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, false);
  }
}

final onboardingProvider =
    StateNotifierProvider<OnboardingNotifier, bool?>(
        (ref) => OnboardingNotifier());
