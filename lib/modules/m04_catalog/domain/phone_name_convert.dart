// «Привести телефоны к формату» (owner, 2026-12-05: «мы уже ввели товары как
// Poco C85 5G 8/256 black — те, что сделаны до этого, приведи к нынешнему
// формату»). Reads the memory, RAM and colour typed by hand in a product
// name («8/256», «8+256», «8GB/256GB», «128gb», «256 ГБ», «1TB», a colour
// word in ru / uz / ky / en) and proposes the name the phone chips write
// ([composePhoneName]: «Poco C85 5G, 256 ГБ, ОЗУ 8 ГБ, Чёрный»). The model
// stays as typed, minus the parsed parts and the separators left over.
//
// Pure: the catalog's preview lists the proposals («было → станет»), the
// owner ticks them, the repository renames. Proposals with a doubt
// ([PhoneNameDoubt]) are offered unticked. The words below are recognition
// data, not UI text (tool/l10n_allow.txt).
library;

import 'phone_specs.dart';
import 'product_logic.dart' show ProductBrief;

/// Why a proposal is not certain (the preview offers it unticked).
enum PhoneNameDoubt {
  /// The memory is a number without «ГБ» («Samsung A05 64 black»).
  bareNumber,

  /// One number that may be the RAM as well as the memory («Poco X6 8gb»,
  /// «16GB» alone): only the RAM is known, or 16 GB may be either.
  oneSize,

  /// Two different memory (or RAM) sizes; the first one is taken.
  twoSizes,

  /// The pair reads memory first («256/8»).
  order,

  /// Words after the memory that are neither a colour nor a model word; they
  /// stay in the model ([PhoneNameProposal.unknownWords]).
  unknownWord,

  /// An accessory word (чехол, кабель, карта памяти…).
  accessory,

  /// Another product has (or would get) the same name.
  sameName,
}

/// The name proposed for one product.
class PhoneNameProposal {
  PhoneNameProposal({
    required this.name,
    required this.model,
    required this.specs,
    Set<PhoneNameDoubt>? doubts,
    this.unknownWords = const [],
  }) : doubts = doubts ?? <PhoneNameDoubt>{};

  /// The new name ([composePhoneName] of [model] and [specs]).
  final String name;
  final String model;
  final PhoneSpecs specs;
  final Set<PhoneNameDoubt> doubts;

  /// The words of [PhoneNameDoubt.unknownWord], as typed.
  final List<String> unknownWords;

  bool get sure => doubts.isEmpty;
}

/// One product of the conversion: its id, current name and the proposal.
class PhoneRenameItem {
  PhoneRenameItem({required this.id, required this.from, required this.proposal});
  final String id;
  final String from;
  final PhoneNameProposal proposal;
  String get to => proposal.name;
  bool get sure => proposal.sure;
}

/// The proposals for the active products of [products] whose names carry
/// phone memory in free form, sorted by the current name. [labels]: how the
/// new names are spelled (the UI language); [formats]: every language's
/// labels, so a name already written by the chips in any of them is left
/// alone. A new name equal to another product's name (or to another
/// proposal's) gets [PhoneNameDoubt.sameName]. Archived products are not
/// renamed but count for the same-name check.
List<PhoneRenameItem> planPhoneRenames(Iterable<ProductBrief> products, PhoneSpecLabels labels,
    {List<PhoneSpecLabels> formats = const []}) {
  final all = products.toList();
  final items = <PhoneRenameItem>[
    for (final p in all)
      if (p.active)
        if (proposePhoneName(p.name, labels, formats: formats) case final proposal?)
          PhoneRenameItem(id: p.id, from: p.name, proposal: proposal),
  ];
  String key(String n) => n.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  final owners = <String, Set<String>>{};
  for (final p in all) {
    (owners[key(p.name)] ??= <String>{}).add(p.id);
  }
  final targets = <String, int>{};
  for (final i in items) {
    targets.update(key(i.to), (n) => n + 1, ifAbsent: () => 1);
  }
  for (final i in items) {
    final k = key(i.to);
    final taken = (owners[k] ?? const <String>{}).any((id) => id != i.id);
    if (taken || (targets[k] ?? 0) > 1) i.proposal.doubts.add(PhoneNameDoubt.sameName);
  }
  items.sort((a, b) => a.from.toLowerCase().compareTo(b.from.toLowerCase()));
  return items;
}

