import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "../../core/l10n/app_strings.dart";

class AiScreen extends ConsumerWidget {
  const AiScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(s.t("ai_title"))),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.smart_toy_outlined, size: 72),
            const SizedBox(height: 16),
            Text(s.t("ai_title"),
                style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 12),
            Text(s.t("ai_body"), textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}
