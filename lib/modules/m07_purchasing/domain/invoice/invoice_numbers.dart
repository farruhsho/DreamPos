// Numbers, dates and invoice numbers as printed on supplier invoices
// (plan.md §4 stage 1–3). Pure Dart.
import 'invoice_vocab.dart';

/// Normalizes OCR text before parsing: apostrophes, no-break and thin
/// spaces, dashes, table borders `|`, letter/digit confusables inside
/// numeric-looking tokens (`O о О`→0, `l I |`→1, `З`→3, `б`→6) and a unit
/// glued to a number (`10шт` → `10 шт`).
String normalizeInvoiceText(String s) {
  var t = s
      .replaceAll(RegExp('[ʻʼ‘’`´]'), "'")
      .replaceAll(RegExp('[    \t]'), ' ')
      .replaceAll(RegExp('[‐-―−]'), '-')
      .replaceAll(RegExp('[«»“”„]'), '"')
      .replaceAllMapped(RegExp(r'(\d)\|(\d)'), (m) => '${m[1]}1${m[2]}')
      .replaceAll('|', ' ')
      .replaceAll('¦', ' ');
  final lines = t.split('\n').map((line) {
    // «4 OOO» after a number group is «4 000», not a legal form.
    line = line.replaceAllMapped(RegExp(r'(?<=(?:^|\s)\d{1,3}) [OoОо]{3}(?=[\s,.]|$)'), (_) => ' 000');
    final words = line.split(' ').map(fixNumericToken).join(' ');
    return words.replaceAllMapped(_gluedUnit, (m) => '${m[1]} ${m[2]}').replaceAll(RegExp(' {2,}'), ' ').trim();
  });
  t = lines.join('\n');
  return t;
}

final RegExp _gluedUnit = RegExp(
    r"(\d)(шт\.?|штук|кг|kg|гр|gr|г|g|мл|ml|л|l|lt|уп\.?|dona|дона|ta)(?=[\s.,;:)/]|$)",
    caseSensitive: false,
    unicode: true);

final RegExp _confusable = RegExp('[OoОоlI|ЗзбB]');

/// Replaces letters OCR confuses with digits, only inside a token that is
/// mostly digits (`25O` → `250`, `1O,OO` → `10,00`); words stay as they are.
String fixNumericToken(String token) {
  if (token.isEmpty) return token;
  final digits = RegExp(r'\d').allMatches(token).length;
  if (digits == 0) return token;
  final conf = _confusable.allMatches(token).length;
  if (conf == 0) return token;
  final other = token.length - digits - conf - RegExp(r'[.,\-%]').allMatches(token).length;
  if (other > 0 || digits < conf) return token;
  return token.replaceAllMapped(_confusable, (m) {
    switch (m[0]) {
      case 'O' || 'o' || 'О' || 'о':
        return '0';
      case 'l' || 'I' || '|':
        return '1';
      case 'З' || 'з':
        return '3';
      case 'б':
        return '6';
      case 'B':
        return '8';
    }
    return m[0]!;
  });
}

/// A number token as printed: digits with `.`/`,` separators and an
/// optional `-00` kopeck part.
final RegExp numericToken = RegExp(r'^\d[\d.,]*(?:-\d{2})?$');

/// A percent token (`12%`, `12,5%`).
final RegExp percentToken = RegExp(r'^\d{1,2}(?:[.,]\d{1,2})?%$');

