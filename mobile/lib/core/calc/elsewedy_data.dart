// Elsewedy Cables (Egypt) LV cable data — GENERATED from
// knowledge_core/elsewedy_cables.json (dataset elsewedy-eg-1).
// Source: Elsewedy Cables "Power Cables Catalogue" (PDF 2024), 170 pp.
// STATUS: APPROVED Egyptian reference — Mohamed sign-off 2026-12-04
// (TABLE_VERIFICATION 2.26, rows 39-46). Engine default reference.
// Anomaly A1 (p.63 prints "9") dispositioned as 69 A print error.
// Dart mirror of calculation_engine/elsewedy.py — keep in sync.

/// Multicore unarmoured 0.6/1 kV ratings (A), key "Cu_PVC_3" etc.
/// Pages: Cu/PVC p.70, Al/PVC p.72, Cu/XLPE p.88, Al/XLPE p.90.
final Map<String, Map<double, Map<String, double>>> elsewedyMcRatings = {
  "Al_PVC_2": {16.0: {"ground": 94.0, "duct": 68.0, "free_air": 71.0}, 25.0: {"ground": 121.0, "duct": 88.0, "free_air": 94.0}, 35.0: {"ground": 147.0, "duct": 106.0, "free_air": 116.0}, 50.0: {"ground": 174.0, "duct": 128.0, "free_air": 141.0}, 70.0: {"ground": 214.0, "duct": 158.0, "free_air": 178.0}, 95.0: {"ground": 256.0, "duct": 191.0, "free_air": 218.0}, 120.0: {"ground": 292.0, "duct": 221.0, "free_air": 253.0}, 150.0: {"ground": 327.0, "duct": 249.0, "free_air": 288.0}, 185.0: {"ground": 370.0, "duct": 287.0, "free_air": 333.0}, 240.0: {"ground": 429.0, "duct": 338.0, "free_air": 394.0}, 300.0: {"ground": 486.0, "duct": 386.0, "free_air": 455.0}},
  "Al_PVC_3": {16.0: {"ground": 78.0, "duct": 56.0, "free_air": 59.0}, 25.0: {"ground": 101.0, "duct": 73.0, "free_air": 79.0}, 35.0: {"ground": 121.0, "duct": 89.0, "free_air": 97.0}, 50.0: {"ground": 147.0, "duct": 106.0, "free_air": 117.0}, 70.0: {"ground": 180.0, "duct": 131.0, "free_air": 148.0}, 95.0: {"ground": 216.0, "duct": 159.0, "free_air": 182.0}, 120.0: {"ground": 245.0, "duct": 182.0, "free_air": 210.0}, 150.0: {"ground": 275.0, "duct": 206.0, "free_air": 241.0}, 185.0: {"ground": 311.0, "duct": 236.0, "free_air": 278.0}, 240.0: {"ground": 362.0, "duct": 279.0, "free_air": 331.0}, 300.0: {"ground": 409.0, "duct": 318.0, "free_air": 381.0}},
  "Al_XLPE_2": {16.0: {"ground": 113.0, "duct": 79.0, "free_air": 89.0}, 25.0: {"ground": 146.0, "duct": 103.0, "free_air": 119.0}, 35.0: {"ground": 176.0, "duct": 126.0, "free_air": 147.0}, 50.0: {"ground": 209.0, "duct": 151.0, "free_air": 179.0}, 70.0: {"ground": 257.0, "duct": 188.0, "free_air": 227.0}, 95.0: {"ground": 307.0, "duct": 227.0, "free_air": 278.0}, 120.0: {"ground": 350.0, "duct": 262.0, "free_air": 324.0}, 150.0: {"ground": 392.0, "duct": 297.0, "free_air": 370.0}, 185.0: {"ground": 444.0, "duct": 340.0, "free_air": 428.0}, 240.0: {"ground": 516.0, "duct": 402.0, "free_air": 509.0}, 300.0: {"ground": 585.0, "duct": 462.0, "free_air": 589.0}},
  "Al_XLPE_3": {16.0: {"ground": 92.0, "duct": 65.0, "free_air": 73.0}, 25.0: {"ground": 118.0, "duct": 86.0, "free_air": 98.0}, 35.0: {"ground": 142.0, "duct": 103.0, "free_air": 121.0}, 50.0: {"ground": 171.0, "duct": 121.0, "free_air": 145.0}, 70.0: {"ground": 209.0, "duct": 151.0, "free_air": 183.0}, 95.0: {"ground": 251.0, "duct": 183.0, "free_air": 225.0}, 120.0: {"ground": 286.0, "duct": 211.0, "free_air": 262.0}, 150.0: {"ground": 319.0, "duct": 239.0, "free_air": 297.0}, 185.0: {"ground": 361.0, "duct": 274.0, "free_air": 344.0}, 240.0: {"ground": 420.0, "duct": 323.0, "free_air": 409.0}, 300.0: {"ground": 474.0, "duct": 369.0, "free_air": 471.0}},
  "Cu_PVC_2": {1.5: {"ground": 34.0, "duct": 25.0, "free_air": 21.0}, 2.5: {"ground": 43.0, "duct": 33.0, "free_air": 29.0}, 4.0: {"ground": 57.0, "duct": 42.0, "free_air": 41.0}, 6.0: {"ground": 72.0, "duct": 53.0, "free_air": 52.0}, 10.0: {"ground": 93.0, "duct": 73.0, "free_air": 69.0}, 16.0: {"ground": 122.0, "duct": 86.0, "free_air": 92.0}, 25.0: {"ground": 156.0, "duct": 114.0, "free_air": 121.0}, 35.0: {"ground": 189.0, "duct": 137.0, "free_air": 149.0}, 50.0: {"ground": 236.0, "duct": 165.0, "free_air": 186.0}, 70.0: {"ground": 287.0, "duct": 204.0, "free_air": 230.0}, 95.0: {"ground": 346.0, "duct": 249.0, "free_air": 287.0}, 120.0: {"ground": 396.0, "duct": 287.0, "free_air": 336.0}, 150.0: {"ground": 443.0, "duct": 325.0, "free_air": 383.0}, 185.0: {"ground": 503.0, "duct": 373.0, "free_air": 446.0}, 240.0: {"ground": 582.0, "duct": 439.0, "free_air": 528.0}, 300.0: {"ground": 653.0, "duct": 497.0, "free_air": 601.0}},
  "Cu_PVC_3": {1.5: {"ground": 27.0, "duct": 21.0, "free_air": 20.0}, 2.5: {"ground": 35.0, "duct": 27.0, "free_air": 24.0}, 4.0: {"ground": 46.0, "duct": 36.0, "free_air": 34.0}, 6.0: {"ground": 59.0, "duct": 43.0, "free_air": 43.0}, 10.0: {"ground": 78.0, "duct": 57.0, "free_air": 59.0}, 16.0: {"ground": 98.0, "duct": 71.0, "free_air": 80.0}, 25.0: {"ground": 130.0, "duct": 94.0, "free_air": 102.0}, 35.0: {"ground": 156.0, "duct": 114.0, "free_air": 125.0}, 50.0: {"ground": 189.0, "duct": 136.0, "free_air": 151.0}, 70.0: {"ground": 232.0, "duct": 169.0, "free_air": 191.0}, 95.0: {"ground": 278.0, "duct": 205.0, "free_air": 235.0}, 120.0: {"ground": 315.0, "duct": 234.0, "free_air": 270.0}, 150.0: {"ground": 354.0, "duct": 266.0, "free_air": 310.0}, 185.0: {"ground": 399.0, "duct": 303.0, "free_air": 357.0}, 240.0: {"ground": 462.0, "duct": 357.0, "free_air": 423.0}, 300.0: {"ground": 521.0, "duct": 406.0, "free_air": 486.0}},
  "Cu_XLPE_2": {1.5: {"ground": 41.0, "duct": 31.0, "free_air": 28.0}, 2.5: {"ground": 50.0, "duct": 39.0, "free_air": 38.0}, 4.0: {"ground": 68.0, "duct": 49.0, "free_air": 52.0}, 6.0: {"ground": 86.0, "duct": 64.0, "free_air": 67.0}, 10.0: {"ground": 112.0, "duct": 85.0, "free_air": 89.0}, 16.0: {"ground": 144.0, "duct": 102.0, "free_air": 118.0}, 25.0: {"ground": 188.0, "duct": 133.0, "free_air": 154.0}, 35.0: {"ground": 227.0, "duct": 162.0, "free_air": 189.0}, 50.0: {"ground": 276.0, "duct": 193.0, "free_air": 230.0}, 70.0: {"ground": 337.0, "duct": 236.0, "free_air": 286.0}, 95.0: {"ground": 405.0, "duct": 288.0, "free_air": 357.0}, 120.0: {"ground": 463.0, "duct": 336.0, "free_air": 419.0}, 150.0: {"ground": 519.0, "duct": 378.0, "free_air": 478.0}, 185.0: {"ground": 590.0, "duct": 438.0, "free_air": 560.0}, 240.0: {"ground": 682.0, "duct": 513.0, "free_air": 663.0}, 300.0: {"ground": 767.0, "duct": 582.0, "free_air": 757.0}},
  "Cu_XLPE_3": {1.5: {"ground": 31.0, "duct": 25.0, "free_air": 23.0}, 2.5: {"ground": 42.0, "duct": 33.0, "free_air": 34.0}, 4.0: {"ground": 54.0, "duct": 39.0, "free_air": 44.0}, 6.0: {"ground": 68.0, "duct": 49.0, "free_air": 53.0}, 10.0: {"ground": 89.0, "duct": 65.0, "free_air": 72.0}, 16.0: {"ground": 116.0, "duct": 82.0, "free_air": 95.0}, 25.0: {"ground": 153.0, "duct": 110.0, "free_air": 126.0}, 35.0: {"ground": 184.0, "duct": 132.0, "free_air": 156.0}, 50.0: {"ground": 220.0, "duct": 157.0, "free_air": 186.0}, 70.0: {"ground": 270.0, "duct": 195.0, "free_air": 236.0}, 95.0: {"ground": 324.0, "duct": 236.0, "free_air": 290.0}, 120.0: {"ground": 368.0, "duct": 272.0, "free_air": 337.0}, 150.0: {"ground": 410.0, "duct": 307.0, "free_air": 383.0}, 185.0: {"ground": 464.0, "duct": 351.0, "free_air": 441.0}, 240.0: {"ground": 537.0, "duct": 414.0, "free_air": 524.0}, 300.0: {"ground": 605.0, "duct": 471.0, "free_air": 602.0}},
};

