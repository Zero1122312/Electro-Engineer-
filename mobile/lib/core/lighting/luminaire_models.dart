/// Luminaire photometry models (Phase 3 — Lighting depth).
///
/// Mirrors calculation_engine/luminaires.py: intensity tables are in
/// cd/1000 lm against the angle from the downward vertical; absolute
/// intensity I = I_table * lumens / 1000. Seed photometry is typical
/// (analytic distributions) — manufacturer IES/LDT data is required for
/// detailed design.
library;

import "dart:math";

import "../calc/photometry.dart";

/// Analytic distributions available for custom luminaires (mirrors the
/// Python DISTRIBUTION_SHAPES; tables generated with the same
/// normalisation so Python/Dart parity holds).
const List<String> distributionIds = [
  "cosine",
  "wide",
  "medium",
  "narrow",
  "spot",
  "batwing",
  "highbay",
  "custom_table",
];

/// Distribution display labels (EN, AR) — mirrors Python
/// DISTRIBUTION_LABELS, including manufacturer photometry files.
const Map<String, (String, String)> distributionLabels = {
  "cosine": ("Cosine (Lambertian)", "جيب تمام (لامبرتي)"),
  "wide": ("Wide", "واسع"),
  "medium": ("Medium", "متوسط"),
  "narrow": ("Narrow", "ضيق"),
  "spot": ("Spot", "مركّز"),
  "batwing": ("Batwing (wide)", "جناحي واسع"),
  "highbay": ("Highbay", "أسقف عالية"),
  "custom_table": ("Custom table", "جدول مخصص"),
  "manufacturer_file": ("Manufacturer photometry file", "ملف قياس ضوئي من المصنع"),
};

double _shapeValue(String distribution, double thetaRad) {
  final c = cos(thetaRad);
  switch (distribution) {
    case "cosine":
      return c;
    case "wide":
      return pow(c, 0.6).toDouble();
    case "medium":
      return pow(c, 1.6).toDouble();
    case "narrow":
      return pow(c, 3.0).toDouble();
    case "spot":
      return pow(c, 4.5).toDouble();
    case "highbay":
      return pow(c, 1.4).toDouble();
    case "batwing":
      return pow(c, 0.8).toDouble() * (1 + 0.55 * pow(sin(thetaRad), 2));
    default:
      return c;
  }
}

/// Normalised cd/klm table (0..90 deg, 5 deg steps) for a named shape.
/// Same Simpson-rule normalisation as the Python engine.
List<(double, double)> tableForDistribution(String distribution) {
  const stepDeg = 0.25;
  var n = (90.0 / stepDeg).round();
  if (n.isOdd) n += 1;
  final h = (pi / 2) / n;
  var total = 0.0;
  for (var i = 0; i <= n; i++) {
    final theta = i * h;
    final coeff = (i == 0 || i == n) ? 1.0 : (i.isOdd ? 4.0 : 2.0);
    total += coeff * _shapeValue(distribution, theta) * sin(theta);
  }
  final integral = 2 * pi * total * h / 3;
  final scale = 1000.0 / integral;
  return [
    for (var a = 0; a <= 90; a += 5)
      (
        a.toDouble(),
        (_shapeValue(distribution, a * pi / 180) * scale * 100).round() / 100
      )
  ];
}

class Luminaire {
  final String id;
  final String nameEn;
  final String nameAr;
  final String luminaireType;
  final double lumens;
  final double watts;
  final double cctK;
  final double cri;
  final String distribution;

  /// (angleDeg, cdPerKlm) points, strictly increasing angles.
  final List<(double, double)> intensityTable;
  final double lengthMm;
  final double widthMm;
  final double heightMm;
  final String mounting;
  final double shrMax;
  final String verificationStatus;
  final bool custom;
  final String noteEn;
  final String noteAr;

  /// Manufacturer IES/LDT photometry (Phase 13); null for seed/custom
  /// analytic photometry.
  final PhotometryData? photometry;

  /// Catalog brand id (Phase 16: "generic", "philips", ...).
  final String brand;

  /// Published datasheet/product source for the specs ("" unknown).
  final String sourceUrl;

  /// Published beam angle in degrees (0 = not published).
  final double beamAngleDeg;

  /// Published ingress-protection rating ("" unknown).
  final String ipRating;

