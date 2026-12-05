// Vocabulary of printed supplier invoices (ru, uz Latin, uz Cyrillic):
// header labels, table column names, units, legal forms, currency words.
// This is recognition data, not UI text (tool/l10n_allow.txt lists this
// file). All patterns are matched against text lower-cased by
// [vocabLower] (apostrophes unified to `'`).
library;

/// Lower case with the Uzbek apostrophes (`ʻ ʼ ‘ ’ ` ´`) unified to `'`.
String vocabLower(String s) => s.toLowerCase().replaceAll(RegExp('[ʻʼ‘’`´]'), "'");

/// Words that start the invoice number: «Накладная №», «Счёт-фактура №»,
/// «Yuk xati №», «Hisob-faktura №», «Ҳисобварақ-фактура №», «ТТН №».
const String invoiceNoLead = r"(?:товарн\w*\s+накладн\w*|накладн\w*|сч[её]т[\s-]*фактур\w*|сч[её]т|ттн|упд|"
    r"hisob[\s-]*faktura|hisobvaraq[\s-]*faktura|ҳисобварақ[\s-]*фактура|ҳисоб[\s-]*фактура|хисобварак[\s-]*фактура|"
    r"yuk\s+xati|юк\s+хати|invoice|waybill)";

/// «№», «N», «No», «N°», «#».
const String invoiceNoSign = r'(?:№|n[o°]?\.?|#)';

/// Labels before the seller's name / INN.
const List<String> sellerLabels = [
  'поставщик', 'продавец', 'грузоотправитель', 'отправитель', 'исполнитель',
  'yetkazib beruvchi', 'sotuvchi', "jo'natuvchi", 'етказиб берувчи', 'сотувчи', 'юк жўнатувчи', 'жўнатувчи',
];

/// Labels before the buyer's name / INN.
const List<String> buyerLabels = [
  'покупатель', 'грузополучатель', 'получатель', 'плательщик', 'заказчик',
  'xaridor', 'oluvchi', 'buyurtmachi', 'харидор', 'олувчи', 'юк олувчи', 'буюртмачи',
];

/// Legal forms that mark a company name.
const String legalForms = r"(?:ооо|оао|зао|пао|ао|чп|ип|сп|ук|xk|хк|ooo|mchj|мчж|yatt|ятт|aj|аж|qk|кк|dp|дп|mas'uliyati\s+cheklangan)";

/// INN labels: ИНН, INN, СТИР, STIR.
const String innLabel = r'(?:инн|inn|стир|stir|ст[иі]р)';

/// Date words: «от», «sana», «сана», «дата».
const String dateLead = r"(?:от|sana|сана|дата|date)";

/// Totals line: «Итого», «Всего», «Jami», «Жами», «Total».
final RegExp totalsLine = RegExp(r"(?:^|[\s:|])(?:итого|всего\s+к\s+оплате|всего|jami|жами|total|umumiy\s+summa)(?![\p{L}])",
    caseSensitive: false, unicode: true);

/// Lines after the table that are never goods (signatures, amounts in words).
final RegExp footerLine = RegExp(
    r"(?:сумма\s+прописью|отпустил|принял|получил|руководитель|бухгалтер|м\.п\.|rahbar|buxgalter|топширди|қабул\s+қилди|"
    r"topshirdi|qabul\s+qildi|подпись|imzo|имзо)",
    caseSensitive: false,
    unicode: true);

/// Table column roles.
enum InvoiceColumn { no, name, code, unit, qty, price, sum, vatRate, vatSum, sumWithVat }

