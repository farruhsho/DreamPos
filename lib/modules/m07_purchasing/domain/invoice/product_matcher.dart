// Invoice line → catalog product (plan.md §4 «Matcher», plan_final G4/G10).
// Pure Dart: the application loads [CatalogEntry]s from the database.
//
// Order: barcode / SKU exact (1.0) → learned alias of this supplier (0.99)
// → equal normalized name (0.97) → fuzzy score:
//   0.55·Dice(trigrams of the phonetic skeleton) + 0.35·token overlap (size
//   tokens count twice) + 0.10·common prefix, ×0.4 on a size conflict
//   (1.5l vs 0.5l), +0.05 for a product of this supplier.
// Cyrillic and Latin spellings meet in an Uzbek-scheme transliteration.
//
// [ProductMatcher.similar] reuses the same scoring for the catalog's
// «похожий товар» warning (product editor, import preview): every product
// that shares a code or the normalized name, plus the fuzzy neighbours.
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
    this.active = true,
  });
  final String id;
  final String name;
  final String? sku;
  final String? barcode;
  final String unit;

  /// Suppliers this product came from (receipts) or is assigned to.
  final Set<String> supplierIds;

  /// False for an archived product (still matched: people re-create
  /// archived products by mistake).
  final bool active;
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
      final cn = _canonColors(n);
      _canon.add(cn);
      _skel.add(_skeleton(n));
      for (final code in [e.barcode, e.sku]) {
        final c = code?.trim() ?? '';
        if (c.isEmpty) continue;
        _byCode.putIfAbsent(c, () => i);
        (_allByCode[c] ??= <int>[]).add(i);
      }
      _byNorm.putIfAbsent(n, () => i);
      (_allByCanon[cn] ??= <int>[]).add(i);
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

  /// [_norm] with every colour word as its colour token ([_canonColors]):
  /// «qora» and «чёрный» are the same word for the token overlap, the
  /// colour conflict and [similar]'s name hits. The trigram score keeps the
  /// spelled name, so invoice matching scores as before.
  final _canon = <String>[];
  final _skel = <String>[];
  final _byCode = <String, int>{};
  final _byNorm = <String, int>{};

  /// Every product per code / colour-canonical name ([similar] lists them
  /// all; [match] takes the first of [_byCode] / [_byNorm]).
  final _allByCode = <String, List<int>>{};
  final _allByCanon = <String, List<int>>{};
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
    return _fuzzyCandidates(n).take(top).toList();
  }

  /// The fuzzy candidates of a normalized name (score > 0.2), best first:
  /// the 60 products sharing the most trigrams, scored.
  List<ProductMatch> _fuzzyCandidates(String n) {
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
    return scored;
  }

  /// Products that look like a product being created (the «похожий товар»
  /// warning), best first, at most [top]:
  /// * every product owning one of [codes] (barcode or SKU, each tried in
  ///   its scan spellings), 1.0;
  /// * every product with the same [normalizeName] (a colour in any
  ///   language counts as the same word), 0.97;
  /// * the fuzzy neighbours scoring at least [minScore].
  /// A product appears once, with its best score; [exclude] ids (the product
  /// itself, the source of a copy) never appear. Unlike [match] it does not
  /// stop at the first exact hit, and it uses no aliases or supplier bonus.
  List<ProductMatch> similar(String name,
      {List<String> codes = const [], int top = 5, double minScore = 0.60, Set<String> exclude = const {}}) {
    final best = <String, ProductMatch>{};
    void add(ProductMatch m) {
      final id = m.entry.id;
      if (exclude.contains(id)) return;
      final cur = best[id];
      if (cur == null || m.score > cur.score) best[id] = m;
    }

    for (final c in codes) {
      for (final v in scanCodeCandidates(c)) {
        for (final i in _allByCode[v] ?? const <int>[]) {
          add(ProductMatch(_catalog[i], 1.0, MatchKind.code));
        }
      }
    }
    final n = normalizeName(name);
    if (n.isNotEmpty) {
      for (final i in _allByCanon[_canonColors(n)] ?? const <int>[]) {
        add(ProductMatch(_catalog[i], 0.97, MatchKind.name));
      }
      for (final m in _fuzzyCandidates(n)) {
        if (m.score >= minScore) add(m);
      }
    }
    final out = best.values.toList()
      ..sort((a, b) {
        final byScore = b.score.compareTo(a.score);
        return byScore != 0 ? byScore : a.entry.name.compareTo(b.entry.name);
      });
    return out.take(top).toList();
  }

  double _fuzzy(String n, String skel, Set<String> grams, int i) {
    final other = _trigrams(_skel[i]);
    final inter = grams.intersection(other).length;
    final dice = grams.isEmpty || other.isEmpty ? 0.0 : 2 * inter / (grams.length + other.length);
    final ta = _tokensOf(_canonColors(n)), tb = _tokensOf(_canon[i]);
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
    if (_sizeConflict(ta, tb) || _colorConflict(ta, tb)) s *= 0.4;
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

final RegExp _size = RegExp(r'^\d+(?:\.\d+)?(?:l|kg|%|m|gb)$');

/// Both names name colours and not the same ones («iPhone 15 128 ГБ
/// чёрный» is not the blue one; «Titanium Gray» is not «Titanium Black»;
/// «чай зелёный» is not «чай чёрный»). Tokens of a colour-canonical name
/// ([_canonColors]).
bool _colorConflict(Set<String> a, Set<String> b) {
  Set<String> colors(Set<String> t) => t.where((x) => x.startsWith(_colorTag)).toSet();
  final ca = colors(a);
  if (ca.isEmpty) return false;
  final cb = colors(b);
  return cb.isNotEmpty && (ca.length != cb.length || !ca.containsAll(cb));
}

/// «Light» / «dark» before a colour word make another colour: «light blue»,
/// «ачык көк», «svetlo zelyoniy» (светло-зелёный), «toq kok» (тёмно-синий).
/// Normalized forms.
const Set<String> _lightWords = {'light', 'svetlo', 'achik', 'ochiq', 'och', 'pale'};
const Set<String> _darkWords = {'dark', 'temno', 'tyomno', 'toq', 'tuq', 'kochkul', 'deep'};

/// Index of «light blue» in the colour table (голубой): light + blue is it.
const int _blue = 5, _lightBlue = 6;

/// Prefix of a colour token. No [normalizeName] token can start with it
/// (normalized names are `[a-z0-9.% ]`).
const String _colorTag = '#c';

/// A normalized name with each colour word replaced by its colour token
/// (`#c0` black, `#c1` white…); a light / dark word before a colour joins
/// it (`#c7l` light green, `#c5d` dark blue; light blue is `#c6`).
String _canonColors(String n) {
  if (n.isEmpty) return n;
  final t = n.split(' ');
  final out = <String>[];
  for (var i = 0; i < t.length; i++) {
    final c = _colorOf[t[i]];
    if (c != null) {
      out.add('$_colorTag$c');
      continue;
    }
    final next = i + 1 < t.length ? _colorOf[t[i + 1]] : null;
    final light = _lightWords.contains(t[i]), dark = _darkWords.contains(t[i]);
    if (next != null && (light || dark)) {
      out.add(light && next == _blue ? '$_colorTag$_lightBlue' : '$_colorTag$next${light ? 'l' : 'd'}');
      i++;
      continue;
    }
    out.add(t[i]);
  }
  return out.join(' ');
}

/// Colour words (ru / uz / ky / en) → colour index, keyed by the
/// [normalizeName] token. Russian stems get every adjective ending.
final Map<String, int> _colorOf = () {
  const ruEnds = ['ый', 'ий', 'ой', 'ая', 'яя', 'ое', 'ее', 'ые', 'ие'];
  const groups = <List<String>>[
    // black
    ['черн*', 'чёрн*', 'qora', 'кара', 'black'],
    // white
    ['бел*', 'oq', 'ак', 'white'],
    // grey
    ['сер*', 'kulrang', 'боз', 'gray', 'grey'],
    // silver
    ['серебрист*', 'серебрян*', 'kumushrang', 'kumush', 'күмүш', 'silver'],
    // gold
    ['золот*', 'золотист*', 'oltinrang', 'oltin', 'алтын', 'gold'],
    // blue
    ['син*', "koʻk", "ko'k", 'көк', 'blue'],
    // light blue
    ['голуб*', 'havorang'],
    // green
    ['зелен*', 'зелён*', 'yashil', 'жашыл', 'green'],
    // red
    ['красн*', 'qizil', 'кызыл', 'red'],
    // pink
    ['розов*', 'pushti', 'кызгылт', 'pink', 'rose'],
    // purple
    ['фиолетов*', 'сиренев*', 'лилов*', 'binafsha', 'күлгүн', 'purple', 'violet'],
    // yellow
    ['желт*', 'жёлт*', 'sariq', 'сары', 'yellow'],
    // orange
    ['оранжев*', 'apelsinrang', 'апельсин', 'orange'],
    // titanium
    ['титан', 'титанов*', 'titan', 'titanium'],
  ];
  final out = <String, int>{};
  for (var i = 0; i < groups.length; i++) {
    for (final w in groups[i]) {
      final forms = w.endsWith('*') ? [for (final e in ruEnds) w.substring(0, w.length - 1) + e] : [w];
      for (final f in forms) {
        final n = normalizeName(f);
        if (n.isNotEmpty && !n.contains(' ')) out.putIfAbsent(n, () => i);
      }
    }
  }
  return out;
}();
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
/// `500 гр` → `0.5kg`, phone memory `128 ГБ` → `128gb`, `1 ТБ` → `1024gb`),
/// stopwords dropped, single spaces.
String normalizeName(String name) {
  var s = vocabLower(name);
  s = s.split('').map((c) => _translit[c] ?? c).join();
  s = s.replaceAll("'", '');
  // Phone «RAM/memory»: «8/256 ГБ» = «8 ГБ 256 ГБ».
  s = s.replaceAllMapped(RegExp(r'(\d+)\s*/\s*(\d+)\s*(gb|tb)(?![a-z])'), (m) => '${m[1]} gb ${m[2]} ${m[3]}');
  // Sizes: number + unit word.
  s = s.replaceAllMapped(
      RegExp(r'(\d+(?:[.,]\d+)?)\s*(ml|l|lt|litr|kg|gb|tb|gr|g|gramm|m|%)(?![a-z])'), (m) {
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
      case 'tb':
        v *= 1024;
        u = 'gb';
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