  /// Published CCT options in K (empty = single [cctK]).
  final List<double> cctOptionsK;

  /// Manufacturer UGR rating/limit (0 = not rated).
  final double ugrRating;

  const Luminaire({
    required this.id,
    required this.nameEn,
    required this.nameAr,
    required this.luminaireType,
    required this.lumens,
    required this.watts,
    required this.cctK,
    required this.cri,
    required this.distribution,
    required this.intensityTable,
    this.lengthMm = 0,
    this.widthMm = 0,
    this.heightMm = 0,
    this.mounting = "surface",
    this.shrMax = 1.5,
    this.verificationStatus = "typical_photometry",
    this.custom = false,
    this.noteEn = "",
    this.noteAr = "",
    this.photometry,
    this.brand = "generic",
    this.sourceUrl = "",
    this.beamAngleDeg = 0,
    this.ipRating = "",
    this.cctOptionsK = const [],
    this.ugrRating = 0,
  });

  double get efficacyLmPerW => lumens / watts;

  /// Interpolated table intensity (cd/klm); beyond the last angle -> 0.
  double intensityCdPerKlm(double thetaDeg) {
    final table = intensityTable;
    if (thetaDeg <= table.first.$1) return table.first.$2;
    if (thetaDeg >= table.last.$1) {
      return thetaDeg == table.last.$1 ? table.last.$2 : 0.0;
    }
    for (var i = 0; i < table.length - 1; i++) {
      final (a0, i0) = table[i];
      final (a1, i1) = table[i + 1];
      if (thetaDeg >= a0 && thetaDeg <= a1) {
        if (a1 == a0) return i0;
        return i0 + (i1 - i0) * (thetaDeg - a0) / (a1 - a0);
      }
    }
    return 0.0;
  }

  double intensityCd(double thetaDeg) =>
      intensityCdPerKlm(thetaDeg) * lumens / 1000.0;

  /// Absolute intensity (cd) towards (theta, phi): manufacturer
  /// I(theta, phi) file data when attached, else the symmetric table.
  double intensityCdPhi(double thetaDeg, [double phiDeg = 0]) {
    final p = photometry;
    if (p != null) return photometryIntensityCd(p, thetaDeg, phiDeg);
    return intensityCd(thetaDeg);
  }

  /// Luminous aperture area (m2) for luminance/UGR work: photometry
  /// luminous dimensions first, then overall dimensions, else 0.
  double get luminousAreaM2 {
    final p = photometry;
    if (p != null && p.luminousLengthM > 0 && p.luminousWidthM > 0) {
      return p.luminousLengthM * p.luminousWidthM;
    }
    if (lengthMm > 0 && widthMm > 0) return lengthMm * widthMm / 1e6;
    return 0.0;
  }

  /// (downward, upward, totalFluxPerKlm) via trapezoidal integration —
  /// identical rule to the Python engine.
  (double, double, double) fluxFractions() {
    final p = photometry;
    if (p != null) {
      final (downLm, upLm, totalLm) = photometryFlux(p);
      if (totalLm <= 0) return (0.0, 0.0, 0.0);
      return (downLm / totalLm, upLm / totalLm, totalLm);
    }
    var down = 0.0;
    var up = 0.0;
    final table = intensityTable;
    for (var i = 0; i < table.length - 1; i++) {
      final (a0, i0) = table[i];
      final (a1, i1) = table[i + 1];
      final points = <(double, double)>[(a0, i0)];
      if (a0 < 90.0 && a1 > 90.0) {
        points.add((90.0, i0 + (i1 - i0) * (90.0 - a0) / (a1 - a0)));
      }
      points.add((a1, i1));
      for (var j = 0; j < points.length - 1; j++) {
        final (p0, v0) = points[j];
        final (p1, v1) = points[j + 1];
        final seg = 2 *
            pi *
            0.5 *
            (v0 * sin(p0 * pi / 180) + v1 * sin(p1 * pi / 180)) *
            (p1 - p0) *
            pi /
            180;
        if (p1 <= 90.0) {
          down += seg;
        } else {
          up += seg;
        }
      }
    }
    final total = down + up;
    if (total <= 0) return (0.0, 0.0, 0.0);
    return (down / total, up / total, total);
  }