/// Column header words (lower case) per role; the first hit wins, so the
/// longer, more specific phrases come first.
const Map<InvoiceColumn, List<String>> columnWords = {
  InvoiceColumn.sumWithVat: [
    'сумма с ндс', 'стоимость с ндс', 'всего с ндс', "qqs bilan", 'ққс билан', 'с учетом ндс', 'с учётом ндс',
    'етказиб бериш қиймати (ққс', "yetkazib berish qiymati (qqs",
  ],
  InvoiceColumn.vatSum: ['сумма ндс', 'ндс сумма', 'qqs summasi', 'qqs summa', 'ққс сумма', 'ққс суммаси'],
  InvoiceColumn.vatRate: ['ставка ндс', 'ндс ставка', 'ққс ставка', 'qqs stavka', 'qqs stavkasi', 'ставка', 'stavka'],
  InvoiceColumn.code: ['штрих', 'shtrix', 'икпу', 'mxik', 'мхик', 'ikpu', 'артикул', 'код', 'kod', 'barcode'],
  InvoiceColumn.name: [
    'наименование', 'номенклатура', 'товар', 'mahsulot', 'tovar', 'nomi', 'номи', 'маҳсулот', 'махсулот', 'хизмат',
    'xizmat', 'name',
  ],
  InvoiceColumn.unit: [
    'ед. изм', 'ед.изм', 'ед изм', 'единица', 'ед.', "o'lchov", "o'lch", 'birlik', 'ўлчов', 'улчов', 'unit',
  ],
  InvoiceColumn.qty: ['количество', 'кол-во', 'кол.', 'кол', 'miqdori', 'miqdor', 'soni', 'миқдори', 'миқдор', 'сони', 'qty'],
  InvoiceColumn.price: ['цена', 'narxi', 'narx', 'нархи', 'нарх', 'price'],
  InvoiceColumn.sum: [
    'етказиб бериш қиймати', 'yetkazib berish qiymati', 'сумма', 'стоимость', 'summasi', 'summa', 'qiymati',
    'қиймати', 'суммаси', 'amount',
  ],
  InvoiceColumn.no: ['п/п', 't/r', 'т/р'],
};

/// Unit words → app unit (`pcs kg g l m pack`); null = keep the raw word.
const Map<String, String?> unitWords = {
  'шт': 'pcs', 'шт.': 'pcs', 'штук': 'pcs', 'штука': 'pcs', 'дона': 'pcs', 'dona': 'pcs', 'ta': 'pcs', 'pcs': 'pcs',
  'кг': 'kg', 'кг.': 'kg', 'kg': 'kg', 'килограмм': 'kg',
  'г': 'g', 'гр': 'g', 'гр.': 'g', 'gr': 'g', 'g': 'g', 'грамм': 'g',
  'л': 'l', 'л.': 'l', 'l': 'l', 'lt': 'l', 'литр': 'l', 'litr': 'l',
  'м': 'm', 'м.': 'm', 'метр': 'm', 'metr': 'm',
  'уп': 'pack', 'уп.': 'pack', 'упак': 'pack', 'упак.': 'pack', 'упаковка': 'pack', 'пачка': 'pack', 'pachka': 'pack',
  'qadoq': 'pack', 'қадоқ': 'pack', 'кор': 'pack', 'кор.': 'pack', 'коробка': 'pack', 'blok': 'pack', 'блок': 'pack',
  'quti': 'pack', 'қути': 'pack',
  'пар': null, 'пара': null, 'компл': null, 'компл.': null, 'комплект': null, 'juft': null,
};

/// Currency words removed from amounts.
final RegExp currencyWords = RegExp(r"(?:сум|so'm|som|сўм|uzs|руб\.?|₽)$", caseSensitive: false, unicode: true);

/// Words that are not part of a product name for matching.
const Set<String> nameStopwords = {
  'пэт', 'pet', 'шт', 'dona', 'дона', 'уп', 'tovar', 'товар', 'ст', 'ст.', 'бут', 'бут.', 'butilka', 'бутылка',
  // phone specs: «ОЗУ 8 ГБ» = «8 GB RAM» = «8gb»
  'озу', 'ram', 'xotira', 'память', 'памяти',
};

/// Month names (ru, uz Latin, uz Cyrillic) → month number. Matched as
/// prefixes of 3+ letters.
const Map<String, int> monthWords = {
  'январ': 1, 'феврал': 2, 'март': 3, 'апрел': 4, 'мая': 5, 'май': 5, 'июн': 6, 'июл': 7, 'август': 8,
  'сентябр': 9, 'октябр': 10, 'ноябр': 11, 'декабр': 12,
  'yanvar': 1, 'fevral': 2, 'mart': 3, 'aprel': 4, 'may': 5, 'iyun': 6, 'iyul': 7, 'avgust': 8, 'sentabr': 9,
  'sentyabr': 9, 'oktabr': 10, 'oktyabr': 10, 'noyabr': 11, 'dekabr': 12,
  'сентабр': 9, 'октабр': 10,
};