const Map<String, int> elsewedyMcPage = {"Cu_PVC": 70, "Al_PVC": 72, "Cu_XLPE": 88, "Al_XLPE": 90};

/// Max conductor DC resistance at 20 C (ohm/km).
final Map<String, Map<double, double>> elsewedyRDc20 = {
  "Cu": {1.5: 12.1, 2.5: 7.41, 4.0: 4.61, 6.0: 3.08, 10.0: 1.83, 16.0: 1.15, 25.0: 0.727, 35.0: 0.524, 50.0: 0.387, 70.0: 0.268, 95.0: 0.193, 120.0: 0.153, 150.0: 0.124, 185.0: 0.0991, 240.0: 0.0754, 300.0: 0.0601},
  "Al": {16.0: 1.91, 25.0: 1.2, 35.0: 0.868, 50.0: 0.641, 70.0: 0.443, 95.0: 0.32, 120.0: 0.253, 150.0: 0.206, 185.0: 0.164, 240.0: 0.125, 300.0: 0.1},
};

/// Table 19 voltage drop (mV/A/m, pf 0.8, Tmax), p.27.
final Map<String, Map<double, double>> elsewedyVd19 = {
  "Cu_PVC": {1.5: 20.175, 2.5: 12.392, 4.0: 7.749, 6.0: 5.207, 10.0: 3.13, 16.0: 1.998, 25.0: 1.296, 35.0: 0.957, 50.0: 0.726, 70.0: 0.527, 95.0: 0.402, 120.0: 0.334, 150.0: 0.287, 185.0: 0.246, 240.0: 0.207, 300.0: 0.182},
  "Cu_XLPE": {1.5: 21.489, 2.5: 13.195, 4.0: 8.242, 6.0: 5.534, 10.0: 3.322, 16.0: 2.117, 25.0: 1.37, 35.0: 1.009, 50.0: 0.764, 70.0: 0.553, 95.0: 0.418, 120.0: 0.347, 150.0: 0.297, 185.0: 0.254, 240.0: 0.212, 300.0: 0.185},
  "Al_PVC": {16.0: 3.271, 25.0: 2.089, 35.0: 1.533, 50.0: 1.152, 70.0: 0.82, 95.0: 0.615, 120.0: 0.501, 150.0: 0.423, 185.0: 0.354, 240.0: 0.289, 300.0: 0.247},
  "Al_XLPE": {16.0: 3.478, 25.0: 2.218, 35.0: 1.625, 50.0: 1.218, 70.0: 0.866, 95.0: 0.646, 120.0: 0.526, 150.0: 0.443, 185.0: 0.369, 240.0: 0.3, 300.0: 0.255},
};

