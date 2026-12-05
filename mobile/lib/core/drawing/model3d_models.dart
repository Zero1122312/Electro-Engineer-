/// Phase 15B parametric 3D library value types: catalog definitions
/// (generated seed in model3d_seed.dart) and placed-object plan JSON.
///
/// Placed objects persist parameter *overrides* only, so catalog
/// default improvements reach untouched objects. Unknown model ids /
/// sources (e.g. a future glTF object from a newer app) are preserved
/// verbatim in [PlacedObject.raw] so older builds never silently
/// delete objects they cannot render.
library;

/// One editable parameter of a parametric model (metres unless the
/// key says otherwise). [kind] is "float", "int" or "enum".
class ModelParamDef {
  final String key;
  final String labelAr;
  final String labelEn;
  final String kind;
  final double defaultValue;
  final double? min;
  final double? max;
  final double step;
  final List<double> choices;
  const ModelParamDef({
    required this.key,
    required this.labelAr,
    required this.labelEn,
    required this.kind,
    required this.defaultValue,
    this.min,
    this.max,
    this.step = 0.05,
    this.choices = const [],
  });
}

/// One catalog model definition (Phase 15B §3).
class Model3DDef {
  final String id;
  final String nameAr;
  final String nameEn;

  /// "furniture" (visual/layout only) or "equipment" (BOQ, 15B3).
  final String category;

  /// "floor" | "wall" | "ceiling" | "run".
  final String mount;

  /// Effective plan layer: "furniture" or "equipment".
  final String layer;
  final String? boqCode;
  final double defaultMountHeightM;
  final List<ModelParamDef> params;

  /// Material slot -> palette id.
  final Map<String, String> materials;
  const Model3DDef({
    required this.id,
    required this.nameAr,
    required this.nameEn,
    required this.category,
    required this.mount,
    required this.layer,
    required this.boqCode,
    required this.defaultMountHeightM,
    required this.params,
    required this.materials,
  });

  ModelParamDef? paramByKey(String key) {
    for (final p in params) {
      if (p.key == key) return p;
    }
    return null;
  }
}

/// One placed 3D-library object in a floor plan (Phase 15B §5.5).
///
/// [x]/[y] are the footprint centre in plan metres. [params] stores
/// overrides only. [points] is reserved for run models (cable tray,
/// 15B2); when present it replaces x/y placement.
class PlacedObject {
  final String id;
  final String modelId;

  /// "parametric" (15B) — "gltf" reserved for the future hybrid.
  final String source;
  final double x;
  final double y;
  final double rotationDeg;
  final double mountHeightM;
  final Map<String, double> params;
  final Map<String, String> materialOverrides;
  final String? label;
  final String? panelId;
  final String? circuitId;
  final List<(double, double)>? points;

  /// Verbatim JSON for objects this build cannot model (unknown
  /// model/source). When non-null, [toJson] returns it unchanged.
  final Map<String, dynamic>? raw;

  const PlacedObject({
    required this.id,
    required this.modelId,
    this.source = "parametric",
    this.x = 0,
    this.y = 0,
    this.rotationDeg = 0,
    this.mountHeightM = 0,
    this.params = const {},
    this.materialOverrides = const {},
    this.label,
    this.panelId,
    this.circuitId,
    this.points,
    this.raw,
  });

  bool get isParametric => raw == null;

  PlacedObject copyWith({
    double? x,
    double? y,
    double? rotationDeg,
    double? mountHeightM,
    Map<String, double>? params,
    Map<String, String>? materialOverrides,
    Object? label = _unset,
    Object? panelId = _unset,
    Object? circuitId = _unset,
    List<(double, double)>? points,
  }) =>
      PlacedObject(
        id: id,
        modelId: modelId,
        source: source,
        x: x ?? this.x,
        y: y ?? this.y,
        rotationDeg: rotationDeg ?? this.rotationDeg,
        mountHeightM: mountHeightM ?? this.mountHeightM,
        params: params ?? this.params,
        materialOverrides: materialOverrides ?? this.materialOverrides,
        label: identical(label, _unset) ? this.label : label as String?,
        panelId: identical(panelId, _unset) ? this.panelId : panelId as String?,
        circuitId: identical(circuitId, _unset)
            ? this.circuitId
            : circuitId as String?,
        points: points ?? this.points,
        raw: raw,
      );
  static const Object _unset = Object();

  Map<String, dynamic> toJson() {
    if (raw != null) return Map<String, dynamic>.from(raw!);
    return {
      "id": id,
      "model_id": modelId,
      "source": source,
      if (points != null)
        "points": [
          for (final p in points!) [p.$1, p.$2]
        ]
      else ...{
        "x": x,
        "y": y,
      },
      "rotation_deg": rotationDeg,
      "mount_height_m": mountHeightM,
      "params": params,
      "material_overrides": materialOverrides,
      if (label != null) "label": label,
      if (panelId != null) "panel_id": panelId,
      if (circuitId != null) "circuit_id": circuitId,
    };
  }

  factory PlacedObject.fromJson(Map<String, dynamic> j,
      {bool knownModel = true, double defaultMountHeightM = 0}) {
    final source = "${j["source"] ?? "parametric"}";
    if (!knownModel || source != "parametric") {
      return PlacedObject(
        id: "${j["id"] ?? ""}",
        modelId: "${j["model_id"] ?? ""}",
        source: source,
        raw: Map<String, dynamic>.from(j),
      );
    }
    final params = <String, double>{};
    final rawParams = j["params"];
    if (rawParams is Map) {
      for (final e in rawParams.entries) {
        final v = e.value;
        if (v is num) params["${e.key}"] = v.toDouble();
      }
    }
    final materials = <String, String>{};
    final rawMaterials = j["material_overrides"];
    if (rawMaterials is Map) {
      for (final e in rawMaterials.entries) {
        materials["${e.key}"] = "${e.value}";
      }
    }
    List<(double, double)>? points;
    final rawPoints = j["points"];
    if (rawPoints is List) {
      points = [
        for (final p in rawPoints)
          if (p is List && p.length >= 2)
            ((p[0] as num).toDouble(), (p[1] as num).toDouble())
      ];
    }
    return PlacedObject(
      id: "${j["id"] ?? ""}",
      modelId: "${j["model_id"] ?? ""}",
      source: source,
      x: (j["x"] as num?)?.toDouble() ?? 0,
      y: (j["y"] as num?)?.toDouble() ?? 0,
      rotationDeg: (j["rotation_deg"] as num?)?.toDouble() ?? 0,
      // Absent mount height falls back to the catalog default
      // (mirror of the Python plan validator).
      mountHeightM:
          (j["mount_height_m"] as num?)?.toDouble() ?? defaultMountHeightM,
      params: params,
      materialOverrides: materials,
      label: j["label"] as String?,
      panelId: j["panel_id"] as String?,
      circuitId: j["circuit_id"] as String?,
      points: points,
    );
  }
}
