import 'package:dreampos/core/ocr/hocr.dart';
import 'package:dreampos/core/ocr/ocr_page.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Tesseract hOCR → lines, words, boxes, confidences', () {
    const hocr = '''
<div class='ocr_page' id='page_1' title='image "x.png"; bbox 0 0 2480 3508; ppageno 0'>
 <div class='ocr_carea' id='block_1_1' title="bbox 100 90 900 140">
  <p class='ocr_par' id='par_1_1' lang='rus' title="bbox 100 90 900 140">
   <span class='ocr_line' id='line_1_1' title="bbox 100 90 900 140; baseline 0 -8; x_size 40; x_descenders 8; x_ascenders 10">
    <span class='ocrx_word' id='word_1_1' title='bbox 100 95 300 135; x_wconf 96'>Накладная</span>
    <span class='ocrx_word' id='word_1_2' title='bbox 310 95 330 135; x_wconf 91'>№</span>
    <span class='ocrx_word' id='word_1_3' title='bbox 340 95 420 135; x_wconf 47'><strong>0451</strong></span>
   </span>
   <span class='ocr_line' id='line_1_2' title="bbox 100 150 900 190">
    <span class='ocrx_word' id='word_1_4' title='bbox 100 150 400 190; x_wconf 88'>&quot;Барака&amp;Ко&quot;</span>
    <span class='ocrx_word' id='word_1_5' title='bbox 410 150 420 190; x_wconf 10'> </span>
   </span>
  </p>
 </div>
</div>''';
    final page = parseHocr(hocr);
    expect(page.hasGeometry, isTrue);
    expect(page.lines, hasLength(2));
    expect(page.lines[0].text, 'Накладная № 0451');
    expect(page.lines[0].box.toString(), '[100,90,900,140]');
    expect(page.lines[0].words[2].conf, closeTo(0.47, 1e-9));
    expect(page.lines[0].words[0].box!.cx, 200);
    expect(page.lines[1].text, '"Барака&Ко"', reason: 'entities decoded, empty words dropped');
    expect(page.text, 'Накладная № 0451\n"Барака&Ко"');
  });

  test('not hOCR / empty → empty page; text mode has no geometry', () {
    expect(parseHocr('').isEmpty, isTrue);
    expect(parseHocr('plain text').lines, isEmpty);
    final t = OcrPage.fromText('a  b\n\n c ');
    expect(t.hasGeometry, isFalse);
    expect(t.lines.map((l) => l.text), ['a b', 'c']);
  });
}
