/// Friendly error screen + error-log viewer (Phase 12).
///
/// [FriendlyErrorWidget] replaces the red-screen ErrorWidget: it
/// renders without Riverpod/localization dependencies (bilingual
/// stacked text) so it works even when the failure is in the
/// localization or provider layer. Details copy to the clipboard;
/// "back home" uses the global navigator key from main.dart.
library;

import "package:flutter/services.dart";
import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";

import "../../core/calc/calc_result.dart";
import "../../core/l10n/app_strings.dart";
import "../../core/launch/error_log.dart";

/// App version shown in error exports (pubspec 1.3.1+7).
const String appVersionLabel = "1.3.1+7";

class FriendlyErrorWidget extends StatelessWidget {
  final FlutterErrorDetails details;
  final VoidCallback? onHome;

  const FriendlyErrorWidget({super.key, required this.details, this.onHome});

  String get _detailsText =>
      "${details.exceptionAsString()}\n\n${details.stack ?? ""}".trim();

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Material(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(Icons.error_outline, size: 72),
                const SizedBox(height: 16),
                const Text("حصلت مشكلة — Something went wrong",
                    textAlign: TextAlign.center,
                    style:
                        TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                const Text(
                  "التطبيق واجه خطأ غير متوقع. بياناتك المحفوظة سليمة.\n"
                  "The app hit an unexpected error. Your saved data is safe.",
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: onHome,
                  child: const Text("ارجع للرئيسية — Back to home"),
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () =>
                      Clipboard.setData(ClipboardData(text: _detailsText)),
                  child: const Text("انسخ التفاصيل — Copy details"),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ErrorLogScreen extends ConsumerWidget {
  const ErrorLogScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final entries = ref.watch(errorLogProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(s.t("err_log_title")),
        actions: [
          IconButton(
            icon: const Icon(Icons.copy_outlined),
            tooltip: s.t("err_log_export"),
            onPressed: entries.isEmpty
                ? null
                : () async {
                    await Clipboard.setData(ClipboardData(
                        text: formatLogExport(entries,
                            appVersion: appVersionLabel,
                            engineVersion: engineVersion)));
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(s.t("err_copied"))));
                    }
                  },
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: s.t("err_log_clear"),
            onPressed: entries.isEmpty
                ? null
                : () async {
                    await ref.read(errorLogProvider.notifier).clear();
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(s.t("err_log_cleared"))));
                    }
                  },
          ),
        ],
      ),
      body: entries.isEmpty
          ? Center(child: Text(s.t("err_log_empty")))
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: entries.length,
              itemBuilder: (context, i) {
                final e = entries[i];
                return Card(
                  child: ExpansionTile(
                    title: Text(e.message, maxLines: 2),
                    subtitle: Text("${e.time.toIso8601String()} • ${e.kind}",
                        textDirection: TextDirection.ltr),
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: SelectableText(e.format(),
                            textDirection: TextDirection.ltr),
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}
