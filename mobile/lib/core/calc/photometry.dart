/// Photometry depth (Phase 13) — Dart mirror of
/// calculation_engine/photometry.py + the Phase 13 helpers in
/// calculation_engine/luminaires.py.
///
/// IES LM-63 / EULUMDAT (.ldt) import, CIE 117 UGR, BRE daylight
/// factor + simplified EN 15193 LENI, marching-squares isolux
/// contours and wall illuminance for the 3D false-colour view.
/// Formulas, symmetry rules and rounding are identical to the Python
/// engine so reference vectors BH-BL reproduce on both sides.
library;

import "dart:math";

import "../lighting/lighting_design.dart";
import "../lighting/luminaire_models.dart";
import "../lighting/luminaire_seed.dart";
import "calc_result.dart";
import "clause_links.dart";

const double _eps = 1e-9;

const List<String> photometrySymmetries = [
  "axial",
  "quadrant",
  "half",
  "full",
  "plane_c0_c180",
  "plane_c90_c270",
];

/// Manufacturer photometry on a (phi, gamma) candela grid.
///
/// JSON keys are the Python photometry dict's snake_case keys;
/// unknown keys (candela_multiplier, ballast_factor, tilt_factor,
/// conversion_factor, keywords, ...) pass through in [extras].
class PhotometryData {
  final String format;
  final String sourceFile;
  final String manufacturer;
  final String name;
  final String symmetry;
  final List<double> verticalAnglesDeg;
  final List<double> horizontalAnglesDeg;

  /// Absolute candela, [phiIndex][gammaIndex].
  final List<List<double>> candelaCd;
  final double lampLumens;
  final double inputWatts;
  final double cctK;
  final double cri;
  final bool absolutePhotometry;
  final double luminousLengthM;
  final double luminousWidthM;
  final double luminaireLengthM;
  final double luminaireWidthM;
  final double luminaireHeightM;
  final double? lorlPct;
  final double totalFluxLm;
  final double downwardFluxLm;
  final double upwardFluxLm;
  final Map<String, dynamic> extras;

  const PhotometryData({
    required this.format,
    this.sourceFile = "",
    this.manufacturer = "",
    this.name = "Imported luminaire",
    required this.symmetry,
    required this.verticalAnglesDeg,
    required this.horizontalAnglesDeg,
    required this.candelaCd,
    this.lampLumens = 0,
    this.inputWatts = 0,
    this.cctK = 0,
    this.cri = 0,
    this.absolutePhotometry = false,
    this.luminousLengthM = 0,
    this.luminousWidthM = 0,
    this.luminaireLengthM = 0,
    this.luminaireWidthM = 0,
    this.luminaireHeightM = 0,
    this.lorlPct,
    this.totalFluxLm = 0,
    this.downwardFluxLm = 0,
    this.upwardFluxLm = 0,
    this.extras = const {},
  });

  static const Set<String> _knownKeys = {
    "format",
    "source_file",
    "manufacturer",
    "name",
    "symmetry",
    "vertical_angles_deg",
    "horizontal_angles_deg",
    "candela_cd",
    "lamp_lumens",
    "input_watts",
    "cct_k",
    "cri",
    "absolute_photometry",
    "luminous_length_m",
    "luminous_width_m",
    "luminaire_length_m",
    "luminaire_width_m",
    "luminaire_height_m",
    "lorl_pct",
    "total_flux_lm",
    "downward_flux_lm",
    "upward_flux_lm",
  };

  Map<String, dynamic> toJson() => {
        "format": format,
        "source_file": sourceFile,
        "manufacturer": manufacturer,
        "name": name,
        "symmetry": symmetry,
        "vertical_angles_deg": verticalAnglesDeg,
        "horizontal_angles_deg": horizontalAnglesDeg,
        "candela_cd": candelaCd,
        "lamp_lumens": lampLumens,
        "input_watts": inputWatts,
        "cct_k": cctK,
        "cri": cri,
        "absolute_photometry": absolutePhotometry,
        "luminous_length_m": luminousLengthM,
        "luminous_width_m": luminousWidthM,
        "luminaire_length_m": luminaireLengthM,
        "luminaire_width_m": luminaireWidthM,
        "luminaire_height_m": luminaireHeightM,
        "lorl_pct": lorlPct,
        "total_flux_lm": totalFluxLm,
        "downward_flux_lm": downwardFluxLm,
        "upward_flux_lm": upwardFluxLm,
        for (final e in extras.entries)
          if (!_knownKeys.contains(e.key)) e.key: e.value,
      };

  factory PhotometryData.fromJson(Map<String, dynamic> j) {
    List<double> doubles(String key) => [
          for (final v in (j[key] as List? ?? const []))
            (v as num).toDouble()
        ];
    final gammas = doubles("vertical_angles_deg");
    final phis = doubles("horizontal_angles_deg");
    if (gammas.isEmpty) {
      throw const CalcValidationException("photometry.vertical_angles_deg",
          "err_required", "vertical_angles_deg must be a non-empty list");
    }
    if (phis.isEmpty) {
      throw const CalcValidationException("photometry.horizontal_angles_deg",
          "err_required", "horizontal_angles_deg must be a non-empty list");
    }
    void checkAngles(String field, List<double> values, double max) {
      for (var i = 0; i < values.length; i++) {
        if (values[i] < 0 || values[i] > max) {
          throw CalcValidationException(
              "$field[$i]", "err_range", "angle must be in [0, $max]");
        }
        if (i > 0 && values[i] <= values[i - 1]) {
          throw CalcValidationException(
              field, "err_range", "angles must be strictly increasing");
        }
      }
    }

    checkAngles("photometry.vertical_angles_deg", gammas, 180);
    checkAngles("photometry.horizontal_angles_deg", phis, 360);
    final rawCandela = j["candela_cd"] as List? ?? const [];
    if (rawCandela.length != phis.length) {
      throw const CalcValidationException("photometry.candela_cd", "err_range",
          "candela_cd must hold one row per horizontal angle");
    }
    final candela = <List<double>>[];
    var anyPositive = false;
    for (var i = 0; i < rawCandela.length; i++) {
      final row = [
        for (final v in (rawCandela[i] as List)) (v as num).toDouble()
      ];
      if (row.length != gammas.length) {
        throw CalcValidationException("photometry.candela_cd[$i]", "err_range",
            "candela_cd row must hold one value per vertical angle");
      }
      for (final v in row) {
        if (v < 0) {
          throw CalcValidationException("photometry.candela_cd[$i]",
              "err_range", "candela values must be >= 0");
        }
        if (v > 0) anyPositive = true;
      }
      candela.add(row);
    }
    if (!anyPositive) {
      throw const CalcValidationException("photometry.candela_cd", "err_range",
          "at least one candela value must be > 0");
    }
    final symmetry = "${j["symmetry"] ?? "full"}";
    if (!photometrySymmetries.contains(symmetry)) {
      throw CalcValidationException("photometry.symmetry", "err_choice",
          "symmetry must be one of ${photometrySymmetries.join(", ")}");
    }
    double numOr(String key, double fallback) =>
        (j[key] as num?)?.toDouble() ?? fallback;
    final lampLumens = numOr("lamp_lumens", 0);
    var data = PhotometryData(
      format: "${j["format"] ?? "ies"}",
      sourceFile: "${j["source_file"] ?? ""}",
      manufacturer: "${j["manufacturer"] ?? ""}",
      name: "${j["name"] ?? "Imported luminaire"}",
      symmetry: symmetry,
      verticalAnglesDeg: gammas,
      horizontalAnglesDeg: phis,
      candelaCd: candela,
      lampLumens: lampLumens,
      inputWatts: numOr("input_watts", 0),
      cctK: numOr("cct_k", 0),
      cri: numOr("cri", 0),
      absolutePhotometry: j["absolute_photometry"] as bool? ?? false,
      luminousLengthM: numOr("luminous_length_m", 0),
      luminousWidthM: numOr("luminous_width_m", 0),
      luminaireLengthM: numOr("luminaire_length_m", 0),
      luminaireWidthM: numOr("luminaire_width_m", 0),
      luminaireHeightM: numOr("luminaire_height_m", 0),
      lorlPct: (j["lorl_pct"] as num?)?.toDouble(),
      totalFluxLm: numOr("total_flux_lm", 0),
      downwardFluxLm: numOr("downward_flux_lm", 0),
      upwardFluxLm: numOr("upward_flux_lm", 0),
      extras: {
        for (final e in j.entries)
          if (!_knownKeys.contains(e.key)) e.key: e.value,
      },
    );
    if (data.totalFluxLm <= 0) {
      final (down, up, total) = photometryFlux(data);
      data = data.copyWith(
        downwardFluxLm: down,
        upwardFluxLm: up,
        totalFluxLm: total,
        lorlPct: data.lorlPct ??
            (lampLumens > 0 ? total / lampLumens * 100 : null),
      );
    }
    return data;
  }

