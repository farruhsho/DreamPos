// Invoice line → catalog product (plan.md §4 «Matcher», plan_final G4/G10).
// Pure Dart: the application loads [CatalogEntry]s from the database.
//
// Order: barcode / SKU exact (1.0) → learned alias of this supplier (0.99)
// → equal normalized name (0.97) → fuzzy score:
//   0.55·Dice(trigrams of the phonetic skeleton) + 0.35·token overlap (size
//   tokens count twice) + 0.10·common prefix, ×0.4 on a size conflict
//   (1.5l vs 0.5l), +0.05 for a product of this supplier.
// Cyrillic and Latin spellings meet in an Uzbek-scheme transliteration.
import 'dart:math' as math;

import '../../../../core/barcode/scan_code.dart';
import 'invoice_vocab.dart';

/// What the matcher knows about a product.
class CatalogEntry {
  const CatalogEntry({
    required this.id,
    required this.name,
    this.sku,
    this.barcode,
    this.unit = 'pcs',
    this.supplierIds = const {},
  });
  final String id;
  final String name;
  final String? sku;
  final String? barcode;
  final String unit;

  /// Suppliers this product came from (receipts) or is assigned to.
  final Set<String> supplierIds;
}

/// Confidence band of a match.
enum MatchBand {
  /// ≥ 0.85: taken as is (green).
  auto,

  /// 0.60–0.85: proposed, the user confirms (amber).
  suggested,

  /// < 0.60 or nothing: the user picks (red).
  unmatched,
}

MatchBand bandOf(double score) =>
    score >= 0.85 ? MatchBand.auto : (score >= 0.60 ? MatchBand.suggested : MatchBand.unmatched);

/// How a match was found.
enum MatchKind { code, alias, name, fuzzy }

class ProductMatch {
  const ProductMatch(this.entry, this.score, this.kind);
  final CatalogEntry entry;
  final double score;
  final MatchKind kind;
  MatchBand get band => bandOf(score);

  @override
  String toString() => '${entry.name} ${score.toStringAsFixed(2)} $kind';
}

/// Matches invoice lines against a catalog snapshot. Build once per
/// invoice (the trigram index is built in the constructor).
class ProductMatcher {
  ProductMatcher(List<CatalogEntry> catalog, {Map<String, String> aliases = const {}, this.supplierId})
      : _catalog = catalog,
        _aliases = aliases {
    for (var i = 0; i < catalog.length; i++) {
      final e = catalog[i];
      final n = normalizeName(e.name);
      _norm.add(n);
      _skel.add(_skeleton(n));
      if (e.barcode != null && e.barcode!.trim().isNotEmpty) _byCode.putIfAbsent(e.barcode!.trim(), () => i);
      if (e.sku != null && e.sku!.trim().isNotEmpty) _byCode.putIfAbsent(e.sku!.trim(), () => i);
      _byNorm.putIfAbsent(n, () => i);
      for (final g in _trigrams(_skel[i])) {
        (_index[g] ??= <int>[]).add(i);
      }
    }
  }

  final List<CatalogEntry> _catalog;

  /// Learned aliases: [normalizeName] of the invoice name → product id.
  final Map<String, String> _aliases;
  final String? supplierId;
  final _norm = <String>[];
  final _skel = <String>[];
  final _byCode = <String, int>{};
  final _byNorm = <String, int>{};
  final _index = <String, List<int>>{};

