// Printed supplier invoice → [ParsedInvoice] (plan.md §4, plan_final §4).
// Pure Dart. Works on OCR text (one line per row) and on hOCR geometry
// (words re-clustered into table rows by their vertical centre: Tesseract
// splits table columns into separate blocks).
//
// The robust core is the resolution of the trailing run of numbers of a
// row (stage 6): every way to read space-separated digit groups as
// numbers, assigned to the column order of the header or to the usual
// orders, scored by qty × price = sum (and sum + VAT = total with VAT).
import 'dart:math' as math;

import '../../../../core/ocr/ocr_page.dart';
import 'invoice_model.dart';
import 'invoice_numbers.dart';
import 'invoice_vocab.dart';

/// Parses one recognized invoice page.
class InvoiceParser {
  const InvoiceParser({this.now});

  /// Clock for date plausibility (tests).
  final DateTime? now;

  ParsedInvoice parseText(String text) => parse(OcrPage.fromText(text));

  ParsedInvoice parse(OcrPage page) {
    final rows = _rows(page);
    final header = _findHeader(rows);
    final headerAt = header?.$1;
    final order = header?.$2 ?? const <InvoiceColumn>[];

    // Goods region: after the header (or from the top) to the totals line.
    final start = headerAt == null ? 0 : headerAt + header!.$3;
    var end = rows.length;
    int? totalsAt;
    for (var i = start; i < rows.length; i++) {
      if (totalsLine.hasMatch(rows[i].text)) {
        totalsAt = i;
        end = i;
        break;
      }
      if (footerLine.hasMatch(rows[i].text)) {
        end = i;
        break;
      }
    }

    final lines = <ParsedLine>[];
    final pending = <String>[];
    for (var i = start; i < end; i++) {
      final r = rows[i];
      if (headerAt == null && _isHeaderField(r.text)) continue;
      final line = _analyzeRow(r, order, strict: headerAt == null);
      if (line != null) {
        if (pending.isNotEmpty && lines.isNotEmpty) _appendName(lines.last, pending);
        pending.clear();
        lines.add(line);
      } else if (headerAt != null && lines.isNotEmpty && _isContinuation(r.text)) {
        pending.add(r.text);
      }
    }
    if (pending.isNotEmpty && lines.isNotEmpty && totalsAt != null) _appendName(lines.last, pending);

    // Header fields: rows above the table (or above the first goods line).
    final topEnd = headerAt ?? _firstGoodsRow(rows, lines) ?? (rows.length * 0.4).ceil();
    final fields = _headerFields(rows.take(math.max(topEnd, 1)).toList());

    // Totals.
    final hasVat = lines.any((l) => l.sumWithVat != null);
    double? total;
    var includesVat = false;
    double? vatTotal;
    if (totalsAt != null) {
      final sumNet = lines.fold<double>(0, (s, l) => s + (l.sum ?? (l.qty ?? 0) * (l.price ?? 0)));
      final sumVat = hasVat ? lines.fold<double>(0, (s, l) => s + (l.sumWithVat ?? l.sum ?? 0)) : null;
      final cands = _totalCandidates(rows[totalsAt]);
      if (cands.isNotEmpty) {
        double best = cands.last;
        var bestDiff = double.infinity;
        if (lines.isNotEmpty) {
          for (final c in cands) {
            for (final (target, vat) in [(sumNet, false), if (sumVat != null) (sumVat, true)]) {
              final d = (c - target).abs();
              if (d < bestDiff || (d == bestDiff && vat)) {
                bestDiff = d;
                best = c;
                includesVat = vat;
              }
            }
          }
        }
        total = best;
        if (hasVat && sumVat != null) {
          final vs = lines.fold<double>(0, (s, l) => s + (l.vatSum ?? 0));
          if (vs > 0) vatTotal = vs;
        }
      }
    }

    final warnings = <InvoiceWarning>[];
    if (lines.isEmpty && fields.number == null && fields.date == null && fields.inns.isEmpty) {
      warnings.add(const InvoiceWarning(InvoiceWarningKind.unreadable));
    } else if (lines.isEmpty) {
      warnings.add(const InvoiceWarning(InvoiceWarningKind.noLines));
    }
    if (total != null && lines.isNotEmpty) {
      final sum = includesVat
          ? lines.fold<double>(0, (s, l) => s + (l.sumWithVat ?? l.sum ?? 0))
          : lines.fold<double>(0, (s, l) => s + (l.sum ?? (l.qty ?? 0) * (l.price ?? 0)));
      final diff = total - sum;
      if (diff.abs() > math.max(total.abs() * 0.001, 1)) {
        warnings.add(InvoiceWarning(InvoiceWarningKind.totalMismatch, diff: _round2(diff)));
      }
    }

    return ParsedInvoice(
      supplierName: fields.supplierName,
      supplierInn: fields.supplierInn,
      buyerInn: fields.buyerInn,
      number: fields.number,
      date: fields.date,
      total: total,
      vatTotal: vatTotal,
      totalIncludesVat: includesVat,
      lines: lines,
      warnings: warnings,
      layout: headerAt == null
          ? InvoiceLayout.text
          : (page.hasGeometry ? InvoiceLayout.positional : InvoiceLayout.header),
    );
  }

