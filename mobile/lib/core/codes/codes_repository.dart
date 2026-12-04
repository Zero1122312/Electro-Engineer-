/// Loads the bundled Codes Library seed asset (Phase 2).
///
/// The asset is generated from knowledge_core/seed.json by
/// `python -m knowledge_core.export_seed`; a Python test asserts the two
/// files stay byte-identical.
library;

import "dart:convert";

import "package:flutter/services.dart" show rootBundle;
import "package:flutter_riverpod/flutter_riverpod.dart";

import "standard_models.dart";

const String codesSeedAsset = "assets/data/codes_seed.json";

Future<CodesDataset> loadCodesDataset() async {
  final raw = await rootBundle.loadString(codesSeedAsset);
  return CodesDataset.fromJson(
      Map<String, dynamic>.from(jsonDecode(raw) as Map));
}

final codesDatasetProvider = FutureProvider<CodesDataset>((ref) async {
  return loadCodesDataset();
});
