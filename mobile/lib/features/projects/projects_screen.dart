import "package:flutter/material.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "../../core/l10n/app_strings.dart";

class ProjectsScreen extends ConsumerWidget {
  const ProjectsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(s.t("projects_title"))),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.folder_outlined, size: 72),
            const SizedBox(height: 16),
            Text(s.t("projects_title"),
                style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 12),
            Text(s.t("projects_body"), textAlign: TextAlign.center),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: null, // disabled until Phase 2 data model
              child: Text(s.t("projects_create")),
            ),
          ],
        ),
      ),
    );
  }
}