/// Parses one printed amount: `1 250 000,00`, `1.250.000,00`,
/// `1,250,000.00`, `1250000`, `12 500-00`, `0,5`. The last separator
/// followed by 1–2 digits is the decimal mark; separators followed by
/// exactly 3 digits group thousands. [qty]: a single separator followed by
/// exactly 3 digits with a short integer part is a decimal (`0,500` kg).
double? parseAmount(String input, {bool qty = false}) {
  var t = input.trim().replaceAll(RegExp(r'\s'), '');
  t = t.replaceAll(currencyWords, '');
  t = t.replaceAll(RegExp(r'[.,\-]+$'), '');
  if (t.isEmpty) return null;
  final dash = RegExp(r'^(\d[\d.,]*)-(\d{2})$').firstMatch(t);
  if (dash != null) t = '${dash[1]!.replaceAll(RegExp('[.,]'), '')}.${dash[2]}';
  if (!RegExp(r'^\d[\d.,]*$').hasMatch(t)) return null;
  final last = t.lastIndexOf(RegExp('[.,]'));
  if (last < 0) return double.parse(t);
  final after = t.length - last - 1;
  final seps = RegExp('[.,]').allMatches(t).length;
  String intPart;
  var frac = '';
  if (after == 1 || after == 2) {
    intPart = t.substring(0, last);
    frac = t.substring(last + 1);
  } else if (after == 3) {
    if (qty && seps == 1 && last <= 3) {
      intPart = t.substring(0, last);
      frac = t.substring(last + 1);
    } else {
      intPart = t;
    }
  } else {
    return null;
  }
  // Grouping: every group after the first has exactly 3 digits, one kind
  // of separator.
  final groups = intPart.split(RegExp('[.,]'));
  if (groups.length > 1) {
    if (groups.first.isEmpty || groups.first.length > 3) return null;
    if (groups.skip(1).any((g) => g.length != 3)) return null;
    final kinds = RegExp('[.,]').allMatches(intPart).map((m) => m[0]).toSet();
    if (kinds.length > 1) return null;
    if (frac.isNotEmpty && kinds.contains(t[last])) return null;
  }
  final v = double.tryParse('${groups.join()}${frac.isEmpty ? '' : '.$frac'}');
  return v;
}

/// One way to read a run of number tokens: the values and how many
/// thousand-groups were joined.
class NumberReading {
  const NumberReading(this.values, this.joins);
  final List<double> values;
  final int joins;
  @override
  String toString() => '$values/$joins';
}

final RegExp _lead = RegExp(r'^\d{1,3}$');
final RegExp _mid = RegExp(r'^\d{3}$');
final RegExp _tail = RegExp(r'^\d{3}(?:[.,]\d{1,2}|-\d{2})?$');

/// All readings of [tokens] (each a [numericToken]) as a sequence of
/// numbers: a token alone, or `\d{1,3}` followed by `\d{3}` groups joined
/// (`4 000 200 000` → `[4000, 200000]` or `[4000200000]` …). A token with
/// a leading zero (`000`, `05`) never starts a number. At most [limit]
/// readings.
List<NumberReading> numberReadings(List<String> tokens, {int limit = 400}) {
  final out = <NumberReading>[];
  void go(int i, List<double> acc, int joins) {
    if (out.length >= limit) return;
    if (i == tokens.length) {
      out.add(NumberReading(List.of(acc), joins));
      return;
    }
    final t = tokens[i];
    final leadingZero = t.length > 1 && t.startsWith('0') && !RegExp(r'^0[.,]\d').hasMatch(t);
    if (leadingZero) return;
    final single = parseAmount(t, qty: true);
    if (single != null) {
      acc.add(single);
      go(i + 1, acc, joins);
      acc.removeLast();
      // A 3-digit-decimal reading of `1,250` as money is a separate case.
      final money = parseAmount(t);
      if (money != null && money != single) {
        acc.add(money);
        go(i + 1, acc, joins);
        acc.removeLast();
      }
    }
    if (_lead.hasMatch(t)) {
      final buf = StringBuffer(t);
      for (var j = i + 1; j < tokens.length; j++) {
        final g = tokens[j];
        if (!_tail.hasMatch(g)) break;
        buf.write(' $g');
        final v = parseAmount(buf.toString());
        if (v != null) {
          acc.add(v);
          go(j + 1, acc, joins + (j - i));
          acc.removeLast();
        }
        if (!_mid.hasMatch(g)) break;
      }
    }
  }

  go(0, [], 0);
  return out;
}

