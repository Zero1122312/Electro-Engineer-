import "dart:async";
import "dart:ui" as ui;

import "package:material_ui/material_ui.dart";
import "package:cupertino_ui/cupertino_ui.dart";
import "package:flutter_localizations/flutter_localizations.dart"
    hide GlobalMaterialLocalizations, GlobalCupertinoLocalizations;
import "package:flutter_riverpod/flutter_riverpod.dart";
import "core/l10n/app_strings.dart";
import "core/launch/error_log.dart";
import "core/launch/onboarding_provider.dart";
import "core/storage/saved_results_provider.dart";
import "core/theme/app_theme.dart";
import "core/visuals/device_illustrations.dart";
import "features/launch/error_screen.dart";
import "features/launch/onboarding_screen.dart";
import "features/shell/app_shell.dart";

/// Global navigator so the friendly error screen can return home
/// even when the failing subtree cannot.
final appNavigatorKey = GlobalKey<NavigatorState>();

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  // Phase 12: local-only error capture (no third-party SDK).
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    recordGlobalError(
      kind: "flutter",
      error: details.exception,
      stack: details.stack,
      context: details.context?.toString() ?? "",
    );
  };
  ui.PlatformDispatcher.instance.onError = (error, stack) {
    recordGlobalError(kind: "platform", error: error, stack: stack);
    return true;
  };
  ErrorWidget.builder = (details) => FriendlyErrorWidget(
        details: details,
        onHome: () => appNavigatorKey.currentState
            ?.popUntil((route) => route.isFirst),
      );

  runZonedGuarded(
    () => runApp(const ProviderScope(child: ElectroEngineerApp())),
    (error, stack) =>
        recordGlobalError(kind: "zone", error: error, stack: stack),
  );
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
      navigatorKey: appNavigatorKey,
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
      home: const _LaunchGate(),
    );
  }
}

/// First-run gate (Phase 12): branded splash while the onboarding
/// flag loads, onboarding tour on first run, then the app shell.
/// Also merges globally-captured errors into the persisted log.
class _LaunchGate extends ConsumerStatefulWidget {
  const _LaunchGate();

  @override
  ConsumerState<_LaunchGate> createState() => _LaunchGateState();
}

class _LaunchGateState extends ConsumerState<_LaunchGate> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      for (final e in drainPendingErrors()) {
        await ref.read(errorLogProvider.notifier).record(
              kind: e.kind,
              error: e.message,
              context: e.context,
            );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final seen = ref.watch(onboardingProvider);
    if (seen == null) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ModuleIllustration(kind: "panel", size: 120),
              const SizedBox(height: 24),
              Text(ref.watch(stringsProvider).t("app_title"),
                  style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 16),
              const CircularProgressIndicator(),
            ],
          ),
        ),
      );
    }
    return seen ? const AppShell() : const OnboardingScreen();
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
