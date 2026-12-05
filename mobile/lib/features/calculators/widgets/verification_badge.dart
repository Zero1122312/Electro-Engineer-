/// Per-result verification badge (Phase 15A): shows, next to a
/// calculation result, whether the licensed tables behind it are
/// signed by the responsible engineer or still pending review.
/// Driven by the same gate data as the Verification screen
/// (verification_data.dart, generated from verification.py).
library;

import "package:material_ui/material_ui.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";

import "../../../core/calc/verification_data.dart";
import "../../../core/l10n/app_strings.dart";
import "../../launch/verification_screen.dart";

/// Which sign-off modules back each calculator result. Phase 15A
/// wires the cable and lighting families first; add a calculator
/// here to light its badge up.
const Map<String, List<String>> verificationBadgeModules = {
  // Elsewedy catalogue (signed) + IEC cable tables (pending).
  "cable_sizing": ["cables", "elsewedy"],
  "lighting": ["lighting"],
  "lighting_point_grid": ["lighting"],
  "lighting_layout": ["lighting"],
  "emergency_lighting": ["lighting"],
};

enum VerificationBadgeState { approved, partial, pending }

class VerificationBadgeSummary {
  final int total;
  final int signed;
  final int blockingOpen;
  final int highOpen;
  const VerificationBadgeSummary({
    required this.total,
    required this.signed,
    required this.blockingOpen,
    required this.highOpen,
  });

  VerificationBadgeState get state {
    if (total > 0 && signed == total) return VerificationBadgeState.approved;
    if (signed > 0) return VerificationBadgeState.partial;
    return VerificationBadgeState.pending;
  }
}

/// Aggregate the sign-off gate over [modules] (pure, unit-tested).
VerificationBadgeSummary summarizeVerification(List<String> modules) {
  final rows = verificationRowsData
      .where((r) => modules.contains(r.module))
      .toList();
  return VerificationBadgeSummary(
    total: rows.length,
    signed: rows.where((r) => r.signed).length,
    blockingOpen:
        rows.where((r) => !r.signed && r.priority == "blocking").length,
    highOpen: rows.where((r) => !r.signed && r.priority == "high").length,
  );
}

class VerificationBadge extends ConsumerWidget {
  final List<String> modules;
  const VerificationBadge({super.key, required this.modules});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final theme = Theme.of(context);
    final summary = summarizeVerification(modules);

    final (icon, color, labelKey) = switch (summary.state) {
      VerificationBadgeState.approved => (
          Icons.verified_outlined,
          Colors.green,
          "badge_approved"
        ),
      VerificationBadgeState.partial => (
          Icons.pending_outlined,
          Colors.orange,
          "badge_partial"
        ),
      VerificationBadgeState.pending => (
          Icons.warning_amber_outlined,
          theme.colorScheme.error,
          "badge_pending"
        ),
    };

    final detail = StringBuffer(
        "${summary.signed}/${summary.total} ${s.t("badge_rows_signed")}");
    if (summary.blockingOpen > 0) {
      detail.write(
          " · ${summary.blockingOpen} ${s.t("badge_blocking_open")}");
    }

    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const VerificationScreen()),
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          border: Border.all(color: color.withValues(alpha: 0.6)),
          borderRadius: BorderRadius.circular(8),
          color: color.withValues(alpha: 0.08),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                "${s.t(labelKey)} · $detail",
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: color, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