/// Tables 14-17 short-circuit current at 1 s (kA), pp.24-25.
final Map<String, Map<double, double>> elsewedySc1sKa = {
  "Cu_PVC": {1.5: 0.2, 2.5: 0.3, 4.0: 0.5, 6.0: 0.7, 10.0: 1.2, 16.0: 1.8, 25.0: 2.9, 35.0: 4.0, 50.0: 5.8, 70.0: 8.1, 95.0: 10.9, 120.0: 13.8, 150.0: 17.3, 185.0: 21.3, 240.0: 27.6, 300.0: 34.5},
  "Cu_XLPE": {1.5: 0.2, 2.5: 0.4, 4.0: 0.6, 6.0: 0.9, 10.0: 1.4, 16.0: 2.3, 25.0: 3.6, 35.0: 5.0, 50.0: 7.2, 70.0: 10.0, 95.0: 13.6, 120.0: 17.2, 150.0: 21.5, 185.0: 26.5, 240.0: 34.3, 300.0: 42.9},
  "Al_PVC": {1.5: 0.1, 2.5: 0.2, 4.0: 0.3, 6.0: 0.5, 10.0: 0.8, 16.0: 1.2, 25.0: 1.9, 35.0: 2.7, 50.0: 3.8, 70.0: 5.3, 95.0: 7.2, 120.0: 9.1, 150.0: 11.4, 185.0: 14.1, 240.0: 18.2, 300.0: 22.8},
  "Al_XLPE": {1.5: 0.1, 2.5: 0.2, 4.0: 0.4, 6.0: 0.6, 10.0: 0.9, 16.0: 1.5, 25.0: 2.4, 35.0: 3.3, 50.0: 4.7, 70.0: 6.6, 95.0: 9.0, 120.0: 11.3, 150.0: 14.2, 185.0: 17.5, 240.0: 22.7, 300.0: 28.3},
};