  /// The best [top] candidates for one line, best first. [codes]: barcodes
  /// or SKUs printed in the line (each tried with its scan spellings).
  List<ProductMatch> match(String name, {List<String> codes = const [], int top = 3}) {
    for (final c in codes) {
      for (final v in scanCodeCandidates(c)) {
        final i = _byCode[v];
        if (i != null) return [ProductMatch(_catalog[i], 1.0, MatchKind.code)];
      }
    }
    final n = normalizeName(name);
    if (n.isEmpty) return const [];
    final aliasId = _aliases[n];
    if (aliasId != null) {
      final e = _catalog.where((e) => e.id == aliasId).firstOrNull;
      if (e != null) return [ProductMatch(e, 0.99, MatchKind.alias)];
    }
    final exact = _byNorm[n];
    if (exact != null) return [ProductMatch(_catalog[exact], 0.97, MatchKind.name)];

    final skel = _skeleton(n);
    final grams = _trigrams(skel);
    final hits = <int, int>{};
    for (final g in grams) {
      for (final i in _index[g] ?? const <int>[]) {
        hits[i] = (hits[i] ?? 0) + 1;
      }
    }
    final pre = hits.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final scored = <ProductMatch>[];
    for (final e in pre.take(60)) {
      final s = _fuzzy(n, skel, grams, e.key);
      if (s > 0.2) scored.add(ProductMatch(_catalog[e.key], s, MatchKind.fuzzy));
    }
    scored.sort((a, b) => b.score.compareTo(a.score));
    return scored.take(top).toList();
  }

  double _fuzzy(String n, String skel, Set<String> grams, int i) {
    final other = _trigrams(_skel[i]);
    final inter = grams.intersection(other).length;
    final dice = grams.isEmpty || other.isEmpty ? 0.0 : 2 * inter / (grams.length + other.length);
    final ta = _tokensOf(n), tb = _tokensOf(_norm[i]);
    double weight(String t) => _isSize(t) ? 2 : 1;
    var common = 0.0, all = 0.0;
    for (final t in {...ta, ...tb}) {
      all += weight(t);
      final inA = ta.contains(t) || ta.any((x) => _skeleton(x) == _skeleton(t));
      final inB = tb.contains(t) || tb.any((x) => _skeleton(x) == _skeleton(t));
      if (inA && inB) common += weight(t);
    }
    final overlap = all == 0 ? 0.0 : common / all;
    var prefix = 0;
    final sb = _skel[i];
    while (prefix < skel.length && prefix < sb.length && skel[prefix] == sb[prefix]) {
      prefix++;
    }
    final pre = math.min(1.0, prefix / math.max(1, math.min(6, math.min(skel.length, sb.length))));
    var s = 0.55 * dice + 0.35 * overlap + 0.10 * pre;
    if (_sizeConflict(ta, tb)) s *= 0.4;
    final sid = supplierId;
    if (sid != null && _catalog[i].supplierIds.contains(sid)) s += 0.05;
    return math.min(s, 0.96);
  }

  bool _sizeConflict(Set<String> a, Set<String> b) {
    final sa = a.where(_isSize).toList(), sb = b.where(_isSize).toList();
    for (final x in sa) {
      final ux = _sizeUnit(x);
      for (final y in sb) {
        if (_sizeUnit(y) == ux && x != y) {
          if (!sa.contains(y) && !sb.contains(x)) return true;
        }
      }
    }
    return false;
  }
}

final RegExp _size = RegExp(r'^\d+(?:\.\d+)?(?:l|kg|%|m)$');
bool _isSize(String t) => _size.hasMatch(t);
String _sizeUnit(String t) => t.replaceAll(RegExp(r'[\d.]'), '');

Set<String> _tokensOf(String n) => n.split(' ').where((t) => t.isNotEmpty).toSet();

Set<String> _trigrams(String s) {
  final t = ' ${s.replaceAll(' ', '')} ';
  if (t.length < 3) return {t};
  return {for (var i = 0; i + 3 <= t.length; i++) t.substring(i, i + 3)};
}

/// Phonetic skeleton of a normalized name: `c q → k`, `x → h`, `w → v`,
/// `y → i`, doubled letters collapsed.
String _skeleton(String n) {
  final b = StringBuffer();
  var prev = '';
  for (final ch in n.split('')) {
    var c = ch;
    switch (c) {
      case 'c' || 'q':
        c = 'k';
      case 'x':
        c = 'h';
      case 'w':
        c = 'v';
      case 'y':
        c = 'i';
    }
    if (c == prev && c != ' ' && !RegExp(r'\d').hasMatch(c)) continue;
    b.write(c);
    prev = c;
  }
  return b.toString();
}

