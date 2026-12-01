/// Recognized text of one page (pure Dart, no Flutter): what the OCR engine
/// returned, with word geometry when it gave hOCR ([parseHocr]) and without
/// it in text mode ([OcrPage.fromText]). The invoice parser of M07
/// (lib/modules/m07_purchasing/domain/invoice/) reads only these models
/// (plan_final G20).
library;

/// Axis-aligned box in image pixels.
class OcrBox {
  const OcrBox(this.x0, this.y0, this.x1, this.y1);
  final int x0;
  final int y0;
  final int x1;
  final int y1;

  int get width => x1 - x0;
  int get height => y1 - y0;
  double get cx => (x0 + x1) / 2;
  double get cy => (y0 + y1) / 2;

  OcrBox union(OcrBox o) => OcrBox(
        x0 < o.x0 ? x0 : o.x0,
        y0 < o.y0 ? y0 : o.y0,
        x1 > o.x1 ? x1 : o.x1,
        y1 > o.y1 ? y1 : o.y1,
      );

  @override
  String toString() => '[$x0,$y0,$x1,$y1]';
}

/// One recognized word; [conf] is 0..1 (1 when the engine gave none).
class OcrWord {
  const OcrWord(this.text, {this.box, this.conf = 1});
  final String text;
  final OcrBox? box;
  final double conf;

  @override
  String toString() => text;
}

/// One line of words, left to right.
class OcrLine {
  const OcrLine(this.words, {this.box});
  final List<OcrWord> words;
  final OcrBox? box;

  String get text => words.map((w) => w.text).join(' ');

  /// Mean word confidence (1 for an empty line).
  double get conf {
    if (words.isEmpty) return 1;
    var s = 0.0;
    for (final w in words) {
      s += w.conf;
    }
    return s / words.length;
  }

  @override
  String toString() => text;
}

/// A recognized page: [lines] top to bottom and the plain [text].
class OcrPage {
  const OcrPage(this.lines, {this.hasGeometry = false});

  /// Text mode: one [OcrLine] per non-empty line, words split on spaces,
  /// no geometry.
  factory OcrPage.fromText(String text) => OcrPage([
        for (final raw in text.split(RegExp(r'\r?\n')))
          if (raw.trim().isNotEmpty)
            OcrLine([
              for (final w in raw.trim().split(RegExp(r'[ \t]+'))) OcrWord(w),
            ]),
      ]);

  final List<OcrLine> lines;

  /// Whether the words carry boxes (hOCR), so table columns can be found
  /// by position.
  final bool hasGeometry;

  String get text => lines.map((l) => l.text).join('\n');

  bool get isEmpty => lines.every((l) => l.words.isEmpty);
}
