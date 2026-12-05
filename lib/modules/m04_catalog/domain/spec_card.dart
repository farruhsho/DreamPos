// Printable spec card of a product («Распечатать характеристику телефона,
// красиво оформить», owner 2026-12-05): what the card shows, read from the
// product. Pure Dart; the PDF is drawn by
// lib/features/catalog/spec_card_pdf.dart.
//
// - Memory, RAM and colour come from the product name (D-033, phone_specs).
// - Other characteristics are the description lines written as
//   «Ключ: значение» (the table); any other line is printed as text.
// - The barcode is EAN-13 when the code is a valid EAN-13, else Code 128.
library;

import 'phone_specs.dart';
import 'product_logic.dart' show Ean13;

/// One «Ключ: значение» line of the description.
typedef SpecRow = ({String key, String value});

/// A description read for the card: the table rows and the other lines.
class SpecText {
  const SpecText(this.rows, this.notes);
  final List<SpecRow> rows;

  /// Lines that are not «Ключ: значение», in order.
  final List<String> notes;

  bool get isEmpty => rows.isEmpty && notes.isEmpty;
}

/// Longest key read as a table row (a longer text before «:» is a sentence).
const specKeyMaxLength = 32;

/// Most words of a key.
const specKeyMaxWords = 4;

final _bullet = RegExp(r'^[-•*–—·]\s+');
final _letter = RegExp(r'[^\d\s\p{P}\p{S}]', unicode: true);

/// Splits [description] into «Ключ: значение» rows and other lines.
///
/// A row: a key of at most [specKeyMaxLength] characters and
/// [specKeyMaxWords] words with a letter in it, a colon, a value. A key
/// without a value («Экран:», a template line not filled in yet) is
/// skipped; a link («https://…») or a time («10:30») stays text. Bullets
/// («- », «• ») before a line are dropped.
SpecText parseSpecText(String? description) {
  final rows = <SpecRow>[];
  final notes = <String>[];
  for (final raw in (description ?? '').split(RegExp(r'\r?\n'))) {
    final line = raw.trim().replaceFirst(_bullet, '').trim();
    if (line.isEmpty) continue;
    final i = line.indexOf(':');
    if (i > 0) {
      final key = line.substring(0, i).trim();
      final value = line.substring(i + 1).trim();
      final keyOk = key.isNotEmpty &&
          key.length <= specKeyMaxLength &&
          key.split(RegExp(r'\s+')).length <= specKeyMaxWords &&
          _letter.hasMatch(key) &&
          !value.startsWith('//');
      if (keyOk) {
        if (value.isNotEmpty) rows.add((key: key, value: value));
        continue;
      }
    }
    notes.add(line);
  }
  return SpecText(rows, notes);
}

/// The model and the phone parts of a product name: the parts the chips
/// wrote (memory, RAM, colour), read back in any of [labelSets]
/// ([readPhoneName]); for any other name the whole name is the model.
({String model, PhoneSpecs? specs}) specCardTitle(String name, List<PhoneSpecLabels> labelSets) {
  final p = readPhoneName(name, labelSets);
  return p == null ? (model: name.trim(), specs: null) : (model: p.model, specs: p.specs);
}

/// Barcode symbology of the card.
enum SpecBarcode { ean13, code128 }

/// EAN-13 for a valid EAN-13, Code 128 for any other printable ASCII code
/// (a scanner reads it back as the same text), null when there is no code
/// or it cannot be encoded.
SpecBarcode? specCardBarcode(String? code) {
  final c = code?.trim() ?? '';
  if (c.isEmpty) return null;
  if (Ean13.isValid(c)) return SpecBarcode.ean13;
  if (c.codeUnits.every((u) => u >= 32 && u < 127)) return SpecBarcode.code128;
  return null;
}

/// Paper of the card: one card per A4 page, one per A5 page, or four A6
/// cards on an A4 sheet with cut marks.
enum SpecCardFormat {
  a4,
  a5,
  a6;

  /// Cards on one printed sheet.
  int get perSheet => this == SpecCardFormat.a6 ? 4 : 1;

  /// Card size relative to A6 (the design size; A4 = 2, A5 = √2): every
  /// font, gap and line scales by it, so the card looks the same.
  double get scale => switch (this) {
        SpecCardFormat.a4 => 2.0,
        SpecCardFormat.a5 => 1.4142135623730951,
        SpecCardFormat.a6 => 1.0,
      };

  /// Printed sheets for [cards] cards.
  int sheetsFor(int cards) => cards <= 0 ? 0 : (cards + perSheet - 1) ~/ perSheet;
}

/// Table rows and text lines the card has room for (no photo, no badges).
/// The card scales with the paper, so the room is the same on A4, A5 and A6.
const specCardMaxLines = 12;

/// A value longer than this takes two lines of the table.
const specCardValueChars = 38;

/// Characters of one text line on the card.
const specCardLineChars = 52;

/// Most lines of the text under the table.
const specCardMaxNoteLines = 4;

/// Lines a table row takes (a long value wraps to a second line).
int specRowLines(SpecRow r) => r.value.length > specCardValueChars ? 2 : 1;

/// What of [text] fits on the card: the rows first, in order, while they
/// fit in [roomLines] ([specRowLines] each; see [specCardRoom]), then the
/// notes in the lines left (at most [specCardMaxNoteLines]). [cut] tells
/// that something was left out.
({List<SpecRow> rows, List<String> notes, bool cut}) fitSpecText(SpecText text, {int roomLines = specCardMaxLines}) {
  var left = roomLines < 0 ? 0 : roomLines;
  final rows = <SpecRow>[];
  for (final r in text.rows) {
    final n = specRowLines(r);
    if (n > left) break;
    rows.add(r);
    left -= n;
  }
  if (left > specCardMaxNoteLines) left = specCardMaxNoteLines;
  final notes = <String>[];
  for (final n in text.notes) {
    final lines = (n.length + specCardLineChars - 1) ~/ specCardLineChars;
    if (lines > left) break;
    notes.add(n);
    left -= lines;
  }
  return (rows: rows, notes: notes, cut: rows.length < text.rows.length || notes.length < text.notes.length);
}

/// Room for the table and text on a card: [specCardMaxLines] less what the
/// photo or the memory / RAM / colour badges take above it, and the
/// wholesale line of the price band.
int specCardRoom({required bool badges, bool photo = false, bool wholesale = false}) =>
    specCardMaxLines - (photo ? 3 : (badges ? 2 : 0)) - (wholesale ? 1 : 0);

/// «Шаблон телефона» of the product editor: adds a «Ключ: » line for each
/// of [keys] that [text] does not have yet (a line «Ключ:» with or without
/// a value, any letter case), after the text. Nothing is overwritten or
/// reordered. [cursor] is the end of the first added line (where the value
/// is typed), null when nothing was added.
({String text, int? cursor}) appendSpecTemplate(String text, List<String> keys) {
  String norm(String s) => s.trim().toLowerCase();
  final have = <String>{
    for (final line in text.split(RegExp(r'\r?\n')))
      if (line.contains(':')) norm(line.substring(0, line.indexOf(':')).replaceFirst(_bullet, '')),
  };
  final add = [for (final k in keys) if (!have.contains(norm(k))) '${k.trim()}: '];
  if (add.isEmpty) return (text: text, cursor: null);
  final base = text.trimRight();
  final head = base.isEmpty ? '' : '$base\n';
  return (text: '$head${add.join('\n')}', cursor: head.length + add.first.length);
}
