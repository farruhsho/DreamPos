/// hOCR (Tesseract `GetHOCRText`) to [OcrPage] (pure Dart, regex based).
///
/// Reads `ocr_line` / `ocrx_line`-like spans (`ocr_line`, `ocr_caption`,
/// `ocr_header`, `ocr_textfloat`) and their `ocrx_word` spans with
/// `title="bbox x0 y0 x1 y1; x_wconf N"`. HTML entities are decoded; inner
/// tags (`<strong>`, `<em>`) are dropped.
library;

import 'ocr_page.dart';

final RegExp _lineSpan = RegExp(
  r"""<span[^>]*class=['"](?:ocr_line|ocr_caption|ocr_header|ocr_textfloat)['"][^>]*>""",
);
final RegExp _wordSpan = RegExp(
  r"""<span[^>]*class=['"]ocrx_word['"][^>]*title=['"]([^'"]*)['"][^>]*>(.*?)</span>""",
  dotAll: true,
);
final RegExp _title = RegExp(r"""title=['"]([^'"]*)['"]""");
final RegExp _bbox = RegExp(r'bbox\s+(-?\d+)\s+(-?\d+)\s+(-?\d+)\s+(-?\d+)');
final RegExp _wconf = RegExp(r'x_wconf\s+(\d+(?:\.\d+)?)');
final RegExp _tag = RegExp(r'<[^>]+>');

/// Parses [hocr]. Text outside any line span is ignored; an empty or
/// non-hOCR input gives an empty page.
OcrPage parseHocr(String hocr) {
  final starts = _lineSpan.allMatches(hocr).toList();
  final lines = <OcrLine>[];
  for (var i = 0; i < starts.length; i++) {
    final m = starts[i];
    final end = i + 1 < starts.length ? starts[i + 1].start : hocr.length;
    final body = hocr.substring(m.end, end);
    final words = <OcrWord>[];
    for (final w in _wordSpan.allMatches(body)) {
      final text = decodeEntities(w.group(2)!.replaceAll(_tag, '')).trim();
      if (text.isEmpty) continue;
      words.add(OcrWord(text, box: _boxOf(w.group(1)!), conf: _confOf(w.group(1)!)));
    }
    if (words.isEmpty) continue;
    final t = _title.firstMatch(m.group(0)!);
    var box = t == null ? null : _boxOf(t.group(1)!);
    if (box == null) {
      for (final w in words) {
        if (w.box != null) box = box == null ? w.box : box.union(w.box!);
      }
    }
    lines.add(OcrLine(words, box: box));
  }
  return OcrPage(lines, hasGeometry: lines.any((l) => l.words.any((w) => w.box != null)));
}

OcrBox? _boxOf(String title) {
  final b = _bbox.firstMatch(title);
  if (b == null) return null;
  return OcrBox(int.parse(b.group(1)!), int.parse(b.group(2)!), int.parse(b.group(3)!), int.parse(b.group(4)!));
}

double _confOf(String title) {
  final c = _wconf.firstMatch(title);
  if (c == null) return 1;
  final v = double.parse(c.group(1)!) / 100;
  return v.clamp(0, 1).toDouble();
}

/// Decodes the HTML entities Tesseract writes (`&amp; &lt; &gt; &quot;
/// &#39; &apos;`, numeric `&#NNN;` / `&#xHH;`).
String decodeEntities(String s) => s.replaceAllMapped(RegExp(r'&(#x[0-9a-fA-F]+|#\d+|amp|lt|gt|quot|apos);'), (m) {
      final e = m.group(1)!;
      switch (e) {
        case 'amp':
          return '&';
        case 'lt':
          return '<';
        case 'gt':
          return '>';
        case 'quot':
          return '"';
        case 'apos':
          return "'";
      }
      final code = e.startsWith('#x') ? int.tryParse(e.substring(2), radix: 16) : int.tryParse(e.substring(1));
      return code == null ? m.group(0)! : String.fromCharCode(code);
    });