const List<double> elsewedyKtTemps = [15, 20, 25, 30, 35, 40, 45, 50, 55];
const Map<String, List<double>> elsewedyKtAir = {
  "PVC": [1.21, 1.15, 1.07, 1.0, 0.92, 0.84, 0.75, 0.66, 0.55],
  "XLPE": [1.15, 1.10, 1.05, 1.0, 0.95, 0.90, 0.84, 0.78, 0.72],
};
const Map<String, List<double>> elsewedyKtGround = {
  "PVC": [1.05, 1.0, 0.95, 0.89, 0.84, 0.77, 0.71, 0.63, 0.55],
  "XLPE": [1.04, 1.0, 0.96, 0.93, 0.89, 0.85, 0.80, 0.76, 0.71],
};
const List<int> elsewedyKgAirCables = [1, 2, 3, 4, 6, 9];
const List<double> elsewedyKgAir = [1.0, 0.88, 0.82, 0.79, 0.76, 0.73];
const Map<int, double> elsewedyKgGround = {1: 1.0, 2: 0.81, 3: 0.69, 4: 0.62, 5: 0.58, 6: 0.54};

List<double> elsewedySizes(String material, String insulation, int phases) {
  final cores = phases == 3 ? 3 : 2;
  return elsewedyMcRatings["${material}_${insulation}_$cores"]!.keys.toList()..sort();
}

