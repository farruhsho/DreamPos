// Stored names of the seed rows of finance (DB §5.5, §5.6.1; migration
// steps 1-4 and a new organization): the chart of accounts template v1, the
// money accounts, the payment methods and the currencies. They are stored
// data, not UI text: chosen by the organization's document language
// (`receipt_locale`, the same on every register of a shop), never by the UI
// language of the device, so two registers create identical rows (DB §4.1
// п. 4, §8.3 step 2: «имена — на языке receipt_locale»).
//
// Frozen: changing a name would make two builds create different rows.

/// Index of a document language in the name lists below.
int _index(String locale) => switch (locale) { 'uz' => 1, 'ky' => 2, 'en' => 3, _ => 0 };

/// Name of the seeded GL account [code] in [locale] (ru | uz | ky | en).
String glSeedName(String code, String locale) => _gl[code]![_index(locale)];

/// Name of a seeded money account kind (`cash_register` …) in [locale].
String financeAccountSeedName(String kind, String locale) => _accounts[kind]![_index(locale)];

/// Name of a seeded payment method [code] in [locale].
String paymentMethodSeedName(String code, String locale) => _methods[code]![_index(locale)];

/// Name of currency [code] in [locale]; the code itself when unknown.
String currencySeedName(String code, String locale) => _currencies[code]?[_index(locale)] ?? code;

