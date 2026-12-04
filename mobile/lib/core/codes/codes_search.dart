/// AR/EN keyword search over the Codes Library (Phase 2).
///
/// Exact mirror of knowledge_core/search.py + textnorm.py: same Arabic
/// normalisation, same scoring, same deterministic ordering, so the app
/// and the backend rank results identically.
library;

import "standard_models.dart";

final RegExp _diacritics = RegExp(r"[ً-ٰٟـ]");
final RegExp _tokenSplit = RegExp(r"[^\w؀-ۿ]+", unicode: true);

const Map<String, String> _fold = {
  "آ": "ا",
  "أ": "ا",
  "إ": "ا",
  "ى": "ي",
  "ة": "ه",
  "ؤ": "و",
  "ئ": "ي",
};

String normalizeText(String text) {
  var cleaned = text.replaceAll(_diacritics, "");
  _fold.forEach((source, target) {
    cleaned = cleaned.replaceAll(source, target);
  });
  return cleaned.toLowerCase();
}

List<String> tokenize(String text) =>
    normalizeText(text).split(_tokenSplit).where((t) => t.isNotEmpty).toList();

class SearchFilters {
  final String? country;
  final String? topic;
  final String? status;
  final String? verificationStatus;
  final String? standardId;
  final String? calculatorId;

  const SearchFilters({
    this.country,
    this.topic,
    this.status,
    this.verificationStatus,
    this.standardId,
    this.calculatorId,
  });
}

class SearchHit {
  final String kind; // clause | standard
  final int score;
  final Clause? clause;
  final Standard? standard;

  const SearchHit({
    required this.kind,
    required this.score,
    this.clause,
    this.standard,
  });

  String get id => clause?.id ?? standard!.id;
}

int _score(String queryNorm, List<String> tokens, String title,
    String keywords, String body) {
  final titleN = normalizeText(title);
  final keywordsN = normalizeText(keywords);
  final bodyN = normalizeText(body);
  var score = 0;
  if (queryNorm.isNotEmpty && titleN.contains(queryNorm)) score += 100;
  for (final token in tokens) {
    if (titleN.contains(token)) score += 10;
    if (keywordsN.contains(token)) score += 6;
    if (bodyN.contains(token)) score += 2;
  }
  return score;
}

List<SearchHit> searchCodes(
  CodesDataset dataset,
  String query, {
  SearchFilters filters = const SearchFilters(),
  int limit = 50,
}) {
  final queryNorm = normalizeText(query).trim();
  final tokens = tokenize(query);
  final hits = <SearchHit>[];

  for (final clause in dataset.clauses) {
    final standard = dataset.standardById(clause.standardId);
    if (filters.standardId != null && clause.standardId != filters.standardId) {
      continue;
    }
    if (filters.topic != null && clause.topic != filters.topic) continue;
    if (filters.calculatorId != null &&
        !clause.calculatorIds.contains(filters.calculatorId)) {
      continue;
    }
    if (filters.verificationStatus != null &&
        clause.verificationStatus != filters.verificationStatus) {
      continue;
    }
    if (standard != null) {
      if (filters.country != null && standard.country != filters.country) {
        continue;
      }
      if (filters.status != null && standard.status != filters.status) {
        continue;
      }
    }
    if (tokens.isEmpty) {
      hits.add(SearchHit(kind: "clause", score: 1, clause: clause, standard: standard));
      continue;
    }
    final title =
        "${clause.refLabel} ${clause.titleEn} ${clause.titleAr} ${clause.section}";
    final keywords =
        "${clause.keywordsEn.join(' ')} ${clause.keywordsAr.join(' ')} ${clause.topic}";
    final body =
        "${clause.summaryEn} ${clause.summaryAr} ${clause.applicabilityEn} ${clause.applicabilityAr}";
    final score = _score(queryNorm, tokens, title, keywords, body);
    if (score > 0) {
      hits.add(SearchHit(kind: "clause", score: score, clause: clause, standard: standard));
    }
  }

  for (final standard in dataset.standards) {
    if (filters.standardId != null && standard.id != filters.standardId) {
      continue;
    }
    if (filters.country != null && standard.country != filters.country) {
      continue;
    }
    if (filters.status != null && standard.status != filters.status) continue;
    if (filters.topic != null && !standard.topics.contains(filters.topic)) {
      continue;
    }
    if (filters.calculatorId != null) continue;
    if (filters.verificationStatus != null &&
        standard.verificationStatus != filters.verificationStatus) {
      continue;
    }
    if (tokens.isEmpty) {
      hits.add(SearchHit(kind: "standard", score: 1, standard: standard));
      continue;
    }
    final title = "${standard.code} ${standard.nameEn} ${standard.nameAr}";
    final keywords =
        "${standard.keywordsEn.join(' ')} ${standard.keywordsAr.join(' ')} ${standard.topics.join(' ')}";
    final body = "${standard.noteEn} ${standard.noteAr}";
    final score = _score(queryNorm, tokens, title, keywords, body);
    if (score > 0) {
      hits.add(SearchHit(kind: "standard", score: score, standard: standard));
    }
  }

  hits.sort((a, b) {
    final byScore = b.score.compareTo(a.score);
    if (byScore != 0) return byScore;
    final byCode =
        (a.standard?.code ?? "").compareTo(b.standard?.code ?? "");
    if (byCode != 0) return byCode;
    return (a.clause?.section ?? "").compareTo(b.clause?.section ?? "");
  });
  return hits.take(limit).toList();
}