/// Parses dates in [text]: `dd.mm.yyyy`, `dd/mm/yyyy`, `dd-mm-yyyy`,
/// `yyyy-mm-dd`, `dd.mm.yy` (2-digit years pivot at next year), and month
/// names in ru / uz («12 ноября 2026 г.», «12-noyabr 2026», «"03" ноябр
/// 2026 й.»). Only plausible dates: 2000 ≤ year ≤ [now].year + 1.
List<DateTime> findDates(String text, {DateTime? now}) {
  final today = now ?? DateTime.now();
  final out = <(int, DateTime)>[];
  void add(int at, int y, int m, int d) {
    if (y < 100) y += (y <= (today.year % 100) + 1) ? 2000 : 1900;
    if (y < 2000 || y > today.year + 1 || m < 1 || m > 12 || d < 1) return;
    final dt = DateTime(y, m, d);
    if (dt.month != m || dt.day != d) return;
    out.add((at, dt));
  }

  for (final m in RegExp(r'(?<!\d)(\d{1,2})[./-](\d{1,2})[./-](\d{4}|\d{2})(?!\d)').allMatches(text)) {
    add(m.start, int.parse(m[3]!), int.parse(m[2]!), int.parse(m[1]!));
  }
  for (final m in RegExp(r'(?<!\d)(\d{4})[-./](\d{1,2})[-./](\d{1,2})(?!\d)').allMatches(text)) {
    add(m.start, int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
  }
  final lower = vocabLower(text);
  for (final m in RegExp(r"""(?<!\d)["«]?(\d{1,2})["»]?[\s-]*([a-zа-яёўқғҳ']{3,})\.?[\s,]*(\d{4})(?!\d)""", unicode: true)
      .allMatches(lower)) {
    final word = m[2]!;
    int? month;
    for (final e in monthWords.entries) {
      if (word.startsWith(e.key)) {
        month = e.value;
        break;
      }
    }
    if (month != null) add(m.start, int.parse(m[3]!), month, int.parse(m[1]!));
  }
  out.sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final e in out) e.$2];
}

/// INNs (9 digits in Uzbekistan, 10/12 in Russia) after an INN label in
/// [line].
List<String> findInns(String line) => [
      for (final m in RegExp('$innLabel\\D{0,6}(\\d{9}|\\d{10}|\\d{12})(?!\\d)', caseSensitive: false, unicode: true)
          .allMatches(line))
        m[1]!,
    ];

const Map<String, String> _lookalikes = {
  'А': 'A', 'В': 'B', 'Е': 'E', 'К': 'K', 'М': 'M', 'Н': 'H', 'О': 'O', 'Р': 'P', 'С': 'C', 'Т': 'T', 'Х': 'X',
  'У': 'Y', 'Ё': 'E',
};

/// Invoice number as compared for duplicates: upper case, `№ N No #`
/// prefix and every non-alphanumeric removed, Cyrillic letters that look
/// Latin made Latin, leading zeros of an all-digit number dropped
/// (`№ 0451` = `451`, `ФК-112` = `фк 112`). Null for an empty result.
String? normalizeInvoiceNo(String? raw) {
  if (raw == null) return null;
  var t = raw.trim().toUpperCase();
  // «N», «No» are a prefix only before a dot, °, a space or a digit: the
  // N of «NK-112» or the NO of «NOV-15» is part of the number.
  t = t.replaceFirst(RegExp(r'^(?:№|#|(?:NO|N)(?:\.|°|\s+|(?=\d)))\s*'), '');
  t = t.split('').map((c) => _lookalikes[c] ?? c).join();
  t = t.replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');
  if (RegExp(r'^\d+$').hasMatch(t)) t = t.replaceFirst(RegExp('^0+(?=.)'), '');
  return t.isEmpty ? null : t;
}

/// Whether [code] (digits) is a valid EAN-8 / UPC-A / EAN-13 / GTIN-14.
bool isValidGtin(String code) {
  if (!RegExp(r'^\d+$').hasMatch(code) || ![8, 12, 13, 14].contains(code.length)) return false;
  var sum = 0;
  for (var i = 0; i < code.length - 1; i++) {
    final d = code.codeUnitAt(code.length - 2 - i) - 48;
    sum += i.isEven ? d * 3 : d;
  }
  return (10 - sum % 10) % 10 == code.codeUnitAt(code.length - 1) - 48;
}