/// The chips-format name for [name], or null when it has nothing to convert:
/// no memory in free form, no model before it, already written by the chips
/// ([readPhoneName] in [labels] or any of [formats]), or the same name.
PhoneNameProposal? proposePhoneName(String name, PhoneSpecLabels labels,
    {List<PhoneSpecLabels> formats = const []}) {
  final s = name.trim();
  if (s.isEmpty) return null;
  final sets = [labels, ...formats];
  if (readPhoneName(s, sets) != null) return null;
  final vocab = _Vocab.of(sets);
  final doubts = <PhoneNameDoubt>{};

  // ---- memory and RAM: their spans in [s] and the values, in order
  final spans = <(int, int)>[];
  final values = <(int, _Role)>[];
  bool overlaps(int a, int b) => spans.any((x) => a < x.$2 && b > x.$1);

  // A rejected pair is retried one character on: «Note 12+ 8/256» is not
  // «12+8» but «8/256».
  for (var at = 0; at < s.length;) {
    final m = _pair.allMatches(s, at).firstOrNull;
    if (m == null) break;
    final a = int.parse(m[1]!);
    var b = int.parse(m[2]!);
    if (_isTb(m[3])) b *= 1024;
    if (phoneRamGb.contains(a) && phoneStorageGb.contains(b) && a < b) {
      values
        ..add((a, _Role.ram))
        ..add((b, _Role.storage));
    } else if (phoneStorageGb.contains(a) && phoneRamGb.contains(b) && b < a) {
      values
        ..add((b, _Role.ram))
        ..add((a, _Role.storage));
      doubts.add(PhoneNameDoubt.order);
    } else {
      at = m.start + 1; // «1/2», «220/110»: not memory
      continue;
    }
    spans.add((m.start, m.end));
    at = m.end;
  }

  for (final m in _single.allMatches(s)) {
    if (overlaps(m.start, m.end)) continue;
    var v = int.parse(m[1]!);
    if (_isTb(m[2])) v *= 1024;
    var start = m.start, end = m.end;
    var role = _Role.unknown;
    // A marker that is part of another size's span («8GB RAM 256GB») is
    // not this one's.
    var before = _markerBefore.firstMatch(s.substring(0, start));
    if (before != null && overlaps(before.start, before.end)) before = null;
    final after = before != null ? null : _markerAfter.firstMatch(s.substring(end));
    final marker = before?[1] ?? after?[1];
    bool fits(_Role r) => switch (r) {
          _Role.ram => phoneRamGb.contains(v),
          _Role.storage => phoneStorageGb.contains(v),
          _Role.unknown => phoneRamGb.contains(v) || phoneStorageGb.contains(v),
        };
    if (marker != null) {
      role = _ramMarkers.contains(marker.toLowerCase()) ? _Role.ram : _Role.storage;
      if (fits(role)) {
        if (before != null) {
          start = before.start;
        } else {
          end += after!.end;
        }
      } else {
        role = _Role.unknown; // «128 ГБ ОЗУ 6 ГБ»: the next size's marker
      }
    }
    if (!fits(role)) continue; // «10GB», «100 ГБ»: not phone memory
    spans.add((start, end));
    values.add((v, role));
  }

  if (values.isEmpty) {
    // A bare number («iPhone 16 128», «Samsung A05 64 black»): only one,
    // after the model, followed by nothing but a colour.
    final bare = [
      for (final m in _bare.allMatches(s))
        if (RegExp(r'\p{L}', unicode: true).hasMatch(s.substring(0, m.start)) &&
            _words(s.substring(m.end)).every((w) => vocab.isColourish(w)))
          m,
    ];
    if (bare.length != 1) return null;
    spans.add((bare.single.start, bare.single.end));
    values.add((int.parse(bare.single[1]!), _Role.storage));
    doubts.add(PhoneNameDoubt.bareNumber);
  }

  // Unknown roles: 32 GB and up is memory, 12 GB and less is RAM; 16 GB is
  // RAM next to a bigger memory, else memory (with a doubt).
  final storages = <int>[], rams = <int>[];
  for (var i = 0; i < values.length; i++) {
    final (v, role) = values[i];
    switch (role) {
      case _Role.ram:
        rams.add(v);
      case _Role.storage:
        storages.add(v);
      case _Role.unknown:
        if (v >= 32 && phoneStorageGb.contains(v)) {
          storages.add(v);
        } else if (v <= 12 || !phoneStorageGb.contains(v)) {
          rams.add(v);
        } else {
          final bigger = values.any((x) => x.$1 > v && x.$2 != _Role.ram && phoneStorageGb.contains(x.$1));
          if (bigger) {
            rams.add(v);
          } else {
            storages.add(v);
            doubts.add(PhoneNameDoubt.oneSize);
          }
        }
    }
  }
  if (storages.toSet().length > 1 || rams.toSet().length > 1) doubts.add(PhoneNameDoubt.twoSizes);
  final storage = storages.firstOrNull, ram = rams.firstOrNull;
  if (storage == null) doubts.add(PhoneNameDoubt.oneSize);
  if (storage != null && ram != null && ram >= storage) doubts.add(PhoneNameDoubt.twoSizes);

  // ---- the model (before the first span) and the rest
  spans.sort((a, b) => a.$1.compareTo(b.$1));
  // The model as typed: separators at its ends dropped, commas inside
  // (the chips' separator) made spaces.
  final modelText = s
      .substring(0, spans.first.$1)
      .replaceAll(RegExp(r'[,;]'), ' ')
      // lone separators at the end («Poco X6 - 8/256»), not «Galaxy S23+»
      .replaceAll(RegExp(r'(?:\s+[:/+|\-–—]+)+\s*$'), '')
      .replaceAll(RegExp(r'^[\s:/+|\-–—)\]}]+|[\s(\[{:]+$'), '')
      .replaceAll(RegExp(r'\s+'), ' ');
  final rest = StringBuffer();
  for (var i = 0; i < spans.length; i++) {
    final from = spans[i].$2;
    final to = i + 1 < spans.length ? spans[i + 1].$1 : s.length;
    if (to > from) rest.write(' ${s.substring(from, to)}');
  }
  var modelWords = modelText.isEmpty ? <String>[] : modelText.split(' ');
  final tail = _words(rest.toString());

  final extra = <String>[];
  final unknown = <String>[];
  var phrase = <String>[];
  final keep = <String>[]; // tail words that are not model words, in order
  for (final w in tail) {
    if (vocab.isModelWord(w)) {
      extra.add(w);
    } else {
      keep.add(w);
    }
  }
  final lastColour = keep.lastIndexWhere(vocab.isColour);
  if (lastColour >= 0) {
    // The colour phrase ends with the last colour word and takes up to two
    // colour words or modifiers before it: «Midnight Black», «Natural
    // Titanium», «light blue». Any other word («Б/У», «LL/A», «Original»,
    // «Gift Box», «Dubai») is not a colour: it stays an unknown word (a
    // doubt, so the proposal is not ticked) instead of a made-up colour.
    var start = lastColour;
    while (start > 0 && lastColour - start < 2 && vocab.isColourish(keep[start - 1])) {
      start--;
    }
    phrase = keep.sublist(start, lastColour + 1);
    unknown
      ..addAll(keep.sublist(0, start))
      ..addAll(keep.sublist(lastColour + 1));
  } else {
    unknown.addAll(keep);
  }
  if (phrase.isEmpty && unknown.isEmpty) {
    // A colour typed before the memory: «iPhone 13 Blue 128GB».
    var i = modelWords.length;
    while (i > 1 && vocab.isColourish(_strip(modelWords[i - 1]))) {
      i--;
    }
    final run = [for (final w in modelWords.sublist(i)) _strip(w)];
    if (run.any(vocab.isColour)) {
      phrase = run;
      modelWords = modelWords.sublist(0, i);
    }
  }
  if (unknown.isNotEmpty) doubts.add(PhoneNameDoubt.unknownWord);

  final model = [...modelWords, ...extra, ...unknown].join(' ').trim();
  if (model.isEmpty) return null;

  if (_words(s).any(vocab.isAccessory)) doubts.add(PhoneNameDoubt.accessory);

  final specs = PhoneSpecs(storageGb: storage, ramGb: ram);
  if (phrase.isNotEmpty) {
    final c = vocab.colourOf(phrase);
    if (c != null) {
      specs.color = c;
    } else {
      final typed = phrase.join(' ');
      specs.otherColor = typed[0].toUpperCase() + typed.substring(1);
    }
  }
  final out = composePhoneName(model, specs, labels);
  if (out == s || out.length > 200) return null;
  // Never propose a name the chips would not read back.
  if (readPhoneName(out, [labels]) == null) return null;
  return PhoneNameProposal(name: out, model: model, specs: specs, doubts: doubts, unknownWords: unknown);
}