const Map<String, String> _translit = {
  'а': 'a', 'б': 'b', 'в': 'v', 'г': 'g', 'д': 'd', 'е': 'e', 'ё': 'yo', 'ж': 'j', 'з': 'z', 'и': 'i', 'й': 'y',
  'к': 'k', 'л': 'l', 'м': 'm', 'н': 'n', 'о': 'o', 'п': 'p', 'р': 'r', 'с': 's', 'т': 't', 'у': 'u', 'ф': 'f',
  'х': 'h', 'ц': 'ts', 'ч': 'ch', 'ш': 'sh', 'щ': 'sh', 'ъ': '', 'ы': 'i', 'ь': '', 'э': 'e', 'ю': 'yu', 'я': 'ya',
  'ў': 'o', 'қ': 'q', 'ғ': 'g', 'ҳ': 'h', 'і': 'i', 'ї': 'i', 'є': 'e', 'ң': 'n', 'ө': 'o', 'ү': 'u',
};

/// Lower case, Cyrillic → Latin (Uzbek scheme), apostrophes and quotes
/// removed, sizes canonical (`1,5 л` / `1.5L` / `1500 мл` → `1.5l`,
/// `500 гр` → `0.5kg`), stopwords dropped, single spaces.
String normalizeName(String name) {
  var s = vocabLower(name);
  s = s.split('').map((c) => _translit[c] ?? c).join();
  s = s.replaceAll("'", '');
  // Sizes: number + unit word.
  s = s.replaceAllMapped(
      RegExp(r'(\d+(?:[.,]\d+)?)\s*(ml|l|lt|litr|kg|gr|g|gramm|m|%)(?![a-z])'), (m) {
    var v = double.parse(m[1]!.replaceAll(',', '.'));
    var u = m[2]!;
    switch (u) {
      case 'ml':
        v /= 1000;
        u = 'l';
      case 'lt' || 'litr':
        u = 'l';
      case 'gr' || 'g' || 'gramm':
        v /= 1000;
        u = 'kg';
    }
    return ' ${_num(v)}$u ';
  });
  s = s.replaceAll(RegExp(r'[^a-z0-9.% ]'), ' ');
  s = s.replaceAll(RegExp(r'(?<![0-9])\.|\.(?![0-9])'), ' ');
  final words = s.split(RegExp(r'\s+')).where((w) => w.isNotEmpty && !_stopwords.contains(w)).toList();
  return words.join(' ');
}

const Set<String> _companyForms = {
  'ooo', 'oao', 'zao', 'pao', 'ao', 'chp', 'ip', 'sp', 'xk', 'hk', 'mchj', 'yatt', 'iatt', 'aj', 'qk', 'kk', 'dp',
};

/// Company name for matching suppliers: [normalizeName] without legal forms
/// (`ООО "Барака Савдо"` = `Baraka Savdo MChJ`).
String normalizeCompanyName(String name) =>
    normalizeName(name).split(' ').where((w) => !_companyForms.contains(w)).join(' ');

/// Dice similarity (0..1) of the trigram sets of two normalized names.
double nameSimilarity(String a, String b) {
  final ga = _trigrams(_skeleton(a)), gb = _trigrams(_skeleton(b));
  if (ga.isEmpty || gb.isEmpty) return 0;
  return 2 * ga.intersection(gb).length / (ga.length + gb.length);
}

/// [nameStopwords] transliterated like the names they are removed from.
final Set<String> _stopwords = {
  for (final w in nameStopwords) w.split('').map((c) => _translit[c] ?? c).join().replaceAll('.', ''),
};

String _num(double v) {
  final r = (v * 1000).round() / 1000;
  if (r == r.roundToDouble()) return r.toInt().toString();
  return r.toString().replaceAll(RegExp(r'0+$'), '');
}