/// [ru, uz, ky, en] per account code (DB §5.6.1, template v1).
const _gl = <String, List<String>>{
  '1000': ['Денежные средства', "Pul mablag'lari", 'Акча каражаттары', 'Cash and cash equivalents'], // l10n-ignore
  '1010': ['Наличные в кассах', 'Kassalardagi naqd pul', 'Кассалардагы накталай акча', 'Cash in registers'], // l10n-ignore
  '1020': ['Наличные в сейфах', 'Seyflardagi naqd pul', 'Сейфтердеги накталай акча', 'Cash in safes'], // l10n-ignore
  '1030': ['Расчётные счета в банках', 'Banklardagi hisob raqamlar', 'Банктардагы эсептешүү эсептери', 'Bank accounts'], // l10n-ignore
  '1040': ['Эквайринг и QR к зачислению', 'Ekvayring va QR (tushishi kutilmoqda)', 'Эквайринг жана QR (түшүүгө)', 'Card and QR receipts in clearing'], // l10n-ignore
  '1050': ['Электронные кошельки', 'Elektron hamyonlar', 'Электрондук капчыктар', 'E-wallets'], // l10n-ignore
  '1060': ['Подотчётные суммы сотрудников', 'Xodimlarning hisobdor summalari', 'Кызматкерлердин отчеттук суммалары', 'Employee imprest'], // l10n-ignore
  '1090': ['Денежные средства в пути', "Yo'ldagi pul mablag'lari", 'Жолдогу акча каражаттары', 'Cash in transit'], // l10n-ignore
  '1100': ['Дебиторская задолженность', 'Debitorlik qarzi', 'Дебитордук карыз', 'Receivables'], // l10n-ignore
  '1110': ['Покупатели: продажи в долг', 'Xaridorlar: nasiya savdo', 'Сатып алуучулар: карызга сатуу', 'Customers: credit sales'], // l10n-ignore
  '1120': ['Покупатели: рассрочка', "Xaridorlar: muddatli to'lov", 'Сатып алуучулар: бөлүп төлөө', 'Customers: instalments'], // l10n-ignore
  '1130': ['Авансы, выданные поставщикам', "Yetkazib beruvchilarga berilgan avanslar", 'Жеткирүүчүлөргө берилген аванстар', 'Advances to suppliers'], // l10n-ignore
  '1150': ['НДС по приобретённым ценностям (к зачёту)', "Sotib olingan qiymatlar bo'yicha QQS (hisobga olinadigan)", 'Сатып алынган баалуулуктар боюнча КНС (эсепке алууга)', 'Input VAT (recoverable)'], // l10n-ignore
  '1180': ['Расчёты по чекам (транзитный)', "Cheklar bo'yicha hisob-kitoblar (tranzit)", 'Чектер боюнча эсептешүүлөр (транзиттик)', 'Receipt settlements (transit)'], // l10n-ignore
  '1190': ['Прочая дебиторская задолженность', 'Boshqa debitorlik qarzi', 'Башка дебитордук карыз', 'Other receivables'], // l10n-ignore
  '1200': ['Запасы', 'Zaxiralar', 'Запастар', 'Inventory'], // l10n-ignore
  '1210': ['Товары на складах', 'Omborlardagi tovarlar', 'Кампалардагы товарлар', 'Goods in warehouses'], // l10n-ignore
  '1220': ['Товары в пути (перемещения)', "Yo'ldagi tovarlar (ko'chirishlar)", 'Жолдогу товарлар (которуулар)', 'Goods in transit (transfers)'], // l10n-ignore
  '1290': ['Товары без количественного учёта', 'Miqdoriy hisobsiz tovarlar', 'Сандык эсепсиз товарлар', 'Goods without quantity tracking'], // l10n-ignore
  '1300': ['Внеоборотные активы', 'Uzoq muddatli aktivlar', 'Айлануудан тышкаркы активдер', 'Non-current assets'], // l10n-ignore
  '1310': ['Оборудование и основные средства', "Uskunalar va asosiy vositalar", 'Жабдуулар жана негизги каражаттар', 'Equipment and fixed assets'], // l10n-ignore
  '2100': ['Кредиторская задолженность', 'Kreditorlik qarzi', 'Кредитордук карыз', 'Payables'], // l10n-ignore
  '2110': ['Поставщики', 'Yetkazib beruvchilar', 'Жеткирүүчүлөр', 'Suppliers'], // l10n-ignore
  '2120': ['Авансы, полученные от покупателей', 'Xaridorlardan olingan avanslar', 'Сатып алуучулардан алынган аванстар', 'Advances from customers'], // l10n-ignore
  '2130': ['Обязательства по подарочным сертификатам', "Sovg'a sertifikatlari bo'yicha majburiyatlar", 'Белек сертификаттары боюнча милдеттенмелер', 'Gift card liabilities'], // l10n-ignore
  '2140': ['Бонусные обязательства (лояльность)', 'Bonus majburiyatlari (sodiqlik)', 'Бонустук милдеттенмелер (лоялдуулук)', 'Loyalty bonus liabilities'], // l10n-ignore
  '2150': ['Расчёты с персоналом', 'Xodimlar bilan hisob-kitoblar', 'Персонал менен эсептешүүлөр', 'Settlements with staff'], // l10n-ignore
  '2160': ['НДС к уплате', "To'lanadigan QQS", 'Төлөнүүчү КНС', 'VAT payable'], // l10n-ignore
  '2170': ['Налоги к уплате (оборот, продажи, прочие)', "To'lanadigan soliqlar (aylanma, savdo, boshqa)", 'Төлөнүүчү салыктар (жүгүртүү, сатуу, башка)', 'Taxes payable (turnover, sales, other)'], // l10n-ignore
  '2180': ['Расчёты по обменам (клиринг)', "Almashtirishlar bo'yicha hisob-kitoblar (kliring)", 'Алмашуулар боюнча эсептешүүлөр (клиринг)', 'Exchange settlements (clearing)'], // l10n-ignore
  '2190': ['Прочая кредиторская задолженность', 'Boshqa kreditorlik qarzi', 'Башка кредитордук карыз', 'Other payables'], // l10n-ignore
  '2200': ['Займы и кредиты', 'Qarzlar va kreditlar', 'Карыздар жана кредиттер', 'Loans and borrowings'], // l10n-ignore
  '2300': ['Доходы будущих периодов', 'Kelgusi davrlar daromadlari', 'Келечек мезгилдердин кирешелери', 'Deferred income'], // l10n-ignore
  '2310': ['Отложенная наценка по рассрочке', "Muddatli to'lov bo'yicha kechiktirilgan ustama", 'Бөлүп төлөө боюнча кийинкиге калтырылган үстөк', 'Deferred instalment markup'], // l10n-ignore
  '3000': ['Капитал', 'Kapital', 'Капитал', 'Equity'], // l10n-ignore
  '3100': ['Вводные остатки (капитал)', 'Boshlang\'ich qoldiqlar (kapital)', 'Баштапкы калдыктар (капитал)', 'Opening balances (equity)'], // l10n-ignore
  '3200': ['Взносы владельца', 'Egasining badallari', 'Ээсинин салымдары', "Owner's contributions"], // l10n-ignore
  '3300': ['Изъятия владельца', 'Egasining olib qo\'yishlari', 'Ээсинин алып коюулары', "Owner's drawings"], // l10n-ignore
  '3900': ['Нераспределённая прибыль', 'Taqsimlanmagan foyda', 'Бөлүштүрүлбөгөн пайда', 'Retained earnings'], // l10n-ignore
  '4000': ['Выручка', 'Tushum', 'Түшүм', 'Revenue'], // l10n-ignore
  '4100': ['Выручка от продажи товаров', 'Tovarlar sotuvidan tushum', 'Товарларды сатуудан түшүм', 'Revenue from goods'], // l10n-ignore
  '4110': ['Выручка от услуг', 'Xizmatlardan tushum', 'Кызматтардан түшүм', 'Revenue from services'], // l10n-ignore
  '4200': ['Возвраты покупателей', 'Xaridorlar qaytarishlari', 'Сатып алуучулардын кайтаруулары', 'Customer returns'], // l10n-ignore
  '4300': ['Скидки покупателям', 'Xaridorlarga chegirmalar', 'Сатып алуучуларга арзандатуулар', 'Customer discounts'], // l10n-ignore
  '4400': ['Доход от рассрочки (наценка)', "Muddatli to'lovdan daromad (ustama)", 'Бөлүп төлөөдөн киреше (үстөк)', 'Instalment income (markup)'], // l10n-ignore
  '5000': ['Себестоимость', 'Tannarx', 'Өздүк нарк', 'Cost of sales'], // l10n-ignore
  '5100': ['Себестоимость проданных товаров', 'Sotilgan tovarlar tannarxi', 'Сатылган товарлардын өздүк наркы', 'Cost of goods sold'], // l10n-ignore
  '5300': ['Отклонение себестоимости', "Tannarx og'ishi", 'Өздүк нарктын четтөөсү', 'Cost variance'], // l10n-ignore
  '6000': ['Операционные расходы', 'Operatsion xarajatlar', 'Операциялык чыгашалар', 'Operating expenses'], // l10n-ignore
  '6100': ['Персонал', 'Xodimlar', 'Персонал', 'Staff'], // l10n-ignore
  '6110': ['Заработная плата', 'Ish haqi', 'Эмгек акы', 'Salaries'], // l10n-ignore
  '6120': ['Премии и комиссии продавцов', 'Sotuvchilar mukofotlari va komissiyalari', 'Сатуучулардын сыйлыктары жана комиссиялары', 'Sales bonuses and commissions'], // l10n-ignore
  '6130': ['Налоги и взносы с фонда оплаты труда', "Ish haqi fondidan soliqlar va badallar", 'Эмгек акы фондунан салыктар жана төгүмдөр', 'Payroll taxes and contributions'], // l10n-ignore
  '6190': ['Прочие расходы на персонал', 'Xodimlarga boshqa xarajatlar', 'Персоналга башка чыгашалар', 'Other staff expenses'], // l10n-ignore
  '6200': ['Помещение', 'Bino', 'Имарат', 'Premises'], // l10n-ignore
  '6210': ['Аренда', 'Ijara', 'Ижара', 'Rent'], // l10n-ignore
  '6220': ['Коммунальные услуги', 'Kommunal xizmatlar', 'Коммуналдык кызматтар', 'Utilities'], // l10n-ignore
  '6230': ['Ремонт и содержание помещения', "Binoni ta'mirlash va saqlash", 'Имаратты оңдоо жана күтүү', 'Premises repair and upkeep'], // l10n-ignore
  '6300': ['Банк и эквайринг', 'Bank va ekvayring', 'Банк жана эквайринг', 'Bank and acquiring'], // l10n-ignore
  '6310': ['Комиссии эквайринга и QR', 'Ekvayring va QR komissiyalari', 'Эквайринг жана QR комиссиялары', 'Card and QR fees'], // l10n-ignore
  '6320': ['Банковские комиссии', 'Bank komissiyalari', 'Банк комиссиялары', 'Bank fees'], // l10n-ignore
  '6400': ['Потери товаров', "Tovar yo'qotishlari", 'Товар жоготуулары', 'Inventory losses'], // l10n-ignore
  '6410': ['Списание товаров (брак, порча, срок)', "Tovarlarni hisobdan chiqarish (brak, buzilish, muddat)", 'Товарларды эсептен чыгаруу (брак, бузулуу, мөөнөт)', 'Write-offs (defects, spoilage, expiry)'], // l10n-ignore
  '6420': ['Недостачи и излишки инвентаризации (нетто)', 'Inventarizatsiya kamomadi va ortiqchasi (netto)', 'Инвентаризациянын жетишпестиги жана ашыкчасы (нетто)', 'Count shortages and surpluses (net)'], // l10n-ignore
  '6430': ['Внутреннее потребление', "Ichki iste'mol", 'Ички керектөө', 'Internal use'], // l10n-ignore
  '6440': ['Образцы и подарки', "Namunalar va sovg'alar", 'Үлгүлөр жана белектер', 'Samples and gifts'], // l10n-ignore
  '6450': ['Расхождения при перемещениях', "Ko'chirishlardagi tafovutlar", 'Которуулардагы айырмачылыктар', 'Transfer discrepancies'], // l10n-ignore
  '6460': ['Гарантийные замены и ремонт', "Kafolatli almashtirish va ta'mirlash", 'Кепилдик алмаштыруулар жана оңдоо', 'Warranty replacements and repairs'], // l10n-ignore
  '6500': ['Недостачи и излишки кассы (нетто)', 'Kassa kamomadi va ortiqchasi (netto)', 'Кассанын жетишпестиги жана ашыкчасы (нетто)', 'Cash shortages and overages (net)'], // l10n-ignore
  '6600': ['Маркетинг', 'Marketing', 'Маркетинг', 'Marketing'], // l10n-ignore
  '6610': ['Реклама и продвижение', 'Reklama va targ\'ibot', 'Жарнама жана илгерилетүү', 'Advertising and promotion'], // l10n-ignore
  '6620': ['Бонусы лояльности (начисление)', 'Sodiqlik bonuslari (hisoblash)', 'Лоялдуулук бонустары (эсептөө)', 'Loyalty bonuses (accrual)'], // l10n-ignore
  '6630': ['SMS и рассылки', "SMS va xabarnomalar", 'SMS жана таратуулар', 'SMS and mailings'], // l10n-ignore
  '6700': ['Транспорт и доставка', 'Transport va yetkazib berish', 'Транспорт жана жеткирүү', 'Transport and delivery'], // l10n-ignore
  '6710': ['Транспорт', 'Transport', 'Транспорт', 'Transport'], // l10n-ignore
  '6720': ['Доставка покупателям', 'Xaridorlarga yetkazib berish', 'Сатып алуучуларга жеткирүү', 'Delivery to customers'], // l10n-ignore
  '6800': ['Административные', "Ma'muriy", 'Административдик', 'Administrative'], // l10n-ignore
  '6810': ['Хозяйственные товары', "Xo'jalik tovarlari", 'Чарба товарлары', 'Household supplies'], // l10n-ignore
  '6820': ['Связь и интернет', 'Aloqa va internet', 'Байланыш жана интернет', 'Phone and internet'], // l10n-ignore
  '6830': ['Программное обеспечение и подписки', "Dasturiy ta'minot va obunalar", 'Программалык камсыздоо жана жазылуулар', 'Software and subscriptions'], // l10n-ignore
  '6840': ['Канцтовары и печать', 'Kanstovarlar va chop etish', 'Кеңсе товарлары жана басып чыгаруу', 'Stationery and printing'], // l10n-ignore
  '6850': ['Охрана', "Qo'riqlash", 'Күзөт', 'Security'], // l10n-ignore
  '6900': ['Прочие операционные', 'Boshqa operatsion', 'Башка операциялык', 'Other operating'], // l10n-ignore
  '6910': ['Списание безнадёжной задолженности', 'Umidsiz qarzni hisobdan chiqarish', 'Үмүтсүз карызды эсептен чыгаруу', 'Bad debt write-off'], // l10n-ignore
  '6990': ['Прочие расходы', 'Boshqa xarajatlar', 'Башка чыгашалар', 'Other expenses'], // l10n-ignore
  '7000': ['Прочие доходы и расходы', 'Boshqa daromad va xarajatlar', 'Башка кирешелер жана чыгашалар', 'Other income and expenses'], // l10n-ignore
  '7100': ['Прочие доходы', 'Boshqa daromadlar', 'Башка кирешелер', 'Other income'], // l10n-ignore
  '7110': ['Бонусы и скидки от поставщиков', 'Yetkazib beruvchilardan bonus va chegirmalar', 'Жеткирүүчүлөрдөн бонустар жана арзандатуулар', 'Supplier bonuses and discounts'], // l10n-ignore
  '7120': ['Доход от субаренды', 'Subijaradan daromad', 'Субижарадан киреше', 'Sublease income'], // l10n-ignore
  '7130': ['Сгорание подарочных сертификатов', "Sovg'a sertifikatlarining kuyishi", 'Белек сертификаттарынын күйүшү', 'Gift card breakage'], // l10n-ignore
  '7140': ['Сгорание бонусов', 'Bonuslarning kuyishi', 'Бонустардын күйүшү', 'Bonus expiry'], // l10n-ignore
  '7150': ['Пени и штрафы полученные', 'Olingan penya va jarimalar', 'Алынган туумдар жана айыптар', 'Penalties received'], // l10n-ignore
  '7190': ['Прочие доходы', 'Boshqa daromadlar', 'Башка кирешелер', 'Other income'], // l10n-ignore
  '7200': ['Курсовые разницы (нетто)', 'Kurs farqlari (netto)', 'Курстук айырмалар (нетто)', 'Exchange differences (net)'], // l10n-ignore
  '7300': ['Прочие расходы', 'Boshqa xarajatlar', 'Башка чыгашалар', 'Other expenses'], // l10n-ignore
  '7310': ['Штрафы и пени уплаченные', "To'langan jarima va penyalar", 'Төлөнгөн айыптар жана туумдар', 'Penalties paid'], // l10n-ignore
  '7320': ['Проценты по займам', "Qarzlar bo'yicha foizlar", 'Карыздар боюнча пайыздар', 'Interest on loans'], // l10n-ignore
  '7390': ['Прочие расходы (непроизводственные)', 'Boshqa xarajatlar (noishlab chiqarish)', 'Башка чыгашалар (өндүрүштүк эмес)', 'Other non-operating expenses'], // l10n-ignore
  '8000': ['Налоги', 'Soliqlar', 'Салыктар', 'Taxes'], // l10n-ignore
  '8100': ['Налог с оборота / упрощённый НДС', 'Aylanmadan soliq / soddalashtirilgan QQS', 'Жүгүртүүдөн салык / жөнөкөйлөтүлгөн КНС', 'Turnover tax / simplified VAT'], // l10n-ignore
  '8200': ['Налог на прибыль', "Foyda solig'i", 'Пайдага салык', 'Income tax'], // l10n-ignore
  '8300': ['Налог с продаж', "Savdo solig'i", 'Сатуудан салык', 'Sales tax'], // l10n-ignore
  '8900': ['Прочие налоги', 'Boshqa soliqlar', 'Башка салыктар', 'Other taxes'], // l10n-ignore
};

