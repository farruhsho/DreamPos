// Names of the rows the v7 -> v8 migration (and a new organization, OrgFactory)
// creates without a source row: the main branch, the sales floor, the transit
// warehouse and the default register (DB §4.2). They are stored data, not UI
// text: chosen by the organization's document language (`receipt_locale`,
// the same on every register of a shop), never by the UI language of the
// device, so two registers create identical rows (DB §4.1 п. 4).
//
// Frozen: changing a name would make two builds create different rows.

/// Document languages of DreamPOS (D-024).
const seedLocales = ['ru', 'uz', 'ky', 'en'];

/// Seed row names of one document language.
final class SeedNames {
  const SeedNames({required this.branch, required this.salesFloor, required this.transit, required this.register});

  final String branch;
  final String salesFloor;
  final String transit;
  final String register;
}

const _names = <String, SeedNames>{
  'ru': SeedNames(
    branch: 'Основной', // l10n-ignore: stored seed name
    salesFloor: 'Торговый зал', // l10n-ignore: stored seed name
    transit: 'В пути', // l10n-ignore: stored seed name
    register: 'Касса 1', // l10n-ignore: stored seed name
  ),
  'uz': SeedNames(branch: 'Asosiy', salesFloor: 'Savdo zali', transit: "Yo'lda", register: 'Kassa 1'),
  'ky': SeedNames(
    branch: 'Негизги', // l10n-ignore: stored seed name
    salesFloor: 'Соода залы', // l10n-ignore: stored seed name
    transit: 'Жолдо', // l10n-ignore: stored seed name
    register: 'Касса 1', // l10n-ignore: stored seed name
  ),
  'en': SeedNames(branch: 'Main', salesFloor: 'Sales floor', transit: 'In transit', register: 'Register 1'),
};

/// Seed names for the document language [locale] (`ru` for an unknown one).
SeedNames seedNamesFor(String? locale) => _names[locale] ?? _names['ru']!;

/// Name of an organization without `store_name`.
const seedOrgName = 'DreamPOS';

/// Stored names of the role templates (DB §3.2.2: «шаблоны — из ARB по
/// `template_code`, хранится русское»; the UI shows the ARB name of the code).
const roleTemplateSeedNames = <String, String>{
  'owner': 'Владелец', // l10n-ignore: stored seed name
  'admin': 'Администратор', // l10n-ignore: stored seed name
  'branch_manager': 'Управляющий филиалом', // l10n-ignore: stored seed name
  'senior_cashier': 'Старший кассир', // l10n-ignore: stored seed name
  'cashier': 'Кассир', // l10n-ignore: stored seed name
  'sales_consultant': 'Продавец-консультант', // l10n-ignore: stored seed name
  'storekeeper': 'Кладовщик', // l10n-ignore: stored seed name
  'accountant': 'Бухгалтер', // l10n-ignore: stored seed name
};

/// Stored names of the migration roles «… (как в DreamPOS 1.x)» (UR §10.4 п. 3)
/// by v7 role.
const legacyRoleSeedNames = <String, String>{
  'manager': 'Менеджер (как в DreamPOS 1.x)', // l10n-ignore: stored seed name
  'cashier': 'Кассир (как в DreamPOS 1.x)', // l10n-ignore: stored seed name
  'storekeeper': 'Кладовщик (как в DreamPOS 1.x)', // l10n-ignore: stored seed name
};

/// Stored names of the system units (DB §3.3.3; E5 G3) by document language:
/// the labels of `Qty.unitLabel` for the six 1.x codes, frozen here (the UI
/// keeps showing the ARB label of the code).
const unitSeedNames = <String, Map<String, String>>{
  'ru': {
    'pcs': 'шт', 'kg': 'кг', 'g': 'г', 'l': 'л', 'm': 'м', 'pack': 'уп', // l10n-ignore: stored seed name
    'box': 'кор', 'pair': 'пара', 'set': 'компл', 'ml': 'мл', 'm2': 'м²', // l10n-ignore: stored seed name
  },
  'uz': {
    'pcs': 'dona', 'kg': 'kg', 'g': 'g', 'l': 'l', 'm': 'm', 'pack': 'qadoq', //
    'box': 'quti', 'pair': 'juft', 'set': "to'plam", 'ml': 'ml', 'm2': 'm²',
  },
  'ky': {
    'pcs': 'даана', 'kg': 'кг', 'g': 'г', 'l': 'л', 'm': 'м', 'pack': 'таңгак', // l10n-ignore: stored seed name
    'box': 'куту', 'pair': 'жуп', 'set': 'топтом', 'ml': 'мл', 'm2': 'м²', // l10n-ignore: stored seed name
  },
  'en': {
    'pcs': 'pcs', 'kg': 'kg', 'g': 'g', 'l': 'l', 'm': 'm', 'pack': 'pack', //
    'box': 'box', 'pair': 'pair', 'set': 'set', 'ml': 'ml', 'm2': 'm²',
  },
};

/// Stored names of the seeded price lists (DB §3.3.10, §4.2) by document
/// language: retail (default) and wholesale.
const priceListSeedNames = <String, ({String retail, String wholesale})>{
  'ru': (retail: 'Розница', wholesale: 'Опт'), // l10n-ignore: stored seed name
  'uz': (retail: 'Chakana', wholesale: 'Ulgurji'),
  'ky': (retail: 'Чекене', wholesale: 'Дүң'), // l10n-ignore: stored seed name
  'en': (retail: 'Retail', wholesale: 'Wholesale'),
};

/// Stored names of the label templates `small`, `medium`, `large` (DB §3.3.15,
/// §4.2; the A4 presets of 1.x, `price_labels.dart`) by document language.
const labelTemplateSeedNames = <String, Map<String, String>>{
  'ru': {
    'small': 'Маленькие 4×10 (52×29 мм)', // l10n-ignore: stored seed name
    'medium': 'Средние 3×8 (70×37 мм)', // l10n-ignore: stored seed name
    'large': 'Крупные 2×5 (105×59 мм)', // l10n-ignore: stored seed name
  },
  'uz': {'small': 'Kichik 4×10 (52×29 mm)', 'medium': 'Oʻrta 3×8 (70×37 mm)', 'large': 'Katta 2×5 (105×59 mm)'},
  'ky': {
    'small': 'Кичине 4×10 (52×29 мм)', // l10n-ignore: stored seed name
    'medium': 'Орточо 3×8 (70×37 мм)', // l10n-ignore: stored seed name
    'large': 'Чоң 2×5 (105×59 мм)', // l10n-ignore: stored seed name
  },
  'en': {'small': 'Small 4×10 (52×29 mm)', 'medium': 'Medium 3×8 (70×37 mm)', 'large': 'Large 2×5 (105×59 mm)'},
};

/// Stored note of the migration's opening value document (DB §4.4 M5 п. 4;
/// E5 G4) by document language: data, not UI text (D-024).
const openingValueNotes = <String, String>{
  'ru': 'Начальная стоимость запасов (миграция v8)', // l10n-ignore: stored document note
  'uz': "Zaxiralarning boshlang'ich qiymati (v8 migratsiyasi)",
  'ky': 'Запастардын баштапкы наркы (v8 миграциясы)', // l10n-ignore: stored document note
  'en': 'Opening inventory value (v8 migration)',
};
