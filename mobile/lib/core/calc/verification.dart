/// Licensed-table verification gate — Dart mirror of
/// calculation_engine/verification.py (Phase 12). Parity locked by
/// reference vectors BF/BG.
library;

import "calc_result.dart";
import "verification_data.dart";

const String verificationDisclaimer =
    "Verification status is transparency bookkeeping: a signed row "
    "means Mohamed checked the underlying table/default against the "
    "named licensed source. Open rows keep the affected results "
    "preliminary. Manufacturer data (Elsewedy) is not Egyptian Code "
    "compliance; code sign-off is rows 11-12.";

List<VerificationRow> verificationRows({String? module, bool? signed}) {
  return verificationRowsData.where((r) {
    if (module != null && r.module != module) return false;
    if (signed != null && r.signed != signed) return false;
    return true;
  }).toList();
}

CalcResult verificationStatus({String? module}) {
  final rows = verificationRows(module: module);
  final total = rows.length;
  final signed = rows.where((r) => r.signed).length;
  final blockingOpen = rows
      .where((r) => !r.signed && r.priority == "blocking")
      .length;
  final highOpen =
      rows.where((r) => !r.signed && r.priority == "high").length;
  final signedPct = total == 0 ? 0.0 : 100.0 * signed / total;

  final byModule = <String, Map<String, int>>{};
  for (final r in verificationRowsData) {
    final bucket = byModule.putIfAbsent(
        r.module, () => {"total": 0, "signed": 0, "open": 0});
    bucket["total"] = bucket["total"]! + 1;
    final key = r.signed ? "signed" : "open";
    bucket[key] = bucket[key]! + 1;
  }

  return CalcResult(
    calculator: "verification_status",
    inputs: {"Module": module ?? "all"},
    values: {
      "total_rows": total.toDouble(),
      "signed_rows": signed.toDouble(),
      "open_rows": (total - signed).toDouble(),
      "blocking_open": blockingOpen.toDouble(),
      "high_open": highOpen.toDouble(),
      "signed_pct": signedPct,
      "release_gate_open": blockingOpen == 0 ? 1 : 0,
    },
    steps: [
      "rows=$total signed=$signed open=${total - signed}",
      "blocking_open=$blockingOpen high_open=$highOpen",
      "signed_pct=100*$signed/$total=${signedPct.toStringAsFixed(4)}",
    ],
    assumptions: const [verificationDisclaimer],
    warningKeys: [
      if (blockingOpen > 0) "warn_verification_blocking",
      if (total - signed > 0) "warn_verification_open",
    ],
    references: const [
      "docs/TABLE_VERIFICATION.md §4 (sign-off checklist)",
      "docs/SIGNOFF_DASHBOARD.md (Phase 12 burn-down)",
    ],
    ok: blockingOpen == 0,
    details: {
      "by_module": byModule,
      "row_numbers": rows.map((r) => r.row).toList(),
    },
  );
}