/// [ru, uz, ky, en] per seeded money account kind (DB §8.3 step 3).
const _accounts = <String, List<String>>{
  'cash_register': ['Наличные', 'Naqd pul', 'Накталай акча', 'Cash'], // l10n-ignore
  'cash_safe': ['Сейф', 'Seyf', 'Сейф', 'Safe'], // l10n-ignore
  'acquiring_clearing': ['Эквайринг (карты)', 'Ekvayring (kartalar)', 'Эквайринг (карталар)', 'Card acquiring'], // l10n-ignore
  'bank': ['Расчётный счёт', 'Hisob raqami', 'Эсептешүү эсеби', 'Bank account'], // l10n-ignore
};

/// [ru, uz, ky, en] per seeded payment method (DB §5.5.4).
const _methods = <String, List<String>>{
  'cash': ['Наличные', 'Naqd pul', 'Накталай', 'Cash'], // l10n-ignore
  'cash_usd': ['Наличные USD', 'Naqd USD', 'Накталай USD', 'Cash USD'], // l10n-ignore
  'card': ['Карта', 'Karta', 'Карта', 'Card'], // l10n-ignore
  'card_uzcard': ['Uzcard', 'Uzcard', 'Uzcard', 'Uzcard'],
  'card_humo': ['Humo', 'Humo', 'Humo', 'Humo'],
  'card_visa': ['Visa', 'Visa', 'Visa', 'Visa'],
  'card_mastercard': ['Mastercard', 'Mastercard', 'Mastercard', 'Mastercard'],
  'transfer': ['Перевод', "O'tkazma", 'Которуу', 'Bank transfer'], // l10n-ignore
  'qr_uzqr': ['UzQR', 'UzQR', 'UzQR', 'UzQR'],
  'qr_payme': ['Payme', 'Payme', 'Payme', 'Payme'],
  'qr_click': ['Click', 'Click', 'Click', 'Click'],
  'qr_uzum': ['Uzum', 'Uzum', 'Uzum', 'Uzum'],
  'bonus': ['Бонусы', 'Bonuslar', 'Бонустар', 'Bonus'], // l10n-ignore
  'gift_card': ['Сертификат', 'Sertifikat', 'Сертификат', 'Gift card'], // l10n-ignore
  'debt': ['В долг', 'Nasiya', 'Карызга', 'On credit'], // l10n-ignore
  'installment': ['Рассрочка', "Muddatli to'lov", 'Бөлүп төлөө', 'Instalments'], // l10n-ignore
  'advance': ['Аванс', 'Avans', 'Аванс', 'Advance'], // l10n-ignore
  'exchange': ['Обмен', 'Almashtirish', 'Алмашуу', 'Exchange'], // l10n-ignore
};

/// [ru, uz, ky, en] per preset currency (CurrencyConfig.presets).
const _currencies = <String, List<String>>{
  'UZS': ['Узбекский сум', "O'zbek so'mi", 'Өзбек сумы', 'Uzbek som'], // l10n-ignore
  'TJS': ['Таджикский сомони', 'Tojik somonisi', 'Тажик сомониси', 'Tajik somoni'], // l10n-ignore
  'KZT': ['Казахстанский тенге', "Qozog'iston tengesi", 'Казакстан теңгеси', 'Kazakh tenge'], // l10n-ignore
  'KGS': ['Кыргызский сом', "Qirg'iz so'mi", 'Кыргыз сому', 'Kyrgyz som'], // l10n-ignore
  'RUB': ['Российский рубль', 'Rossiya rubli', 'Орус рублу', 'Russian rouble'], // l10n-ignore
  'USD': ['Доллар США', 'AQSh dollari', 'АКШ доллары', 'US dollar'], // l10n-ignore
};