  PhotometryData copyWith({
    double? inputWatts,
    double? totalFluxLm,
    double? downwardFluxLm,
    double? upwardFluxLm,
    double? lorlPct,
  }) =>
      PhotometryData(
        format: format,
        sourceFile: sourceFile,
        manufacturer: manufacturer,
        name: name,
        symmetry: symmetry,
        verticalAnglesDeg: verticalAnglesDeg,
        horizontalAnglesDeg: horizontalAnglesDeg,
        candelaCd: candelaCd,
        lampLumens: lampLumens,
        inputWatts: inputWatts ?? this.inputWatts,
        cctK: cctK,
        cri: cri,
        absolutePhotometry: absolutePhotometry,
        luminousLengthM: luminousLengthM,
        luminousWidthM: luminousWidthM,
        luminaireLengthM: luminaireLengthM,
        luminaireWidthM: luminaireWidthM,
        luminaireHeightM: luminaireHeightM,
        lorlPct: lorlPct ?? this.lorlPct,
        totalFluxLm: totalFluxLm ?? this.totalFluxLm,
        downwardFluxLm: downwardFluxLm ?? this.downwardFluxLm,
        upwardFluxLm: upwardFluxLm ?? this.upwardFluxLm,
        extras: extras,
      );
}

// ---------------------------------------------------------------------------
// I(theta, phi) evaluation (mirrors luminaires.py photometry helpers)
// ---------------------------------------------------------------------------

double _reducePhi(String symmetry, double phiDeg) {
  final p = phiDeg % 360.0;
  switch (symmetry) {
    case "axial":
      return 0.0;
    case "quadrant":
      var q = p;
      if (q > 180.0) q = 360.0 - q;
      if (q > 90.0) q = 180.0 - q;
      return q;
    case "half":
    case "plane_c0_c180":
      return p <= 180.0 ? p : 360.0 - p;
    case "plane_c90_c270":
      return (p >= 90.0 && p <= 270.0) ? p : (180.0 - p) % 360.0;
    default:
      return p; // full
  }
}

(int, int, double) _interpAxis(List<double> values, double x) {
  if (x <= values.first) return (0, 0, 0.0);
  if (x >= values.last) return (values.length - 1, values.length - 1, 0.0);
  for (var i = 0; i < values.length - 1; i++) {
    if (x >= values[i] && x <= values[i + 1]) {
      final span = values[i + 1] - values[i];
      return (i, i + 1, span > 0 ? (x - values[i]) / span : 0.0);
    }
  }
  return (values.length - 1, values.length - 1, 0.0);
}

/// Absolute luminous intensity (cd) at (gamma, phi) from file data.
/// Bilinear interpolation after symmetry expansion; gamma beyond the
/// grid returns 0 unless the grid reaches 180 deg.
double photometryIntensityCd(PhotometryData p, double gammaDeg,
    [double phiDeg = 0]) {
  final gammas = p.verticalAnglesDeg;
  final phis = p.horizontalAnglesDeg;
  final candela = p.candelaCd;
  var gamma = gammaDeg;
  if (gamma > gammas.last) {
    if (gammas.last < 180.0) return 0.0;
    gamma = gammas.last;
  }
  final (g0, g1, gf) = _interpAxis(gammas, max(gamma, gammas.first));

  double atRow(List<double> row) => row[g0] + (row[g1] - row[g0]) * gf;

  if (p.symmetry == "axial" || phis.length == 1) {
    return atRow(candela[0]);
  }
  final phi = _reducePhi(p.symmetry, phiDeg);
  if (p.symmetry == "full") {
    var wrapped = phi;
    if (wrapped < phis.first) wrapped += 360.0;
    final extPhis = [...phis, phis.first + 360.0];
    final extRows = [...candela, candela[0]];
    final (p0, p1, pf) = _interpAxis(extPhis, wrapped);
    final a = atRow(extRows[p0]);
    return a + (atRow(extRows[p1]) - a) * pf;
  }
  final (p0, p1, pf) = _interpAxis(phis, phi);
  final a = atRow(candela[p0]);
  return a + (atRow(candela[p1]) - a) * pf;
}

double _meanIntensityCd(PhotometryData p, double gammaDeg) {
  var total = 0.0;
  for (var k = 0; k < 72; k++) {
    total += photometryIntensityCd(p, gammaDeg, k * 5.0);
  }
  return total / 72.0;
}

/// (downward, upward, total) flux (lm) by trapezoidal integration of
/// 2*pi*Iavg(gamma)*sin(gamma) over the stored gamma nodes (with
/// 0/90/180 inserted) — identical rule to the Python engine.
(double, double, double) photometryFlux(PhotometryData p) {
  final nodeSet = <double>{...p.verticalAnglesDeg, 0.0, 90.0, 180.0};
  final gammas = nodeSet.where((g) => g >= 0 && g <= 180).toList()..sort();
  var down = 0.0;
  var up = 0.0;
  for (var i = 0; i < gammas.length - 1; i++) {
    final g0 = gammas[i];
    final g1 = gammas[i + 1];
    final f0 = _meanIntensityCd(p, g0) * sin(g0 * pi / 180);
    final f1 = _meanIntensityCd(p, g1) * sin(g1 * pi / 180);
    final seg = 2.0 * pi * 0.5 * (f0 + f1) * (g1 - g0) * pi / 180;
    if (g1 <= 90.0) {
      down += seg;
    } else {
      up += seg;
    }
  }
  return (down, up, down + up);
}

/// Rotationally averaged cd/klm table derived from file data.
List<(double, double)> photometryAverageTable(
    PhotometryData p, double totalFluxLm) {
  if (totalFluxLm <= 0) {
    throw const CalcValidationException("photometry.total_flux_lm",
        "err_positive", "photometry total flux must be > 0");
  }
  final gammas = [...p.verticalAnglesDeg];
  if (gammas.first > 0) gammas.insert(0, 0.0);
  return [
    for (final g in gammas) (g, _meanIntensityCd(p, g) / totalFluxLm * 1000.0)
  ];
}

// ---------------------------------------------------------------------------
// Validation helpers
// ---------------------------------------------------------------------------