  // ------------------------------------------------------------------ rows

  List<_Row> _rows(OcrPage page) {
    if (!page.hasGeometry) {
      return [
        for (final l in page.lines)
          if (l.words.isNotEmpty) _Row(normalizeInvoiceText(l.text), l.conf),
      ];
    }
    // Re-cluster words by vertical centre (tolerance 0.6 × median height).
    final words = [
      for (final l in page.lines)
        for (final w in l.words)
          if (w.box != null) w,
    ];
    if (words.isEmpty) return const [];
    final heights = [for (final w in words) w.box!.height]..sort();
    final tol = math.max(2.0, heights[heights.length ~/ 2] * 0.6);
    words.sort((a, b) => a.box!.cy.compareTo(b.box!.cy));
    final clusters = <List<OcrWord>>[];
    final centres = <double>[];
    for (final w in words) {
      if (clusters.isNotEmpty && (w.box!.cy - centres.last).abs() <= tol) {
        clusters.last.add(w);
        final n = clusters.last.length;
        centres[centres.length - 1] = centres.last + (w.box!.cy - centres.last) / n;
      } else {
        clusters.add([w]);
        centres.add(w.box!.cy);
      }
    }
    return [
      for (final c in clusters)
        () {
          c.sort((a, b) => a.box!.x0.compareTo(b.box!.x0));
          final line = OcrLine(c);
          return _Row(normalizeInvoiceText(line.text), line.conf);
        }(),
    ];
  }

  // ---------------------------------------------------------------- header

  /// Header row: index, the column roles in printed order, rows used (1–2).
  (int, List<InvoiceColumn>, int)? _findHeader(List<_Row> rows) {
    for (var i = 0; i < rows.length; i++) {
      final one = _columnsOf(rows[i].text);
      if (one.length >= 3 || (one.length >= 2 && _hasNumericRole(one))) {
        // A 2-line header: the next row adds roles and has no amounts.
        if (i + 1 < rows.length) {
          final next = _columnsOf(rows[i + 1].text);
          if (next.isNotEmpty && !RegExp(r'\d{2,}').hasMatch(rows[i + 1].text)) {
            final both = _columnsOf('${rows[i].text} ${rows[i + 1].text}');
            if (both.length > one.length) return (i, both, 2);
          }
        }
        return (i, one, 1);
      }
    }
    return null;
  }

  bool _hasNumericRole(List<InvoiceColumn> cols) =>
      cols.any((c) => c == InvoiceColumn.qty || c == InvoiceColumn.price || c == InvoiceColumn.sum);

