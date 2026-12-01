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
