import "package:material_ui/material_ui.dart";
import "package:cupertino_ui/cupertino_ui.dart";
import "package:flutter_localizations/flutter_localizations.dart"
    hide GlobalMaterialLocalizations, GlobalCupertinoLocalizations;
import "package:flutter_riverpod/flutter_riverpod.dart";
import "core/l10n/app_strings.dart";
import "core/storage/saved_results_provider.dart";
import "core/theme/app_theme.dart";
import "features/shell/app_shell.dart";

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: ElectroEngineerApp()));
}

class ElectroEngineerApp extends ConsumerWidget {
  const ElectroEngineerApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    // Keep the simple locale provider in sync with persisted settings.
    final locale = Locale(settings.localeCode);
    return MaterialApp(
      title: "Electro Engineer",
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: settings.themeMode,
      locale: locale,
      supportedLocales: const [Locale("ar"), Locale("en")],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) {
        return Directionality(
          textDirection:
              settings.localeCode == "ar" ? TextDirection.rtl : TextDirection.ltr,
          child: _LocaleSync(child: child ?? const SizedBox.shrink()),
        );
      },
      home: const AppShell(),
    );
  }
}

/// Syncs settings locale into [localeCodeProvider] so stringsProvider updates.
class _LocaleSync extends ConsumerStatefulWidget {
  final Widget child;
  const _LocaleSync({required this.child});
  @override
  ConsumerState<_LocaleSync> createState() => _LocaleSyncState();
}

class _LocaleSyncState extends ConsumerState<_LocaleSync> {
  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (ref.read(localeCodeProvider) != settings.localeCode) {
        ref.read(localeCodeProvider.notifier).state = settings.localeCode;
      }
    });
    return widget.child;
  }
}