  Luminaire copyWith({
    String? id,
    String? nameEn,
    String? nameAr,
    String? luminaireType,
    double? lumens,
    double? watts,
    double? cctK,
    double? cri,
    String? distribution,
    List<(double, double)>? intensityTable,
    double? lengthMm,
    double? widthMm,
    double? heightMm,
    String? mounting,
    double? shrMax,
    String? verificationStatus,
    bool? custom,
    String? noteEn,
    String? noteAr,
    Object? photometry = _unset,
    String? brand,
    String? sourceUrl,
    double? beamAngleDeg,
    String? ipRating,
    List<double>? cctOptionsK,
    double? ugrRating,
  }) =>
      Luminaire(
        id: id ?? this.id,
        nameEn: nameEn ?? this.nameEn,
        nameAr: nameAr ?? this.nameAr,
        luminaireType: luminaireType ?? this.luminaireType,
        lumens: lumens ?? this.lumens,
        watts: watts ?? this.watts,
        cctK: cctK ?? this.cctK,
        cri: cri ?? this.cri,
        distribution: distribution ?? this.distribution,
        intensityTable: intensityTable ?? this.intensityTable,
        lengthMm: lengthMm ?? this.lengthMm,
        widthMm: widthMm ?? this.widthMm,
        heightMm: heightMm ?? this.heightMm,
        mounting: mounting ?? this.mounting,
        shrMax: shrMax ?? this.shrMax,
        verificationStatus: verificationStatus ?? this.verificationStatus,
        custom: custom ?? this.custom,
        noteEn: noteEn ?? this.noteEn,
        noteAr: noteAr ?? this.noteAr,
        photometry: identical(photometry, _unset)
            ? this.photometry
            : photometry as PhotometryData?,
        brand: brand ?? this.brand,
        sourceUrl: sourceUrl ?? this.sourceUrl,
        beamAngleDeg: beamAngleDeg ?? this.beamAngleDeg,
        ipRating: ipRating ?? this.ipRating,
        cctOptionsK: cctOptionsK ?? this.cctOptionsK,
        ugrRating: ugrRating ?? this.ugrRating,
      );

  static const Object _unset = Object();

  Map<String, dynamic> toJson() => {
        "id": id,
        "name_en": nameEn,
        "name_ar": nameAr,
        "luminaire_type": luminaireType,
        "lumens": lumens,
        "watts": watts,
        "efficacy_lm_per_w": (efficacyLmPerW * 100).round() / 100,
        "cct_k": cctK,
        "cri": cri,
        "distribution": distribution,
        "intensity_table": [
          for (final (a, i) in intensityTable)
            {"angle_deg": a, "cd_per_klm": i}
        ],
        "length_mm": lengthMm,
        "width_mm": widthMm,
        "height_mm": heightMm,
        "mounting": mounting,
        "shr_max": shrMax,
        "verification_status": verificationStatus,
        "custom": custom,
        "note_en": noteEn,
        "note_ar": noteAr,
        "photometry": photometry?.toJson(),
        "brand": brand,
        "source_url": sourceUrl,
        "beam_angle_deg": beamAngleDeg,
        "ip_rating": ipRating,
        "cct_options_k": cctOptionsK,
        "ugr_rating": ugrRating,
      };

