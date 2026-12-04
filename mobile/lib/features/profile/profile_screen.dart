import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "../../core/calc/calc_result.dart";
import "../../core/l10n/app_strings.dart";
import "../../core/storage/saved_results_provider.dart";

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final settings = ref.watch(settingsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(s.t("profile_title"))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(s.t("settings_language"),
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: [
              ButtonSegment(value: "ar", label: Text(s.t("lang_arabic"))),
              ButtonSegment(value: "en", label: Text(s.t("lang_english"))),
            ],
            selected: {settings.localeCode},
            onSelectionChanged: (v) =>
                ref.read(settingsProvider.notifier).setLocale(v.first),
          ),
          const SizedBox(height: 24),
          Text(s.t("settings_theme"),
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          SegmentedButton<ThemeMode>(
            segments: [
              ButtonSegment(
                  value: ThemeMode.light, label: Text(s.t("theme_light"))),
              ButtonSegment(
                  value: ThemeMode.dark, label: Text(s.t("theme_dark"))),
              ButtonSegment(
                  value: ThemeMode.system, label: Text(s.t("theme_system"))),
            ],
            selected: {settings.themeMode},
            onSelectionChanged: (v) =>
                ref.read(settingsProvider.notifier).setTheme(v.first),
          ),
          const SizedBox(height: 24),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.t("about_title"),
                      style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 8),
                  Text(s.t("app_title")),
                  Text(s.t("about_phase")),
                  Text("${s.t("about_engine")}: $engineVersion",
                      textDirection: TextDirection.ltr),
                  const SizedBox(height: 12),
                  Text(s.t("about_disclaimer")),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