double _positive(String field, double? v) {
  if (v == null || v.isNaN || v.isInfinite) {
    throw CalcValidationException(field, "err_required", "$field is required");
  }
  if (v <= 0) {
    throw CalcValidationException(field, "err_positive", "$field must be > 0");
  }
  return v;
}

double _nonNegative(String field, double? v) {
  if (v == null || v.isNaN || v.isInfinite) {
    throw CalcValidationException(field, "err_required", "$field is required");
  }
  if (v < 0) {
    throw CalcValidationException(field, "err_range", "$field must be >= 0");
  }
  return v;
}

double _range(String field, double? v, double lo, double hi,
    {bool minInclusive = true}) {
  if (v == null || v.isNaN || v.isInfinite) {
    throw CalcValidationException(field, "err_required", "$field is required");
  }
  final loOk = minInclusive ? v >= lo : v > lo;
  if (!loOk || v > hi) {
    throw CalcValidationException(field, "err_range",
        "$field must be in ${minInclusive ? "[" : "("}$lo, $hi]");
  }
  return v;
}

String _g(double v) {
  if (v == v.roundToDouble() && v.abs() < 1e15) return "${v.toInt()}";
  var s = v.toStringAsFixed(4);
  while (s.contains(".") && s.endsWith("0")) {
    s = s.substring(0, s.length - 1);
  }
  if (s.endsWith(".")) s = s.substring(0, s.length - 1);
  return s;
}

List<double> _floats(String text) {
  final out = <double>[];
  for (final tok in text.trim().split(RegExp(r"[\s,]+"))) {
    if (tok.isEmpty) continue;
    final v = double.tryParse(tok);
    if (v != null) out.add(v);
  }
  return out;
}

String _slug(String text) {
  final slug = text
      .toLowerCase()
      .replaceAll(RegExp(r"[^a-z0-9]+"), "-")
      .replaceAll(RegExp(r"^-+|-+$"), "");
  return slug.isEmpty ? "luminaire" : slug;
}

// ---------------------------------------------------------------------------
// IES LM-63 parser
// ---------------------------------------------------------------------------

PhotometryData parseIes(String text, {String sourceFile = ""}) {
  if (!text.toUpperCase().contains("TILT=")) {
    throw const CalcValidationException(
        "ies_text", "err_range", "not an IES LM-63 file (no TILT= line)");
  }
  final lines =
      text.replaceAll("\r\n", "\n").replaceAll("\r", "\n").split("\n");
  final keywords = <String, String>{};
  var tiltMode = "NONE";
  var idx = 0;
  final keywordRe = RegExp(r"\[([A-Z0-9_]+)\]\s*(.*)", caseSensitive: false);
  while (idx < lines.length) {
    final line = lines[idx].trim();
    idx++;
    if (line.toUpperCase().startsWith("TILT=")) {
      tiltMode = line.split("=").sublist(1).join("=").trim().toUpperCase();
      break;
    }
    final m = keywordRe.firstMatch(line);
    if (m != null) keywords[m.group(1)!.toUpperCase()] = m.group(2)!.trim();
  }
  final numbers = _floats(lines.sublist(idx).join("\n"));
  var pos = 0;
  List<double> take(int count, String what) {
    if (pos + count > numbers.length) {
      throw CalcValidationException(
          "ies_text", "err_range", "file truncated while reading $what");
    }
    final out = numbers.sublist(pos, pos + count);
    pos += count;
    return out;
  }

  var tiltFactor = 1.0;
  if (tiltMode == "INCLUDE") {
    final nTilt = take(1, "tilt angle count")[0].toInt();
    final tiltAngles = take(nTilt, "tilt angles");
    final tiltFactors = take(nTilt, "tilt multiplying factors");
    if (tiltAngles.isNotEmpty) {
      if (0.0 <= tiltAngles.first) {
        tiltFactor = tiltFactors.first;
      } else if (0.0 >= tiltAngles.last) {
        tiltFactor = tiltFactors.last;
      } else {
        for (var i = 0; i < tiltAngles.length - 1; i++) {
          final a0 = tiltAngles[i], a1 = tiltAngles[i + 1];
          if (a0 <= 0.0 && 0.0 <= a1) {
            tiltFactor = tiltFactors[i] +
                (tiltFactors[i + 1] - tiltFactors[i]) * (0.0 - a0) / (a1 - a0);
            break;
          }
        }
      }
    }
  } else if (tiltMode != "NONE") {
    throw CalcValidationException("ies_text", "err_choice",
        "unsupported TILT mode $tiltMode (file reference)");
  }

  final header = take(10, "lamp/photometry header");
  final nLamps = header[0].toInt();
  final lumensPerLamp = header[1];
  final multiplier = header[2];
  final nVertical = header[3].toInt();
  final nHorizontal = header[4].toInt();
  final unitsType = header[6].toInt();
  final width = header[7];
  final length = header[8];
  final height = header[9];
  final ballastLine = take(3, "ballast/watts line");
  final ballastFactor = ballastLine[0];
  final inputWatts = ballastLine[2];
  final gammas = take(nVertical, "vertical angles");
  final phis = take(nHorizontal, "horizontal angles");
  final candelaFlat = take(nVertical * nHorizontal, "candela values");

  final unitScale = unitsType == 1 ? 0.3048 : 1.0;
  var absolute = lumensPerLamp < 0;
  final lampLumens = absolute ? 0.0 : nLamps * lumensPerLamp;
  final baseScale = multiplier * ballastFactor * tiltFactor;
  var candela = [
    for (var h = 0; h < nHorizontal; h++)
      [
        for (var v = 0; v < nVertical; v++)
          candelaFlat[h * nVertical + v] * baseScale
      ]
  ];
  final String symmetry;
  if (nHorizontal == 1) {
    symmetry = "axial";
  } else if (phis.last <= 90.0 + _eps) {
    symmetry = "quadrant";
  } else if (phis.last <= 180.0 + _eps) {
    symmetry = "half";
  } else {
    symmetry = "full";
  }
  // Relative vs absolute candela (Phase 16, real Signify files):
  // relative cd/klm data cannot integrate above 1000 lm per 1000
  // lamp lumens (LORL <= 100%); LM-63-2002 LED files storing
  // absolute candela with a positive lumens field integrate to the
  // luminaire lumens instead. Mirror of the Python parser.
  var iesScaling = absolute ? "absolute" : "relative";
  if (!absolute) {
    final probe = PhotometryData(
      format: "ies",
      symmetry: symmetry,
      verticalAnglesDeg: gammas,
      horizontalAnglesDeg: phis,
      candelaCd: candela,
    );
    final fluxBase = photometryFlux(probe).$3;
    if (fluxBase > 1000.0 * (1.0 + _eps)) {
      absolute = true;
      iesScaling = "absolute_detected";
    } else {
      final relScale = lampLumens / 1000.0;
      candela = [
        for (final row in candela) [for (final v in row) v * relScale]
      ];
    }
  }
  final name = keywords["LUMINAIRE"] ?? keywords["LAMP"] ?? "Imported luminaire";
  var data = PhotometryData(
    format: "ies",
    sourceFile: sourceFile,
    manufacturer: keywords["MANUFAC"] ?? "",
    name: name,
    symmetry: symmetry,
    verticalAnglesDeg: gammas,
    horizontalAnglesDeg: phis,
    candelaCd: candela,
    lampLumens: lampLumens,
    inputWatts: inputWatts,
    absolutePhotometry: absolute,
    luminousLengthM: length * unitScale,
    luminousWidthM: width * unitScale,
    luminaireLengthM: length * unitScale,
    luminaireWidthM: width * unitScale,
    luminaireHeightM: height * unitScale,
    extras: {
      "ies_scaling": iesScaling,
      "candela_multiplier": multiplier,
      "ballast_factor": ballastFactor,
      "tilt_factor": tiltFactor,
      "keywords": keywords,
    },
  );
  final (down, up, total) = photometryFlux(data);
  data = data.copyWith(
    downwardFluxLm: down,
    upwardFluxLm: up,
    totalFluxLm: total,
    lorlPct: lampLumens > 0 ? total / lampLumens * 100 : null,
  );
  return data;
}

// ---------------------------------------------------------------------------
// EULUMDAT (.ldt) parser
// ---------------------------------------------------------------------------

const Map<int, String> _ldtSymmetry = {
  0: "full",
  1: "axial",
  2: "plane_c0_c180",
  3: "plane_c90_c270",
  4: "quadrant",
};

PhotometryData parseLdt(String text, {String sourceFile = ""}) {
  if (text.trim().isEmpty) {
    throw const CalcValidationException(
        "ldt_text", "err_required", "empty EULUMDAT file");
  }
  final lines = [
    for (final ln in text.replaceAll("\r\n", "\n").replaceAll("\r", "\n").split("\n"))
      ln.trim()
  ];
  if (lines.length < 42) {
    throw const CalcValidationException(
        "ldt_text", "err_range", "file too short for EULUMDAT header");
  }
  double num(int i, String what) {
    final v = i < lines.length ? double.tryParse(lines[i].replaceAll(",", ".")) : null;
    if (v == null) {
      throw CalcValidationException("ldt_text", "err_range",
          "bad numeric value for $what: ${i < lines.length ? lines[i] : ""}");
    }
    return v;
  }

  final manufacturer = lines[0];
  final symmetryIndicator = num(2, "symmetry indicator").toInt();
  final nPlanes = num(3, "number of C-planes").toInt();
  final nGammas = num(5, "number of gamma angles").toInt();
  final name = lines[8].isEmpty ? "Imported luminaire" : lines[8];
  final lengthMm = num(12, "luminaire length");
  final widthMm = num(13, "luminaire width");
  final heightMm = num(14, "luminaire height");
  final lumLengthMm = num(15, "luminous length");
  final lumWidthMm = num(16, "luminous width");
  final lorlPct = num(22, "LORL");
  final conversion = num(23, "conversion factor");
  final nLampSets = num(25, "lamp sets").toInt();
  var idx = 26;
  var lampLumens = 0.0;
  var inputWatts = 0.0;
  var cct = 0.0;
  var cri = 0.0;
  for (var s = 0; s < max(1, nLampSets); s++) {
    final nLamps = num(idx, "lamp count");
    final flux = num(idx + 2, "lamp flux");
    final setCct = num(idx + 3, "CCT");
    if (setCct != 0) cct = setCct;
    final setCri = num(idx + 4, "CRI");
    if (setCri != 0) cri = setCri;
    final watts = num(idx + 5, "lamp watts");
    lampLumens += nLamps * flux;
    inputWatts += watts;
    idx += 6;
  }
  idx += 10; // direct ratios DR0..DR9
  final tail = _floats(lines.sublist(idx).join("\n"));
  final need = nPlanes + nGammas + nPlanes * nGammas;
  if (tail.length < need) {
    throw const CalcValidationException(
        "ldt_text", "err_range", "file truncated in angle/candela data");
  }
  final phis = tail.sublist(0, nPlanes);
  final gammas = tail.sublist(nPlanes, nPlanes + nGammas);
  final candelaFlat = tail.sublist(nPlanes + nGammas, need);
  final scale = conversion * (lampLumens > 0 ? lampLumens / 1000.0 : 1.0);
  final candela = [
    for (var h = 0; h < nPlanes; h++)
      [
        for (var v = 0; v < nGammas; v++)
          candelaFlat[h * nGammas + v] * scale
      ]
  ];
  var symmetry = _ldtSymmetry[symmetryIndicator] ?? "full";
  if (nPlanes == 1) symmetry = "axial";
  var data = PhotometryData(
    format: "ldt",
    sourceFile: sourceFile,
    manufacturer: manufacturer,
    name: name,
    symmetry: symmetry,
    verticalAnglesDeg: gammas,
    horizontalAnglesDeg: phis,
    candelaCd: candela,
    lampLumens: lampLumens,
    inputWatts: inputWatts,
    cctK: cct,
    cri: cri,
    luminousLengthM: lumLengthMm / 1000.0,
    luminousWidthM: lumWidthMm / 1000.0,
    luminaireLengthM: lengthMm / 1000.0,
    luminaireWidthM: widthMm / 1000.0,
    luminaireHeightM: heightMm / 1000.0,
    lorlPct: lorlPct,
    extras: {"conversion_factor": conversion},
  );
  final (down, up, total) = photometryFlux(data);
  data = data.copyWith(
      downwardFluxLm: down, upwardFluxLm: up, totalFluxLm: total);
  return data;
}

PhotometryData parsePhotometry(String text, {String filename = ""}) {
  final lower = filename.toLowerCase();
  if (lower.endsWith(".ldt")) return parseLdt(text, sourceFile: filename);
  if (lower.endsWith(".ies")) return parseIes(text, sourceFile: filename);
  if (text.toUpperCase().contains("TILT=")) {
    return parseIes(text, sourceFile: filename);
  }
  return parseLdt(text, sourceFile: filename);
}

/// Build a library luminaire from parsed photometry.
Luminaire photometryToLuminaire(PhotometryData p, {String? luminaireId}) {
  var total = p.totalFluxLm;
  if (total <= 0) {
    total = photometryFlux(p).$3;
  }
  final watts = p.inputWatts;
  if (watts <= 0) {
    throw const CalcValidationException("photometry.input_watts",
        "err_positive", "file carries no input watts; supply watts on import");
  }
  final display = "${p.manufacturer} ${p.name}".trim();
  final lid = luminaireId ?? "custom-imported-${_slug(display)}";
  final fmt = p.format.toUpperCase();
  final source = p.sourceFile.isEmpty ? "$fmt file" : p.sourceFile;
  return Luminaire(
    id: lid,
    nameEn: display,
    nameAr: display,
    luminaireType: "custom",
    lumens: total,
    watts: watts,
    cctK: p.cctK > 0 ? p.cctK : 4000,
    cri: p.cri > 0 ? p.cri : 80,
    distribution: "manufacturer_file",
    intensityTable: photometryAverageTable(p, total),
    lengthMm: p.luminaireLengthM * 1000,
    widthMm: p.luminaireWidthM * 1000,
    heightMm: p.luminaireHeightM * 1000,
    mounting: "surface",
    shrMax: 1.5,
    verificationStatus: "manufacturer_file",
    custom: true,
    noteEn:
        "Photometry imported from $source ($fmt); verify against the installed product.",
    noteAr:
        "بيانات ضوئية مستوردة من $source ($fmt)؛ تحقق من مطابقتها للمنتج المركّب.",
    photometry: p,
  );
}

CalcResult calculatePhotometryImport({
  required String text,
  String filename = "",
  String? luminaireId,
  double? wattsOverride,
}) {
  if (text.isEmpty) {
    throw const CalcValidationException(
        "text", "err_required", "photometry file text is required");
  }
  var p = parsePhotometry(text, filename: filename);
  if (wattsOverride != null) {
    p = p.copyWith(inputWatts: _positive("watts_override", wattsOverride));
  }
  final lum = photometryToLuminaire(p, luminaireId: luminaireId);
  final total = p.totalFluxLm;
  final down = p.downwardFluxLm;
  final up = p.upwardFluxLm;
  final gammas = p.verticalAnglesDeg;
  final phis = p.horizontalAnglesDeg;
  final i0 = photometryIntensityCd(p, 0, 0);
  final phiSample = phis.length <= 37
      ? phis
      : [for (var i = 0; i < phis.length; i += 4) phis[i]];
  var iMax = 0.0;
  for (final g in gammas) {
    for (final phi in phiSample) {
      iMax = max(iMax, photometryIntensityCd(p, g, phi));
    }
  }
  final warnings = <String>["warn_photometry_import"];
  if (p.lorlPct != null && p.format == "ldt") {
    final integrated = p.lampLumens > 0 ? total / p.lampLumens * 100 : 0.0;
    if ((p.lorlPct! - integrated).abs() > 5.0) {
      warnings.add("warn_lorl_mismatch");
    }
  }
  if (gammas.last < 90.0) warnings.add("warn_photometry_grid_short");

  return CalcResult(
    calculator: "photometry_import",
    inputs: {
      "Filename": filename.isEmpty ? "(pasted text)" : filename,
      "Luminaire": lum.id,
    },
    values: {
      "total_flux_lm": total,
      "downward_flux_lm": down,
      "upward_flux_lm": up,
      "downward_fraction": total > 0 ? down / total : 0.0,
      "lamp_lumens": p.lampLumens,
      "input_watts": lum.watts,
      "efficacy_lm_per_w": lum.efficacyLmPerW,
      "i0_cd": i0,
      "i_max_cd": iMax,
      "n_c_planes": phis.length.toDouble(),
      "n_gamma_angles": gammas.length.toDouble(),
      if (p.lorlPct != null) "lorl_pct": p.lorlPct!,
    },
    steps: [
      "Parsed ${p.format.toUpperCase()} file: ${phis.length} C-plane(s) x ${gammas.length} gamma angle(s), symmetry '${p.symmetry}'.",
      "Integrated flux: total ${total.toStringAsFixed(1)} lm (down ${down.toStringAsFixed(1)} lm, up ${up.toStringAsFixed(1)} lm); lamp lumens ${p.lampLumens.toStringAsFixed(0)} lm; input ${_g(lum.watts)} W -> efficacy ${lum.efficacyLmPerW.toStringAsFixed(1)} lm/W.",
      "I(0 deg) = ${i0.toStringAsFixed(1)} cd; peak intensity on grid = ${iMax.toStringAsFixed(1)} cd.",
      "Point-by-point calculations now use interpolated I(theta, phi) from this file; the photometric UF uses the file's zonal (down/up) flux split.",
    ],
    assumptions: const [
      "IES: relative photometry scaled by multiplier x ballast x lamp lumens/1000; absolute photometry (lumens = -1, or detected when unscaled flux exceeds 1000 lm per 1000 lamp lumens) taken as absolute candela; TILT=INCLUDE factor applied at 0 deg tilt.",
      "LDT: candela in cd/klm scaled by conversion factor x lamp flux/1000; symmetry per EULUMDAT indicator.",
      "Flux integration: trapezoidal 2*pi*Iavg(gamma)*sin(gamma) over stored gamma nodes with phi-averaged intensity.",
    ],
    warningKeys: warnings,
    references: const [
      "IES LM-63 photometric file format",
      "EULUMDAT photometric file format",
      "CIE 121 photometry of luminaires (measurement basis)",
    ],
    clauseRefs: clauseRefsFor("photometry_import"),
    ok: true,
    details: {
      "luminaire": lum.toJson(),
      "photometry": p.toJson(),
      "symmetry": p.symmetry,
      "format": p.format,
    },
  );
}

// ---------------------------------------------------------------------------
// UGR (CIE 117)
// ---------------------------------------------------------------------------

double _guthPositionIndex(double sigmaDeg, double tauDeg) {
  final tau = tauDeg.clamp(0.0, 90.0);
  final sigma = max(0.0, sigmaDeg);
  final a = (35.2 - 0.31889 * tau - 1.22 * exp(-2.0 * tau / 9.0)) * 1e-3;
  final b = (21.0 + 0.26667 * tau - 0.002963 * tau * tau) * 1e-5;
  return max(1.0, exp(a * sigma + b * sigma * sigma));
}

CalcResult calculateUgr({
  required double lengthM,
  required double widthM,
  required double ceilingM,
  double workplaneM = 0.75,
  required Luminaire luminaire,
  int? rows,
  int? cols,
  List<(double, double)>? positions,
  double observerEyeHeightM = 1.2,
  List<(double, double, double)>? observers,
  String? spaceType,
  double? ugrLimit,
  double maintenanceFactor = 0.8,
  String reflectanceSet = "70/50/20",
  double? luminousAreaM2,
}) {
  final length = _positive("length_m", lengthM);
  final width = _positive("width_m", widthM);
  final ceiling = _positive("ceiling_height_m", ceilingM);
  final workplane = _nonNegative("working_plane_height_m", workplaneM);
  if (workplane >= ceiling) {
    throw const CalcValidationException("working_plane_height_m", "err_range",
        "must be below the ceiling height");
  }
  final hm = ceiling - workplane;
  final lum = luminaire;
  final mf = _range("maintenance_factor", maintenanceFactor, 0, 1,
      minInclusive: false);
  final eye = _positive("observer_eye_height_m", observerEyeHeightM);
  if (eye >= ceiling) {
    throw const CalcValidationException("observer_eye_height_m", "err_range",
        "must be below the ceiling height");
  }
  final (rc, rw, rf, reflLabel) =
      parseReflectances(reflectanceSet, null, null, null);

  final List<(double, double)> pos;
  if (positions != null) {
    if (positions.isEmpty) {
      throw const CalcValidationException(
          "positions", "err_required", "must be non-empty");
    }
    pos = [
      for (var i = 0; i < positions.length; i++)
        (
          _range("positions[$i].x_m", positions[i].$1, 0, length),
          _range("positions[$i].y_m", positions[i].$2, 0, width),
        )
    ];
  } else {
    final r = rows ?? 1;
    final c = cols ?? 1;
    if (r < 1 || c < 1) {
      throw const CalcValidationException(
          "rows", "err_positive", "rows/cols must be >= 1");
    }
    pos = layoutPositions(length, width, r, c);
  }

  final areaLum = luminousAreaM2 != null
      ? _positive("luminous_area_m2", luminousAreaM2)
      : lum.luminousAreaM2;
  if (areaLum <= 0) {
    throw const CalcValidationException("luminous_area_m2", "err_positive",
        "luminaire carries no luminous dimensions; supply luminous_area_m2");
  }

  double? limit;
  if (ugrLimit != null) {
    limit = _positive("ugr_limit", ugrLimit);
  } else if (spaceType != null) {
    SpaceType? space;
    for (final s in spaceTypes) {
      if (s.id == spaceType) space = s;
    }
    if (space == null) {
      throw CalcValidationException(
          "space_type", "err_choice", "unknown space type $spaceType");
    }
    limit = space.ugrLimit;
  }

  final List<(double, double, double)> obsList;
  if (observers != null) {
    obsList = [
      for (var i = 0; i < observers.length; i++)
        (
          _range("observers[$i].x_m", observers[i].$1, 0, length),
          _range("observers[$i].y_m", observers[i].$2, 0, width),
          observers[i].$3,
        )
    ];
    for (final o in obsList) {
      if (o.$3.isNaN || o.$3.isInfinite) {
        throw const CalcValidationException(
            "observers.view_deg", "err_required", "view_deg must be a number");
      }
    }
  } else {
    obsList = [
      (length / 2.0, width / 2.0, 0.0),
      (length / 2.0, width / 2.0, 90.0),
    ];
  }

  final ufInfo = photometricUf(
    lum,
    lengthM: length,
    widthM: width,
    mountingHeightM: hm,
    rhoCeiling: rc,
    rhoWall: rw,
    rhoFloor: rf,
  );
  final area = length * width;
  final eAvg = pos.length * lum.lumens * ufInfo.uf * mf / area;
  final lb = ufInfo.rhoAvg * eAvg / pi;
  if (lb <= 0) {
    throw const CalcValidationException("reflectances", "err_range",
        "background luminance is zero; check reflectances");
  }

  final dz = ceiling - eye;
  final observerResults = <Map<String, dynamic>>[];
  final steps = <String>[
    "Luminaire ${lum.nameEn}: luminous area A = ${areaLum.toStringAsFixed(4)} m2; ${pos.length} luminaire(s) at ceiling ${_g(ceiling)} m; eye height ${_g(eye)} m.",
    "Background luminance: Eavg = N*Phi*UF*MF/A = ${eAvg.toStringAsFixed(1)} lx (UF ${ufInfo.uf.toStringAsFixed(3)}, reflectances $reflLabel); Lb = rho_avg*Eavg/pi = ${lb.toStringAsFixed(2)} cd/m2.",
  ];
  var ugrMax = 0.0;
  for (var oi = 0; oi < obsList.length; oi++) {
    final (ox, oy, viewDeg) = obsList[oi];
    final view = viewDeg * pi / 180;
    var total = 0.0;
    var contributing = 0;
    for (final (lx, ly) in pos) {
      final dx = lx - ox;
      final dy = ly - oy;
      final forward = dx * cos(view) + dy * sin(view);
      final lateral = -dx * sin(view) + dy * cos(view);
      if (forward <= 0.05) continue;
      final d = sqrt(forward * forward + lateral * lateral + dz * dz);
      final horiz = sqrt(dx * dx + dy * dy);
      final gamma = atan2(horiz, dz) * 180 / pi;
      final phi = atan2(oy - ly, ox - lx) * 180 / pi % 360.0;
      final intensity = lum.intensityCdPhi(gamma, phi) * mf;
      final aProj = areaLum * cos(gamma * pi / 180);
      if (aProj <= _eps || intensity <= 0) continue;
      final luminance = intensity / aProj;
      final omega = aProj / (d * d);
      final sigma = acos((forward / d).clamp(-1.0, 1.0)) * 180 / pi;
      final tau = atan2(lateral.abs(), dz) * 180 / pi;
      final pIndex = _guthPositionIndex(sigma, tau);
      total += luminance * luminance * omega / (pIndex * pIndex);
      contributing++;
    }
    final ugr = total > 0 ? 8.0 * log(0.25 / lb * total) / ln10 : 0.0;
    ugrMax = max(ugrMax, ugr);
    observerResults.add({
      "x_m": ox,
      "y_m": oy,
      "view_deg": viewDeg,
      "ugr": ugr,
      "sum_term": total,
      "contributing_luminaires": contributing,
    });
    steps.add(
        "Observer ${oi + 1} at (${_g(ox)}, ${_g(oy)}) looking ${_g(viewDeg)} deg: $contributing luminaire(s) in field; sum L^2*omega/p^2 = ${total.toStringAsFixed(1)}; UGR = 8*log10(0.25/${lb.toStringAsFixed(2)} * ${total.toStringAsFixed(1)}) = ${ugr.toStringAsFixed(2)}.");
  }

  final warnings = <String>[];
  var ok = true;
  if (limit != null) {
    if (ugrMax > limit + _eps) {
      ok = false;
      warnings.add("warn_ugr_exceeded");
    } else {
      steps.add(
          "Limit check: UGRmax ${ugrMax.toStringAsFixed(2)} <= ${_g(limit)} ✓");
    }
  } else {
    warnings.add("warn_ugr_no_limit");
  }
  warnings.add("warn_ugr_guidance");
  if (lum.photometry == null) warnings.add("warn_ugr_typical");

  return CalcResult(
    calculator: "lighting_ugr",
    inputs: {
      "Room": "$lengthM x $widthM m",
      "Ceiling": "$ceilingM m",
      "Workplane": "$workplaneM m",
      "Luminaire": "${lum.nameEn} (${lum.lumens.toStringAsFixed(0)} lm, ${lum.watts.toStringAsFixed(0)} W)",
      "Layout": "${pos.length} luminaires",
      "Eye height": "$observerEyeHeightM m",
      if (spaceType != null) "Space type": spaceType,
      if (limit != null) "UGR limit": _g(limit),
      "MF": "$mf",
      "Reflectances": reflLabel,
    },
    values: {
      "ugr_max": ugrMax,
      if (limit != null) "ugr_limit": limit,
      "background_luminance_cd_m2": lb,
      "e_avg_lux": eAvg,
      "uf_photometric": ufInfo.uf,
      "observer_count": observerResults.length.toDouble(),
      "n_luminaires": pos.length.toDouble(),
      "luminous_area_m2": areaLum,
    },
    steps: steps,
    assumptions: const [
      "CIE 117 tabular UGR: sources in the forward field only; luminaire luminance from I(gamma, phi) over the projected luminous area A*cos(gamma).",
      "Position index from the CIE 117 Guth formula p(sigma, tau); background luminance from the room flux balance Lb = rho_avg*Eavg/pi.",
      "Maintenance factor applied to luminaire luminance; luminaires ceiling-mounted, observer eye at the stated height looking horizontally.",
      "UGR is assessed at the listed observer positions/directions only — check all occupied positions in detailed design.",
    ],
    warningKeys: warnings,
    references: const [
      "CIE 117 discomfort glare (UGR tabular method)",
      "EN 12464-1 UGR limits per task/area — verify current edition",
    ],
    clauseRefs: clauseRefsFor("lighting_ugr"),
    ok: ok,
    details: {"observers": observerResults},
  );
}

// ---------------------------------------------------------------------------
// Daylight + LENI (BRE / EN 15193 simplified)
// ---------------------------------------------------------------------------

double _leniFd(double dfAvgPct) {
  const bins = <(double, double)>[
    (1.0, 1.0),
    (2.0, 0.9),
    (3.0, 0.8),
    (5.0, 0.7),
  ];
  for (final (bound, factor) in bins) {
    if (dfAvgPct < bound) return factor;
  }
  return 0.6;
}

CalcResult calculateDaylight({
  required double lengthM,
  required double widthM,
  required double ceilingM,
  required double windowAreaM2,
  String windowWall = "length",
  double windowHeightM = 1.5,
  double glazingTransmittance = 0.7,
  double visibleSkyAngleDeg = 65,
  double maintenanceFactor = 0.9,
  String reflectanceSet = "70/50/20",
  double obstructionReflectance = 0.2,
  double targetDfPct = 2.0,
  double? installedPowerW,
  double annualHours = 2500,
  double occupancyFactor = 0.9,
}) {
  final length = _positive("length_m", lengthM);
  final width = _positive("width_m", widthM);
  final height = _positive("ceiling_height_m", ceilingM);
  final aw = _positive("window_area_m2", windowAreaM2);
  final wall = windowWall.trim().toLowerCase();
  if (wall != "length" && wall != "width") {
    throw const CalcValidationException(
        "window_wall", "err_choice", "must be 'length' or 'width'");
  }
  final winH = _positive("window_height_m", windowHeightM);
  final transmittance = _range(
      "glazing_transmittance", glazingTransmittance, 0, 1,
      minInclusive: false);
  final theta = _range("visible_sky_angle_deg", visibleSkyAngleDeg, 0, 90,
      minInclusive: false);
  final mf = _range("maintenance_factor", maintenanceFactor, 0, 1,
      minInclusive: false);
  final rhoObs = _range("obstruction_reflectance", obstructionReflectance, 0, 1);
  final targetDf = _positive("target_df_pct", targetDfPct);
  final hours = _positive("annual_hours", annualHours);
  final occ = _range("occupancy_factor", occupancyFactor, 0, 1,
      minInclusive: false);
  final (rc, rw, rf, reflLabel) =
      parseReflectances(reflectanceSet, null, null, null);

  final aFloor = length * width;
  final aWalls = 2.0 * (length + width) * height;
  final aTotal = 2.0 * aFloor + aWalls;
  final rhoAvg = (rc * aFloor + rw * aWalls + rf * aFloor) / aTotal;

  final dfAvg =
      transmittance * aw * theta * mf / (aTotal * (1.0 - rhoAvg * rhoAvg));
  final phiIn = transmittance * aw * mf * 0.5 * (theta / 90.0);
  final sc0 = phiIn * 0.45 / aFloor * 100.0;
  final erc0 = theta > 0
      ? phiIn * ((90.0 - theta) / theta) * rhoObs * 0.45 / aFloor * 100.0
      : 0.0;
  final irc0 =
      rhoAvg < 1.0 ? phiIn * rhoAvg / ((1.0 - rhoAvg) * aTotal) * 100.0 : 0.0;
  final compTotal = sc0 + erc0 + irc0;
  final compScale = compTotal > 0 ? dfAvg / compTotal : 0.0;
  final sc = sc0 * compScale;
  final erc = erc0 * compScale;
  final irc = irc0 * compScale;

  final depth = wall == "length" ? width : length;
  final depthRatio = depth / winH;
  final uniformityEst = depthRatio <= 2.5 ? 0.4 : 0.2;
  final dfMinEst = dfAvg * uniformityEst;

  final warnings = <String>[];
  final ok = dfAvg + _eps >= targetDf;
  final steps = <String>[
    "Room ${_g(length)} x ${_g(width)} x ${_g(height)} m: A_floor = ${_g(aFloor)} m2, A_total = ${aTotal.toStringAsFixed(1)} m2, rho_avg = ${rhoAvg.toStringAsFixed(3)} ($reflLabel).",
    "BRE average daylight factor: DF = T*Aw*theta*M/(A*(1-rho^2)) = ${_g(transmittance)}*${_g(aw)}*${_g(theta)}*${_g(mf)}/(${aTotal.toStringAsFixed(1)}*(1-${rhoAvg.toStringAsFixed(3)}^2)) = ${dfAvg.toStringAsFixed(2)} %.",
    "Components: sky ${sc.toStringAsFixed(2)} %, externally reflected ${erc.toStringAsFixed(2)} %, internally reflected ${irc.toStringAsFixed(2)} %.",
    "Depth from window wall ${_g(depth)} m = ${depthRatio.toStringAsFixed(2)} x window height; estimated DFmin/DFavg ~ ${_g(uniformityEst)} -> DFmin ~ ${dfMinEst.toStringAsFixed(2)} %.",
  ];
  if (!ok) warnings.add("warn_df_below_target");
  if (depthRatio > 2.5) warnings.add("warn_daylight_depth");

  final fD = _leniFd(dfAvg);
  double? leni;
  double? annualKwh;
  if (installedPowerW != null) {
    final power = _positive("installed_power_w", installedPowerW);
    annualKwh = power * hours * fD * occ / 1000.0;
    leni = annualKwh / aFloor;
    steps.add(
        "LENI (EN 15193 simplified): F_D = ${_g(fD)} (DF ${dfAvg.toStringAsFixed(2)}%), F_O = ${_g(occ)}; energy = ${_g(power)} W x ${_g(hours)} h x ${_g(fD)} x ${_g(occ)} = ${annualKwh.toStringAsFixed(0)} kWh/yr -> LENI = ${leni.toStringAsFixed(2)} kWh/m2/yr.");
  } else {
    warnings.add("warn_leni_no_power");
  }
  warnings.add("warn_daylight_estimate");

  return CalcResult(
    calculator: "lighting_daylight",
    inputs: {
      "Room": "$lengthM x $widthM m",
      "Ceiling": "$ceilingM m",
      "Window area": "$windowAreaM2 m2",
      "Window wall": wall,
      "Window height": "$windowHeightM m",
      "Glazing T": "$glazingTransmittance",
      "Sky angle": "$visibleSkyAngleDeg deg",
      "MF": "$mf",
      "Reflectances": reflLabel,
      "DF target": "$targetDfPct %",
      if (installedPowerW != null) "Installed power": "$installedPowerW W",
    },
    values: {
      "df_avg_pct": dfAvg,
      "df_sky_pct": sc,
      "df_external_pct": erc,
      "df_internal_pct": irc,
      "df_min_est_pct": dfMinEst,
      "uniformity_est": uniformityEst,
      "depth_ratio": depthRatio,
      "rho_avg": rhoAvg,
      "area_total_m2": aTotal,
      "area_floor_m2": aFloor,
      "daylight_factor_fd": fD,
      if (leni != null) "leni_kwh_m2_yr": leni,
      if (annualKwh != null) "annual_kwh": annualKwh,
    },
    steps: steps,
    assumptions: const [
      "BRE/Lynes average daylight factor for a side-lit room under a uniform sky; theta is the visible-sky angle from the window centre.",
      "Component split by flux fractions (vertical-window factor 0.5, 45% of direct entering flux to the workplane, obstruction reflectance externally, rho/(1-rho) flux balance internally), scaled to the BRE/Lynes DF total.",
      "DFmin estimated from the depth/window-height ratio (0.4 up to 2.5, else 0.2) — guidance only.",
      "LENI: EN 15193 simplified with DF-binned daylight dependency F_D and a single occupancy factor; parasitic/standby energy excluded.",
    ],
    warningKeys: warnings,
    references: const [
      "BRE daylight factor method (Lynes average DF formula)",
      "EN 15193 energy performance of lighting (LENI) — simplified factors",
      "EN 17037 daylight in buildings — verify criteria for the task",
    ],
    clauseRefs: clauseRefsFor("lighting_daylight"),
    ok: ok,
  );
}

// ---------------------------------------------------------------------------
// Isolux contours + wall illuminance
// ---------------------------------------------------------------------------

/// Marching-squares isolux segments per level (plan metres).
/// Ambiguous saddle cells use the centre-average decider — identical
/// case table to the Python engine.
List<({double level, List<(double, double, double, double)> segments})>
    isoluxSegments(
  List<List<double>> grid,
  List<double> xs,
  List<double> ys,
  List<double> levels,
) {
  final out = <({double level, List<(double, double, double, double)> segments})>[];
  final ny = grid.length;
  final nx = ny > 0 ? grid[0].length : 0;
  for (final level in levels) {
    final segments = <(double, double, double, double)>[];
    for (var j = 0; j < ny - 1; j++) {
      for (var i = 0; i < nx - 1; i++) {
        final v00 = grid[j][i];
        final v10 = grid[j][i + 1];
        final v01 = grid[j + 1][i];
        final v11 = grid[j + 1][i + 1];
        final caseIndex = (v00 >= level ? 1 : 0) |
            (v10 >= level ? 2 : 0) |
            (v11 >= level ? 4 : 0) |
            (v01 >= level ? 8 : 0);
        if (caseIndex == 0 || caseIndex == 15) continue;
        final x0 = xs[i], x1 = xs[i + 1];
        final y0 = ys[j], y1 = ys[j + 1];
        double interp(double va, double vb) =>
            (vb - va).abs() < _eps ? 0.5 : (level - va) / (vb - va);
        final bottom = (x0 + (x1 - x0) * interp(v00, v10), y0);
        final right = (x1, y0 + (y1 - y0) * interp(v10, v11));
        final top = (x0 + (x1 - x0) * interp(v01, v11), y1);
        final left = (x0, y0 + (y1 - y0) * interp(v00, v01));
        final table =
            <int, List<((double, double), (double, double))>>{
          1: [(left, bottom)],
          2: [(bottom, right)],
          3: [(left, right)],
          4: [(right, top)],
          6: [(bottom, top)],
          7: [(left, top)],
          8: [(top, left)],
          9: [(bottom, top)],
          11: [(right, top)],
          12: [(left, right)],
          13: [(bottom, right)],
          14: [(left, bottom)],
        };
        final List<((double, double), (double, double))> pairs;
        if (caseIndex == 5) {
          final centre = (v00 + v10 + v01 + v11) / 4.0;
          pairs = centre >= level
              ? [(left, top), (bottom, right)]
              : [(left, bottom), (right, top)];
        } else if (caseIndex == 10) {
          final centre = (v00 + v10 + v01 + v11) / 4.0;
          pairs = centre >= level
              ? [(left, bottom), (right, top)]
              : [(left, top), (bottom, right)];
        } else {
          pairs = table[caseIndex]!;
        }
        for (final ((ax, ay), (bx, by)) in pairs) {
          segments.add((ax, ay, bx, by));
        }
      }
    }
    out.add((level: level, segments: segments));
  }
  return out;
}

CalcResult calculateIsolux({
  required List<List<double>> gridLux,
  required List<double> gridXM,
  required List<double> gridYM,
  List<double>? levels,
}) {
  if (gridLux.isEmpty || gridLux.first.isEmpty) {
    throw const CalcValidationException(
        "grid_lux", "err_required", "must be a non-empty 2D grid");
  }
  final grid = [
    for (final row in gridLux)
      [for (final v in row) _nonNegative("grid_lux", v)]
  ];
  if (gridXM.length != grid[0].length || gridYM.length != grid.length) {
    throw const CalcValidationException(
        "grid_x_m", "err_range", "grid axes must match grid_lux dimensions");
  }
  var eMin = double.infinity;
  var eMax = double.negativeInfinity;
  for (final row in grid) {
    for (final v in row) {
      eMin = min(eMin, v);
      eMax = max(eMax, v);
    }
  }
  final levelValues = levels ??
      [
        for (var k = 1; k <= 4; k++)
          ((eMin + (eMax - eMin) * k / 5.0) * 10).round() / 10
      ];
  for (final v in levelValues) {
    _positive("levels", v);
  }
  final contours = isoluxSegments(grid, gridXM, gridYM, levelValues);
  final totalSegments =
      contours.fold(0, (a, c) => a + c.segments.length);
  return CalcResult(
    calculator: "lighting_isolux",
    inputs: {
      "Grid": "${gridXM.length}x${gridYM.length}",
      "Levels": levelValues.map(_g).join(", "),
    },
    values: {
      "total_segments": totalSegments.toDouble(),
      "e_min_lux": eMin,
      "e_max_lux": eMax,
    },
    steps: [
      "Marching-squares isolux contours at ${levelValues.length} level(s) over a ${gridXM.length}x${gridYM.length} grid (${eMin.toStringAsFixed(1)}-${eMax.toStringAsFixed(1)} lx): $totalSegments segment(s).",
    ],
    assumptions: const [
      "Linear interpolation along cell edges; saddle cells resolved by centre average.",
    ],
    warningKeys: const [],
    references: const [
      "Marching squares contouring on the point-by-point lux grid"
    ],
    clauseRefs: clauseRefsFor("lighting_isolux"),
    ok: true,
    details: {
      "contours": [
        for (final c in contours)
          {
            "level": c.level,
            "segments": [
              for (final s in c.segments) [s.$1, s.$2, s.$3, s.$4]
            ],
            "segment_count": c.segments.length,
          }
      ],
    },
  );
}

/// Direct vertical illuminance (lux) at a wall point.
/// E_v = sum I(gamma, phi)*cos(incidence)/d^2.
double wallIlluminanceDirect(
  Luminaire lum,
  List<(double, double)> positions, {
  required String wall,
  required double alongM,
  required double heightM,
  required double roomLengthM,
  required double roomWidthM,
  required double ceilingM,
  double maintenanceFactor = 1.0,
}) {
  final (double px, double py, double nx, double ny) = switch (wall) {
    "south" => (alongM, 0.0, 0.0, 1.0),
    "north" => (alongM, roomWidthM, 0.0, -1.0),
    "west" => (0.0, alongM, 1.0, 0.0),
    "east" => (roomLengthM, alongM, -1.0, 0.0),
    _ => throw const CalcValidationException(
        "wall", "err_choice", "must be north/south/east/west"),
  };
  var total = 0.0;
  for (final (lx, ly) in positions) {
    final dx = px - lx;
    final dy = py - ly;
    final dz = ceilingM - heightM;
    final d = sqrt(dx * dx + dy * dy + dz * dz);
    if (d <= _eps) continue;
    final gamma = atan2(sqrt(dx * dx + dy * dy), dz) * 180 / pi;
    final phi = atan2(dy, dx) * 180 / pi % 360.0;
    final cosInc = -(dx * nx + dy * ny) / d;
    if (cosInc <= 0) continue;
    total += lum.intensityCdPhi(gamma, phi) * cosInc / (d * d);
  }
  return total * maintenanceFactor;
}

// ---------------------------------------------------------------------------
// Synthetic sample files (byte-identical to Python SAMPLE_IES/SAMPLE_LDT)
// ---------------------------------------------------------------------------

const String sampleIes = "IESNA:LM-63-2002\n"
    "[TEST] SYNTHETIC sample generated by Electro Engineer tests - not manufacturer data\n"
    "[MANUFAC] Electro Engineer (synthetic)\n"
    "[LUMINAIRE] Synthetic panel 600x600\n"
    "[LAMP] LED module\n"
    "TILT=NONE\n"
    "1 3600 1.0 5 1 1 2 0.595 0.595 0.01\n"
    "1.0 1.0 36\n"
    "0 30 45 60 90\n"
    "0\n"
    "318.3 275.6 225.1 159.2 0.0\n";

const String sampleLdt = "Electro Engineer (synthetic)\n"
    "1\n"
    "1\n"
    "1\n"
    "15\n"
    "5\n"
    "15\n"
    "SYNTHETIC-001\n"
    "Synthetic downlight\n"
    "1\n"
    "synthetic_downlight.ldt\n"
    "2026-12-04 Electro Engineer tests\n"
    "170\n"
    "170\n"
    "90\n"
    "150\n"
    "150\n"
    "0\n"
    "0\n"
    "0\n"
    "0\n"
    "100\n"
    "98\n"
    "1.0\n"
    "0\n"
    "1\n"
    "1\n"
    "LED module\n"
    "1800\n"
    "4000\n"
    "80\n"
    "18\n"
    "0\n"
    "0\n"
    "0\n"
    "0\n"
    "0\n"
    "0\n"
    "0\n"
    "0\n"
    "0\n"
    "0\n"
    "0\n"
    "0\n"
    "15\n"
    "30\n"
    "45\n"
    "60\n"
    "500.0\n"
    "450.0\n"
    "375.0\n"
    "270.0\n"
    "85.0\n";