  factory Luminaire.fromJson(Map<String, dynamic> j) {
    final rawTable = (j["intensity_table"] as List? ?? const []);
    final rawPhotometry = j["photometry"];
    final photometry = rawPhotometry is Map
        ? PhotometryData.fromJson(Map<String, dynamic>.from(rawPhotometry))
        : null;
    var distribution = j["distribution"] as String? ?? "custom_table";
    const shapeIds = {
      "cosine",
      "wide",
      "medium",
      "narrow",
      "spot",
      "batwing",
      "highbay",
    };
    final List<(double, double)> table;
    if (rawTable.isNotEmpty) {
      table = [
        for (final e in rawTable)
          (
            ((e as Map)["angle_deg"] as num).toDouble(),
            (e["cd_per_klm"] as num).toDouble(),
          )
      ];
      if (!shapeIds.contains(distribution) &&
          distribution != "manufacturer_file") {
        distribution = "custom_table";
      }
    } else if (shapeIds.contains(distribution)) {
      table = tableForDistribution(distribution);
    } else if (photometry != null) {
      // Derive the rotationally averaged table from the file data.
      table = photometryAverageTable(
          photometry, photometryFlux(photometry).$3);
      distribution = "manufacturer_file";
    } else {
      throw ArgumentError(
          "luminaire.intensity_table is required when no photometry is attached");
    }
    return Luminaire(
      id: j["id"] as String? ?? "",
      nameEn: j["name_en"] as String? ?? "",
      nameAr: j["name_ar"] as String? ?? (j["name_en"] as String? ?? ""),
      luminaireType: j["luminaire_type"] as String? ?? "custom",
      lumens: (j["lumens"] as num?)?.toDouble() ?? 0,
      watts: (j["watts"] as num?)?.toDouble() ?? 0,
      cctK: (j["cct_k"] as num?)?.toDouble() ?? 4000,
      cri: (j["cri"] as num?)?.toDouble() ?? 80,
      distribution: distribution,
      intensityTable: table,
      lengthMm: (j["length_mm"] as num?)?.toDouble() ?? 0,
      widthMm: (j["width_mm"] as num?)?.toDouble() ?? 0,
      heightMm: (j["height_mm"] as num?)?.toDouble() ?? 0,
      mounting: j["mounting"] as String? ?? "surface",
      shrMax: (j["shr_max"] as num?)?.toDouble() ?? 1.5,
      verificationStatus:
          j["verification_status"] as String? ?? "user_defined",
      custom: j["custom"] as bool? ?? true,
      noteEn: j["note_en"] as String? ?? "",
      noteAr: j["note_ar"] as String? ?? "",
      photometry: photometry,
      brand: j["brand"] as String? ?? "generic",
      sourceUrl: j["source_url"] as String? ?? "",
      beamAngleDeg: (j["beam_angle_deg"] as num?)?.toDouble() ?? 0,
      ipRating: j["ip_rating"] as String? ?? "",
      cctOptionsK: [
        for (final v in (j["cct_options_k"] as List? ?? const []))
          (v as num).toDouble()
      ],
      ugrRating: (j["ugr_rating"] as num?)?.toDouble() ?? 0,
    );
  }
}

/// EN 12464-1 UGR limits per space type (metadata level — mirrors
/// Python SPACE_TYPES ugr_limit; verify against the licensed standard).
const Map<String, double> spaceTypeUgrLimits = {
  "office": 19,
  "classroom": 19,
  "lecture_hall": 19,
  "corridor": 25,
  "stairs": 25,
  "warehouse": 25,
  "retail": 22,
  "workshop": 22,
  "parking_indoor": 25,
  "hospital_ward": 19,
  "kitchen": 22,
  "bathroom": 22,
  "living_room": 22,
  "bedroom": 22,
  "clinic_exam": 19,
};

/// EN 12464-1 minimum colour rendering index Ra per space type
/// (metadata level — mirrors Python SPACE_TYPES ra_min).
const Map<String, double> spaceTypeRaMins = {
  "office": 80,
  "classroom": 80,
  "lecture_hall": 80,
  "corridor": 40,
  "stairs": 40,
  "warehouse": 60,
  "retail": 80,
  "workshop": 60,
  "parking_indoor": 40,
  "hospital_ward": 80,
  "kitchen": 80,
  "bathroom": 80,
  "living_room": 80,
  "bedroom": 80,
  "clinic_exam": 90,
};

/// Space-type lighting guidance (EN 12464-1 metadata level).
class SpaceType {
  final String id;
  final String nameEn;
  final String nameAr;
  final double targetLux;
  final double u0Target;
  final double _ugrLimit;
  final double _raMin;

  const SpaceType({
    required this.id,
    required this.nameEn,
    required this.nameAr,
    required this.targetLux,
    required this.u0Target,
    double ugrLimit = 0,
    double raMin = 0,
  })  : _ugrLimit = ugrLimit,
        _raMin = raMin;

  /// UGR limit for the task/area; seed entries resolve via
  /// [spaceTypeUgrLimits] unless an explicit value was supplied.
  double get ugrLimit =>
      _ugrLimit > 0 ? _ugrLimit : (spaceTypeUgrLimits[id] ?? 19);

  /// Minimum colour rendering index Ra for the task/area (Phase 16);
  /// resolves via [spaceTypeRaMins] unless an explicit value was
  /// supplied, defaulting to 80 for unknown space types.
  double get raMin => _raMin > 0 ? _raMin : (spaceTypeRaMins[id] ?? 80);
}
