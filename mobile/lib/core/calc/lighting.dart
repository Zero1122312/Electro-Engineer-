import "dart:math";
import "calc_result.dart";
import "clause_links.dart";
import "constants.dart";

CalcResult calculateLighting({
  required double lengthM,
  required double widthM,
  required double ceilingM,
  required double workplaneM,
  required double targetLux,
  required double lumens,
  required double watts,
  required double maintenanceFactor,
  String reflectanceSet = "70/50/20",
  double shrMax = 1.5,
}) {
  if (lengthM <= 0) {
    throw const CalcValidationException(
        "length_m", "err_positive", "Length must be > 0");
  }
  if (widthM <= 0) {
    throw const CalcValidationException(
        "width_m", "err_positive", "Width must be > 0");
  }
  if (ceilingM <= 0) {
    throw const CalcValidationException(
        "ceiling_height_m", "err_positive", "Ceiling height must be > 0");
  }
  if (workplaneM < 0) {
    throw const CalcValidationException(
        "working_plane_height_m", "err_non_negative", "Workplane must be >= 0");
  }
  if (workplaneM >= ceilingM) {
    throw const CalcValidationException(
        "working_plane_height_m", "err_range", "Workplane must be below ceiling");
  }
  if (targetLux <= 0) {
    throw const CalcValidationException(
        "target_lux", "err_positive", "Target lux must be > 0");
  }
  if (lumens <= 0) {
    throw const CalcValidationException(
        "luminaire_lumens", "err_positive", "Lumens must be > 0");
  }
  if (watts <= 0) {
    throw const CalcValidationException(
        "luminaire_watts", "err_positive", "Watts must be > 0");
  }
  if (maintenanceFactor <= 0 || maintenanceFactor > 1) {
    throw const CalcValidationException(
        "maintenance_factor", "err_pf", "MF must be in (0,1]");
  }
  if (!ufTables.containsKey(reflectanceSet)) {
    throw const CalcValidationException(
        "reflectance_set", "err_choice", "Unknown reflectance set");
  }
  if (shrMax <= 0) {
    throw const CalcValidationException(
        "shr_max", "err_positive", "SHRmax must be > 0");
  }

  final hm = ceilingM - workplaneM;
  final area = lengthM * widthM;
  final k = area / (hm * (lengthM + widthM));
  final (uf, clamped) = utilizationFactor(reflectanceSet, k);
  final nExact = targetLux * area / (lumens * uf * maintenanceFactor);
  final n = nExact.ceil();
  var cols = sqrt(n * lengthM / widthM).ceil();
  if (cols < 1) cols = 1;
  final rows = (n / cols).ceil();
  final nGrid = cols * rows;
  final spacingL = lengthM / cols;
  final spacingW = widthM / rows;
  final achieved = nGrid * lumens * uf * maintenanceFactor / area;
  final totalW = nGrid * watts;
  final lpd = totalW / area;

  final warnings = <String>[];
  if (clamped) warnings.add("warn_uf_clamped");
  if (maintenanceFactor < 0.6 || maintenanceFactor > 0.9) {
    warnings.add("warn_mf");
  }
  final shrL = spacingL / hm;
  final shrW = spacingW / hm;
  var ok = true;
  if (shrL > shrMax || shrW > shrMax) {
    warnings.add("warn_spacing");
    ok = false;
  }

  final steps = <String>[
    "hm = ceiling - workplane = ${hm.toStringAsFixed(2)} m",
    "K = L*W/(hm*(L+W)) = ${k.toStringAsFixed(4)}",
    "UF ($reflectanceSet, K=${k.toStringAsFixed(2)}) = ${uf.toStringAsFixed(4)}",
    "N = E*A/(Phi*UF*MF) = ${nExact.toStringAsFixed(3)} -> $n luminaires",
    "Grid: cols=ceil(sqrt(N*L/W))=$cols, rows=ceil(N/cols)=$rows -> $nGrid installed",
    "Spacing: ${spacingL.toStringAsFixed(2)} x ${spacingW.toStringAsFixed(2)} m (SHR ${shrL.toStringAsFixed(2)}/${shrW.toStringAsFixed(2)}, max $shrMax)",
    "Achieved E = Ngrid*Phi*UF*MF/A = ${achieved.toStringAsFixed(1)} lx",
    "LPD = ${totalW.toStringAsFixed(1)} W / ${area.toStringAsFixed(1)} m2 = ${lpd.toStringAsFixed(2)} W/m2",
  ];

  return CalcResult(
    calculator: "lighting",
    inputs: {
      "Room": "$lengthM x $widthM m",
      "Ceiling": "$ceilingM m",
      "Workplane": "$workplaneM m",
      "E target": "$targetLux lx",
      "Luminaire": "$lumens lm, $watts W",
      "MF": "$maintenanceFactor",
      "Reflectances": reflectanceSet,
      "SHRmax": "$shrMax",
    },
    values: {
      "hm_m": hm,
      "k": k,
      "uf": uf,
      "n_exact": nExact,
      "n_required": n.toDouble(),
      "cols": cols.toDouble(),
      "rows": rows.toDouble(),
      "n_installed": nGrid.toDouble(),
      "spacing_l_m": spacingL,
      "spacing_w_m": spacingW,
      "achieved_lux": achieved,
      "total_w": totalW,
      "lpd_w_m2": lpd,
    },
    steps: steps,
    assumptions: [
      "Lumen (zonal cavity simplified) method with UF interpolated by room index K.",
      "Regular grid layout; wall offset = half spacing.",
    ],
    warningKeys: warnings,
    references: [
      "CIE / IES lumen method",
      "Egyptian Code / SBC 601 lighting levels (verify adopted edition)",
    ],
    clauseRefs: clauseRefsFor("lighting"),
    ok: ok,
  );
}
