// Phone characteristics of a product: memory, RAM and colour picked from
// ready lists (owner, 2026-12-05: a phone shop enters them «по готовой»).
//
// On the 1.x line they live in the product name, «iPhone 15, 128 ГБ, ОЗУ
// 6 ГБ, Чёрный», so the till's search finds them, the receipt prints them and
// the «похожий товар» check (ProductMatcher.similar) tells «128 ГБ» from
// «256 ГБ» and black from blue. No schema change. [parsePhoneName] reads the
// name back, so editing or copying a phone shows its chips again.
library;

/// Built-in memory sizes, in GB (1024 = 1 TB).
const List<int> phoneStorageGb = [16, 32, 64, 128, 256, 512, 1024, 2048];

/// Built-in RAM sizes, in GB.
const List<int> phoneRamGb = [2, 3, 4, 6, 8, 12, 16, 24];

/// Built-in colours (their words in every language are in the l10n files;
/// the matcher knows them as colours).
enum PhoneColor { black, white, gray, silver, gold, blue, lightBlue, green, red, pink, purple, yellow, orange, titanium }

/// Memory, RAM and colour of one phone; null fields are not set.
class PhoneSpecs {
  PhoneSpecs({this.storageGb, this.ramGb, this.color, this.otherColor});
  int? storageGb;
  int? ramGb;
  PhoneColor? color;

  /// A colour typed by hand (used when [color] is null).
  String? otherColor;

  String? get _other {
    final t = otherColor?.trim() ?? '';
    return t.isEmpty ? null : t;
  }

  bool get isEmpty => storageGb == null && ramGb == null && color == null && _other == null;
}

/// How the parts of the name are spelled in the UI language.
class PhoneSpecLabels {
  const PhoneSpecLabels({required this.gb, required this.tb, required this.ram, required this.color});

  /// «128 ГБ».
  final String Function(String n) gb;

  /// «1 ТБ».
  final String Function(String n) tb;

  /// «ОЗУ 8 ГБ» from «8 ГБ».
  final String Function(String size) ram;
  final String Function(PhoneColor c) color;

  /// «128 ГБ», «1 ТБ».
  String size(int gb) => gb >= 1024 && gb % 1024 == 0 ? tb('${gb ~/ 1024}') : this.gb('$gb');
}

/// Separator of the name parts.
const String phoneNameSeparator = ', ';

/// «{model}, {memory}, {RAM}, {colour}», skipping parts that are not set.
String composePhoneName(String model, PhoneSpecs s, PhoneSpecLabels l) {
  final m = model.trim();
  final parts = [
    if (m.isNotEmpty) m,
    if (s.storageGb != null) l.size(s.storageGb!),
    if (s.ramGb != null) l.ram(l.size(s.ramGb!)),
    if (s.color != null) l.color(s.color!) else if (s._other != null) s._other!,
  ];
  return parts.join(phoneNameSeparator);
}

/// Reads a name written by [composePhoneName] back into the model and its
/// specs; null when the name has no recognisable part after the model
/// (an ordinary product, or a name typed some other way).
({String model, PhoneSpecs specs})? parsePhoneName(String name, PhoneSpecLabels l) {
  final parts = name.split(phoneNameSeparator).map((p) => p.trim()).toList();
  if (parts.length < 2 || parts.first.isEmpty) return null;
  String norm(String s) => s.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  final storage = {for (final g in phoneStorageGb) norm(l.size(g)): g};
  final ram = {for (final g in phoneRamGb) norm(l.ram(l.size(g))): g};
  final colors = {for (final c in PhoneColor.values) norm(l.color(c)): c};
  final specs = PhoneSpecs();
  for (var i = 1; i < parts.length; i++) {
    final p = norm(parts[i]);
    final last = i == parts.length - 1;
    if (specs.storageGb == null && storage.containsKey(p)) {
      specs.storageGb = storage[p];
    } else if (specs.ramGb == null && ram.containsKey(p)) {
      specs.ramGb = ram[p];
    } else if (last && colors.containsKey(p)) {
      specs.color = colors[p];
    } else if (last && (specs.storageGb != null || specs.ramGb != null)) {
      specs.otherColor = parts[i];
    } else {
      return null;
    }
  }
  return specs.isEmpty ? null : (model: parts.first, specs: specs);
}

/// A phone name written by the chips, in any of [labelSets] (the UI
/// languages, the current one first): the first set in which
/// [parsePhoneName] reads [name] with memory or RAM and [composePhoneName]
/// writes it back exactly. Null for anything else, so the editor never
/// rewrites a hand-typed «Футболка, белый» or «iPhone 13, 128 Гб».
({String model, PhoneSpecs specs, PhoneSpecLabels labels})? readPhoneName(
    String name, List<PhoneSpecLabels> labelSets) {
  for (final l in labelSets) {
    final p = parsePhoneName(name, l);
    if (p == null || (p.specs.storageGb == null && p.specs.ramGb == null)) continue;
    if (composePhoneName(p.model, p.specs, l) == name) return (model: p.model, specs: p.specs, labels: l);
  }
  return null;
}
