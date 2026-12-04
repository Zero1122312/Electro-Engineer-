/// First-run onboarding tour (Phase 12): 5 pages — what the app
/// does, Elsewedy reference, AI Engineer, Drawing Studio, and the
/// design-assistance disclaimer with the verification gate.
library;

import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";

import "../../core/l10n/app_strings.dart";
import "../../core/launch/onboarding_provider.dart";
import "../../core/visuals/device_illustrations.dart";
import "sample_loader.dart";
import "verification_screen.dart";

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _controller = PageController();
  int _page = 0;
  bool _loadingSample = false;

  static const _kinds = ["panel", "cable", "ai", "drawing", "codes"];

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _finish({bool loadSample = false}) async {
    if (loadSample) {
      setState(() => _loadingSample = true);
      await loadSampleProject(ref);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ref.read(stringsProvider).t("ob_sample_loaded"))),
      );
    }
    await ref.read(onboardingProvider.notifier).markSeen();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final theme = Theme.of(context);
    final last = _page == _kinds.length - 1;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                onPressed: _loadingSample ? null : () => _finish(),
                child: Text(s.t("ob_skip")),
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _controller,
                itemCount: _kinds.length,
                onPageChanged: (i) => setState(() => _page = i),
                itemBuilder: (context, i) {
                  final n = i + 1;
                  return SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                          minHeight: MediaQuery.of(context).size.height * 0.5),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                        ModuleIllustration(
                          kind: _kinds[i],
                          size: 160,
                          semanticsLabel: s.t("ob${n}_title"),
                        ),
                        const SizedBox(height: 32),
                        Text(s.t("ob${n}_title"),
                            style: theme.textTheme.headlineSmall,
                            textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        Text(s.t("ob${n}_body"),
                            style: theme.textTheme.bodyLarge,
                            textAlign: TextAlign.center),
                        if (last) ...[
                          const SizedBox(height: 20),
                          TextButton(
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                  builder: (_) =>
                                      const VerificationScreen()),
                            ),
                            child: Text(s.t("profile_verification")),
                          ),
                        ],
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < _kinds.length; i++)
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    width: i == _page ? 24 : 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: i == _page
                          ? theme.colorScheme.primary
                          : theme.colorScheme.outlineVariant,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 24),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FilledButton(
                    onPressed: _loadingSample
                        ? null
                        : () {
                            if (last) {
                              _finish();
                            } else {
                              _controller.nextPage(
                                duration: const Duration(milliseconds: 300),
                                curve: Curves.easeOut,
                              );
                            }
                          },
                    child: Text(last ? s.t("ob_start") : s.t("ob_next")),
                  ),
                  if (last) ...[
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: _loadingSample
                          ? null
                          : () => _finish(loadSample: true),
                      child: _loadingSample
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : Text(s.t("ob_load_sample")),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