enum _Role { ram, storage, unknown }

bool _isTb(String? unit) => unit != null && const {'tb', 'тб'}.contains(unit.toLowerCase());

/// «8/256», «8+256», «8GB/256GB», «12/1TB»: RAM, then memory.
final RegExp _pair = RegExp(
    r'(?<![\p{L}\p{N}.,])(\d{1,3})\s*(?:gb|гб)?\s*[/+]\s*(\d{1,4})\s*(gb|гб|tb|тб)?(?![\p{L}\p{N}])',
    caseSensitive: false,
    unicode: true);

/// «128gb», «256 ГБ», «1TB».
final RegExp _single =
    RegExp(r'(?<![\p{L}\p{N}.,])(\d{1,4})\s*(gb|гб|tb|тб)(?![\p{L}\p{N}])', caseSensitive: false, unicode: true);

/// A memory size without a unit.
final RegExp _bare = RegExp(r'(?<![\p{L}\p{N}.,/+\-])(32|64|128|256|512)(?![\p{L}\p{N}.,/+%\-])', unicode: true);

const Set<String> _ramMarkers = {'ram', 'озу'};

/// «RAM 8GB», «ОЗУ: 8 ГБ» / «ROM 256GB»: the marker before the size…
final RegExp _markerBefore =
    RegExp(r'(?<![\p{L}\p{N}])(ram|озу|rom|пзу)\s*[:\-]?\s*$', caseSensitive: false, unicode: true);

