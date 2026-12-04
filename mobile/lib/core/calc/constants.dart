import "dart:math";

/// Standard tables for Phase 1. Ampacity: method C, 30 C, typical values —
/// flagged in assumptions; verify against the adopted licensed code tables.

const List<double> standardSizes = [
  1.5, 2.5, 4, 6, 10, 16, 25, 35, 50, 70, 95, 120, 150, 185, 240, 300
];

const List<double> standardBreakers = [
  6, 10, 16, 20, 25, 32, 40, 50, 63, 80, 100, 125, 160, 200, 250, 315, 400, 500, 630
];

const List<double> standardTransformers = [
  25, 50, 75, 100, 125, 160, 200, 250, 315, 400, 500, 630, 800, 1000, 1250, 1600, 2000, 2500
];

final Map<double, double> ampCuPvc = {
  1.5: 15.5, 2.5: 21, 4: 28, 6: 36, 10: 50, 16: 66, 25: 83, 35: 103,
  50: 125, 70: 160, 95: 194, 120: 220, 150: 250, 185: 280, 240: 330, 300: 380,
};
final Map<double, double> ampCuXlpe = {
  1.5: 18, 2.5: 24, 4: 32, 6: 41, 10: 57, 16: 76, 25: 96, 35: 119,
  50: 144, 70: 184, 95: 223, 120: 259, 150: 294, 185: 341, 240: 403, 300: 461,
};
final Map<double, double> ampAlPvc = {
  16: 51, 25: 65, 35: 81, 50: 98, 70: 125, 95: 152, 120: 172, 150: 196,
  185: 219, 240: 258, 300: 297,
};
final Map<double, double> ampAlXlpe = {
  16: 60, 25: 76, 35: 94, 50: 114, 70: 146, 95: 176, 120: 205, 150: 233,
  185: 268, 240: 317, 300: 363,
};

Map<double, double> ampacityTable(String material, String insulation) {
  if (material == "Cu" && insulation == "PVC") return ampCuPvc;
  if (material == "Cu" && insulation == "XLPE") return ampCuXlpe;
  if (material == "Al" && insulation == "PVC") return ampAlPvc;
  return ampAlXlpe;
}

double tMaxFor(String insulation) => insulation == "XLPE" ? 90 : 70;

double kFactor(String material, String insulation) {
  if (material == "Cu" && insulation == "PVC") return 115;
  if (material == "Cu" && insulation == "XLPE") return 143;
  if (material == "Al" && insulation == "PVC") return 76;
  return 94;
}

double resistivity20(String material) => material == "Cu" ? 0.0175 : 0.0282;
double alphaFor(String material) => material == "Cu" ? 0.00393 : 0.00403;

const Map<int, double> groupingFactors = {
  1: 1.00, 2: 0.80, 3: 0.70, 4: 0.65, 5: 0.60, 6: 0.57, 7: 0.54, 8: 0.52,
  9: 0.50, 12: 0.45, 16: 0.41, 20: 0.38,
};

/// Between keys use the next-lower factor (conservative). >20 invalid (null).
double? groupingFactor(int circuits) {
  if (circuits < 1 || circuits > 20) return null;
  if (groupingFactors.containsKey(circuits)) return groupingFactors[circuits];
  final keys = groupingFactors.keys.toList()..sort();
  double f = 1.0;
  for (final k in keys) {
    if (k <= circuits) f = groupingFactors[k]!;
  }
  return f;
}

double tempFactor(double tMax, double tAmbient) =>
    sqrt((tMax - tAmbient) / (tMax - 30));

double? nextBreaker(double current) {
  for (final b in standardBreakers) {
    if (b >= current) return b;
  }
  return null;
}

double? nextTransformer(double kva) {
  for (final t in standardTransformers) {
    if (t >= kva) return t;
  }
  return null;
}

/// UF tables keyed by reflectance set id.
final Map<String, Map<double, double>> ufTables = {
  "70/50/20": {
    0.6: 0.37, 0.8: 0.46, 1.0: 0.52, 1.25: 0.58, 1.5: 0.63,
    2.0: 0.70, 2.5: 0.75, 3.0: 0.79, 4.0: 0.84, 5.0: 0.87,
  },
  "50/30/20": {
    0.6: 0.33, 0.8: 0.41, 1.0: 0.47, 1.25: 0.53, 1.5: 0.58,
    2.0: 0.65, 2.5: 0.70, 3.0: 0.74, 4.0: 0.79, 5.0: 0.82,
  },
  "30/10/10": {
    0.6: 0.29, 0.8: 0.36, 1.0: 0.41, 1.25: 0.47, 1.5: 0.51,
    2.0: 0.58, 2.5: 0.63, 3.0: 0.67, 4.0: 0.72, 5.0: 0.75,
  },
};

/// Returns (uf, clamped).
(double, bool) utilizationFactor(String setId, double k) {
  final table = ufTables[setId] ?? ufTables["70/50/20"]!;
  final keys = table.keys.toList()..sort();
  if (k <= keys.first) return (table[keys.first]!, k < keys.first);
  if (k >= keys.last) return (table[keys.last]!, k > keys.last);
  for (var i = 0; i < keys.length - 1; i++) {
    final k1 = keys[i], k2 = keys[i + 1];
    if (k >= k1 && k <= k2) {
      final u1 = table[k1]!, u2 = table[k2]!;
      final uf = u1 + (u2 - u1) * (k - k1) / (k2 - k1);
      return (uf, false);
    }
  }
  return (table[keys.last]!, false);
}
