// Synthetic OCR texts of typical printed invoices (ru, uz Latin, uz
// Cyrillic), shaped like Tesseract text output: columns separated by
// spaces, OCR noise where noted. Used by invoice_parser_test.dart.

/// RU ТОРГ-12 style; line 2 wraps onto a second line.
const ruTorg12 = '''
ТОВАРНАЯ НАКЛАДНАЯ № 0451 от 14.11.2026
Поставщик: ООО "Барака Савдо" ИНН 305123456
Покупатель: ЧП "Dream Market" ИНН 301112223
№ Наименование товара Ед. Кол-во Цена Сумма
1 Кока-Кола 1,5 л ПЭТ шт 24 12 500,00 300 000,00
2 Масло подсолнечное "Олейна" шт 12 28 900,00 346 800,00
1 л рафинированное
Итого: 646 800,00
Отпустил ____________ Получил ____________
''';

/// RU счёт-фактура with VAT columns (rate, VAT sum, total with VAT).
const ruVatInvoice = '''
СЧЕТ-ФАКТУРА № СФ-2026/118 от 2 ноября 2026 г.
Продавец: ООО «Оптовик Плюс» ИНН 207654321
Покупатель: ИП Каримов ИНН 512345678
№ п/п Наименование Ед.изм Кол-во Цена Стоимость Ставка НДС Сумма НДС Сумма с НДС
1 Сахар-песок 1 кг кг 50 13 000,00 650 000,00 12% 78 000,00 728 000,00
2 Мука в/с 2 кг уп 20 21 500,00 430 000,00 12% 51 600,00 481 600,00
Итого: 1 080 000,00 129 600,00 1 209 600,00
''';

/// UZ Latin «yuk xati»: amounts without decimals, thousands by spaces.
const uzLatinWaybill = '''
YUK XATI № 45 sana: 03.11.2026
Yetkazib beruvchi: "Toshkent Non" MChJ STIR 302998877
Oluvchi: "Dream Market" XK STIR 301112223
T/r Mahsulot nomi O'lchov birligi Miqdori Narxi Summasi
1 Non "Patir" dona 50 4 000 200 000
2 Shakar 1kg qadoq 10 14500 145 000
Jami: 345 000 so'm
''';

/// UZ Cyrillic hisob-faktura (soliq/Didox export): ИКПУ, VAT columns.
const uzCyrInvoice = '''
ҲИСОБВАРАҚ-ФАКТУРА № ФК-112 12.11.2026 й.
Етказиб берувчи: "Сут Савдо" МЧЖ СТИР 303456789
Харидор: "Dream Market" ХК СТИР 301112223
№ Товар номи ИКПУ Ўлчов бирлиги Миқдори Нархи Етказиб бериш қиймати ҚҚС ставка ҚҚС сумма Жами
1 Сут 3,2% 1л 10201001001000000 дона 30 9 800,00 294 000,00 12% 35 280,00 329 280,00
2 Қатиқ 0,5л 10201002001000000 дона 20 7 500,00 150 000,00 12% 18 000,00 168 000,00
Жами: 444 000,00 53 280,00 497 280,00
''';

/// Price before quantity in the header.
const ruSwappedColumns = '''
Накладная № 77 от 20.11.2026
Поставщик: ООО "Чой Уйи"
Наименование Цена Кол-во Сумма
Чай зелёный 100 г 15 000 10 150 000
Чай чёрный "Ахмад" 25 пак 22 000 6 132 000
Итого 282 000
''';

/// OCR noise: O for 0, l for 1, glued units, a lost space in a number.
const ruOcrNoise = '''
Накладная № l02 от 21.11.2026
Поставщик: ООО "Водолей"
Наименование Кол-во Цена Сумма
Вода "Hydrolife" 0,5 л 10шт 2 50O 25 00O
Вода "Hydrolife" 1,5 л 6шт 4 OOO 24 000
Итого 49 000
''';

/// Long names wrapped over two and three lines.
const ruWrapped = '''
Накладная № 9 от 05.11.2026
Поставщик: ИП Расулов
№ Наименование Кол-во Цена Сумма
1 Шоколад молочный "Alpen Gold" 6 9 000 54 000
с цельным фундуком
90 г
2 Печенье "Юбилейное" 10 6 500 65 000
Итого 119 000
''';

/// No header: a till-like slip with «qty x price = sum» lines.
const noHeaderSlip = '''
ООО "Мини Опт" ИНН 309876543
Чек № 5521 22.11.2026
Пепси 1 л 12 x 9 000 = 108 000
Фанта 1 л 6 x 9 000 = 54 000
Телефон +998 90 123 45 67
Итого 162 000
''';

/// The printed total does not match the lines (one line misread).
const ruTotalMismatch = '''
Накладная № 310 от 10.11.2026
Поставщик: ООО "Барака Савдо" ИНН 305123456
Наименование Кол-во Цена Сумма
Сок "Rich" яблоко 1 л 12 18 000 216 000
Сок "Rich" вишня 1 л 12 18 000 216 000
Итого: 450 000
''';

/// A photo of something that is not an invoice (or empty).
const garbagePage = '''
~ . ,
| | ;
''';

/// A page photographed sideways: Tesseract reads rotated glyphs as noise.
const rotatedPage = '''
ʻ ı ı ɐ ɥ ʞ
ɯ ɐ ʍ ı ɔ
' : , ı ı ʞ ı ɔ
o ɟ ɯ ɐ
''';

/// Same product on two lines (D3): merged after matching.
const ruDuplicateLines = '''
Накладная № 15 от 25.11.2026
Поставщик: ООО "Барака Савдо"
Наименование Кол-во Цена Сумма
Кока-Кола 1,5 л 12 12 500 150 000
Фанта 1,5 л 6 12 000 72 000
Кока-Кола 1,5 л 12 12 500 150 000
Итого 372 000
''';