/// …or after it («8GB RAM»).
final RegExp _markerAfter = RegExp(r'^\s*(ram|озу|rom|пзу)(?![\p{L}\p{N}])', caseSensitive: false, unicode: true);

/// The words of [text] as typed, separators and stray punctuation dropped.
List<String> _words(String text) => [
      for (final w in text.split(RegExp(r'[\s,;:/+|()\[\]{}]+')))
        if (_strip(w) case final t when t.isNotEmpty && RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(t)) t,
    ];

/// [w] without punctuation at its ends («(Black)» → «Black», «-» → «»).
String _strip(String w) => w.replaceAll(_edges, '');

final RegExp _edges = RegExp(r"^[^\p{L}\p{N}']+|[^\p{L}\p{N}']+$", unicode: true);

/// Lower case, ё → е, every apostrophe as `'` («koʻk», «ko‘k», «ko'k»).
String _norm(String w) => w.toLowerCase().replaceAll('ё', 'е').replaceAll(RegExp('[ʻʼ‘’`´]'), "'");

/// Colour words (ru / uz / ky / en). Russian stems get every adjective
/// ending; the labels of the UI languages are added by [_Vocab.of].
const Map<PhoneColor, List<String>> _colourWords = {
  PhoneColor.black: ['черн*', 'qora', 'кара', 'black'],
  PhoneColor.white: ['бел*', 'oq', 'ак', 'white'],
  PhoneColor.gray: ['сер*', 'kulrang', 'боз', 'gray', 'grey'],
  PhoneColor.silver: ['серебрист*', 'серебрян*', 'kumushrang', 'kumush', 'күмүш', 'silver'],
  PhoneColor.gold: ['золот*', 'золотист*', 'oltinrang', 'oltin', 'алтын', 'gold'],
  PhoneColor.blue: ['син*', "ko'k", 'kok', 'көк', 'blue'],
  PhoneColor.lightBlue: ['голуб*', 'havorang'],
  PhoneColor.green: ['зелен*', 'yashil', 'жашыл', 'green'],
  PhoneColor.red: ['красн*', 'qizil', 'кызыл', 'red'],
  PhoneColor.pink: ['розов*', 'pushti', 'кызгылт', 'pink', 'rose'],
  PhoneColor.purple: ['фиолетов*', 'сиренев*', 'лилов*', 'binafsha', 'binafsharang', 'күлгүн', 'purple', 'violet'],
  PhoneColor.yellow: ['желт*', 'sariq', 'сары', 'yellow'],
  PhoneColor.orange: ['оранжев*', 'apelsinrang', 'апельсин', 'orange'],
  PhoneColor.titanium: ['титан', 'титанов*', 'titan', 'titanium'],
};

/// Colours without a chip: kept as typed («другой цвет»).
const List<String> _otherColourWords = [
  'графит*', 'graphite', 'midnight', 'starlight', 'лавандов*', 'lavender', 'мятн*', 'mint', 'кораллов*', 'coral',
  'кремов*', 'cream', 'бронзов*', 'bronze', 'коричнев*', 'brown', 'jigarrang', 'бежев*', 'beige', 'бирюзов*',
  'turquoise', 'navy', 'lime', 'cyan', 'teal', 'champagne', 'aqua', 'ultramarine', 'ультрамарин', 'оливков*',
  'olive',
];