double elsewedyIz0(String material, String insulation, int phases, double size, String installation) {
  final cores = phases == 3 ? 3 : 2;
  return elsewedyMcRatings["${material}_${insulation}_$cores"]![size]![installation]!;
}

/// Returns (kt, clampedOutsideTable) via linear interpolation.
(double, bool) elsewedyKt(String insulation, double tempC, String installation) {
  final ys = (installation == "free_air" ? elsewedyKtAir : elsewedyKtGround)[insulation]!;
  const xs = elsewedyKtTemps;
  if (tempC <= xs.first) return (ys.first, tempC < xs.first);
  if (tempC >= xs.last) return (ys.last, tempC > xs.last);
  for (var i = 1; i < xs.length; i++) {
    if (tempC <= xs[i]) {
      final t = (tempC - xs[i - 1]) / (xs[i] - xs[i - 1]);
      return (ys[i - 1] + t * (ys[i] - ys[i - 1]), false);
    }
  }
  return (ys.last, false);
}

/// Returns (kg or null for duct fallback, clampedBeyondTable).
(double?, bool) elsewedyKg(int grouped, String installation) {
  if (installation == "duct") return (null, false);
  if (installation == "ground") {
    final v = elsewedyKgGround[grouped];
    if (v != null) return (v, false);
    return (elsewedyKgGround[6]!, grouped > 6);
  }
  for (var i = 0; i < elsewedyKgAirCables.length; i++) {
    if (grouped <= elsewedyKgAirCables[i]) return (elsewedyKgAir[i], false);
  }
  return (elsewedyKgAir.last, true);
}

/// (R at Tmax, X) ohm/km; X derived from Table 19 at pf 0.8.
(double, double) elsewedyRxOhmKm(String material, String insulation, double size) {
  const alpha = {"Cu": 0.00393, "Al": 0.00403};
  const tmax = {"PVC": 70.0, "XLPE": 90.0};
  final rDc = elsewedyRDc20[material]![size]!;
  final rTmax = rDc * (1 + alpha[material]! * (tmax[insulation]! - 20));
  final mv = elsewedyVd19["${material}_$insulation"]![size]!;
  // sqrt(3) = 1.7320508075688772
  final x = ((mv / 1000) / 1.7320508075688772 - (rTmax / 1000) * 0.8) / 0.6 * 1000;
  return (rTmax, x);
}

double elsewedyScK(String material, String insulation) =>
    elsewedySc1sKa["${material}_$insulation"]![120.0]! * 1000 / 120;

bool elsewedyScOk(String material, String insulation, double size, double iscKa, double tS) {
  final table = elsewedySc1sKa["${material}_$insulation"]!;
  final v = table[size];
  if (v == null) return false;
  // sqrt via Newton-free: use dart:math in caller files; here use pow-free approx guard
  return v * v >= iscKa * iscKa * tS - 1e-9;
}