  /// Column roles named in [text], in their printed order.
  List<InvoiceColumn> _columnsOf(String text) {
    final lower = vocabLower(text);
    if (RegExp(r'\d{3,}').hasMatch(lower.replaceAll(RegExp(r'\(\d+\)'), ''))) {
      // A goods row with a word like «товар» is not a header.
      final digits = RegExp(r'\d').allMatches(lower).length;
      if (digits > 6) return const [];
    }
    final claimed = List<bool>.filled(lower.length, false);
    final found = <(int, InvoiceColumn)>[];
    for (final e in columnWords.entries) {
      var hit = -1;
      for (final w in e.value) {
        var from = 0;
        while (true) {
          final at = lower.indexOf(w, from);
          if (at < 0) break;
          from = at + 1;
          final before = at == 0 ? ' ' : lower[at - 1];
          if (RegExp(r'[\p{L}]', unicode: true).hasMatch(before)) continue;
          if (claimed.sublist(at, at + w.length).any((c) => c)) continue;
          // «кол» / «код» etc. must end a word (not «колбаса»).
          final afterAt = at + w.length;
          if (w.length <= 4 &&
              !w.endsWith('.') &&
              afterAt < lower.length &&
              RegExp(r'[\p{L}]', unicode: true).hasMatch(lower[afterAt]) &&
              !(w == 'кол' && lower.startsWith('кол-', at))) {
            continue;
          }
          for (var k = at; k < afterAt; k++) {
            claimed[k] = true;
          }
          hit = at;
          break;
        }
        if (hit >= 0) break;
      }
      if (hit >= 0) found.add((hit, e.key));
    }
    // «Жами» as a column (UZ hisob-faktura) = total with VAT.
    final jami = RegExp(r'(?:^|\s)(жами|jami|всего)(?:\s|$)').firstMatch(lower);
    if (jami != null && found.length >= 2 && !found.any((f) => f.$2 == InvoiceColumn.sumWithVat)) {
      found.add((jami.start, InvoiceColumn.sumWithVat));
    }
    found.sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final f in found) f.$2];
  }

  bool _isHeaderField(String text) {
    final lower = vocabLower(text);
    return RegExp(invoiceNoLead, unicode: true).hasMatch(lower) ||
        RegExp(innLabel, unicode: true).hasMatch(lower) ||
        sellerLabels.any(lower.contains) ||
        buyerLabels.any(lower.contains);
  }

  int? _firstGoodsRow(List<_Row> rows, List<ParsedLine> lines) {
    if (lines.isEmpty) return null;
    final first = lines.first.rawText;
    final i = rows.indexWhere((r) => r.text == first);
    return i < 0 ? null : i;
  }

  _Fields _headerFields(List<_Row> rows) {
    final f = _Fields();
    String? party; // 'seller' | 'buyer'
    for (final r in rows) {
      final text = r.text;
      final lower = vocabLower(text);
      // Invoice number (first one only).
      if (f.number == null) {
        final m = RegExp('$invoiceNoLead[^\\n№#]{0,24}?$invoiceNoSign\\s*([\\p{L}\\d][\\p{L}\\d\\-/.]{0,30})',
                caseSensitive: false, unicode: true)
            .firstMatch(text);
        var no = m?.group(1);
        if (no == null &&
            !RegExp(r'договор|доверенност|shartnoma|ishonchnoma|шартнома|ишончнома', unicode: true).hasMatch(lower)) {
          no = RegExp(r'№\s*([\p{L}\d][\p{L}\d\-/.]{0,30})', unicode: true).firstMatch(text)?.group(1);
        }
        if (no != null) {
          no = no.replaceAll(RegExp(r'[.\-/]+$'), '');
          if (RegExp(r'\d').hasMatch(no)) {
            f.number = no;
            final d = findDates(text.substring(text.indexOf(no)), now: now);
            if (d.isNotEmpty) f.date = d.first;
          }
        }
      }
      if (f.date == null) {
        final d = findDates(text, now: now);
        if (d.isNotEmpty) f.date = d.first;
      }
      // Parties: labels in this row, INNs to the nearest label before them.
      final labels = <(int, String)>[
        for (final w in sellerLabels)
          for (final m in RegExp(RegExp.escape(w)).allMatches(lower)) (m.start, 'seller'),
        for (final w in buyerLabels)
          for (final m in RegExp(RegExp.escape(w)).allMatches(lower)) (m.start, 'buyer'),
      ]..sort((a, b) => a.$1.compareTo(b.$1));
      // «получатель» inside «грузополучатель» etc.: keep the first label at
      // a position.
      for (final m in RegExp('$innLabel\\D{0,6}(\\d{9}|\\d{10}|\\d{12})(?!\\d)', caseSensitive: false, unicode: true)
          .allMatches(text)) {
        final inn = m.group(1)!;
        f.inns.add(inn);
        var who = party;
        for (final l in labels) {
          if (l.$1 <= m.start) who = l.$2;
        }
        if (who == 'buyer') {
          f.buyerInn ??= inn;
        } else if (who == 'seller' || f.supplierInn == null) {
          if (who == 'seller' || party == null) f.supplierInn ??= inn;
        }
      }
      // Seller name: rest of the label line.
      for (final l in labels) {
        if (l.$2 != 'seller' || f.supplierName != null) continue;
        var rest = text.substring(math.min(text.length, l.$1));
        rest = rest.replaceFirst(RegExp(r'^[^\s:]+(?:\s+beruvchi|\s+берувчи)?\s*:?\s*', unicode: true), '');
        rest = rest.split(RegExp('(?:$innLabel|адрес|manzil|манзил|р/с|тел\\.?|${buyerLabels.join('|')})',
            caseSensitive: false, unicode: true)).first;
        final name = _cleanName(rest);
        if (name != null && RegExp(r'\p{L}{2,}', unicode: true).hasMatch(name)) f.supplierName = name;
      }
      if (labels.isNotEmpty) party = labels.last.$2;
    }
    // No label: the first line with a legal form that is not the buyer's.
    if (f.supplierName == null) {
      String? who;
      for (final r in rows) {
        final lower = vocabLower(r.text);
        if (buyerLabels.any(lower.contains)) who = 'buyer';
        if (sellerLabels.any(lower.contains)) who = 'seller';
        if (who == 'buyer') continue;
        final m = RegExp('(?:^|[\\s"«])$legalForms(?:[\\s"».,]|\$)', unicode: true).firstMatch(lower);
        if (m == null) continue;
        final name = _cleanName(r.text.split(RegExp(innLabel, caseSensitive: false, unicode: true)).first);
        if (name != null) {
          f.supplierName = name;
          break;
        }
      }
    }
    return f;
  }

  String? _cleanName(String s) {
    final t = s
        .replaceAll(RegExp(r'[,;:]+\s*$'), '')
        .replaceAll(RegExp(r'\s{2,}'), ' ')
        .trim();
    return t.isEmpty ? null : t;
  }

  // ------------------------------------------------------------------ goods

  bool _isContinuation(String text) {
    if (totalsLine.hasMatch(text) || footerLine.hasMatch(text)) return false;
    if (text.length > 70) return false;
    return RegExp(r'\p{L}', unicode: true).hasMatch(text);
  }

  void _appendName(ParsedLine line, List<String> more) {
    line.name = '${line.name} ${more.join(' ')}'.trim();
    line.flags.add(LineFlag.wrapped);
  }

  /// Total line: every amount the trailing numbers can be read as.
  List<double> _totalCandidates(_Row r) {
    final toks = _tokens(r.text);
    final nums = <String>[];
    for (var i = toks.length - 1; i >= 0; i--) {
      final t = toks[i];
      if (numericToken.hasMatch(t)) {
        nums.insert(0, t);
      } else if (nums.isNotEmpty) {
        break;
      }
    }
    final out = <double>{};
    for (final rd in numberReadings(nums)) {
      out.addAll(rd.values);
    }
    return out.toList()..sort();
  }

  /// Words of a row without punctuation-only tokens, the `x`/`=` of
  /// «qty x price = sum», brackets and trailing `:`/`;`.
  List<String> _tokens(String text) {
    final out = <String>[];
    for (var t in text.split(' ')) {
      t = t.replaceAll(RegExp(r'^[(\[]+|[)\]]+$'), '').replaceAll(RegExp(r'[:;]+$'), '');
      if (t.isEmpty || RegExp(r'^[\-.,=*×/]+$').hasMatch(t)) continue;
      if (t == 'x' || t == 'X' || t == 'х' || t == 'Х') continue;
      out.add(t);
    }
    return out;
  }

  bool _isCurrency(String t) => RegExp(r"^(?:сум|so'm|som|сўм|uzs|руб\.?)$", caseSensitive: false).hasMatch(t);

  /// One goods line, or null when the row is not one (fewer than two
  /// numbers, no name). [strict] (no header): the numbers must agree.
  ParsedLine? _analyzeRow(_Row r, List<InvoiceColumn> order, {required bool strict}) {
    final raw = r.text;
    var toks = _tokens(raw).where((t) => !_isCurrency(t)).toList();
    if (toks.length < 3) return null;
    // Row number «1», «1.», «1)» before a word.
    if (RegExp(r'^\d{1,3}[.)]?$').hasMatch(toks[0]) &&
        !numericToken.hasMatch(toks[1]) &&
        !unitWords.containsKey(toks[1].toLowerCase())) {
      toks = toks.sublist(1);
    }
    final kinds = [for (final t in toks) _kind(t)];
    // Trailing run of numbers, percents, units and codes.
    var tail = toks.length;
    while (tail > 0 && kinds[tail - 1] != _K.word) {
      tail--;
    }
    if (tail == toks.length) return null;

    final headerNumeric = [
      for (final c in order)
        if (c == InvoiceColumn.qty ||
            c == InvoiceColumn.price ||
            c == InvoiceColumn.sum ||
            c == InvoiceColumn.vatRate ||
            c == InvoiceColumn.vatSum ||
            c == InvoiceColumn.sumWithVat)
          c,
    ];

    _Best? best;
    for (var s = tail; s < toks.length; s++) {
      if (kinds[s] != _K.num) continue;
      final nums = <String>[];
      double? rate;
      for (var k = s; k < toks.length; k++) {
        if (kinds[k] == _K.num) nums.add(toks[k]);
        if (kinds[k] == _K.pct) rate = parseAmount(toks[k].replaceAll('%', ''));
      }
      if (nums.length < 2) continue;
      final patterns = <(List<InvoiceColumn>, bool)>[
        if (headerNumeric.isNotEmpty) (headerNumeric.where((c) => rate == null || c != InvoiceColumn.vatRate).toList(), true),
        ..._defaultPatterns.map((p) => (p, false)),
      ];
      for (final rd in numberReadings(nums)) {
        for (final (p, fromHeader) in patterns) {
          if (p.length != rd.values.length) continue;
          final score = _score(p, rd, fromHeader);
          if (best == null || score > best.score + 1e-9) {
            best = _Best(score, s, p, rd, rate);
          }
        }
      }
    }
    if (best == null) return null;
    final v = <InvoiceColumn, double>{
      for (var i = 0; i < best.pattern.length; i++) best.pattern[i]: best.reading.values[i],
    };
    final q = v[InvoiceColumn.qty];
    final p = v[InvoiceColumn.price];
    final sum = v[InvoiceColumn.sum];
    final arithmetic = (q != null && p != null && sum != null)
        ? (_agrees(q * p, sum) ? LineArithmetic.ok : LineArithmetic.mismatch)
        : LineArithmetic.partial;
    if (strict && arithmetic != LineArithmetic.ok) return null;

    // Name: words before the numbers, without a unit word right before
    // them and without codes.
    final nameToks = toks.sublist(0, best.start).toList();
    String? unitRaw;
    for (var k = best.start; k < toks.length; k++) {
      if (kinds[k] == _K.unit) unitRaw ??= toks[k];
    }
    // Codes (barcode, ИКПУ) out of the name first.
    String? code, barcode;
    final keep = <String>[];
    for (final t in nameToks) {
      final digits = t.replaceAll(RegExp(r'\D'), '');
      if (digits.length == t.length && digits.length >= 8) {
        if (isValidGtin(digits)) {
          barcode ??= digits;
          continue;
        }
        if (digits.length >= 15) {
          code ??= digits;
          continue;
        }
      }
      keep.add(t);
    }
    for (var k = best.start; k < toks.length; k++) {
      if (kinds[k] == _K.code) {
        final d = toks[k];
        if (isValidGtin(d) && d.length != 17) {
          barcode ??= d;
        } else {
          code ??= d;
        }
      }
    }
    // One unit word right before the numbers is the unit column, unless a
    // number precedes it (a size: «1 кг», «0,5 л»).
    if (keep.length >= 2 &&
        unitWords.containsKey(keep.last.toLowerCase()) &&
        !numericToken.hasMatch(keep[keep.length - 2])) {
      unitRaw ??= keep.last;
      keep.removeLast();
    }
    final name = keep.join(' ').replaceAll(RegExp(r'^[\-–—.,:;]+|[\-–—,:;]+$'), '').trim();
    if (!RegExp(r'\p{L}{2,}', unicode: true).hasMatch(name) && barcode == null && code == null) return null;
    final unit = unitRaw == null ? null : unitWords[unitRaw.toLowerCase()];
    final line = ParsedLine(
      rawText: raw,
      name: name,
      code: code,
      barcode: barcode,
      qty: q,
      unit: unit,
      unitRaw: unitRaw,
      price: p,
      sum: sum,
      vatRate: best.rate ?? v[InvoiceColumn.vatRate],
      vatSum: v[InvoiceColumn.vatSum],
      sumWithVat: v[InvoiceColumn.sumWithVat],
      ocrConf: r.conf,
      arithmetic: arithmetic,
    );
    // Only two numbers: fill the third when the column order says which.
    if (line.sum == null && q != null && p != null) line.sum = _round2(q * p);
    if (line.price == null && q != null && q > 0 && sum != null) line.price = _round2(sum / q);
    if (arithmetic == LineArithmetic.mismatch) line.flags.add(LineFlag.arithmetic);
    if (r.conf < 0.6) line.flags.add(LineFlag.lowConfidence);
    return line;
  }

  static const _defaultPatterns = <List<InvoiceColumn>>[
    [InvoiceColumn.qty, InvoiceColumn.price, InvoiceColumn.sum],
    [InvoiceColumn.price, InvoiceColumn.qty, InvoiceColumn.sum],
    [InvoiceColumn.qty, InvoiceColumn.price, InvoiceColumn.sum, InvoiceColumn.vatSum, InvoiceColumn.sumWithVat],
    [InvoiceColumn.price, InvoiceColumn.qty, InvoiceColumn.sum, InvoiceColumn.vatSum, InvoiceColumn.sumWithVat],
    [InvoiceColumn.qty, InvoiceColumn.price, InvoiceColumn.sum, InvoiceColumn.sumWithVat],
    [InvoiceColumn.qty, InvoiceColumn.price],
    [InvoiceColumn.qty, InvoiceColumn.sum],
  ];

  double _score(List<InvoiceColumn> p, NumberReading rd, bool fromHeader) {
    final v = <InvoiceColumn, double>{for (var i = 0; i < p.length; i++) p[i]: rd.values[i]};
    var s = 0.0;
    final q = v[InvoiceColumn.qty], pr = v[InvoiceColumn.price], sum = v[InvoiceColumn.sum];
    if (q != null && pr != null && sum != null && _agrees(q * pr, sum)) s += 3;
    final vs = v[InvoiceColumn.vatSum], wv = v[InvoiceColumn.sumWithVat];
    if (sum != null && wv != null) {
      if (_agrees(sum + (vs ?? 0), wv)) {
        s += vs == null ? 1 : 2;
      } else {
        s -= 1;
      }
    }
    final rate = v[InvoiceColumn.vatRate];
    if (rate != null && (rate < 0 || rate > 30)) s -= 2;
    if (q != null) {
      if (q > 0 && q <= 1e5) {
        s += 1;
        if (q == q.roundToDouble()) s += 0.3;
      } else {
        s -= 2;
      }
    }
    if (pr != null && pr <= 0) s -= 1;
    if (sum != null && sum <= 0) s -= 1;
    // A price below the quantity with a sum is unusual but possible; a
    // qty above the price is a weak hint of swapped columns.
    if (q != null && pr != null && q > pr && pr < 50) s -= 0.2;
    s += 0.5 / (1 + rd.joins);
    if (fromHeader) s += 1;
    s += 0.05 * rd.values.length;
    return s;
  }

  bool _agrees(double a, double b) => (a - b).abs() <= math.max(b.abs() * 0.01, 1.0);

  _K _kind(String t) {
    if (percentToken.hasMatch(t)) return _K.pct;
    if (RegExp(r'^\d{15,20}$').hasMatch(t)) return _K.code;
    if (RegExp(r'^\d{12,14}$').hasMatch(t) && isValidGtin(t)) return _K.code;
    if (numericToken.hasMatch(t)) return _K.num;
    if (unitWords.containsKey(t.toLowerCase())) return _K.unit;
    if (t == '%') return _K.pct;
    return _K.word;
  }
}

double _round2(double v) => (v * 100).roundToDouble() / 100;

enum _K { word, num, pct, unit, code }

class _Row {
  const _Row(this.text, this.conf);
  final String text;
  final double conf;
}

class _Best {
  _Best(this.score, this.start, this.pattern, this.reading, this.rate);
  final double score;
  final int start;
  final List<InvoiceColumn> pattern;
  final NumberReading reading;
  final double? rate;
}

class _Fields {
  String? supplierName;
  String? supplierInn;
  String? buyerInn;
  String? number;
  DateTime? date;
  final List<String> inns = [];
}