/// Words in front of a colour: «light blue», «тёмно-синий», «to‘q ko‘k»,
/// and the makers' colour names («Natural Titanium», «Nordic Blue»).
const Set<String> _modifiers = {
  'light', 'dark', 'deep', 'pale', 'space', 'sky', 'ice', 'светло', 'темно', 'ochiq', 'och', "to'q", 'toq',
  'ачык', 'кочкул', 'тук', 'natural', 'nordic', 'phantom', 'cosmic', 'mystic', 'ocean', 'forest', 'desert',
  'arctic', 'glacier', 'pearl', 'sierra', 'pacific', 'alpine', 'ceramic', 'starry', 'electric', 'matte',
  'metallic', 'jet',
};

/// Words after the memory that belong to the model («5G», «NFC», «Dual SIM»).
const Set<String> _modelWords = {
  'pro', 'max', 'plus', 'ultra', 'mini', 'lite', 'neo', 'prime', 'nfc', 'global', 'dual', 'sim', 'esim', 'ds',
  'duos', 'lte', 'version', 'ver', 'edition', 'fe', 'se', 'eu', 'ru', 'cn', 'new',
};

/// Accessories: a word starting with one of these…
const List<String> _accessoryStems = [
  'чехол', 'чехл', 'кабел', 'заряд', 'адаптер', 'наушник', 'стекл', 'пленк', 'держател', 'карта', 'флеш', 'флэш',
  'накопител', 'павербанк', 'powerbank', 'case', 'cover', 'cable', 'charger', 'adapter', 'earphone', 'headphone',
  'earbud', 'glass', 'film', 'card', 'flash', 'microsd', "g'ilof", 'gilof', 'kabel', 'zaryad', 'quloqchin',
  'shisha', 'каптама', 'кулакчын',
];

/// …or exactly one of these.
const Set<String> _accessoryWords = {'usb', 'otg', 'hub', 'sd', 'ssd', 'hdd'};

class _Vocab {
  _Vocab(this._colours, this._phrases, this._other);

  /// Colour word → colour.
  final Map<String, PhoneColor> _colours;

  /// A whole colour phrase («light blue», «ачык көк», «апельсин түстүү») →
  /// colour: the labels of every language.
  final Map<String, PhoneColor> _phrases;
  final Set<String> _other;

  static final Map<String, PhoneColor> _base = () {
    const ends = ['ый', 'ий', 'ой', 'ая', 'яя', 'ое', 'ее', 'ые', 'ие'];
    final out = <String, PhoneColor>{};
    for (final e in _colourWords.entries) {
      for (final w in e.value) {
        for (final f in _forms(w, ends)) {
          out.putIfAbsent(f, () => e.key);
        }
      }
    }
    return out;
  }();

  static final Set<String> _otherBase = {
    for (final w in _otherColourWords) ..._forms(w, const ['ый', 'ий', 'ой', 'ая', 'яя', 'ое', 'ее', 'ые', 'ие']),
  };

  static Iterable<String> _forms(String w, List<String> ends) =>
      w.endsWith('*') ? [for (final e in ends) _norm(w.substring(0, w.length - 1) + e)] : [_norm(w)];

  static _Vocab of(List<PhoneSpecLabels> sets) {
    final colours = Map.of(_base);
    final phrases = <String, PhoneColor>{};
    for (final l in sets) {
      for (final c in PhoneColor.values) {
        final label = _norm(l.color(c)).trim().replaceAll(RegExp(r'\s+'), ' ');
        phrases.putIfAbsent(label, () => c);
        if (!label.contains(' ')) colours.putIfAbsent(label, () => c);
      }
    }
    return _Vocab(colours, phrases, _otherBase);
  }

  /// A colour word, or a word joined with one («тёмно-синий»).
  bool isColour(String w) {
    final n = _norm(w);
    if (_colours.containsKey(n) || _other.contains(n)) return true;
    final parts = n.split('-');
    return parts.length > 1 && parts.any((p) => _colours.containsKey(p) || _other.contains(p));
  }

  bool isColourish(String w) => isColour(w) || _modifiers.contains(_norm(w));

  bool isModelWord(String w) => RegExp(r'\d').hasMatch(w) || _modelWords.contains(_norm(w));

  bool isAccessory(String w) {
    final n = _norm(w);
    return _accessoryWords.contains(n) || _accessoryStems.any(n.startsWith);
  }

  /// The colour of a phrase: a label of any language, or one colour word;
  /// null for anything else (kept as typed).
  PhoneColor? colourOf(List<String> phrase) {
    final whole = phrase.map(_norm).join(' ');
    final byLabel = _phrases[whole];
    if (byLabel != null) return byLabel;
    return phrase.length == 1 ? _colours[_norm(phrase.single)] : null;
  }
}
