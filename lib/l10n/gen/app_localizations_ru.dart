// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Russian (`ru`).
class AppLocalizationsRu extends AppLocalizations {
  AppLocalizationsRu([String locale = 'ru']) : super(locale);

  @override
  String get commonCancel => 'Отмена';

  @override
  String get commonSave => 'Сохранить';

  @override
  String get commonDelete => 'Удалить';

  @override
  String get commonClose => 'Закрыть';

  @override
  String get commonSearch => 'Поиск';

  @override
  String get commonAdd => 'Добавить';

  @override
  String get commonEdit => 'Изменить';

  @override
  String get commonCreate => 'Создать';

  @override
  String get commonConfirm => 'Подтвердить';

  @override
  String get commonOk => 'OK';

  @override
  String get commonYes => 'Да';

  @override
  String get commonNo => 'Нет';

  @override
  String get commonRetry => 'Повторить';

  @override
  String get commonLoading => 'Загрузка…';

  @override
  String get commonError => 'Ошибка';

  @override
  String get commonEmpty => 'Нет данных';

  @override
  String get commonNothingFound => 'Ничего не найдено';

  @override
  String get commonPrint => 'Печать';

  @override
  String get commonExport => 'Экспорт';

  @override
  String get commonImport => 'Импорт';

  @override
  String get commonTotal => 'Итого';

  @override
  String get commonDate => 'Дата';

  @override
  String get commonTime => 'Время';

  @override
  String get commonAmount => 'Сумма';

  @override
  String get commonQty => 'Количество';

  @override
  String get commonPrice => 'Цена';

  @override
  String get commonCost => 'Себестоимость';

  @override
  String get commonStatus => 'Статус';

  @override
  String get commonReason => 'Причина';

  @override
  String get commonComment => 'Комментарий';

  @override
  String get commonNote => 'Примечание';

  @override
  String get commonName => 'Название';

  @override
  String get commonPersonName => 'Имя';

  @override
  String get commonPhone => 'Телефон';

  @override
  String get commonAddress => 'Адрес';

  @override
  String get commonBack => 'Назад';

  @override
  String get commonNext => 'Далее';

  @override
  String get commonDone => 'Готово';

  @override
  String get commonApply => 'Применить';

  @override
  String get commonReset => 'Сбросить';

  @override
  String get commonClear => 'Очистить';

  @override
  String get commonAll => 'Все';

  @override
  String get commonFilter => 'Фильтр';

  @override
  String get commonSort => 'Сортировка';

  @override
  String get commonPeriod => 'Период';

  @override
  String get commonToday => 'Сегодня';

  @override
  String get commonYesterday => 'Вчера';

  @override
  String get commonWeek => 'Неделя';

  @override
  String get commonMonth => 'Месяц';

  @override
  String get commonYear => 'Год';

  @override
  String get commonActions => 'Действия';

  @override
  String get commonDetails => 'Подробнее';

  @override
  String get commonMore => 'Ещё';

  @override
  String get commonShowAll => 'Показать все';

  @override
  String get commonRequired => 'Обязательное поле';

  @override
  String get commonInvalidAmount => 'Неверная сумма';

  @override
  String get commonEnterNumber => 'Введите число';

  @override
  String get commonMustBePositive => 'Должно быть больше нуля';

  @override
  String get commonAmountMustBePositive => 'Должна быть больше нуля';

  @override
  String get commonCannotBeNegative => 'Не может быть отрицательной';

  @override
  String get commonIntegerOnly => 'Только целое число';

  @override
  String get commonEnterName => 'Введите имя';

  @override
  String get commonSomethingWentWrong => 'Что-то пошло не так';

  @override
  String get commonProduct => 'Товар';

  @override
  String get commonProducts => 'Товары';

  @override
  String get commonCustomer => 'Клиент';

  @override
  String get commonCustomers => 'Клиенты';

  @override
  String get commonSupplier => 'Поставщик';

  @override
  String get commonCashier => 'Кассир';

  @override
  String get commonEmployee => 'Сотрудник';

  @override
  String get commonShift => 'Смена';

  @override
  String get commonReceipt => 'Чек';

  @override
  String get commonSale => 'Продажа';

  @override
  String get commonReturn => 'Возврат';

  @override
  String get commonPayment => 'Оплата';

  @override
  String get commonPaymentMethod => 'Способ оплаты';

  @override
  String get commonDiscount => 'Скидка';

  @override
  String get commonChange => 'Сдача';

  @override
  String get commonDebt => 'Долг';

  @override
  String get commonBonuses => 'Бонусы';

  @override
  String get commonBalance => 'Баланс';

  @override
  String get commonGiftCard => 'Сертификат';

  @override
  String get commonCategory => 'Категория';

  @override
  String get commonBarcode => 'Штрихкод';

  @override
  String get commonSku => 'Артикул';

  @override
  String get commonStock => 'Остаток';

  @override
  String get commonUnit => 'Ед. изм.';

  @override
  String get commonVat => 'НДС';

  @override
  String get commonDocument => 'Документ';

  @override
  String get commonVoided => 'Аннулирован';

  @override
  String get commonEnabled => 'Включено';

  @override
  String get commonDisabled => 'Выключено';

  @override
  String get commonNew => 'Новый';

  @override
  String get commonOpen => 'Открыть';

  @override
  String get commonCustomerNotFound => 'Клиент не найден';

  @override
  String commonPositionsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count позиции',
      many: '$count позиций',
      few: '$count позиции',
      one: '$count позиция',
    );
    return '$_temp0';
  }

  @override
  String commonDocumentsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count документа',
      many: '$count документов',
      few: '$count документа',
      one: '$count документ',
    );
    return '$_temp0';
  }

  @override
  String commonReceiptsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count чека',
      many: '$count чеков',
      few: '$count чека',
      one: '$count чек',
    );
    return '$_temp0';
  }

  @override
  String commonReturnsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count возврата',
      many: '$count возвратов',
      few: '$count возврата',
      one: '$count возврат',
    );
    return '$_temp0';
  }

  @override
  String commonMarksCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count отметки',
      many: '$count отметок',
      few: '$count отметки',
      one: '$count отметка',
    );
    return '$_temp0';
  }

  @override
  String commonProductsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count товара',
      many: '$count товаров',
      few: '$count товара',
      one: '$count товар',
    );
    return '$_temp0';
  }

  @override
  String commonCustomersCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count клиента',
      many: '$count клиентов',
      few: '$count клиента',
      one: '$count клиент',
    );
    return '$_temp0';
  }

  @override
  String commonDaysCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count дня',
      many: '$count дней',
      few: '$count дня',
      one: '$count день',
    );
    return '$_temp0';
  }

  @override
  String get payCash => 'Наличные';

  @override
  String get payCard => 'Карта';

  @override
  String get payTransfer => 'Перевод';

  @override
  String get payBonus => 'Бонусы';

  @override
  String get payDebt => 'В долг';

  @override
  String get payGiftCard => 'Сертификат';

  @override
  String get unitPcs => 'шт';

  @override
  String get unitKg => 'кг';

  @override
  String get unitG => 'г';

  @override
  String get unitL => 'л';

  @override
  String get unitM => 'м';

  @override
  String get unitPack => 'уп';

  @override
  String get roleOwner => 'Владелец';

  @override
  String get roleAdmin => 'Администратор';

  @override
  String get roleManager => 'Менеджер';

  @override
  String get roleCashier => 'Кассир';

  @override
  String get roleStorekeeper => 'Кладовщик';

  @override
  String get coreLanguage => 'Язык';

  @override
  String get coreUiLanguage => 'Язык интерфейса';

  @override
  String get coreReceiptLanguage => 'Язык чека';

  @override
  String get coreDuplicateBarcode => 'Товар с таким штрихкодом уже существует';

  @override
  String get coreDuplicateCard => 'Карта с таким номером уже есть';

  @override
  String get coreDuplicateCode => 'Такой код уже существует';

  @override
  String get coreDuplicateRecord => 'Такая запись уже существует';

  @override
  String get coreErase => 'Стереть';

  @override
  String get corePickProductTitle => 'Выбор товара';

  @override
  String get corePickProductHint => 'Название, артикул или штрихкод';

  @override
  String coreSkuShort(String sku) {
    return 'арт. $sku';
  }

  @override
  String coreStockShort(String qty) {
    return 'остаток $qty';
  }

  @override
  String get coreNewCustomer => 'Новый клиент';

  @override
  String get coreNameRequiredLabel => 'Имя *';

  @override
  String get coreCustomerSearchHint => 'Имя, телефон или номер карты';

  @override
  String get coreCreateCustomer => 'Создать клиента';

  @override
  String coreCardShort(String number) {
    return 'карта $number';
  }

  @override
  String coreDiscountShort(String percent) {
    return 'скидка $percent%';
  }

  @override
  String coreDebtShort(String amount) {
    return 'долг $amount';
  }

  @override
  String coreBonusShort(String amount) {
    return 'бонусы $amount';
  }

  @override
  String get corePinFormat => 'PIN — от 4 до 8 цифр';

  @override
  String get corePinTooSimple => 'Слишком простой PIN';

  @override
  String corePrintPhone(String phone) {
    return 'Тел: $phone';
  }

  @override
  String corePrintTaxId(String taxId) {
    return 'ИНН: $taxId';
  }

  @override
  String coreReceiptTitle(String number) {
    return 'ЧЕК №$number';
  }

  @override
  String coreReceiptCopyTitle(String number) {
    return 'КОПИЯ ЧЕК №$number';
  }

  @override
  String corePrintCashier(String name) {
    return 'Кассир: $name';
  }

  @override
  String corePrintCustomer(String name) {
    return 'Клиент: $name';
  }

  @override
  String corePrintWarrantyUntil(String date) {
    return 'Гарантия до $date';
  }

  @override
  String get corePrintTotal => 'ИТОГО';

  @override
  String get corePrintVatIncluded => 'в т.ч. НДС';

  @override
  String get corePrintBonusEarned => 'Начислено бонусов';

  @override
  String get corePrintCustomerDebt => 'Долг клиента';

  @override
  String get corePrintVoided => '*** АННУЛИРОВАН ***';

  @override
  String corePrintReason(String reason) {
    return 'Причина: $reason';
  }

  @override
  String corePrintJobReceipt(String number) {
    return 'Чек $number';
  }

  @override
  String corePrintJobGift(String number) {
    return 'Сертификат $number';
  }

  @override
  String coreGiftSlipTitle(String number) {
    return 'Продажа сертификата №$number';
  }

  @override
  String coreGiftSlipCopyTitle(String number) {
    return 'КОПИЯ Продажа сертификата №$number';
  }

  @override
  String get coreGiftSlipNote =>
      'Сертификат не является фискальным чеком на товар';

  @override
  String get coreGiftCode => 'Код сертификата';

  @override
  String get coreGiftFaceValue => 'Номинал';

  @override
  String get coreGiftValidity => 'Срок действия';

  @override
  String get coreGiftNoExpiry => 'без срока';

  @override
  String coreGiftUntil(String date) {
    return 'до $date';
  }

  @override
  String get coreScanTitle => 'Сканирование';

  @override
  String get coreScanHint => 'Наведите камеру на штрихкод';

  @override
  String get coreScanTorch => 'Фонарик';

  @override
  String get coreScanSwitchCamera => 'Сменить камеру';

  @override
  String get coreScanPlusOne => '+1';

  @override
  String get coreScanSetQty => 'Кол-во…';

  @override
  String get coreScanQtyTitle => 'Количество по строке';

  @override
  String get coreScanCreateProduct => 'Создать товар';

  @override
  String get coreScanNoPermissionTitle => 'Нет доступа к камере';

  @override
  String get coreScanNoPermissionMessage =>
      'Разрешите DreamPOS пользоваться камерой, чтобы сканировать штрихкоды. Штрихкод можно и ввести вручную.';

  @override
  String get coreScanOpenSettings => 'Открыть настройки';

  @override
  String get coreScanUnavailableTitle => 'Камера недоступна';

  @override
  String get coreScanUnavailableMessage =>
      'Не удалось запустить камеру. Штрихкод можно ввести вручную.';

  @override
  String get coreScanWaiting => 'Отсканированные товары появятся здесь';

  @override
  String coreScanDoneCount(String count) {
    return 'Готово · $count';
  }

  @override
  String get coreScanWithCamera => 'Сканировать камерой';

  @override
  String corePrintImei(String imei) {
    return 'IMEI: $imei';
  }

  @override
  String get corePreCheckTitle => 'ПРЕЧЕК';

  @override
  String get corePreCheckNote => 'Предварительный счёт, не является чеком';

  @override
  String get corePrintCashTotal => 'Наличными';

  @override
  String get corePrintJobPreCheck => 'Пречек';

  @override
  String get coreScanChoose => 'Несколько кодов — нажмите на нужный';

  @override
  String get coreScanChooseTitle => 'Выберите код';

  @override
  String get coreScanNoImei => 'В рамке нет IMEI — наведите на штрихкод IMEI';

  @override
  String get coreScanHintProduct => 'Наведите на штрихкод товара';

  @override
  String get coreScanHintImei =>
      'Наведите на IMEI — можно на всю наклейку коробки';

  @override
  String get coreScanKindProduct => 'Товар';

  @override
  String get coreScanKindImei => 'IMEI';

  @override
  String get coreScanKindSerial => 'S/N';

  @override
  String get coreScanKindOther => 'Код';

  @override
  String get coreScanWindowNormal => 'Рамка: обычная';

  @override
  String get coreScanWindowLarge => 'Рамка: большая';

  @override
  String get coreScanWindowStrip =>
      'Рамка: узкая полоса (одна строка наклейки)';

  @override
  String get coreScanZoom => 'Приближение';

  @override
  String get coreScanNoProduct =>
      'В рамке только IMEI — наведите на штрихкод товара (EAN)';

  @override
  String get navDashboard => 'Обзор';

  @override
  String get navPos => 'Касса';

  @override
  String get navSales => 'Чеки';

  @override
  String get navShifts => 'Смена';

  @override
  String get navProducts => 'Товары';

  @override
  String get navInventory => 'Склад';

  @override
  String get navPurchasing => 'Закупки';

  @override
  String get navCustomers => 'Клиенты';

  @override
  String get navMarketing => 'Маркетинг';

  @override
  String get navWarranty => 'Гарантия';

  @override
  String get navReports => 'Отчёты';

  @override
  String get navStaff => 'Сотрудники';

  @override
  String get navSettings => 'Настройки';

  @override
  String get navNotifications => 'Уведомления';

  @override
  String get appMenu => 'Меню';

  @override
  String get appShiftClosed => 'Смена закрыта';

  @override
  String appShiftChip(String number, String time) {
    return 'Смена №$number · с $time';
  }

  @override
  String appShiftChipShort(String number) {
    return 'Смена №$number';
  }

  @override
  String appShiftChipNumber(String number) {
    return '№$number';
  }

  @override
  String get appProfile => 'Профиль';

  @override
  String get appLockSwitch => 'Заблокировать / сменить кассира';

  @override
  String get appGroupOperations => 'Операции';

  @override
  String get appGroupManagement => 'Управление';

  @override
  String get appGroupAdmin => 'Администрирование';

  @override
  String get appCloseMenu => 'Закрыть меню';

  @override
  String get appExpandMenu => 'Развернуть меню';

  @override
  String appNeedPermission(String perm) {
    return 'Нужно право «$perm»';
  }

  @override
  String get appPaletteTitle => 'Поиск и команды';

  @override
  String get appPaletteHint => 'Раздел или действие';

  @override
  String get appPaletteRecent => 'Недавние';

  @override
  String get appPaletteSections => 'Разделы';

  @override
  String get appPaletteActions => 'Действия';

  @override
  String appPaletteNothing(String query) {
    return 'Ничего не найдено по «$query»';
  }

  @override
  String get appPaletteNothingHint =>
      'Среди разделов и действий, доступных вам';

  @override
  String get appPaletteKeySelect => 'выбрать';

  @override
  String get appPaletteKeyOpen => 'открыть';

  @override
  String get appPaletteKeyNextGroup => 'следующая группа';

  @override
  String get appPaletteKeyActions => 'только действия';

  @override
  String get appOpenPos => 'Открыть кассу';

  @override
  String get appKeyHelp => 'Горячие клавиши';

  @override
  String get appKeysModeBackOffice => 'Бэк-офис';

  @override
  String get appKeysGroupCart => 'Чек и товары';

  @override
  String get appKeysGroupOps => 'Операции';

  @override
  String get appKeysGroupPayment => 'Оплата и итог';

  @override
  String get appKeysGroupGlobal => 'Везде';

  @override
  String get appKeysGroupLists => 'Списки';

  @override
  String get appKeysGroupForms => 'Формы и диалоги';

  @override
  String get appKeysSearchScan => 'Поиск товара, сканер';

  @override
  String get appKeysCustomer => 'Покупатель';

  @override
  String get appKeysSelectLine => 'Выбрать позицию';

  @override
  String get appKeysQty => 'Количество ±1';

  @override
  String get appKeysDeleteLine => 'Удалить позицию';

  @override
  String get appKeysMultiply => 'Несколько штук при скане';

  @override
  String get appKeysAndScan => 'и скан';

  @override
  String get appKeysClearSearch => 'Очистить поиск';

  @override
  String get appKeysPay => 'Оплата';

  @override
  String get appKeysPark => 'Отложить чек';

  @override
  String get appKeysParked => 'Отложенные чеки';

  @override
  String get appKeysPayConfirm => 'Провести оплату';

  @override
  String get appKeysNewSale => 'После оплаты: новая продажа';

  @override
  String get appKeysOr => 'или';

  @override
  String get appKeysTillMenu => 'Меню кассы';

  @override
  String get appKeysLock => 'Блокировка, смена кассира';

  @override
  String get appKeysHelp => 'Эта справка';

  @override
  String get appKeysCloseWindow => 'Закрыть окно';

  @override
  String get appKeysF1OnTill => 'В кассе не действует';

  @override
  String get appKeysListSearch => 'Поиск в списке';

  @override
  String get appKeysNewItem => 'Новая запись';

  @override
  String get appKeysCloseCard => 'Снять выделение, закрыть карточку';

  @override
  String get appKeysRefreshNotifications => 'Проверить уведомления';

  @override
  String get appKeysSave => 'Сохранить';

  @override
  String get appKeysMainAction => 'Главное действие окна: сохранить, провести';

  @override
  String get appLockPendingTitle => 'Заблокировать кассу?';

  @override
  String get appExitPendingTitle => 'Закрыть DreamPOS?';

  @override
  String appPendingParked(String count) {
    return 'Отложено чеков: $count';
  }

  @override
  String get appPendingCart => 'В текущем чеке есть товары';

  @override
  String get appPendingKept =>
      'Отложенные чеки сохранятся и будут на кассе после входа.';

  @override
  String get appLockAnyway => 'Заблокировать';

  @override
  String get appExitAnyway => 'Выйти';

  @override
  String get appNewerDbTitle => 'База создана более новой версией DreamPOS';

  @override
  String appNewerDbMessage(String file, String version, String schema) {
    return 'Файл данных этого компьютера записан новой версией DreamPOS (схема v$file), а установлена версия $version (схема v$schema). Чтобы не повредить данные, эта версия его не открывает и ничего в нём не меняет. Установите новую версию DreamPOS.';
  }

  @override
  String appNewerDbCode(String file, String schema) {
    return 'Схема файла v$file · поддерживается v$schema';
  }

  @override
  String get appNewerDbExit => 'Выход';

  @override
  String appUpdateRequiredMessage(String min, String current) {
    return 'Требуется обновление: нужна версия $min, на этом компьютере $current. Продажи и документы сохраняются на устройстве.';
  }

  @override
  String get appScanProduct => 'Сканировать товар';

  @override
  String appNewerDbWebMessage(String file, String version, String schema) {
    return 'Данные в этом браузере записаны более новой версией DreamPOS (схема v$file), а загружена версия $version (схема v$schema) из кэша браузера. Чтобы не повредить данные, эта версия их не открывает. Обновите страницу — загрузится новая версия.';
  }

  @override
  String get appNewerDbReload => 'Обновить страницу';

  @override
  String get appWebTabBusyTitle => 'DreamPOS уже открыт в другой вкладке';

  @override
  String get appWebTabBusyMessage =>
      'В браузере DreamPOS работает только в одной вкладке: две вкладки отправляли бы данные в облако под одним номером кассы. Перейдите в открытую вкладку или откройте DreamPOS здесь — та вкладка остановится.';

  @override
  String get appWebTabTakenTitle => 'DreamPOS открыт в другой вкладке';

  @override
  String get appWebTabTakenMessage =>
      'Работа продолжается в другой вкладке, эта вкладка остановлена. Данные не потеряны.';

  @override
  String get appWebTabOpenHere => 'Открыть здесь';

  @override
  String appUpdateAvailableMessage(String version) {
    return 'Доступна новая версия DreamPOS $version';
  }

  @override
  String get appUpdateWhatsNew => 'Что нового';

  @override
  String appUpdateWhatsNewTitle(String version) {
    return 'Что нового в версии $version';
  }

  @override
  String get appUpdateNoNotes => 'Описание изменений не опубликовано.';

  @override
  String get appUpdateDataSafe =>
      'Обновление не трогает данные магазина: перед установкой создаётся резервная копия.';

  @override
  String get appUpdateOpen => 'Обновить';

  @override
  String get appUpdateHide => 'Скрыть';

  @override
  String get appUpdateAskAdmin =>
      'Обновление устанавливает владелец или администратор магазина: «Настройки → О программе».';

  @override
  String get appUpdateBlockTitle => 'Требуется обновление';

  @override
  String appUpdateBlockMessage(String current, String min) {
    return 'Продажа на версии $current остановлена: нужна версия $min или новее. Все чеки и документы сохранены на этом устройстве, отчёты и остальные разделы доступны.';
  }

  @override
  String get appUpdateBlockUpdate => 'Обновить сейчас';

  @override
  String get appUpdateBlockBackup => 'Резервная копия';

  @override
  String get appUpdateBlockLock => 'Заблокировать';

  @override
  String get appAlreadyRunningTitle => 'DreamPOS уже открыт';

  @override
  String get appAlreadyRunningMessage =>
      'Этот магазин уже открыт в другом окне DreamPOS на этом компьютере. Переключитесь на него (панель задач). Если окна не видно, подождите минуту или перезагрузите компьютер — данные не пострадают.';

  @override
  String appUpdateButton(String version) {
    return 'Обновление $version';
  }

  @override
  String appUpdateButtonDownloading(String percent) {
    return 'Скачивание $percent%';
  }

  @override
  String get appUpdateButtonInstall => 'Установить обновление';

  @override
  String appUpdateReadyMessage(String version) {
    return 'Обновление DreamPOS $version скачано и проверено';
  }

  @override
  String appUpdateRunTitle(String version) {
    return 'Обновить DreamPOS до версии $version?';
  }

  @override
  String appUpdateRunWindows(String mb) {
    return 'Программа скачает обновление ($mb МБ), сделает резервную копию и перезапустится. Данные магазина сохранятся.';
  }

  @override
  String appUpdateRunAndroid(String mb) {
    return 'Программа скачает обновление ($mb МБ), сделает резервную копию и откроет установщик Android. Данные магазина сохранятся.';
  }

  @override
  String appUpdateDownloadTitle(String version) {
    return 'Скачивание обновления $version';
  }

  @override
  String appUpdateDownloadProgress(String done, String total) {
    return '$done из $total МБ';
  }

  @override
  String get appUpdateDownloadHint =>
      'Можно свернуть это окно и работать дальше: когда обновление скачается, программа сообщит.';

  @override
  String get appUpdateDownloadHide => 'Свернуть';

  @override
  String get appUpdateBackupBusy => 'Резервная копия перед обновлением…';

  @override
  String get appUpdateShowProgress => 'Показать';

  @override
  String get appUpdateRunReadyWindows =>
      'Обновление уже скачано и проверено. Программа сделает резервную копию и перезапустится. Данные магазина сохранятся.';

  @override
  String get appUpdateRunReadyAndroid =>
      'Обновление уже скачано и проверено. Программа сделает резервную копию и откроет установщик Android. Данные магазина сохранятся.';

  @override
  String appUpdateReadyToast(String version) {
    return 'Обновление $version скачано. Чтобы установить, нажмите кнопку обновления.';
  }

  @override
  String get appUpdateLaunchBusy => 'Запуск установки…';

  @override
  String get appRestorePendingStrip =>
      'Подготовлено восстановление из копии: перезапустите DreamPOS. Продажи до перезапуска будут заменены копией.';

  @override
  String get domCustomerDiscount => 'Скидка клиента';

  @override
  String get errPinInUse => 'Этот PIN уже используется другим сотрудником';

  @override
  String errTooManyAttempts(String minutes) {
    return 'Слишком много неверных попыток. Подождите $minutes минут';
  }

  @override
  String get errAccountLockedTryLater =>
      'Учётная запись временно заблокирована. Попробуйте позже';

  @override
  String get errAccountLocked => 'Учётная запись временно заблокирована';

  @override
  String get errWrongPin => 'Неверный PIN';

  @override
  String get errAmountMustBePositive => 'Сумма должна быть больше нуля';

  @override
  String get errNoDebt => 'У клиента нет долга';

  @override
  String get errAmountExceedsDebt => 'Сумма больше долга клиента';

  @override
  String get errOpenShiftForCash => 'Для приёма наличных откройте смену';

  @override
  String get errBonusNegative => 'Баланс бонусов не может быть отрицательным';

  @override
  String get errGiftCodeTooShort => 'Код сертификата — минимум 6 символов';

  @override
  String get errGiftCodeTooLong => 'Код сертификата слишком длинный';

  @override
  String get errGiftCodeChars => 'Код: только латинские буквы и цифры';

  @override
  String get errFaceValuePositive => 'Номинал должен быть больше нуля';

  @override
  String get errExpiryPassed => 'Срок действия уже истёк';

  @override
  String get errOpenShiftToSellGift =>
      'Откройте смену, чтобы продать сертификат';

  @override
  String get errChoosePaymentMethod => 'Выберите способ оплаты';

  @override
  String get errGiftPaymentMethods =>
      'Сертификат можно оплатить только наличными, картой или переводом';

  @override
  String get errPaymentMustBePositive => 'Сумма оплаты должна быть больше нуля';

  @override
  String get errGiftPaymentsMismatch =>
      'Сумма оплат не совпадает с номиналом сертификата';

  @override
  String get errCashNotInPayment => 'Наличные не входят в оплату';

  @override
  String get errCashTenderedLess => 'Получено наличных меньше суммы к оплате';

  @override
  String errGiftCodeExists(String code) {
    return 'Сертификат с кодом $code уже существует';
  }

  @override
  String get errDocumentNotFound => 'Документ не найден';

  @override
  String get errGiftSaleAlreadyVoided => 'Продажа уже аннулирована';

  @override
  String get errGiftNotFound => 'Сертификат не найден';

  @override
  String get errGiftUsedCannotVoid =>
      'Сертификат уже использован — аннулирование невозможно';

  @override
  String get errVoidReasonRequired => 'Укажите причину аннулирования';

  @override
  String get errOpenShiftToVoid => 'Откройте смену, чтобы аннулировать продажу';

  @override
  String errGiftSaleNumberVoided(String number) {
    return 'Продажа сертификата №$number уже аннулирована';
  }

  @override
  String get errAddLine => 'Добавьте хотя бы одну позицию';

  @override
  String get errPurchasePriceNegative =>
      'Цена закупки не может быть отрицательной';

  @override
  String get errRetailPricePositive => 'Розничная цена должна быть больше нуля';

  @override
  String get errProductNotFound => 'Товар не найден';

  @override
  String errProductDeleted(String name) {
    return 'Товар «$name» удалён';
  }

  @override
  String errLinePurchasePriceNegative(String name) {
    return '$name: цена закупки отрицательная';
  }

  @override
  String errProductRepeated(String name) {
    return 'Товар «$name» повторяется в документе — объедините строки';
  }

  @override
  String get errSupplierNotFound => 'Поставщик не найден';

  @override
  String get errOrderNotFound => 'Заказ не найден';

  @override
  String get errOrderOtherSupplier => 'Заказ не относится к этому поставщику';

  @override
  String errOrderClosed(String number) {
    return 'Заказ №$number уже закрыт';
  }

  @override
  String get errOrderLineNotFound => 'Позиция не найдена в заказе';

  @override
  String get errOrderLineWithoutOrder => 'Позиция заказа указана без заказа';

  @override
  String get errReversalReasonRequired => 'Укажите причину сторно';

  @override
  String get errReceiptNotFound => 'Приход не найден';

  @override
  String errReceiptAlreadyReversed(String number) {
    return 'Приход №$number уже сторнирован';
  }

  @override
  String errSupplierDeletedNoReversal(String name, String number) {
    return 'Поставщик «$name» удалён — сторно прихода №$number невозможно';
  }

  @override
  String get errQtyMustBePositive => 'Количество должно быть больше нуля';

  @override
  String errQtyIntegerOnly(String unit) {
    return 'Для «$unit» допускается только целое число';
  }

  @override
  String get errQtyTooLarge => 'Слишком большое количество';

  @override
  String get errCartEmpty => 'Чек пуст';

  @override
  String get errPriceNegative => 'Цена не может быть отрицательной';

  @override
  String get errPaymentNegative => 'Сумма оплаты не может быть отрицательной';

  @override
  String errUnknownPaymentMethodNamed(String method) {
    return 'Неизвестный способ оплаты: $method';
  }

  @override
  String get errUnknownPaymentMethod => 'Неизвестный способ оплаты';

  @override
  String get errOpenShiftToSell => 'Откройте смену, чтобы продавать';

  @override
  String get errShiftClosedOpenNew => 'Смена закрыта. Откройте новую смену';

  @override
  String get errProductNotFoundOrDeleted => 'Товар не найден или удалён';

  @override
  String get errPromoInvalid => 'Промокод недействителен';

  @override
  String errManualDiscountLimit(String percent, String limit) {
    return 'Ручная скидка $percent% превышает допустимую ($limit%). Нужно подтверждение менеджера';
  }

  @override
  String get errNonCashExceedsTotal =>
      'Безналичная оплата превышает сумму чека';

  @override
  String errInsufficientPayment(String amount) {
    return 'Недостаточно оплаты: не хватает $amount';
  }

  @override
  String get errBonusNeedsCustomer => 'Для оплаты бонусами выберите клиента';

  @override
  String get errLoyaltyDisabled => 'Бонусная программа выключена';

  @override
  String errInsufficientBonus(String amount) {
    return 'Недостаточно бонусов: доступно $amount';
  }

  @override
  String errBonusMaxRedeem(String amount) {
    return 'Бонусами можно оплатить не более $amount';
  }

  @override
  String get errDebtNeedsCustomer => 'Для продажи в долг выберите клиента';

  @override
  String errCreditLimitExceeded(String limit, String debt) {
    return 'Превышен кредитный лимит клиента ($limit). Текущий долг: $debt';
  }

  @override
  String get errNoCredit => 'Клиенту не открыт кредит';

  @override
  String errGiftCardNotFound(String code) {
    return 'Сертификат $code не найден';
  }

  @override
  String errGiftCardInactive(String code) {
    return 'Сертификат $code не активен';
  }

  @override
  String errGiftCardExpired(String code) {
    return 'Срок действия сертификата $code истёк';
  }

  @override
  String errGiftCardInsufficient(String code, String amount) {
    return 'На сертификате $code только $amount';
  }

  @override
  String get errSelectReturnItems => 'Выберите товары для возврата';

  @override
  String get errSaleNotFound => 'Чек не найден';

  @override
  String get errFullyReturned => 'По этому чеку уже оформлен полный возврат';

  @override
  String errReturnPeriodExpired(String days) {
    return 'Срок возврата ($days дн.) истёк';
  }

  @override
  String get errLineNotInSale => 'Позиция не из этого чека';

  @override
  String errReturnQtyExceeded(String name, String qty) {
    return '«$name»: можно вернуть не более $qty';
  }

  @override
  String get errSaleNoCustomer => 'В чеке нет клиента';

  @override
  String get errOpenShiftForCashRefund =>
      'Для возврата наличными откройте смену';

  @override
  String get errVoidOnlyWithoutReturns =>
      'Аннулировать можно только чек без возвратов';

  @override
  String get errSaleOtherShift => 'Чек из другой смены — оформите возврат';

  @override
  String get errAmountNegative => 'Сумма не может быть отрицательной';

  @override
  String errShiftAlreadyOpen(String number) {
    return 'Смена №$number уже открыта';
  }

  @override
  String get errUnknownOperation => 'Неизвестная операция';

  @override
  String get errShiftClosed => 'Смена закрыта';

  @override
  String get errNotEnoughCash => 'В кассе недостаточно наличных';

  @override
  String get errShiftAlreadyClosed => 'Смена уже закрыта';

  @override
  String errInsufficientStock(String name, String qty) {
    return 'Недостаточно товара «$name»: в наличии $qty';
  }

  @override
  String get errCountClosed => 'Инвентаризация уже закрыта';

  @override
  String errSupplierDeleted(String name) {
    return 'Поставщик «$name» удалён — операция невозможна';
  }

  @override
  String get errOpenShiftForCashPayout =>
      'Для оплаты наличными из кассы откройте смену';

  @override
  String errOverpaySupplier(String amount) {
    return 'Сумма больше долга поставщику ($amount). Подтвердите переплату.';
  }

  @override
  String errOrderCancelled(String number) {
    return 'Заказ №$number отменён';
  }

  @override
  String get errShiftClosedOpenShift => 'Смена закрыта — откройте смену';

  @override
  String get errCancelReasonRequired => 'Укажите причину отмены оплаты';

  @override
  String get errPaymentNotFound => 'Оплата не найдена';

  @override
  String get errPaymentAlreadyCancelled => 'Оплата уже отменена';

  @override
  String get errPaymentShiftClosed =>
      'Смена оплаты закрыта — отмена невозможна';

  @override
  String get errAdjustmentZero => 'Сумма корректировки не может быть нулевой';

  @override
  String get errAdjustmentReasonRequired => 'Укажите причину корректировки';

  @override
  String get errPinAmbiguous =>
      'Этот PIN-код есть у нескольких сотрудников (после синхронизации касс). Войдите другим сотрудником и смените PIN одному из них.';

  @override
  String get errPaymentOtherRegisterShift =>
      'Оплата наличными внесена в смене другой кассы — отменить её можно только на той кассе';

  @override
  String errReceiptOpeningNoReversal(String number) {
    return 'Приход №$number — начальный остаток синхронизации, его нельзя сторнировать';
  }

  @override
  String get errEffectDoneElsewhere =>
      'Этот документ уже проведён на другой кассе, но его изменения ещё не все пришли. Синхронизируйте кассу и откройте документ снова.';

  @override
  String errNoPermission(String permission) {
    return 'Недостаточно прав: «$permission». Обратитесь к управляющему';
  }

  @override
  String errApprovalNeeded(String permission) {
    return 'Нужно подтверждение: «$permission»';
  }

  @override
  String errApprovalRequired(
    String permission,
    String limit,
    String requested,
  ) {
    return 'Нужно подтверждение: «$permission». Ваш лимит: $limit, запрошено: $requested';
  }

  @override
  String errLimitExceeded(String permission, String limit, String requested) {
    return 'Превышен лимит «$permission»: $limit, запрошено: $requested';
  }

  @override
  String get errApprovalInvalid =>
      'Подтверждение недействительно. Нужно новое подтверждение';

  @override
  String get errApprovalExpired =>
      'Срок подтверждения истёк. Нужно новое подтверждение';

  @override
  String get errApprovalChanged =>
      'Операция изменилась после подтверждения. Нужно новое подтверждение';

  @override
  String get errApproverSelf => 'Нельзя подтверждать собственную операцию';

  @override
  String errApproverNoPerm(String name, String permission) {
    return '$name: нет права «$permission» — подтверждать эту операцию нельзя';
  }

  @override
  String errApproverLimit(
    String name,
    String permission,
    String limit,
    String requested,
  ) {
    return 'Лимит $name по «$permission» — $limit, запрошено $requested';
  }

  @override
  String errApproverInactive(String name) {
    return '$name: сотрудник не активен — подтверждать нельзя';
  }

  @override
  String errApproverLocked(String name) {
    return '$name: учётная запись временно заблокирована — подтверждать нельзя';
  }

  @override
  String get errUserInactive =>
      'Учётная запись сотрудника не активна. Войдите заново';

  @override
  String get errReverseBlocked =>
      'Этот документ сам является сторно — сторнировать его нельзя';

  @override
  String get errAlreadyPosted =>
      'Этот документ уже проведён другим сотрудником';

  @override
  String errAccountLockedFor(String minutes) {
    return 'Учётная запись временно заблокирована. Попробуйте через $minutes мин';
  }

  @override
  String errWrongPinAttemptsLeft(String n) {
    return 'Неверный PIN. Осталось попыток: $n';
  }

  @override
  String get errUserInactiveLogin =>
      'Сотрудник отключён. Обратитесь к управляющему';

  @override
  String errRefundOverMethod(String method, String amount) {
    return 'Способом «$method» можно вернуть не больше $amount. Другой способ — с подтверждением менеджера';
  }

  @override
  String errRefundMethodNotPaid(String method) {
    return 'Чек не оплачивался способом «$method». Вернуть так можно только с подтверждением менеджера';
  }

  @override
  String errGiftCardRefundOver(String amount) {
    return 'На сертификат можно вернуть не больше $amount — столько им оплачено. Остаток верните другим способом';
  }

  @override
  String get errGiftCardRefundNoCard =>
      'Чек не оплачен сертификатом — вернуть на сертификат нельзя';

  @override
  String get errGiftCardRefundTwoCards =>
      'Чек оплачен несколькими сертификатами — выберите другой способ возврата';

  @override
  String errGiftCardRefundBlocked(String code) {
    return 'Сертификат $code заблокирован, истёк или аннулирован — выберите другой способ возврата';
  }

  @override
  String errReturnDebtOver(String debt, String total) {
    return 'Долг клиента $debt меньше суммы возврата $total. Выберите другой способ';
  }

  @override
  String get errShiftOtherRegister =>
      'Это смена другой кассы — выдать наличные можно только в смене этой кассы';

  @override
  String get errVoidShiftClosed =>
      'Смена чека закрыта — аннулировать нельзя, оформите возврат';

  @override
  String errCashOverDrawer(String amount, String cash) {
    return 'Нужно выдать наличными $amount, а в кассе $cash';
  }

  @override
  String get errCashOverDrawerHidden =>
      'В кассе недостаточно наличных для этой выдачи';

  @override
  String get errDraftClosed => 'Черновик уже проведён или удалён';

  @override
  String get errDraftChangedElsewhere =>
      'Черновик изменён на другом устройстве — откройте его заново';

  @override
  String errDraftTooManyLines(String n) {
    return 'В черновике не больше $n строк';
  }

  @override
  String get errDraftTooLarge =>
      'Черновик слишком большой — разделите накладную';

  @override
  String errImeiInvalid(String imei) {
    return 'IMEI $imei: нужно 15 цифр с верной контрольной цифрой';
  }

  @override
  String errImeiSv(String imei) {
    return '$imei — это IMEISV (16 цифр). Отсканируйте IMEI из 15 цифр';
  }

  @override
  String get errImeiSame => 'IMEI 2 совпадает с IMEI 1';

  @override
  String errImeiDuplicate(String imei) {
    return 'IMEI $imei уже числится на складе';
  }

  @override
  String errImeiRepeated(String imei) {
    return 'IMEI $imei введён дважды';
  }

  @override
  String errImeiCountMismatch(String name, String n, String qty) {
    return '«$name»: отсканировано IMEI $n из $qty';
  }

  @override
  String errImeiRequired(String name) {
    return 'Отсканируйте IMEI для «$name»';
  }

  @override
  String get errImeiOneUnitPerLine =>
      'Строка с IMEI — один телефон: количество 1';

  @override
  String errImeiNotInStock(String imei) {
    return 'IMEI $imei не числится на складе';
  }

  @override
  String errImeiSold(String imei) {
    return 'IMEI $imei уже продан';
  }

  @override
  String errImeiBlocked(String imei) {
    return 'IMEI $imei заблокирован';
  }

  @override
  String errImeiReverseNotInStock(String imei) {
    return 'Сторно невозможно: IMEI $imei уже не на складе';
  }

  @override
  String errImeiOtherProduct(String imei, String name) {
    return 'IMEI $imei относится к товару «$name»';
  }

  @override
  String errImeiNoUntracked(String name, String imei) {
    return '«$name»: все телефоны на складе уже с IMEI, а IMEI $imei среди них нет';
  }

  @override
  String errImeiLeft(String imei) {
    return 'IMEI $imei уже был на складе и выбыл: оформите приход или возврат';
  }

  @override
  String get errImeiUnitNotFound => 'IMEI не найден';

  @override
  String get authEnterPin => 'Введите PIN-код';

  @override
  String get authDemoMode => 'Демо-режим';

  @override
  String get setupDefaultReceiptFooter => 'Спасибо за покупку!';

  @override
  String get setupWelcome => 'Добро пожаловать в DreamPOS';

  @override
  String get setupIntro =>
      'Настройка займёт меньше минуты. Всё можно изменить позже в «Настройках».';

  @override
  String get setupStart => 'Начать работу';

  @override
  String get setupStoreName => 'Название магазина *';

  @override
  String get setupEnterStoreName => 'Введите название';

  @override
  String get setupTaxId => 'ИНН / STIR';

  @override
  String get setupCurrency => 'Валюта учёта';

  @override
  String setupCurrencyExample(String amount) {
    return 'Пример: $amount';
  }

  @override
  String get setupCurrencyWarning =>
      'Валюту нельзя менять после первой продажи — от неё зависят все суммы в базе.';

  @override
  String get setupOwnerName => 'Ваше имя (владелец) *';

  @override
  String get setupPin => 'PIN-код (4–8 цифр) *';

  @override
  String get setupPinRepeat => 'Повторите PIN *';

  @override
  String get setupPinMismatch => 'PIN не совпадает';

  @override
  String get setupDemo => 'Заполнить демо-данными';

  @override
  String get setupDemoHint =>
      'Товары, клиенты и акции для знакомства с системой. Не включайте для реального магазина.';

  @override
  String get setupStepStore => 'Магазин';

  @override
  String get setupStepCurrency => 'Валюта';

  @override
  String get setupStepOwner => 'Владелец';

  @override
  String get setupOr => 'или';

  @override
  String get setupJoinStore => 'Подключиться к существующему магазину';

  @override
  String get setupJoinStoreHint =>
      'Если магазин уже работает в облаке на другой кассе: товары, клиенты и пользователи загрузятся оттуда.';

  @override
  String get setupJoinTitle => 'Подключение к магазину';

  @override
  String get setupJoinIntro =>
      'Войдите в аккаунт облака и выберите магазин. Его данные и пользователи загрузятся на эту кассу, затем войдите по PIN-коду.';

  @override
  String get setupJoinNewStore => 'Создать новый магазин';

  @override
  String get setupJoinDone => 'Данные магазина загружены. Войдите по PIN-коду.';

  @override
  String get setupJoinPartial =>
      'Касса подключена, но загрузка данных не завершилась. Проверьте связь и повторите.';

  @override
  String get setupJoinRetry => 'Повторить загрузку';

  @override
  String get setupJoinSignUpIntro =>
      'Создайте аккаунт владельца в вашем проекте Firebase. Затем создайте на этой кассе новый магазин, а чтобы перенести его в облако, выберите в разделе Настройки › Синхронизация «Создать магазин в облаке».';

  @override
  String get authQuickPinLead => 'PIN сам определит сотрудника';

  @override
  String get authForgotPin =>
      'Забыли PIN? Его сбросит управляющий или владелец.';

  @override
  String get authSignIn => 'Войти';

  @override
  String get authHintDigits => 'PIN';

  @override
  String get authHintEnter => 'войти';

  @override
  String get authHintErase => 'стереть';

  @override
  String setupStepOf(String step, String total) {
    return 'Шаг $step из $total';
  }

  @override
  String get setupStepStoreSub => 'Название, адрес, телефон';

  @override
  String get setupStepCurrencySub => 'Валюта цен и отчётов';

  @override
  String get setupStepOwnerSub => 'Имя и PIN владельца';

  @override
  String get setupWizardTitle => 'Настройка магазина';

  @override
  String get authWhoWorks => 'Кто работает за кассой?';

  @override
  String get authPickYourself => 'Выберите себя и введите PIN';

  @override
  String get authStaffMissingHint =>
      'Нет себя в списке — значит, вы ещё не появились на этой кассе: дождитесь синхронизации или обратитесь к управляющему.';

  @override
  String authLockedUntil(String time) {
    return 'Заблокирован до $time';
  }

  @override
  String get authOtherEmployee => 'Другой сотрудник';

  @override
  String get authHintPickStaff => 'выбор сотрудника';

  @override
  String get authHintResetPin => 'сбросить PIN';

  @override
  String get authStaffListLabel => 'Сотрудники';

  @override
  String get setupJoinAbort => 'Отключиться от магазина';

  @override
  String get setupJoinAbortQ => 'Прервать подключение?';

  @override
  String get setupJoinAbortMessage =>
      'Касса отключится от магазина. Уже загруженные данные останутся на этом устройстве, ничего не удаляется. Подключиться снова можно сразу, в том числе под другим аккаунтом с доступом к этому магазину.';

  @override
  String get setupJoinLeftover =>
      'На этом устройстве остались данные, загруженные из магазина. Подключитесь к этому магазину снова: создать новый магазин поверх них нельзя.';

  @override
  String get setupJoinSwitchAccount => 'Сменить аккаунт';

  @override
  String get custCreated => 'Клиент создан';

  @override
  String get custNoneToExport => 'Нет клиентов для экспорта';

  @override
  String custCsvCopied(String count) {
    return 'Скопировано $count клиентов в формате CSV — вставьте в Excel';
  }

  @override
  String custTotalCount(String count) {
    return 'Всего: $count';
  }

  @override
  String get custExportTooltip =>
      'Скопировать текущий список в CSV (для Excel)';

  @override
  String get custNewTooltip => 'Новый клиент (Ctrl+N)';

  @override
  String get custNew => 'Новый клиент';

  @override
  String get custSelectTitle => 'Выберите клиента';

  @override
  String get custSelectMessage =>
      'Здесь появятся покупки, долги, бонусы и любимые товары клиента.';

  @override
  String get custStatCustomers => 'Клиентов';

  @override
  String get custStatReceivable => 'Дебиторка';

  @override
  String custOverdueLower(String amount) {
    return 'просрочено $amount';
  }

  @override
  String custOverdue(String amount) {
    return 'Просрочено $amount';
  }

  @override
  String get custStatBonusLiability => 'Бонусные обязательства';

  @override
  String get custSearchHintWide => 'Имя, телефон или карта (Ctrl+F)';

  @override
  String get custSearchHint => 'Имя, телефон, карта';

  @override
  String custSortTooltip(String sort) {
    return 'Сортировка: $sort';
  }

  @override
  String get custTagFilter => 'Фильтр по тегу';

  @override
  String custTagTooltip(String tag) {
    return 'Тег: $tag';
  }

  @override
  String get custAllTags => 'Все теги';

  @override
  String get custEmptyTitle => 'Клиентов пока нет';

  @override
  String get custEmptyMessage =>
      'Добавьте клиентов, чтобы давать скидки, начислять бонусы и продавать в долг.';

  @override
  String get custAdd => 'Добавить клиента';

  @override
  String get custNotFoundTitle => 'Никого не найдено';

  @override
  String get custNotFoundMessage => 'Измените запрос или сбросьте фильтры';

  @override
  String get custResetFilters => 'Сбросить фильтры';

  @override
  String custTileCard(String card) {
    return 'карта $card';
  }

  @override
  String custDiscountLower(String value) {
    return 'скидка $value';
  }

  @override
  String custTilePurchases(String amount) {
    return 'покупки $amount';
  }

  @override
  String custTileVisits(String count) {
    return '$count виз.';
  }

  @override
  String get custTileNeverBought => 'не покупал';

  @override
  String custTileLastVisit(String date) {
    return 'был $date';
  }

  @override
  String get custBirthdayToday => 'День рождения сегодня';

  @override
  String custBirthdayIn(String days) {
    return 'День рождения через $days дн.';
  }

  @override
  String custTileDebt(String amount) {
    return 'долг $amount';
  }

  @override
  String get custTileOverdueChip => 'просрочен';

  @override
  String custTileBonus(String amount) {
    return 'бонусы $amount';
  }

  @override
  String get custCardTitle => 'Карточка клиента';

  @override
  String custDeleteDebt(String amount) {
    return 'Нельзя удалить клиента с долгом $amount. Сначала примите оплату.';
  }

  @override
  String get custDeleteOverpaid => 'Нельзя удалить клиента с переплатой.';

  @override
  String get custDeleteTitle => 'Удалить клиента?';

  @override
  String custDeleteMessage(String name) {
    return '«$name» будет скрыт из списка. История продаж сохранится.';
  }

  @override
  String custDeleteBonusLost(String amount) {
    return 'Бонусы $amount будут недоступны.';
  }

  @override
  String get custDeleted => 'Клиент удалён';

  @override
  String get custNotFoundOrDeleted => 'Клиент не найден или удалён';

  @override
  String get custKpiSpent => 'Сумма покупок';

  @override
  String get custKpiVisits => 'Визитов';

  @override
  String get custKpiAvg => 'Средний чек';

  @override
  String get custKpiLastVisit => 'Последний визит';

  @override
  String get custNoPurchasesYet => 'Покупок ещё не было';

  @override
  String get custNoPurchasesLower => 'покупок не было';

  @override
  String custLimit(String amount) {
    return 'Лимит $amount';
  }

  @override
  String custLimitLower(String amount) {
    return 'лимит $amount';
  }

  @override
  String get custNoCredit => 'Кредит не открыт';

  @override
  String get custNoCreditLower => 'кредит не открыт';

  @override
  String get custNoLimitLower => 'без лимита';

  @override
  String get custBdayToday => 'сегодня!';

  @override
  String custBdayIn(String days) {
    return 'через $days дн.';
  }

  @override
  String custDiscountChip(String percent) {
    return 'Скидка $percent%';
  }

  @override
  String get custDelete => 'Удалить клиента';

  @override
  String get custNoPayPerm => 'Нет права принимать оплату';

  @override
  String get custAcceptDebtPayment => 'Принять оплату долга';

  @override
  String get custNoEditPerm => 'Нет права редактировать клиентов';

  @override
  String get custRemind => 'Напомнить';

  @override
  String get custNeedPromoPerm => 'Нужно право «Акции и бонусы»';

  @override
  String get custReminder => 'Напоминание';

  @override
  String get custTabSales => 'Покупки';

  @override
  String get custTabSalesShort => 'Покупки';

  @override
  String get custTabLedgerShort => 'Операции';

  @override
  String get custTabLedger => 'Долги и бонусы';

  @override
  String get custTabFavShort => 'Любимое';

  @override
  String get custTabFav => 'Любимые товары';

  @override
  String get custAgoToday => 'сегодня';

  @override
  String get custAgoYesterday => 'вчера';

  @override
  String custAgoDays(String days) {
    return '$days дн. назад';
  }

  @override
  String get custCopy => 'Скопировать';

  @override
  String custCopied(String text) {
    return 'Скопировано: $text';
  }

  @override
  String get custSalesEmptyTitle => 'Покупок пока нет';

  @override
  String get custSalesEmptyMessage =>
      'Выберите клиента на кассе, чтобы копить историю и бонусы.';

  @override
  String custReceiptNo(String number) {
    return 'Чек №$number';
  }

  @override
  String custReturnLower(String amount) {
    return 'возврат $amount';
  }

  @override
  String custReturnedQty(String qty) {
    return 'возвращено $qty';
  }

  @override
  String custBonusEarned(String amount) {
    return 'Начислено бонусов: $amount';
  }

  @override
  String get custLedgerEmpty => 'Операций по долгу и бонусам нет';

  @override
  String custDueUntil(String date) {
    return 'срок до $date';
  }

  @override
  String custBalanceAfter(String amount) {
    return 'остаток $amount';
  }

  @override
  String get custDuePassed => 'срок прошёл';

  @override
  String get custFavEmpty => 'Пока нет данных о покупках';

  @override
  String custBought(String qty) {
    return 'куплено $qty';
  }

  @override
  String get custSegDebtors => 'Должники';

  @override
  String get custSegOverdue => 'Просрочка';

  @override
  String get custSegVip => 'VIP';

  @override
  String get custSegSleeping => 'Спящие';

  @override
  String get custSegBirthdays => 'Именинники';

  @override
  String get custSegAllHint => 'Все клиенты';

  @override
  String get custSegDebtorsHint => 'Клиенты с непогашенным долгом';

  @override
  String get custSegOverdueHint => 'Срок оплаты долга прошёл';

  @override
  String get custSegVipHint => 'Топ-10% клиентов по сумме покупок';

  @override
  String custSegSleepingHint(String days) {
    return 'Не покупали больше $days дней';
  }

  @override
  String custSegBirthdaysHint(String days) {
    return 'День рождения в ближайшие $days дней';
  }

  @override
  String get custSortName => 'По имени';

  @override
  String get custSortLastVisit => 'По последнему визиту';

  @override
  String get custSortSpent => 'По сумме покупок';

  @override
  String get custSortDebt => 'По долгу';

  @override
  String get custSortBonus => 'По бонусам';

  @override
  String get custSortCreated => 'Сначала новые';

  @override
  String get custLedgerDebtSale => 'Продажа в долг';

  @override
  String get custLedgerDebtPayment => 'Погашение долга';

  @override
  String get custLedgerDebtAdjust => 'Корректировка долга';

  @override
  String get custLedgerBonusEarn => 'Начисление бонусов';

  @override
  String get custLedgerBonusSpend => 'Списание бонусов';

  @override
  String get custLedgerBonusAdjust => 'Корректировка бонусов';

  @override
  String get custStatusCompleted => 'Оплачен';

  @override
  String get custStatusPartReturned => 'Частичный возврат';

  @override
  String get custStatusReturned => 'Возвращён';

  @override
  String get custStatusHeld => 'Отложен';

  @override
  String custReminderGreeting(String name, String store, String debt) {
    return 'Здравствуйте, $name! Ваш долг в $store составляет $debt.';
  }

  @override
  String custReminderOverdue(String amount) {
    return 'Из них просрочено: $amount.';
  }

  @override
  String custReminderDue(String date) {
    return 'Срок оплаты — до $date.';
  }

  @override
  String get custReminderAsk =>
      'Просим погасить задолженность при ближайшем посещении магазина.';

  @override
  String custReminderPhone(String phone) {
    return 'Телефон для связи: $phone.';
  }

  @override
  String get custThanks => 'Спасибо!';

  @override
  String get custCsvCard => 'Карта';

  @override
  String get custCsvDiscount => 'Скидка %';

  @override
  String custPaymentAccepted(String amount) {
    return 'Оплата $amount принята';
  }

  @override
  String get custCurrentDebt => 'Текущий долг:';

  @override
  String get custPayAmount => 'Сумма оплаты *';

  @override
  String custNotMoreThanDebt(String amount) {
    return 'Не больше долга ($amount)';
  }

  @override
  String custFullAmountValue(String amount) {
    return 'Вся сумма: $amount';
  }

  @override
  String get custFullAmount => 'Вся сумма';

  @override
  String get custShiftClosedCash =>
      'Смена закрыта: для приёма наличных откройте смену или выберите другой способ.';

  @override
  String custCashToShift(String number) {
    return 'Наличные будут учтены в кассе смены №$number';
  }

  @override
  String get custPrintSlip => 'Распечатать квитанцию';

  @override
  String get custAcceptPayment => 'Принять оплату';

  @override
  String get custPdfSlipTitle => 'КВИТАНЦИЯ';

  @override
  String get custPdfSlipSubtitle => 'об оплате долга';

  @override
  String get custPdfDebtBefore => 'Долг до оплаты';

  @override
  String custPdfPaid(String method) {
    return 'Оплачено ($method)';
  }

  @override
  String get custPdfDebtAfter => 'Остаток долга';

  @override
  String get custPdfSignature => 'Подпись клиента: ____________';

  @override
  String custPdfJobName(String name) {
    return 'Квитанция $name';
  }

  @override
  String custBonusAdded(String amount) {
    return 'Начислено $amount';
  }

  @override
  String custBonusRemoved(String amount) {
    return 'Списано $amount';
  }

  @override
  String custBonusHeader(String name, String amount) {
    return '$name · баланс $amount';
  }

  @override
  String get custBonusAdd => 'Начислить';

  @override
  String get custBonusRemove => 'Списать';

  @override
  String get custBonusAmount => 'Сумма бонусов *';

  @override
  String custBonusOnlyOnBalance(String amount) {
    return 'На балансе только $amount';
  }

  @override
  String get custReasonRequired => 'Причина *';

  @override
  String get custReasonHint => 'Например: компенсация за задержку заказа';

  @override
  String get custReasonError => 'Укажите причину корректировки';

  @override
  String get custOurStore => 'наш магазин';

  @override
  String get custReminderTitle => 'Напоминание о долге';

  @override
  String get custPhoneCopied => 'Телефон скопирован';

  @override
  String get custReminderEmpty => 'Текст напоминания пуст';

  @override
  String get custReminderCopied => 'Текст напоминания скопирован';

  @override
  String custPhoneValue(String phone) {
    return 'Телефон: $phone';
  }

  @override
  String get custReminderSendHint =>
      'Отправьте текст в мессенджере или SMS со своего телефона.';

  @override
  String get custCopyPhone => 'Копировать телефон';

  @override
  String get custCopyText => 'Копировать текст';

  @override
  String get custEditTitle => 'Редактирование клиента';

  @override
  String get custBirthday => 'День рождения';

  @override
  String get custCardTaken => 'Эта карта уже привязана к другому клиенту';

  @override
  String get custPhoneUsedTitle => 'Телефон уже используется';

  @override
  String custPhoneUsedMessage(String phone, String name) {
    return 'Номер $phone уже есть у клиента «$name». Сохранить ещё одного клиента с этим номером?';
  }

  @override
  String get custNameField => 'Имя *';

  @override
  String get custEnterName => 'Введите имя клиента';

  @override
  String custPhoneExists(String names) {
    return 'Уже есть: $names';
  }

  @override
  String get custPhoneTooShort => 'Слишком короткий номер';

  @override
  String get custPhoneTooLong => 'Слишком длинный номер';

  @override
  String get custEmailInvalidFormat => 'Неверный формат email';

  @override
  String get custCardNumber => 'Номер карты';

  @override
  String get custGenerateCard => 'Сгенерировать номер карты';

  @override
  String get custNotSet => 'Не указан';

  @override
  String get custNoDiscountPerm => 'Нет права изменять скидку';

  @override
  String get custPersonalDiscount => 'Персональная скидка';

  @override
  String get custDiscountHelper => 'Не суммируется с акциями: берётся лучшая';

  @override
  String custDiscountLimitHelper(String limit) {
    return 'Не больше $limit %. Не суммируется с акциями: берётся лучшая';
  }

  @override
  String custDiscountOverLimit(String limit) {
    return 'Скидка больше вашего лимита ($limit %)';
  }

  @override
  String get custPercentRange => 'От 0 до 100%';

  @override
  String get custNoDebtPerm => 'Нет права управлять долгами';

  @override
  String get custDebtLimit => 'Лимит долга';

  @override
  String get custDebtLimitHelperUnlimited => '0 — без ограничения суммы долга';

  @override
  String get custDebtLimitHelperNoCredit => '0 — продажа в долг запрещена';

  @override
  String get custManagerOnly => 'Только для менеджера';

  @override
  String get custTags => 'Теги';

  @override
  String get custTagsHelper => 'Через запятую, например: опт, постоянный';

  @override
  String get custNote => 'Заметка';

  @override
  String get custCardGenFailed =>
      'Не удалось сгенерировать номер карты, попробуйте ещё раз';

  @override
  String get custNameTooLong => 'Имя слишком длинное';

  @override
  String get custDiscountRange => 'Скидка должна быть от 0 до 100%';

  @override
  String get custDebtLimitNegative => 'Лимит долга не может быть отрицательным';

  @override
  String get custEmailInvalid => 'Неверный email';

  @override
  String custCardTakenBy(String card) {
    return 'Карта $card уже привязана к другому клиенту';
  }

  @override
  String get custNoAssignDiscountPerm => 'Нет права назначать скидку клиенту';

  @override
  String get custNoOpenCreditPerm => 'Нет права открывать кредит клиенту';

  @override
  String get custNoChangeDiscountPerm => 'Нет права изменять скидку клиента';

  @override
  String get custNoChangeDebtLimitPerm => 'Нет права изменять лимит долга';

  @override
  String get custDeleteDebtRepo =>
      'Нельзя удалить клиента с долгом. Сначала примите оплату долга.';

  @override
  String custShownCount(String shown, String total) {
    return 'Показано $shown из $total';
  }

  @override
  String get custColOperation => 'Операция';

  @override
  String get custColMethodDue => 'Способ и срок';

  @override
  String get custColBalanceAfter => 'Остаток';

  @override
  String get custSectionDiscountCredit => 'Скидка и кредит';

  @override
  String get dashAttentionTitle => 'Требует внимания';

  @override
  String get dash7Days => '7 дн.';

  @override
  String get dashAllReceipts => 'Все чеки';

  @override
  String get dashAvgCheck => 'Средний чек';

  @override
  String dashBarTooltip(String revenue, String receipts) {
    return 'Выручка: $revenue\nЧеков: $receipts';
  }

  @override
  String get dashDebtAllPaid => 'Все клиенты рассчитались';

  @override
  String get dashDebtLoading => 'Долги…';

  @override
  String get dashDebtNone => 'Долгов нет';

  @override
  String dashDebtTotal(String amount) {
    return 'Долг клиентов: $amount';
  }

  @override
  String dashDebtors(String count) {
    return 'Должников: $count';
  }

  @override
  String dashDuration(String hours, String minutes) {
    return '$hours ч $minutes мин';
  }

  @override
  String get dashGrossProfit => 'Валовая прибыль';

  @override
  String get dashGrossProfitNoExpenses => 'без операционных расходов';

  @override
  String dashMargin(String pct) {
    return 'маржа $pct%';
  }

  @override
  String get dashNoAccess => 'Нет доступа к разделу';

  @override
  String get dashNoPaymentsToday => 'Оплат сегодня ещё не было';

  @override
  String get dashNoReceipts => 'Чеков пока нет';

  @override
  String get dashNoSales => 'Продаж пока нет';

  @override
  String get dashOnbProductsButton => 'К товарам';

  @override
  String dashOnbProductsDone(String count) {
    return 'В каталоге $count тов. Можно добавить ещё или загрузить остатки.';
  }

  @override
  String get dashOnbProductsText =>
      'Заведите товары с ценами и остатками — вручную или сканером штрихкодов.';

  @override
  String get dashOnbProductsTitle => 'Добавьте товары';

  @override
  String get dashOnbSaleButton => 'Перейти в кассу';

  @override
  String get dashOnbSaleText =>
      'Отсканируйте товар или выберите его в кассе и примите оплату.';

  @override
  String get dashOnbSaleTitle => 'Сделайте первую продажу';

  @override
  String get dashOnbShiftButton => 'Открыть смену';

  @override
  String dashOnbShiftDone(String number) {
    return 'Смена №$number открыта — можно продавать.';
  }

  @override
  String get dashOnbShiftText =>
      'Укажите сумму размена в кассе, чтобы вечером сверить наличные.';

  @override
  String get dashOnbShiftTitle => 'Откройте смену';

  @override
  String get dashPaymentsToday => 'Оплаты сегодня';

  @override
  String dashPcs(String count) {
    return '$count шт.';
  }

  @override
  String get dashPos => 'Касса';

  @override
  String dashReceiptNumber(String number) {
    return 'Чек №$number';
  }

  @override
  String get dashReceipts => 'Чеков';

  @override
  String get dashRecentReceipts => 'Последние чеки';

  @override
  String get dashReports => 'Отчёты';

  @override
  String get dashReturns => 'Возвраты';

  @override
  String get dashRevenue14 => 'Выручка за 14 дней';

  @override
  String dashRevenueSummary(String total, String avg) {
    return 'Итого $total · в среднем $avg в торговый день';
  }

  @override
  String get dashRevenueToday => 'Выручка сегодня';

  @override
  String get dashRevenueTooltip =>
      'Продажи минус возвраты (аннулированные чеки не учитываются)';

  @override
  String get dashShiftClosed => 'Смена закрыта';

  @override
  String get dashShiftClosedText => 'Продажи невозможны, пока смена не открыта';

  @override
  String get dashShiftLong => 'Долго открыта';

  @override
  String get dashShiftLongText =>
      'Смена открыта больше 16 часов — закройте её и сверьте кассу.';

  @override
  String dashShiftOpen(String number) {
    return 'Смена №$number открыта';
  }

  @override
  String get dashShiftRunning => 'Идёт';

  @override
  String dashShiftSince(String time) {
    return 'С $time';
  }

  @override
  String dashShiftTotals(String receipts, String revenue) {
    return 'Чеков: $receipts · выручка $revenue';
  }

  @override
  String get dashStatusPartReturned => 'частичный возврат';

  @override
  String get dashStatusReturned => 'возврат';

  @override
  String get dashStatusVoided => 'аннулирован';

  @override
  String dashStepsDone(String done, String total) {
    return 'Выполнено $done из $total';
  }

  @override
  String get dashStockLoading => 'Остатки…';

  @override
  String dashStockLow(String low, String out) {
    return 'Заканчиваются: $low · нет в наличии: $out';
  }

  @override
  String get dashStockOk => 'Остатков достаточно';

  @override
  String get dashStockSubtitle => 'Товары с остатком ниже минимального';

  @override
  String get dashTitle => 'Обзор';

  @override
  String dashTodayDate(String date) {
    return 'Сегодня, $date';
  }

  @override
  String get dashTop5 => 'Топ-5 товаров';

  @override
  String dashVoidedSuffix(String count) {
    return ' · аннулировано чеков: $count';
  }

  @override
  String get dashWelcome => 'Добро пожаловать в DreamPOS!';

  @override
  String get dashWelcomeText =>
      'Три шага — и здесь появятся выручка, прибыль, лучшие товары и подсказки.';

  @override
  String dashYesterdaySoFar(String value) {
    return 'вчера к этому часу: $value';
  }

  @override
  String get designStatusDraft => 'Черновик';

  @override
  String get designStatusPendingApproval => 'На согласовании';

  @override
  String get designStatusRejected => 'Отклонён';

  @override
  String get designStatusCancelled => 'Отменён';

  @override
  String get designStatusPosted => 'Проведён';

  @override
  String get designStatusReversed => 'Сторнирован';

  @override
  String get designStatusVoided => 'Аннулирован';

  @override
  String get designStatusUnknown => 'Не определён';

  @override
  String get designSyncSynced => 'Синхронизировано';

  @override
  String designSyncPending(int count) {
    return 'В очереди · $count';
  }

  @override
  String designSyncSending(int count) {
    return 'Отправка · $count';
  }

  @override
  String get designSyncReceiving => 'Получение';

  @override
  String designSyncOffline(int count) {
    return 'Офлайн · $count в очереди';
  }

  @override
  String designSyncLicenseGrace(String date) {
    return 'Лицензия · до $date';
  }

  @override
  String get designSyncLicenseRestricted => 'Лицензия не подтверждена';

  @override
  String get designSyncError => 'Ошибка синхронизации';

  @override
  String get designSyncStopped => 'Синхронизация остановлена';

  @override
  String designSyncConflict(int count) {
    return 'Конфликт: $count';
  }

  @override
  String get designSyncCheckConnection => 'Проверить подключение';

  @override
  String designSyncStripOffline(String time, int count) {
    return 'Нет связи с $time · $count в очереди';
  }

  @override
  String designSyncStripLongOffline(int count) {
    return 'Данные не отправлялись больше суток · $count в очереди';
  }

  @override
  String get designSyncDetails => 'Подробнее';

  @override
  String designSyncReconnected(int count) {
    return 'Связь восстановлена · отправлено $count';
  }

  @override
  String get designErrCodeWord => 'Код';

  @override
  String get designErrRequestWord => 'запрос';

  @override
  String get imeiStatusInStock => 'На складе';

  @override
  String get imeiStatusSold => 'Продан';

  @override
  String get imeiStatusWrittenOff => 'Списан';

  @override
  String get imeiStatusReceiptReversed => 'Приход сторнирован';

  @override
  String get imeiStatusUnknown => 'Неизвестно';

  @override
  String get imeiStatusMaybeSold => 'Возможно, продан';

  @override
  String get imeiBlocked => 'Заблокирован';

  @override
  String get imeiKindReceipt => 'Приход';

  @override
  String get imeiKindReceiptReversal => 'Сторно прихода';

  @override
  String get imeiKindSale => 'Продажа';

  @override
  String get imeiKindSaleVoid => 'Аннулирование продажи';

  @override
  String get imeiKindReturn => 'Возврат';

  @override
  String get imeiKindWriteoff => 'Списание';

  @override
  String get imeiKindAdded => 'IMEI добавлен к остатку';

  @override
  String get imeiKindInventoryOut => 'Недостача';

  @override
  String get imeiImplicit => 'Записано кассой без IMEI';

  @override
  String get imeiLookupTitle => 'Узнать по IMEI';

  @override
  String get imeiLookupHint => 'IMEI или его последние цифры';

  @override
  String get imeiLookupStart =>
      'Отсканируйте IMEI с коробки или наклейки телефона или введите его. Чтобы увидеть IMEI на самом телефоне, наберите *#06#.';

  @override
  String get imeiLookupHubHint => 'Продан ли телефон, когда, кому';

  @override
  String imeiNotFoundTitle(String imei) {
    return 'IMEI $imei не найден';
  }

  @override
  String get imeiNotFoundMessage =>
      'Такого телефона нет ни в одном приходе и ни в одной продаже магазина. Проверьте цифры или поищите по последним 4–6 цифрам. Если телефон лежит на складе без IMEI, откройте товар и нажмите «Добавить IMEI».';

  @override
  String imeiFound(String n) {
    return 'Найдено: $n';
  }

  @override
  String get imeiMatchImei2 => 'совпал IMEI 2';

  @override
  String get imeiMatchPrev => 'совпал прежний номер';

  @override
  String get imeiCardTitle => 'Телефон по IMEI';

  @override
  String get imeiImei1 => 'IMEI 1';

  @override
  String get imeiImei2 => 'IMEI 2';

  @override
  String get imeiPrevNumber => 'Прежний номер';

  @override
  String get imeiSecReceived => 'Поступление';

  @override
  String get imeiSecSale => 'Продажа';

  @override
  String get imeiSecHistory => 'История';

  @override
  String get imeiSecWarranty => 'Гарантийные обращения';

  @override
  String get imeiRowReceiptNo => 'Приход №';

  @override
  String get imeiRowSaleNo => 'Чек №';

  @override
  String get imeiRowReceivedBy => 'Принял';

  @override
  String get imeiRowCashier => 'Кассир';

  @override
  String get imeiRowCustomer => 'Покупатель';

  @override
  String get imeiRowPrice => 'Цена продажи';

  @override
  String get imeiRowRegister => 'Касса';

  @override
  String get imeiRowWarrantyUntil => 'Гарантия до';

  @override
  String get imeiOpenSale => 'Открыть чек';

  @override
  String get imeiOpenReceipt => 'Открыть приход';

  @override
  String get imeiUncertainTitle => 'Статус не точный';

  @override
  String imeiUncertainMessage(String tracked, String stock) {
    return 'Телефонов этого товара с IMEI на складе больше, чем остаток ($tracked и $stock): часть могла быть продана на кассе со старой версией, без IMEI. Проверьте, есть ли телефон на полке.';
  }

  @override
  String imeiSameElsewhere(String name) {
    return 'Этот же IMEI записан у товара «$name»';
  }

  @override
  String get imeiWarrantyBySerial => 'по IMEI';

  @override
  String get imeiWarrantyBySale => 'по продаже';

  @override
  String get imeiReturnToStock => 'Вернули на склад';

  @override
  String get imeiReturnNotToStock => 'Не на склад: списан';

  @override
  String imeiDocNo(String no) {
    return '№$no';
  }

  @override
  String get imeiScanTitle => 'Сканируйте IMEI';

  @override
  String imeiScanProgress(String done, String total) {
    return 'Отсканировано $done из $total';
  }

  @override
  String get imeiScanFieldLabel => 'IMEI';

  @override
  String get imeiScanFieldHint => 'Сканер или 15 цифр, затем Enter';

  @override
  String imeiScanSecondHint(String n) {
    return 'IMEI 2 телефона $n или Enter без него';
  }

  @override
  String get imeiDualSim => 'Два IMEI на телефон (2 SIM)';

  @override
  String imeiAllScanned(String total) {
    return 'Все $total отсканированы';
  }

  @override
  String get imeiRemove => 'Убрать';

  @override
  String get imeiSkip => 'Без IMEI';

  @override
  String get imeiReceiptSkipHint =>
      'Телефоны этой строки будут оприходованы без IMEI, это попадёт в журнал. IMEI можно добавить позже: «Добавить IMEI» в карточке товара.';

  @override
  String imeiAlreadyInDoc(String imei) {
    return 'IMEI $imei уже есть в этом документе';
  }

  @override
  String imeiInCart(String imei) {
    return 'IMEI $imei уже в чеке';
  }

  @override
  String imeiSecondOf(String imei) {
    return 'IMEI 2: $imei';
  }

  @override
  String imeiLineProgress(String done, String total) {
    return 'IMEI: $done из $total';
  }

  @override
  String get imeiLineSkipped => 'Без IMEI';

  @override
  String get imeiLineScan => 'Сканировать IMEI';

  @override
  String get imeiPostMissingTitle => 'Не все IMEI отсканированы';

  @override
  String imeiPostMissingMessage(String names) {
    return '$names: отсканируйте IMEI каждого телефона или выберите для строки «Без IMEI».';
  }

  @override
  String get imeiSaleRequiredHint => 'Этот телефон продаётся только по IMEI.';

  @override
  String get imeiSaleOfferHint =>
      'Отсканируйте IMEI, чтобы потом найти продажу по нему.';

  @override
  String imeiSaleSoldAt(String imei, String date, String no) {
    return 'IMEI $imei уже продан $date, чек №$no';
  }

  @override
  String imeiSaleNewUnit(String imei, String n) {
    return 'IMEI $imei запишется при продаже: телефонов этого товара без IMEI на складе: $n';
  }

  @override
  String imeiSaleNotFound(String imei) {
    return 'IMEI $imei нет ни у одного телефона. Отсканируйте сначала штрихкод товара, затем этот IMEI';
  }

  @override
  String get imeiDetails => 'Подробнее';

  @override
  String imeiCartLine(String imei) {
    return 'IMEI $imei';
  }

  @override
  String get imeiCartSkipped => 'Без IMEI';

  @override
  String get imeiQtyLocked => 'Один телефон — одна строка';

  @override
  String get imeiSaleWarnTitle => 'Телефон не на складе';

  @override
  String imeiStatusLine(String status) {
    return 'Статус: $status';
  }

  @override
  String get imeiAddTitle => 'Добавить IMEI';

  @override
  String imeiAddCounts(String stock, String tracked, String untracked) {
    return 'На складе $stock: с IMEI $tracked, без IMEI $untracked';
  }

  @override
  String get imeiAddHint =>
      'Отсканируйте IMEI телефонов, которые уже лежат на складе. Остаток не меняется.';

  @override
  String get imeiAddOverTitle => 'Больше, чем телефонов без IMEI';

  @override
  String imeiAddOverMessage(String name, String n) {
    return 'Телефонов «$name» без IMEI на складе: $n. Добавить IMEI сверх остатка? Новый телефон оформите приходом.';
  }

  @override
  String imeiAddDone(String n) {
    return 'Добавлено IMEI: $n';
  }

  @override
  String get imeiSection => 'IMEI телефонов';

  @override
  String imeiSectionCounts(String tracked, String stock) {
    return 'С IMEI на складе: $tracked из $stock';
  }

  @override
  String get imeiNoUnitsYet => 'IMEI ещё не записаны';

  @override
  String get imeiNoCostRight => 'Себестоимость скрыта';

  @override
  String get imeiPickTitle => 'Один IMEI у нескольких товаров';

  @override
  String imeiPickMessage(String imei) {
    return 'IMEI $imei записан у нескольких товаров на складе. Какой продаёте?';
  }

  @override
  String get imeiSameElsewhereTitle => 'Этот IMEI уже у другого товара';

  @override
  String imeiSameElsewhereConfirm(String imei, String name) {
    return 'IMEI $imei уже записан у товара «$name», и этот телефон на складе. Один телефон не может быть двумя товарами. Всё равно записать?';
  }

  @override
  String get imeiSameElsewhereOk => 'Записать';

  @override
  String imeiSameElsewhereRefused(String imei) {
    return 'IMEI $imei не записан';
  }

  @override
  String get imeiWriteoffHint =>
      'Отсканируйте IMEI каждого списываемого телефона: его статус станет «Списан».';

  @override
  String get imeiWriteoffSkipHint =>
      'Без IMEI остаток уменьшится, но телефоны этого товара с IMEI будут показаны как «Возможно, продан».';

  @override
  String get imeiAdjustWarnTitle => 'Телефоны с IMEI';

  @override
  String get imeiAdjustWarnMessage =>
      'Уменьшение остатка не говорит, какой телефон ушёл: телефоны этого товара с IMEI будут показаны как «Возможно, продан». Чтобы списать телефон, нажмите «Списать» и отсканируйте его IMEI. Всё равно изменить остаток?';

  @override
  String imeiLookupAs(String imei) {
    return 'Поиск по IMEI $imei';
  }

  @override
  String imeiScanProductOk(String name) {
    return 'Штрихкод товара «$name» — теперь отсканируйте IMEI';
  }

  @override
  String imeiScanOtherProduct(String name) {
    return 'Это штрихкод другого товара: «$name». Сканируйте IMEI телефона этого товара';
  }

  @override
  String imeiScanIsBarcode(String code) {
    return '$code — штрихкод товара, а не IMEI. IMEI — 15 цифр, на коробке подписан IMEI или IMEI1';
  }

  @override
  String imeiScanIsSerial(String code) {
    return '$code похож на серийный номер (S/N), а не на IMEI. IMEI — 15 цифр, на коробке подписан IMEI или IMEI1';
  }

  @override
  String imeiPairJoined(String n) {
    return 'IMEI 2 добавлен к телефону $n';
  }

  @override
  String imeiPairAdded(String n) {
    return 'Телефон $n: IMEI 1 и IMEI 2 с одной коробки';
  }

  @override
  String imeiJoinLast(String n) {
    return 'Это IMEI 2 телефона $n';
  }

  @override
  String get imeiOtherModelTitle => 'Это IMEI 2?';

  @override
  String imeiOtherModelMessage(String imei, String first, String n) {
    return '$imei — другая модель, чем IMEI 1 $first (первые 8 цифр разные). Обычно это IMEI следующей коробки. Записать его как IMEI 2 телефона $n?';
  }

  @override
  String get imeiOtherModelOk => 'Да, это IMEI 2';

  @override
  String imeiOtherModelRefused(String imei, String n) {
    return '$imei не записан как IMEI 2. Сканируйте IMEI 2 телефона $n или нажмите Enter без IMEI 2';
  }

  @override
  String imeiSamePhoneAs(String n) {
    return 'Это другой номер того же телефона, что №$n (IMEI 1 и IMEI 2 одного телефона). Сканируйте IMEI следующего телефона';
  }

  @override
  String imeiProductDeleted(String imei, String name) {
    return 'IMEI $imei: телефон на складе, но карточка товара «$name» удалена. Восстановите товар, чтобы продать его';
  }

  @override
  String imeiSecondApartMessage(String imei, String first, String n) {
    return '$imei — та же модель, что IMEI 1 $first, но номер не следующий. Чаще всего это IMEI 1 следующей коробки. Записать его как IMEI 2 телефона $n?';
  }

  @override
  String get imeiPairAskTitle => 'Один телефон?';

  @override
  String imeiPairAskMessage(String a, String b) {
    return '$a и $b — одна модель, но номера не идут подряд. Это IMEI 1 и IMEI 2 одной коробки?\n\nЕсли это две разные коробки, нажмите «Нет» и наведите на IMEI одной коробки.';
  }

  @override
  String get imeiPairAskOk => 'Да, один телефон';

  @override
  String get imeiPairAskNo => 'Нет';

  @override
  String get imeiPairRefused => 'Не записано — наведите на IMEI одной коробки';

  @override
  String get invReceipt => 'Приход';

  @override
  String get invMoveReceiptReversal => 'Сторно прихода';

  @override
  String get invWriteoff => 'Списание';

  @override
  String get invAdjustment => 'Корректировка';

  @override
  String get invCount => 'Инвентаризация';

  @override
  String get invMoveTransfer => 'Перемещение';

  @override
  String get invMovements => 'Движения';

  @override
  String get invStockTab => 'Остатки';

  @override
  String get invReasonDefect => 'Брак';

  @override
  String get invReasonExpired => 'Просрочка';

  @override
  String get invReasonSpoiled => 'Порча';

  @override
  String get invReasonShortage => 'Недостача';

  @override
  String get invReasonPersonalUse => 'Личное потребление';

  @override
  String get invReasonOther => 'Другое';

  @override
  String get invReceiptPosted => 'Проведён';

  @override
  String get invReceiptReversed => 'Сторнирован';

  @override
  String get invCountDraft => 'Черновик';

  @override
  String get invCountCompleted => 'Проведена';

  @override
  String get invCountCancelled => 'Отменена';

  @override
  String get invDeletedProduct => 'Удалённый товар';

  @override
  String invReceiptRef(String number) {
    return 'Приход №$number';
  }

  @override
  String get invFilterLow => 'Мало';

  @override
  String get invFilterOut => 'Нет в наличии';

  @override
  String get invFilterNegative => 'Минус';

  @override
  String get invQtyRequired => 'Введите количество';

  @override
  String get invQtyNegative => 'Количество не может быть отрицательным';

  @override
  String get invQtyPositive => 'Количество должно быть больше нуля';

  @override
  String invQtyIntegerOnly(String unit) {
    return 'Для «$unit» допускается только целое число';
  }

  @override
  String get invQtyTooLarge => 'Слишком большое количество';

  @override
  String get invAddAtLeastOneLine => 'Добавьте хотя бы одну позицию';

  @override
  String invCostNegative(String name) {
    return '$name: цена закупки отрицательная';
  }

  @override
  String invRetailMustBePositive(String name) {
    return '$name: розничная цена должна быть больше нуля';
  }

  @override
  String get invSelectCategory => 'Выберите категорию';

  @override
  String get invSelectProducts => 'Выберите товары';

  @override
  String get invNoProductsToCount => 'Нет товаров для инвентаризации';

  @override
  String get invCountClosed => 'Инвентаризация уже закрыта';

  @override
  String get invNoCountedQty => 'Не введено ни одного фактического количества';

  @override
  String get invNoAccess => 'Нет доступа';

  @override
  String get invNoAccessMessage =>
      'Складские операции доступны кладовщику, менеджеру и владельцу';

  @override
  String get invNoProductsTitle => 'Товаров пока нет';

  @override
  String get invNoProductsMessage =>
      'Добавьте товары в разделе «Товары», затем оформите приход.';

  @override
  String get invChangeFiltersOrQuery => 'Измените фильтры или запрос';

  @override
  String get invStockValue => 'Сумма запаса';

  @override
  String get invPositionsTracked => 'Позиций на учёте';

  @override
  String get invStockAtCost => 'Запас по себестоимости';

  @override
  String get invStockAtRetail => 'Запас в розничных ценах';

  @override
  String invPotentialMargin(String amount) {
    return 'Потенц. наценка $amount';
  }

  @override
  String get invLowOutNegative => 'Мало / нет / минус';

  @override
  String get invAllCategories => 'Все категории';

  @override
  String get invSearchHint => 'Название, артикул, штрихкод';

  @override
  String get invStatusOut => 'Нет';

  @override
  String invSkuShort(String sku) {
    return 'арт. $sku';
  }

  @override
  String invMinShort(String qty) {
    return 'мин. $qty';
  }

  @override
  String get invInactive => 'не активен';

  @override
  String invQuickReceiptTitle(String name) {
    return 'Приход: $name';
  }

  @override
  String invCurrentStock(String qty) {
    return 'Текущий остаток: $qty';
  }

  @override
  String get invUnitCostRequired => 'Цена закупки за ед. *';

  @override
  String get invPostIn => 'Оприходовать';

  @override
  String get invSelectProduct => 'Выберите товар';

  @override
  String get invSpecifyWriteoffReason => 'Укажите причину списания';

  @override
  String get invDescribeReason => 'Опишите причину в комментарии';

  @override
  String get invWriteoffConfirmTitle => 'Списать товар?';

  @override
  String invWriteoffConfirmMessage(
    String name,
    String qty,
    String amount,
    String reason,
  ) {
    return '$name\n$qty на сумму $amount (по себестоимости)\nПричина: $reason';
  }

  @override
  String get invWriteoffAction => 'Списать';

  @override
  String invWrittenOff(String qty, String name) {
    return 'Списано $qty «$name»';
  }

  @override
  String get invChooseProduct => 'Выбрать товар…';

  @override
  String invStockLine(String qty) {
    return 'Остаток: $qty';
  }

  @override
  String invStockLineWithCost(String qty, String cost) {
    return 'Остаток: $qty · себестоимость $cost';
  }

  @override
  String get invCommentRequired => 'Комментарий *';

  @override
  String invWriteoffSum(String amount) {
    return 'Сумма списания: $amount';
  }

  @override
  String get invStockUnchanged => 'Остаток не изменился';

  @override
  String get invStockCorrected => 'Остаток исправлен';

  @override
  String get invAdjustTitle => 'Корректировка остатка';

  @override
  String invBookStock(String qty) {
    return 'Учётный остаток: $qty';
  }

  @override
  String get invActualStock => 'Фактический остаток';

  @override
  String get invReasonRequired => 'Причина *';

  @override
  String get invSpecifyAdjustReason => 'Укажите причину корректировки';

  @override
  String get invUseCountHint =>
      'Для полной проверки остатков используйте инвентаризацию.';

  @override
  String invHistoryTitle(String name) {
    return 'Движения: $name';
  }

  @override
  String get invNoMovementsYet => 'Движений пока нет';

  @override
  String invPriceDetail(String amount) {
    return 'цена $amount';
  }

  @override
  String invStockAfter(String qty) {
    return 'остаток $qty';
  }

  @override
  String get invNewWriteoff => 'Новое списание';

  @override
  String get invWhatToWriteOff => 'Что списываем?';

  @override
  String get invWriteoffs30 => 'Списания за 30 дней';

  @override
  String get invNoWriteoffs30 => 'Списаний за последние 30 дней не было';

  @override
  String invTotalAtCost(String amount) {
    return 'Всего по себестоимости: $amount';
  }

  @override
  String get invDays7 => '7 дней';

  @override
  String get invDays30 => '30 дней';

  @override
  String get invAllTime => 'Всё время';

  @override
  String get invPeriodCustom => 'Период…';

  @override
  String get invMovementsPeriod => 'Период движений';

  @override
  String get invType => 'Тип';

  @override
  String get invAllTypes => 'Все типы';

  @override
  String get invAllProducts => 'Все товары';

  @override
  String get invFilterByProduct => 'Фильтр по товару';

  @override
  String get invNoMovements => 'Движений нет';

  @override
  String get invChangeFiltersOrPeriod => 'Измените фильтры или период';

  @override
  String invRecords(String count) {
    return 'Записей: $count';
  }

  @override
  String invRecordsLimited(String count, String limit) {
    return 'Записей: $count (показаны последние $limit — уточните фильтр)';
  }

  @override
  String invInOut(String inQty, String outQty) {
    return 'приход +$inQty · расход $outQty';
  }

  @override
  String invCurrentStockOf(String name, String qty) {
    return 'Текущий остаток «$name»: $qty';
  }

  @override
  String get invDocsPeriod => 'Период документов';

  @override
  String get invSearchShort => '№ или накладная';

  @override
  String get invSearchLong => 'Поиск: № прихода или накладной';

  @override
  String get invAllSuppliers => 'Все поставщики';

  @override
  String get invAllStatuses => 'Все статусы';

  @override
  String get invNoDocs => 'Документов нет';

  @override
  String get invPostedAppearHere => 'Проведённые приходы появятся здесь';

  @override
  String invDocsCount(String count) {
    return 'Документов: $count';
  }

  @override
  String invDocsCountLimited(String count, String limit) {
    return 'Документов: $count (показаны последние $limit — уточните фильтр)';
  }

  @override
  String invPostedFor(String amount) {
    return 'проведено на $amount';
  }

  @override
  String get invNoSupplier => 'Без поставщика';

  @override
  String get invDeletedSupplier => 'Удалённый поставщик';

  @override
  String invOrderRef(String number) {
    return 'Заказ №$number';
  }

  @override
  String get invOrder => 'Заказ';

  @override
  String get invNoHeader => '№';

  @override
  String invNumber(String number) {
    return '№$number';
  }

  @override
  String get invInvoice => 'Накладная';

  @override
  String get invPositionsHeader => 'Позиций';

  @override
  String get invSource => 'Источник';

  @override
  String invInvoiceShort(String invoice) {
    return 'накл. $invoice';
  }

  @override
  String get invReceiptDocTitle => 'Документ прихода';

  @override
  String invReceiptPostedToast(String number) {
    return 'Приход №$number проведён';
  }

  @override
  String invReceiptPostedToastDetails(String number, String details) {
    return 'Приход №$number проведён · $details';
  }

  @override
  String invReverseTitle(String number) {
    return 'Сторнировать приход №$number?';
  }

  @override
  String get invReverseInfo =>
      'Остатки товаров уменьшатся на количество из документа, себестоимость будет пересчитана. Розничные цены, изменённые этим приходом, вернутся к прежним, если их не меняли позже.';

  @override
  String invReverseSupplierDebt(String supplier, String amount) {
    return 'Долг перед поставщиком $supplier уменьшится на $amount.';
  }

  @override
  String get invReverseIrreversible => 'Отменить сторно нельзя.';

  @override
  String get invReverseReasonLabel => 'Причина сторно *';

  @override
  String get invReverseReasonRequired => 'Укажите причину сторно';

  @override
  String get invReverse => 'Сторнировать';

  @override
  String get invDocNotFound => 'Документ не найден';

  @override
  String get invDocNotFoundMessage =>
      'Возможно, он был удалён или ещё не синхронизирован';

  @override
  String get invSupplierInvoice => 'Накладная поставщика';

  @override
  String get invManualReceipt => 'Ручной приход';

  @override
  String get invAcceptedBy => 'Принял';

  @override
  String invReasonLine(String reason) {
    return 'Причина: $reason';
  }

  @override
  String invTotalsLine(String count, String qty) {
    return 'Позиций: $count · количество $qty';
  }

  @override
  String invTotalLine(String amount) {
    return 'Итого: $amount';
  }

  @override
  String get invPositionsTitle => 'Позиции';

  @override
  String get invNoLinesInDoc => 'В документе нет позиций';

  @override
  String invReversedToast(String number) {
    return 'Приход №$number сторнирован';
  }

  @override
  String get invQtyShort => 'Кол-во';

  @override
  String get invPurchasePrice => 'Цена закупки';

  @override
  String get invNewRetailPrice => 'Новая розн. цена';

  @override
  String invWasPrice(String amount) {
    return 'было $amount';
  }

  @override
  String invPriceWas(String price, String old) {
    return '$price (было $old)';
  }

  @override
  String invRetailPriceLine(String price) {
    return 'Розничная цена: $price';
  }

  @override
  String get invNewReceipt => 'Новый приход';

  @override
  String get invDocuments => 'Документы';

  @override
  String invScanNotFound(String code) {
    return 'Товар со штрихкодом/артикулом «$code» не найден';
  }

  @override
  String get invAddToReceipt => 'Добавить в приход';

  @override
  String get invClearDocTitle => 'Очистить документ?';

  @override
  String get invClearDocMessage => 'Все позиции будут удалены из документа.';

  @override
  String get invCheckFields => 'Проверьте выделенные поля';

  @override
  String get invPostReceiptTitle => 'Провести приход?';

  @override
  String invPostReceiptMessage(String count, String amount) {
    return 'Позиций: $count\nСумма: $amount';
  }

  @override
  String invPostReceiptDebt(String supplier, String amount) {
    return 'Долг перед «$supplier» увеличится на $amount';
  }

  @override
  String get invPost => 'Провести';

  @override
  String invLinesFor(String count, String amount) {
    return '$count поз. на $amount';
  }

  @override
  String invPositionsLower(String count) {
    return 'позиций $count';
  }

  @override
  String get invPostReceipt => 'Провести приход';

  @override
  String get invSupplierHelper =>
      'Если указан, сумма прихода добавится к долгу поставщику';

  @override
  String get invInvoiceNoShort => '№ накладной';

  @override
  String get invInvoiceNoLong => '№ накладной поставщика';

  @override
  String get invScanShort => 'Штрихкод или артикул';

  @override
  String get invScanLong => 'Сканируйте штрихкод или введите артикул';

  @override
  String get invAddProduct => 'Добавить товар';

  @override
  String get invEmptyDoc => 'Документ пуст';

  @override
  String get invEmptyDocMessage =>
      'Отсканируйте товар или нажмите «Добавить товар». Для приёмки по заказу поставщику используйте раздел «Закупки».';

  @override
  String get invSpecifyPurchasePrice => 'Укажите цену закупки';

  @override
  String get invNewPrice => 'Новая цена';

  @override
  String get invNoPricePermission => 'Нет права менять цены';

  @override
  String get invInvalidPrice => 'Неверная цена';

  @override
  String get invDeleteLine => 'Удалить строку';

  @override
  String invLineInfo(String qty, String price) {
    return 'Остаток $qty · розн. $price';
  }

  @override
  String invMarkupPart(String percent) {
    return 'наценка $percent%';
  }

  @override
  String get invNewCount => 'Новая инвентаризация';

  @override
  String get invSelectCount => 'Выберите инвентаризацию';

  @override
  String get invSelectCountMessage =>
      'или создайте новую, чтобы сверить фактические остатки с учётными';

  @override
  String get invNoCountsYet => 'Инвентаризаций ещё не было';

  @override
  String get invNoCountsMessage =>
      'Регулярные пересчёты помогают вовремя находить недостачи';

  @override
  String invCountTitle(String number) {
    return 'Инвентаризация №$number';
  }

  @override
  String get invAddToCount => 'Добавить товар в инвентаризацию';

  @override
  String get invAddAtLeastOneProduct => 'Добавьте хотя бы один товар';

  @override
  String get invSelected => 'Выбранные';

  @override
  String get invCategoryRequired => 'Категория *';

  @override
  String get invRemove => 'Убрать';

  @override
  String get invCountNoteHint => 'зона, ответственный';

  @override
  String get invCountCreateInfo =>
      'Учётные остатки фиксируются в момент создания. Продажи во время пересчёта учитываются при проведении: расхождение считается от текущего остатка.';

  @override
  String invProductNotFound(String code) {
    return 'Товар «$code» не найден';
  }

  @override
  String get invNotInSheetTitle => 'Товара нет в ведомости';

  @override
  String invNotInSheetMessage(String name, String unit) {
    return '«$name» не входит в эту инвентаризацию. Добавить и засчитать 1 $unit?';
  }

  @override
  String invAddedOne(String name) {
    return '«$name» добавлен: 1';
  }

  @override
  String invCompleteTitle(String number) {
    return 'Провести инвентаризацию №$number?';
  }

  @override
  String invCompleteCounted(String counted, String total) {
    return 'Посчитано позиций: $counted из $total.';
  }

  @override
  String invCompleteUncounted(String count) {
    return 'Не посчитано: $count — их остатки не изменятся.';
  }

  @override
  String invCompleteSurplus(String count) {
    return 'Излишки: $count поз.';
  }

  @override
  String invCompleteSurplusSum(String count, String amount) {
    return 'Излишки: $count поз. на $amount';
  }

  @override
  String invCompleteShortage(String count) {
    return 'Недостача: $count поз.';
  }

  @override
  String invCompleteShortageSum(String count, String amount) {
    return 'Недостача: $count поз. на $amount';
  }

  @override
  String invCompleteNet(String amount) {
    return 'Итог: $amount';
  }

  @override
  String invCompleteChanged(String count) {
    return 'По $count поз. остаток изменился после создания ведомости (продажи, приходы). Расхождения считаются от остатка на момент подсчёта строки; продажи и приходы после подсчёта сохраняются.';
  }

  @override
  String get invCompleteFinal =>
      'Остатки будут приведены к фактическим. Действие необратимо.';

  @override
  String invCountCompletedToast(String number) {
    return 'Инвентаризация №$number проведена';
  }

  @override
  String invCancelCountTitle(String number) {
    return 'Отменить инвентаризацию №$number?';
  }

  @override
  String get invCancelCountMessage =>
      'Введённые данные сохранятся в истории, остатки не изменятся.';

  @override
  String get invCancelCount => 'Отменить инвентаризацию';

  @override
  String get invCountCancelledToast => 'Инвентаризация отменена';

  @override
  String get invCountNotFound => 'Инвентаризация не найдена';

  @override
  String invChangedWarning(String count) {
    return 'По $count поз. учётный остаток изменился после создания ведомости (продажи/приходы). Расхождение считается от текущего остатка.';
  }

  @override
  String get invScanPlusOne => 'Скан: +1 к факту';

  @override
  String get invSearchInSheet => 'Поиск в ведомости';

  @override
  String invFilterAllCount(String count) {
    return 'Все ($count)';
  }

  @override
  String invFilterUncounted(String count) {
    return 'Не посчитано ($count)';
  }

  @override
  String get invDiscrepancies => 'Расхождения';

  @override
  String get invNoLinesForFilter => 'Нет строк по фильтру';

  @override
  String invCreatedAt(String date) {
    return 'создана $date';
  }

  @override
  String invCompletedAt(String date) {
    return 'проведена $date';
  }

  @override
  String invCountedChip(String counted, String total) {
    return 'Посчитано $counted/$total';
  }

  @override
  String invSurplusChip(String count) {
    return 'Излишки $count';
  }

  @override
  String invShortageChip(String count) {
    return 'Недостача $count';
  }

  @override
  String get invSaving => 'Сохранение…';

  @override
  String get invDraftSaved => 'Черновик сохранён';

  @override
  String get invBlank => 'Бланк';

  @override
  String get invCancelShort => 'Отменить';

  @override
  String get invProductBookStock => 'Товар · учётный остаток';

  @override
  String get invFact => 'Факт';

  @override
  String get invDiff => 'Разница';

  @override
  String invBookShort(String qty) {
    return 'учёт $qty';
  }

  @override
  String invNowShort(String qty) {
    return 'сейчас $qty';
  }

  @override
  String get invFactHint => 'факт';

  @override
  String get invNotCounted => 'не считали';

  @override
  String get invNumberQ => 'число?';

  @override
  String get invInvalidShort => 'неверно';

  @override
  String invSheetTitle(String number) {
    return 'Инвентаризационная ведомость №$number';
  }

  @override
  String invPageOf(String page, String total) {
    return 'стр. $page/$total';
  }

  @override
  String invSheetSubtitle(String store, String date, String count) {
    return '$store · создана $date · позиций $count';
  }

  @override
  String get invCountedBy => 'Считал: ____________________';

  @override
  String get invCheckedBy => 'Проверил: ____________________';

  @override
  String invDateLine(String date) {
    return 'Дата: $date';
  }

  @override
  String get invBarcodeSku => 'Штрихкод / арт.';

  @override
  String get invUnitShort => 'Ед.';

  @override
  String get invBook => 'Учёт';

  @override
  String invCountFileName(String number) {
    return 'Инвентаризация $number';
  }

  @override
  String invReceiptPdfTitle(String number, String date) {
    return 'Приходная накладная №$number от $date';
  }

  @override
  String get invHandedBy => 'Сдал: ____________________';

  @override
  String get invAcceptedByLine => 'Принял: ____________________';

  @override
  String get invBasis => 'Основание';

  @override
  String invSupplierOrderRef(String number) {
    return 'Заказ поставщику №$number';
  }

  @override
  String get invReversedCaps => 'СТОРНИРОВАН';

  @override
  String get invNewRetailShort => 'Новая розн.';

  @override
  String invReceiptFileName(String number) {
    return 'Приход $number';
  }

  @override
  String get invNeedAttention => 'Требуют внимания';

  @override
  String get invDocRequisites => 'Реквизиты';

  @override
  String get invDiffLabel => 'Расхождений';

  @override
  String get invShortageLabel => 'Недостача';

  @override
  String get invSurplusLabel => 'Излишек';

  @override
  String get invQuickSum => 'Сумма прихода';

  @override
  String get invQuickAfter => 'После прихода';

  @override
  String get invUnitsLabel => 'Единиц';

  @override
  String get invPriceChangedLabel => 'Изменили цену';

  @override
  String get invWasLabel => 'Было по учёту';

  @override
  String get invHubReceiptHint => 'Принять товар от поставщика, сканер камерой';

  @override
  String get invHubCountHint => 'Пересчитать товар на складе';

  @override
  String get invHubLookupHint => 'Остаток и цена по штрихкоду или названию';

  @override
  String get invHubBalances => 'Остатки и движения';

  @override
  String get invHubBalancesHint => 'Остатки, списание, журнал движений';

  @override
  String get invHubBack => 'К плиткам склада';

  @override
  String get invLookupTitle => 'Поиск товара';

  @override
  String get invLookupHint => 'Название, артикул или штрихкод';

  @override
  String invLookupNotFound(String code) {
    return 'Товар со штрихкодом $code не найден';
  }

  @override
  String get invLookupCreateHint =>
      'Можно создать карточку товара с этим штрихкодом.';

  @override
  String get invLookupStartHint =>
      'Отсканируйте штрихкод камерой или введите название.';

  @override
  String get invLookupToReceipt => 'В приход';

  @override
  String invLookupAddedToReceipt(String name) {
    return '«$name» добавлен в приход';
  }

  @override
  String get invLookupMinStock => 'Мин. остаток';

  @override
  String invNotInSheetBatchTitle(String count) {
    return 'Не из ведомости: $count';
  }

  @override
  String get invNotInSheetBatchMessage =>
      'Эти товары отсканированы камерой, но их нет в ведомости. Добавить их с отсканированным количеством?';

  @override
  String invNotInSheetAdded(String count) {
    return 'Добавлено в ведомость: $count';
  }

  @override
  String invNotInSheetPending(String name, String qty) {
    return '$name: $qty — нет в ведомости, спросим при закрытии камеры';
  }

  @override
  String get invHubInvoicePhoto => 'Накладная по фото';

  @override
  String get invHubInvoicePhotoHint =>
      'Сфотографируйте накладную — строки прихода заполнятся сами, проверьте их';

  @override
  String invHubDrafts(String n) {
    return 'Черновики приходов · $n';
  }

  @override
  String get invHubDraftsHint => 'Не проведённые приходы с телефона и кассы';

  @override
  String get invDraftsTitle => 'Черновики приходов';

  @override
  String invDraftsSegment(String n) {
    return 'Черновики ($n)';
  }

  @override
  String get invDraftsEmpty => 'Черновиков нет';

  @override
  String get invDraftsEmptyHint =>
      'Черновик появляется после разбора накладной по фото на телефоне.';

  @override
  String invDraftUnmatched(String n) {
    return 'Без товара: $n';
  }

  @override
  String get invDraftUnsent => 'Не отправлено';

  @override
  String get invDraftDiscard => 'Удалить черновик';

  @override
  String get invDraftDiscardTitle => 'Удалить черновик?';

  @override
  String get invDraftDiscardMessage =>
      'Черновик исчезнет из списка на всех устройствах. Проведённые приходы не изменятся.';

  @override
  String get invDraftOpen => 'Открыть черновик';

  @override
  String get invDraftReplaceTitle => 'Заменить текущий приход?';

  @override
  String get invDraftReplaceMessage =>
      'В форме уже есть строки. Они будут заменены строками черновика.';

  @override
  String invDraftMissingProducts(String n) {
    return 'Строк без товара пропущено: $n';
  }

  @override
  String invDraftLinesAveraged(String names) {
    return 'Строки одного товара с разной ценой объединены, цена — средняя: $names. Проверьте закупочную цену.';
  }

  @override
  String invDraftLoaded(String author, String date) {
    return 'Черновик: $author, $date';
  }

  @override
  String get invDraftLoadedHint =>
      'Проверьте строки и проведите приход. Черновик отметится проведённым.';

  @override
  String invDraftPricesProposed(String n, String author) {
    return 'Предложено новых розничных цен: $n (автор: $author). Они применятся, только если вы их включите.';
  }

  @override
  String invDraftPricesNoRight(String n) {
    return 'В черновике $n предложенных цен; у вас нет права менять цены, они не применятся.';
  }

  @override
  String get invDraftPricesApply => 'Применить цены';

  @override
  String get invDraftPricesUnapply => 'Не менять цены';

  @override
  String get invDraftUnlink => 'Отвязать от черновика';

  @override
  String invDraftAlreadyPosted(String device, String doc) {
    return 'Черновик уже проведён на устройстве $device (приход №$doc).';
  }

  @override
  String get invDraftOfflineCheck =>
      'Нет связи с облаком: дубли проверены только по данным этого устройства.';

  @override
  String get invDupTitle => 'Накладная уже оприходована';

  @override
  String get invDupWarnTitle => 'Возможный дубль накладной';

  @override
  String get invDupBadge => 'Возможный дубль накладной';

  @override
  String invDupPosted(String no, String doc, String date) {
    return 'Накладная №$no этого поставщика уже оприходована: приход №$doc от $date.';
  }

  @override
  String invDupPostedLongAgo(String no, String doc, String date) {
    return 'Номер $no уже был в приходе №$doc от $date (больше 180 дней назад). Проверьте, что это другая накладная.';
  }

  @override
  String invDupReversed(String no, String doc) {
    return 'Накладная №$no была в приходе №$doc, он сторнирован.';
  }

  @override
  String invDupDraft(String no, String date) {
    return 'Накладная №$no уже есть в черновике от $date.';
  }

  @override
  String invDupSameAmountReceipt(String doc, String date) {
    return 'Похожий приход: тот же поставщик и сумма — №$doc от $date.';
  }

  @override
  String invDupSameAmountDraft(String date) {
    return 'Похожий черновик: тот же поставщик и сумма, от $date.';
  }

  @override
  String invDupSamePhoto(String date) {
    return 'Это фото уже импортировано ($date).';
  }

  @override
  String get invDupOpenReceipt => 'Открыть приход';

  @override
  String get invDupOpenDraft => 'Открыть черновик';

  @override
  String get invDupContinue => 'Продолжить';

  @override
  String get invDupPostAnyway => 'Всё равно провести…';

  @override
  String get invDupSaveAnyway => 'Всё равно сохранить…';

  @override
  String get invDupOverrideTitle => 'Почему это не дубль?';

  @override
  String get invDupOverrideReason => 'Причина (попадёт в журнал)';

  @override
  String get invCaptureTitle => 'Накладная по фото';

  @override
  String get invCaptureHint =>
      'Положите накладную ровно, без тени, чтобы весь лист был в кадре. Распознавание работает на телефоне без интернета и может ошибаться — строки нужно проверить.';

  @override
  String get invCaptureTake => 'Сфотографировать';

  @override
  String get invCapturePick => 'Выбрать фото';

  @override
  String get invCaptureImages => 'Изображения';

  @override
  String get invCapturePending =>
      'Есть фото, снятое перед закрытием приложения.';

  @override
  String get invCaptureUsePending => 'Продолжить с последним фото';

  @override
  String get invCaptureRotateHint =>
      'Строки текста должны идти слева направо — поверните фото, если нужно.';

  @override
  String get invCaptureRotateLeft => 'Повернуть влево';

  @override
  String get invCaptureRotateRight => 'Повернуть вправо';

  @override
  String get invCaptureLangRuUz => 'Русский + узбекский';

  @override
  String get invCaptureLangRuEn => 'Русский + английский';

  @override
  String get invCaptureLangUzCyr => 'Узбекский (кириллица) + русский';

  @override
  String get invCaptureLangAll => 'Все четыре языка';

  @override
  String get invCaptureLangAllSlow =>
      'Все языки — медленнее и требует больше памяти.';

  @override
  String get invCaptureRecognize => 'Распознать';

  @override
  String get invCaptureAnother => 'Другое фото';

  @override
  String get invCaptureRunning => 'Распознаём… обычно 5–30 секунд';

  @override
  String get invCaptureCameraDenied =>
      'Нет доступа к камере — разрешите его в настройках телефона';

  @override
  String get invCaptureFailed => 'Не удалось получить фото';

  @override
  String get invCaptureOcrFailed =>
      'Не удалось распознать фото — попробуйте ещё раз или переснимите';

  @override
  String get invReviewTitle => 'Проверка накладной';

  @override
  String get invReviewSource => 'Фото и распознанный текст';

  @override
  String get invReviewPhoto => 'Фото';

  @override
  String get invReviewOcrText => 'Распознанный текст';

  @override
  String invReviewSupplierPrinted(String name) {
    return 'На накладной: $name';
  }

  @override
  String get invReviewDate => 'Дата накладной';

  @override
  String get invReviewDateHint => 'дд.мм.гггг';

  @override
  String get invReviewDateInvalid => 'Дата в виде 14.11.2026';

  @override
  String get invReviewInvoiceTotal => 'Итого по накладной';

  @override
  String get invReviewUnreadable => 'Текст не распознан';

  @override
  String get invReviewUnreadableHint =>
      'Поверните фото или переснимите ровно, при хорошем свете. Строки можно добавить сканером.';

  @override
  String invReviewMerged(String n) {
    return 'Одинаковые строки объединены: $n';
  }

  @override
  String get invReviewUndoMerge => 'Отменить объединение';

  @override
  String get invReviewBandAuto => 'Товар найден';

  @override
  String get invReviewBandSuggested => 'Похожий товар — подтвердите';

  @override
  String get invReviewBandUnmatched =>
      'Товар не найден — выберите или создайте';

  @override
  String get invReviewPickProduct => 'Выбрать товар';

  @override
  String get invReviewRemoveLine => 'Не принимать строку';

  @override
  String invReviewLineSum(String sum) {
    return 'Сумма строки: $sum';
  }

  @override
  String invReviewFlagSum(String sum) {
    return 'Кол-во × цена не равно сумме в накладной ($sum)';
  }

  @override
  String invReviewFlagUnit(String unit) {
    return 'В накладной другая единица: $unit. Если в упаковке несколько штук — пересчитайте количество и цену за единицу товара';
  }

  @override
  String get invReviewFlagLowConf => 'Текст строки распознан неуверенно';

  @override
  String get invReviewFlagSamePrice =>
      'Тот же товар в другой строке с другой ценой';

  @override
  String invReviewFlagMerged(String n) {
    return 'Объединено строк: $n';
  }

  @override
  String invReviewTotalOk(String total) {
    return 'Сходится с итогом накладной ($total)';
  }

  @override
  String invReviewTotalDiff(String total, String diff) {
    return 'Итог накладной $total, разница $diff — проверьте строки';
  }

  @override
  String get invReviewCheckAll =>
      'Проверьте все строки — распознавание может ошибаться.';

  @override
  String get invReviewSaveDraft => 'Сохранить черновик';

  @override
  String get invReviewCreateDraft => 'Создать черновик прихода';

  @override
  String invReviewUnmatchedLeft(String n) {
    return 'Выберите товар для всех строк (осталось $n) или сохраните черновик';
  }

  @override
  String get invReviewAddByScanner => 'Добавить строки сканером';

  @override
  String get invHubSellHint => 'Касса на телефоне: товар камерой, оплата, чек';

  @override
  String invImeiPending(String imei) {
    return 'IMEI $imei запомнен — отсканируйте штрихкод товара этой коробки';
  }

  @override
  String invImeiJoinAsk(String imei, String name) {
    return 'IMEI $imei: у всех телефонов уже есть IMEI. Это IMEI 2 последнего телефона «$name»?';
  }

  @override
  String get invImeiJoinYes => 'Да, IMEI 2';

  @override
  String invCountPhoneTwice(String name, String imei) {
    return '$name: телефон с IMEI $imei уже посчитан';
  }

  @override
  String invCountImeiUnknown(String imei) {
    return 'IMEI $imei нет ни у одного телефона — посчитайте коробку по штрихкоду товара';
  }

  @override
  String invImeiPendingReplaced(String imei, String old) {
    return 'IMEI $imei запомнен вместо $old (это другая коробка) — отсканируйте штрихкод товара этой коробки';
  }

  @override
  String invReceiptRemovePhones(String name, String count) {
    return 'Удалить строку «$name» вместе с отсканированными IMEI ($count)?';
  }

  @override
  String invCountSameBoxImei(String name, String imei) {
    return '$name: IMEI $imei — той же коробки, что штрихкод перед ним. Не считаем второй раз';
  }

  @override
  String invCountSameBoxBarcode(String name) {
    return '$name: штрихкод той же коробки, что IMEI перед ним. Не считаем второй раз';
  }

  @override
  String get mktTitle => 'Маркетинг';

  @override
  String get mktTabPromos => 'Акции';

  @override
  String get mktTabGiftCards => 'Сертификаты';

  @override
  String get mktTabLoyalty => 'Лояльность';

  @override
  String get mktTabMailing => 'Рассылки';

  @override
  String get mktTypePercentOrder => 'Скидка % на чек';

  @override
  String get mktTypeAmountOrder => 'Скидка суммой на чек';

  @override
  String get mktTypePercentCategory => 'Скидка % на категорию';

  @override
  String get mktTypePercentProduct => 'Скидка % на товар';

  @override
  String get mktTypeBuyXGetY => 'Купи X — получи Y';

  @override
  String get mktTypePromoCode => 'Промокод';

  @override
  String get mktHelpPercentOrder =>
      'Процент от суммы чека после скидок по позициям. Можно задать минимальную сумму чека. Из скидок на чек применяется только одна — самая выгодная.';

  @override
  String get mktHelpAmountOrder =>
      'Фиксированная сумма скидки на чек (например, 10 000 при покупке от 100 000). Распределяется по позициям пропорционально — возвраты считаются точно.';

  @override
  String get mktHelpPercentCategory =>
      'Процент на все товары выбранной категории. Не суммируется с другими скидками на позицию и персональной скидкой клиента — берётся лучшая.';

  @override
  String get mktHelpPercentProduct =>
      'Процент на один товар. Не суммируется с другими скидками на позицию — берётся лучшая.';

  @override
  String get mktHelpBuyXGetY =>
      'При покупке X штук товара ещё Y штук бесплатно. Например, «2+1»: каждая третья единица бесплатно. Работает на одну позицию товара.';

  @override
  String get mktHelpPromoCode =>
      'Скидка на чек по коду, который кассир вводит на кассе. Можно задать процент или сумму и минимальную сумму чека. Конкурирует с другими скидками на чек — применяется лучшая.';

  @override
  String get mktStatusActive => 'Активна';

  @override
  String get mktStatusScheduled => 'Запланирована';

  @override
  String get mktStatusFinished => 'Завершена';

  @override
  String get mktStatusDisabled => 'Выключена';

  @override
  String get mktErrEnterName => 'Введите название акции';

  @override
  String get mktErrSelectType => 'Выберите тип акции';

  @override
  String get mktErrEnterPercent => 'Укажите процент скидки';

  @override
  String get mktErrPercentRange =>
      'Процент скидки должен быть больше 0 и не больше 100';

  @override
  String get mktErrEnterAmount => 'Укажите сумму скидки';

  @override
  String mktErrPromoCodeMinAmount(String amount) {
    return 'Сумма скидки по промокоду должна быть не меньше $amount';
  }

  @override
  String get mktErrDiscountAboveMin =>
      'Скидка не может быть больше минимальной суммы чека';

  @override
  String get mktErrSelectCategory => 'Выберите категорию';

  @override
  String get mktErrSelectProduct => 'Выберите товар';

  @override
  String get mktErrBuyMin => '«Купи» — минимум 1 шт.';

  @override
  String get mktErrGetMin => '«Получи» — минимум 1 шт.';

  @override
  String get mktErrQtyTooLarge => 'Слишком большое количество';

  @override
  String get mktErrEnterCode => 'Введите промокод';

  @override
  String get mktErrCodeTooShort => 'Промокод — минимум 3 символа';

  @override
  String get mktErrCodeTooLong => 'Промокод слишком длинный';

  @override
  String get mktErrCodeChars => 'Промокод: только буквы, цифры, «-» и «_»';

  @override
  String mktErrCodeTaken(String code) {
    return 'Промокод $code уже используется в другой активной акции';
  }

  @override
  String get mktErrMinNegative =>
      'Минимальная сумма не может быть отрицательной';

  @override
  String get mktErrEndBeforeStart =>
      'Дата окончания должна быть не раньше даты начала';

  @override
  String mktDescMinOrder(String amount) {
    return ' от $amount';
  }

  @override
  String mktDescOrder(String value, String min) {
    return '$value на чек$min';
  }

  @override
  String mktDescCategory(String value, String target) {
    return '$value на категорию «$target»';
  }

  @override
  String mktDescProduct(String value, String target) {
    return '$value на «$target»';
  }

  @override
  String mktDescBuyXGetY(String buy, String get, String target) {
    return '$buy+$get: купи $buy, ещё $get бесплатно — «$target»';
  }

  @override
  String mktDescPromoCode(String code, String value, String min) {
    return 'Код $code: $value на чек$min';
  }

  @override
  String get mktPeriodUnlimited => 'Бессрочно';

  @override
  String mktPeriodUntil(String date) {
    return 'по $date';
  }

  @override
  String mktPeriodFrom(String date) {
    return 'с $date';
  }

  @override
  String get mktPromoSaved => 'Акция сохранена';

  @override
  String get mktDeletePromoTitle => 'Удалить акцию?';

  @override
  String mktDeletePromoMessage(String name) {
    return '«$name» перестанет применяться на кассе. Проданные чеки не изменятся.';
  }

  @override
  String get mktPromoDeleted => 'Акция удалена';

  @override
  String get mktPromoSearchHint => 'Название или промокод';

  @override
  String get mktNewPromo => 'Новая акция';

  @override
  String get mktTestOnReceipt => 'Проверить на чеке';

  @override
  String mktChipAll(String count) {
    return 'Все $count';
  }

  @override
  String get mktPromosEmptyTitle => 'Акций пока нет';

  @override
  String get mktPromosEmptyMessage =>
      'Создайте скидку на чек, на категорию или товар, «2+1» или промокод. Касса применит её автоматически.';

  @override
  String get mktCreatePromo => 'Создать акцию';

  @override
  String get mktPromosNoMatch => 'Нет акций с таким фильтром';

  @override
  String get mktTurnOff => 'Выключить';

  @override
  String get mktTurnOn => 'Включить';

  @override
  String get mktDuplicate => 'Дублировать';

  @override
  String get mktEditPromo => 'Редактирование акции';

  @override
  String mktCopyName(String name) {
    return '$name (копия)';
  }

  @override
  String get mktProductDeleted => 'Товар удалён';

  @override
  String get mktStartDate => 'Дата начала';

  @override
  String get mktLastDay => 'Последний день акции';

  @override
  String get mktPromoProduct => 'Товар для акции';

  @override
  String get mktNameLabel => 'Название *';

  @override
  String get mktNameHint => 'Например: Скидка выходного дня';

  @override
  String get mktEnterName => 'Введите название';

  @override
  String get mktPromoType => 'Тип акции';

  @override
  String get mktValidityPeriod => 'Период действия';

  @override
  String get mktDateFrom => 'С';

  @override
  String get mktDateTo => 'По (включительно)';

  @override
  String get mktPromoEnabled => 'Акция включена';

  @override
  String mktStatusLine(String status) {
    return 'Статус: $status';
  }

  @override
  String get mktUnlimited => 'не ограничено';

  @override
  String get mktPromoCodeLabel => 'Промокод *';

  @override
  String get mktMin3Chars => 'Минимум 3 символа';

  @override
  String get mktDiscountColon => 'Скидка:';

  @override
  String mktAmountIn(String currency) {
    return 'сумма, $currency';
  }

  @override
  String get mktCreateCategoriesFirst =>
      'Сначала создайте категории в разделе «Товары»';

  @override
  String get mktCategoryLabel => 'Категория *';

  @override
  String get mktProductLabel => 'Товар *';

  @override
  String get mktPickProduct => 'Выбрать товар…';

  @override
  String get mktBuyQty => 'Купи (шт.)';

  @override
  String get mktGetQty => 'Получи бесплатно (шт.)';

  @override
  String get mktMin1 => 'Минимум 1';

  @override
  String mktBuyGetPreview(String total, String free) {
    return 'В чеке из $total шт. — $free шт. бесплатно';
  }

  @override
  String get mktDiscountLabel => 'Скидка *';

  @override
  String get mktEnterPercent => 'Введите процент';

  @override
  String get mktPercentRangeShort => 'Больше 0 и не больше 100';

  @override
  String get mktDiscountAmountLabel => 'Сумма скидки *';

  @override
  String get mktMinOrderLabel => 'Мин. сумма чека';

  @override
  String get mktMinOrderHelper => 'Пусто — без ограничения';

  @override
  String get mktSimTitle => 'Проверка акций на чеке';

  @override
  String get mktSimAddProductTitle => 'Добавить товар в тестовый чек';

  @override
  String mktSimIntro(String count) {
    return 'Добавьте товары и посмотрите, какие скидки применит касса. Действует активных акций: $count. Скидки на позицию не суммируются — берётся лучшая из акции на товар/категорию, «N+M» и персональной скидки клиента. Из скидок на чек (акция на чек, промокод) применяется одна, самая выгодная.';
  }

  @override
  String get mktSimAddProduct => 'Добавить товар';

  @override
  String get mktSimCustomerDiscount => 'Скидка клиента';

  @override
  String get mktSim0To100 => 'От 0 до 100';

  @override
  String get mktSimEmptyTitle => 'Тестовый чек пуст';

  @override
  String get mktSimEmptyMessage => 'Добавьте один или несколько товаров';

  @override
  String mktSimPricePer(String price, String unit) {
    return '$price за $unit';
  }

  @override
  String mktSimOrderShare(String amount) {
    return '−$amount · доля скидки на чек';
  }

  @override
  String get mktSimQtyPositive => 'Укажите количество больше нуля';

  @override
  String get mktSimQtyShort => 'Кол-во';

  @override
  String get mktRemove => 'Убрать';

  @override
  String get mktSimSubtotal => 'Сумма без скидок';

  @override
  String get mktSimToPay => 'К оплате';

  @override
  String get mktSimCodeAccepted => 'Промокод принят';

  @override
  String get mktSimCodeRejected =>
      'Промокод не найден, не активен или сумма чека меньше минимальной';

  @override
  String get mktSimApplied => 'Применённые скидки:';

  @override
  String get mktSimNone => 'нет';

  @override
  String get mktLoyaltyProgram => 'Бонусная программа';

  @override
  String get mktLoyaltyOn => 'Включена';

  @override
  String get mktLoyaltyOff => 'Выключена';

  @override
  String get mktLoyaltyEarn => 'Начисление';

  @override
  String mktLoyaltyEarnValue(String percent) {
    return '$percent% от оплаченной суммы (без учёта оплаты бонусами)';
  }

  @override
  String get mktLoyaltyRedeem => 'Оплата бонусами';

  @override
  String mktLoyaltyRedeemValue(String percent) {
    return 'до $percent% суммы чека';
  }

  @override
  String get mktLoyaltyRate => 'Курс';

  @override
  String mktLoyaltyRateValue(String amount) {
    return '1 бонус = $amount';
  }

  @override
  String get mktLoyaltyNote =>
      'Бонусы начисляются автоматически при продаже клиенту и списываются пропорционально при возврате.';

  @override
  String get mktOpenSettings => 'Открыть настройки';

  @override
  String get mktNoSettingsRight => 'Нет права изменять настройки';

  @override
  String get mktEditInSettings => 'Изменить в настройках';

  @override
  String get mktStatLiability => 'Бонусные обязательства';

  @override
  String get mktStatLiabilityShort => 'Обязательства';

  @override
  String mktStatHolders(String count) {
    return 'у $count клиентов';
  }

  @override
  String get mktStatEarned30 => 'Начислено за 30 дней';

  @override
  String get mktStatEarned => 'Начислено';

  @override
  String get mktStat30Days => 'за 30 дней';

  @override
  String get mktStatSpent30 => 'Списано за 30 дней';

  @override
  String get mktStatSpent => 'Списано';

  @override
  String get mktStatAdjusted30 => 'Корректировки за 30 дней';

  @override
  String get mktStatAdjusted => 'Корректировки';

  @override
  String get mktStatAdjustedHint => 'вручную и при возвратах';

  @override
  String mktTplBirthday(String name, String store) {
    return 'Здравствуйте, $name! $store поздравляет вас с днём рождения! Ждём вас за подарком.';
  }

  @override
  String mktTplSleeping(String name, String store, String bonus) {
    return 'Здравствуйте, $name! Давно не виделись — в $store много новинок. Ваши бонусы: $bonus. Ждём вас!';
  }

  @override
  String mktTplDebt(String name, String store, String debt) {
    return 'Здравствуйте, $name! Напоминаем, что ваш долг в $store составляет $debt. Спасибо!';
  }

  @override
  String mktTplVip(String name, String store, String bonus) {
    return 'Здравствуйте, $name! Вы — наш VIP-клиент. Для вас в $store особые предложения. Ваши бонусы: $bonus.';
  }

  @override
  String mktTplAll(String name) {
    return 'Здравствуйте, $name! ';
  }

  @override
  String get mktOurStore => 'наш магазин';

  @override
  String get mktSegment => 'Сегмент';

  @override
  String get mktMessageText => 'Текст сообщения';

  @override
  String mktTemplateVars(
    String name,
    String fullname,
    String store,
    String debt,
    String bonus,
    String discount,
  ) {
    return 'Подстановки: $name — имя, $fullname, $store, $debt, $bonus, $discount';
  }

  @override
  String mktPhonesCopied(String count) {
    return 'Скопировано телефонов: $count';
  }

  @override
  String mktCopyPhones(String count) {
    return 'Копировать телефоны ($count)';
  }

  @override
  String mktMessagesCopied(String count) {
    return 'Скопировано сообщений: $count';
  }

  @override
  String get mktCopyMessages => 'Копировать сообщения';

  @override
  String get mktSmsNote =>
      'SMS-шлюз не подключён: скопируйте список и отправьте сообщения через мессенджер или телефон.';

  @override
  String mktNoPhoneNote(String count) {
    return 'Без телефона: $count клиент(ов) — они не попадут в список.';
  }

  @override
  String get mktNoPhone => 'нет телефона';

  @override
  String get mktToday => 'сегодня';

  @override
  String mktInDays(String days) {
    return 'через $days дн.';
  }

  @override
  String mktLastVisit(String date) {
    return 'был $date';
  }

  @override
  String mktPurchases(String amount) {
    return 'покупки $amount';
  }

  @override
  String get mktOverdue => 'просрочен';

  @override
  String get mktSegmentEmpty => 'В сегменте никого нет';

  @override
  String get mktGiftActive => 'Активен';

  @override
  String get mktGiftUsed => 'Использован';

  @override
  String get mktGiftExpired => 'Истёк';

  @override
  String get mktGiftBlocked => 'Заблокирован';

  @override
  String get mktErrUniqueCode => 'Не удалось сгенерировать уникальный код';

  @override
  String get mktErrUnblockVoided =>
      'Продажа сертификата аннулирована — разблокировка невозможна';

  @override
  String mktBlockTitle(String code) {
    return 'Заблокировать $code?';
  }

  @override
  String get mktGiftBlockedMsg => 'Сертификат заблокирован';

  @override
  String get mktGiftUnblockedMsg => 'Сертификат разблокирован';

  @override
  String get mktGiftSalesSegment => 'Продажи';

  @override
  String get mktNoSellRight => 'Нет права продавать';

  @override
  String get mktStatActiveShort => 'Активных';

  @override
  String get mktStatActive => 'Активных сертификатов';

  @override
  String get mktStatActiveHint => 'сертификатов';

  @override
  String get mktStatOutstandingShort => 'К погашению';

  @override
  String get mktStatOutstanding => 'Остаток к погашению';

  @override
  String get mktStatOutstandingHintShort => 'на сертификатах';

  @override
  String get mktStatOutstandingHint => 'обязательства магазина';

  @override
  String get mktGiftSearchHint => 'Код или клиент';

  @override
  String get mktGiftSaleTooltip => 'Продажа сертификата (аванс, не выручка)';

  @override
  String get mktIssue => 'Выпустить';

  @override
  String get mktCheckBalance => 'Проверить баланс';

  @override
  String get mktGiftsEmptyTitle => 'Сертификатов пока нет';

  @override
  String get mktGiftsEmptyMessage =>
      'Продавайте подарочные сертификаты — их можно принять в оплату на кассе.';

  @override
  String get mktIssueGift => 'Выпустить сертификат';

  @override
  String get mktCustomerLower => 'клиент';

  @override
  String get mktCodeCopied => 'Код скопирован';

  @override
  String mktOfAmount(String amount) {
    return 'из $amount';
  }

  @override
  String get mktFaceValueLower => 'номинал';

  @override
  String mktIssuedOn(String date) {
    return 'выпущен $date';
  }

  @override
  String get mktNoExpiryLower => 'бессрочный';

  @override
  String mktUntil(String date) {
    return 'до $date';
  }

  @override
  String get mktSaleDocument => 'Документ продажи';

  @override
  String get mktGiftBlank => 'Бланк сертификата';

  @override
  String get mktCopyCode => 'Копировать код';

  @override
  String get mktUnblock => 'Разблокировать';

  @override
  String get mktBlock => 'Заблокировать';

  @override
  String get mktGiftBalanceTitle => 'Баланс сертификата';

  @override
  String get mktCodeEnterOrScan => 'Код (введите или отсканируйте)';

  @override
  String get mktFind => 'Найти';

  @override
  String mktFaceValueAmount(String amount) {
    return 'Номинал $amount';
  }

  @override
  String get mktNoExpiry => 'Бессрочный';

  @override
  String mktValidUntil(String date) {
    return 'Действует до $date';
  }

  @override
  String get mktPdfGiftTitle => 'ПОДАРОЧНЫЙ СЕРТИФИКАТ';

  @override
  String mktPdfValidUntil(String date) {
    return 'Действителен до $date';
  }

  @override
  String get mktPdfGiftNote =>
      'Предъявите сертификат на кассе.\nОбмену на деньги не подлежит.';

  @override
  String mktVoidSaleTitle(String number) {
    return 'Аннулировать продажу №$number';
  }

  @override
  String get mktReasonRequired => 'Причина *';

  @override
  String mktVoidSaleQuestion(String number) {
    return 'Аннулировать продажу №$number?';
  }

  @override
  String mktVoidSaleMessage(String code, String amount, String payments) {
    return 'Сертификат $code будет заблокирован. Верните покупателю $amount: $payments. Возврат попадёт в текущую смену.';
  }

  @override
  String get mktVoid => 'Аннулировать';

  @override
  String mktSaleVoided(String number) {
    return 'Продажа №$number аннулирована';
  }

  @override
  String get mktBlank => 'Бланк';

  @override
  String get mktNoSaleDocument =>
      'Сертификат выпущен до появления документов продажи — документа нет, аннулирование недоступно.';

  @override
  String mktFaceValueLowerAmount(String amount) {
    return 'номинал $amount';
  }

  @override
  String get mktNoVoidRight => 'Нет права аннулировать продажи';

  @override
  String get mktOpenShiftToVoid => 'Откройте смену, чтобы аннулировать продажу';

  @override
  String get mktChecking => 'Проверяем…';

  @override
  String mktSaleNumber(String number) {
    return 'Продажа №$number';
  }

  @override
  String mktVoidedAt(String date) {
    return 'Аннулирована $date';
  }

  @override
  String get mktVoidTooltip =>
      'Сертификат будет заблокирован, деньги возвращаются покупателю';

  @override
  String get mktVoidSale => 'Аннулировать продажу';

  @override
  String get mktSaleCompleted => 'Проведена';

  @override
  String get mktSaleVoidedStatus => 'Аннулирована';

  @override
  String get mktPeriod7Days => '7 дней';

  @override
  String get mktPeriod30Days => '30 дней';

  @override
  String get mktPeriodAllTime => 'Всё время';

  @override
  String get mktGiftSalesEmptyTitle => 'Продаж сертификатов нет';

  @override
  String get mktGiftSalesEmptyMessage =>
      'За выбранный период нет документов с таким статусом.';

  @override
  String mktCompletedFor(String amount) {
    return 'проведено на $amount';
  }

  @override
  String mktVoidedCount(String count) {
    return 'аннулировано: $count';
  }

  @override
  String mktReasonLower(String reason) {
    return 'причина: $reason';
  }

  @override
  String get mktPayMixed => 'Смешанная';

  @override
  String get mktValidUntilInclusive => 'Действует до (включительно)';

  @override
  String mktPayExceeds(String amount) {
    return 'Карта и перевод больше номинала на $amount';
  }

  @override
  String get mktPayEnterCardTransfer => 'Укажите сумму картой и/или переводом';

  @override
  String mktPayTenderedShort(String amount) {
    return 'Получено меньше, чем нужно: $amount';
  }

  @override
  String get mktCodeExists => 'Такой код уже существует';

  @override
  String get mktValidUntilLabel => 'Действует до';

  @override
  String get mktNoExpiryCap => 'Без срока';

  @override
  String get mktBuyerOptional => 'Покупатель (необязательно)';

  @override
  String get mktNotSelected => 'Не выбран';

  @override
  String get mktRemoveBuyer => 'Убрать покупателя';

  @override
  String get mktGiftSaleTitle => 'Продажа сертификата';

  @override
  String get mktShiftClosedNote =>
      'Смена закрыта: откройте смену, чтобы продать сертификат.';

  @override
  String mktShiftAdvanceNote(String number) {
    return 'Смена №$number. Это аванс, не выручка: оплата попадёт в раздел «Сертификаты» отчёта смены.';
  }

  @override
  String get mktFaceValueRequired => 'Номинал *';

  @override
  String get mktGiftCodeRequired => 'Код сертификата *';

  @override
  String get mktGiftCodeHelper =>
      'Сгенерирован автоматически; можно отсканировать или ввести свой';

  @override
  String get mktGenerate => 'Сгенерировать';

  @override
  String get mktMin6Chars => 'Минимум 6 символов';

  @override
  String get mktMax32Chars => 'Максимум 32 символа';

  @override
  String get mktSellGift => 'Продать сертификат';

  @override
  String get mktTenderedCash => 'Получено наличными';

  @override
  String get mktTenderedHelper => 'Пусто — без сдачи';

  @override
  String get mktSlipNumber => 'Номер слипа (необязательно)';

  @override
  String get mktTransferNumber => 'Номер перевода (необязательно)';

  @override
  String get mktInCash => 'Наличными';

  @override
  String mktPrintFailed(String error) {
    return 'Не удалось напечатать: $error';
  }

  @override
  String get mktGiftSold => 'Сертификат продан';

  @override
  String get mktColCode => 'Код';

  @override
  String get mktColFaceValue => 'Номинал';

  @override
  String get mktColBalance => 'Остаток';

  @override
  String get mktColIssued => 'Продан';

  @override
  String get mktColValidUntil => 'Действует до';

  @override
  String get mktColCards => 'Сертификат';

  @override
  String notifOutOfStockTitle(String name) {
    return 'Закончился товар: $name';
  }

  @override
  String notifOutOfStockBody(String qty) {
    return 'Остаток $qty. Оформите закупку, чтобы не терять продажи.';
  }

  @override
  String notifLowStockTitle(String name) {
    return 'Мало товара: $name';
  }

  @override
  String notifLowStockBody(String qty, String min) {
    return 'Остаток $qty, минимальный — $min.';
  }

  @override
  String notifDebtTitle(String name) {
    return 'Просрочен долг: $name';
  }

  @override
  String notifDebtBody(String overdue, String date) {
    return 'Просрочено $overdue, срок оплаты истёк $date. Напомните клиенту об оплате.';
  }

  @override
  String notifDebtBodyPartial(String overdue, String debt, String date) {
    return 'Просрочено $overdue из $debt, срок оплаты истёк $date. Напомните клиенту об оплате.';
  }

  @override
  String notifBirthdayTitle(String name) {
    return 'День рождения: $name';
  }

  @override
  String get notifBirthdayBody =>
      'Поздравьте клиента и предложите подарок или бонусы.';

  @override
  String notifBirthdayBodyAge(String age) {
    return 'Исполняется $age. Поздравьте клиента и предложите подарок или бонусы.';
  }

  @override
  String notifShiftTitle(String number, String hours) {
    return 'Смена №$number открыта $hours ч';
  }

  @override
  String notifShiftBody(String date, String time) {
    return 'Открыта $date в $time. Закройте смену и сверьте наличные в кассе.';
  }

  @override
  String get notifKindLowStock => 'Мало товара';

  @override
  String get notifKindOutOfStock => 'Нет в наличии';

  @override
  String get notifKindDebt => 'Долги';

  @override
  String get notifKindBirthday => 'Дни рождения';

  @override
  String get notifKindShift => 'Смены';

  @override
  String get notifKindTask => 'Задачи';

  @override
  String get notifKindSystem => 'Система';

  @override
  String get notifDeleted => 'Уведомление удалено';

  @override
  String get notifUndo => 'Отменить';

  @override
  String get notifCheckNone => 'Проверка завершена — новых уведомлений нет';

  @override
  String notifCheckCreated(String count) {
    return 'Новых уведомлений: $count';
  }

  @override
  String get notifDeleteReadTitle => 'Удалить прочитанные?';

  @override
  String notifDeleteReadMessage(String count) {
    return 'Будет удалено уведомлений: $count. Непрочитанные останутся.';
  }

  @override
  String get notifDeleteReadDone => 'Прочитанные уведомления удалены';

  @override
  String get notifNoAccess =>
      'Нет доступа к разделу — обратитесь к администратору';

  @override
  String get notifAllReadShort => 'Все прочитаны';

  @override
  String notifUnreadCount(String count) {
    return 'Непрочитанных: $count';
  }

  @override
  String get notifCheckNowTooltip => 'Проверить сейчас (F5)';

  @override
  String get notifCheckNow => 'Проверить сейчас';

  @override
  String get notifReadAll => 'Прочитать все';

  @override
  String get notifAllRead => 'Все уведомления прочитаны';

  @override
  String get notifDeleteRead => 'Удалить прочитанные';

  @override
  String get notifEmptyTitle => 'Уведомлений нет';

  @override
  String get notifEmptyMessage =>
      'Здесь появятся напоминания о заканчивающихся товарах, просроченных долгах, днях рождения клиентов и незакрытых сменах. Проверка идёт автоматически каждые 10 минут.';

  @override
  String notifFilterAll(String count) {
    return 'Все ($count)';
  }

  @override
  String notifFilterUnread(String count) {
    return 'Непрочитанные ($count)';
  }

  @override
  String get notifNoneOfKind => 'Нет уведомлений этого типа';

  @override
  String get notifGoTo => 'Перейти';

  @override
  String get notifMarkUnread => 'Отметить непрочитанным';

  @override
  String get notifMarkRead => 'Отметить прочитанным';

  @override
  String notifUserLockedTitle(String name) {
    return '$name: вход заблокирован';
  }

  @override
  String notifUserLockedBody(String count, String time) {
    return 'Неверный PIN $count раз подряд, вход закрыт до $time. Снять блокировку можно в разделе «Персонал»';
  }

  @override
  String get notifKindCatalog => 'Каталог';

  @override
  String notifGapNoCostTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count товара без себестоимости — прибыль в отчётах неточная',
      many: '$count товаров без себестоимости — прибыль в отчётах неточная',
      few: '$count товара без себестоимости — прибыль в отчётах неточная',
      one: '$count товар без себестоимости — прибыль в отчётах неточная',
    );
    return '$_temp0';
  }

  @override
  String get notifGapNoCostBody =>
      'Откройте каталог с фильтром «Без себестоимости» и заполните её';

  @override
  String notifGapBelowCostTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count товара продаются ниже себестоимости',
      many: '$count товаров продаются ниже себестоимости',
      few: '$count товара продаются ниже себестоимости',
      one: '$count товар продаётся ниже себестоимости',
    );
    return '$_temp0';
  }

  @override
  String get notifGapBelowCostBody =>
      'Каждая такая продажа — в убыток. Проверьте цену или себестоимость';

  @override
  String notifGapNoPriceTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count товара без цены',
      many: '$count товаров без цены',
      few: '$count товара без цены',
      one: '$count товар без цены',
    );
    return '$_temp0';
  }

  @override
  String get notifGapNoPriceBody => 'Укажите розничную цену в карточке товара';

  @override
  String get platformTitle => 'Платформа DreamPOS';

  @override
  String get platformEntryLink => 'Платформа DreamPOS';

  @override
  String get platformEntryHint =>
      'Консоль владельца платформы и супер-администраторов: все магазины и облачные аккаунты.';

  @override
  String get platformLeave => 'Выйти из консоли';

  @override
  String get platformSignOut => 'Выйти';

  @override
  String get platformSignInOther => 'Войти другим аккаунтом';

  @override
  String get platformRefresh => 'Обновить';

  @override
  String get platformSignInTitle => 'Вход в консоль платформы';

  @override
  String get platformSignInIntro =>
      'Для владельца платформы и супер-администраторов DreamPOS. Войдите облачным аккаунтом (Firebase) — тем же проектом, что и для синхронизации касс. Работа магазина на этой кассе не прерывается.';

  @override
  String get platformAccessError => 'Не удалось проверить доступ';

  @override
  String get platformNoAccessTitle => 'Нет доступа';

  @override
  String platformNoAccessMessage(String email) {
    return 'Аккаунт $email не администратор платформы. Попросите владельца платформы назначить вас супер-администратором, затем нажмите «Проверить снова».';
  }

  @override
  String platformNoAccessDeactivated(String email) {
    return 'Доступ супер-администратора для $email отключён владельцем платформы.';
  }

  @override
  String get platformCheckAgain => 'Проверить снова';

  @override
  String get platformClaimTitle => 'Регистрация владельца платформы';

  @override
  String platformClaimIntro(String email) {
    return 'У платформы ещё нет владельца. Введите одноразовый код владельца, полученный от разработчика: аккаунт $email станет владельцем платформы DreamPOS.';
  }

  @override
  String get platformClaimOnce =>
      'Это делается один раз и не отменяется. Владелец назначает супер-администраторов и управляет всеми магазинами.';

  @override
  String get platformCode => 'Одноразовый код владельца';

  @override
  String get platformCodeHelp =>
      'Можно вставить код целиком: пробелы и переносы строк убираются, группы по 5 символов расставляются сами.';

  @override
  String get platformCodePaste => 'Вставить';

  @override
  String get platformCodeTooShort => 'Код слишком короткий.';

  @override
  String get platformClaimSubmit => 'Стать владельцем';

  @override
  String get platformClaimConfirmTitle => 'Стать владельцем платформы?';

  @override
  String platformClaimConfirmMessage(String email) {
    return 'Аккаунт $email станет единственным владельцем платформы DreamPOS. Отменить это нельзя, код больше не сработает.';
  }

  @override
  String get platformClaimDone => 'Вы — владелец платформы DreamPOS.';

  @override
  String get platformTabOverview => 'Обзор';

  @override
  String get platformTabStores => 'Магазины';

  @override
  String get platformTabUsers => 'Пользователи';

  @override
  String get platformTabAdmins => 'Администраторы';

  @override
  String platformSignedInAsOwner(String email) {
    return 'Вы вошли как владелец платформы: $email.';
  }

  @override
  String platformSignedInAsAdmin(String email) {
    return 'Вы вошли как супер-администратор: $email.';
  }

  @override
  String get platformStatStores => 'Магазины';

  @override
  String get platformStatBlockedStores => 'Заблокированные магазины';

  @override
  String get platformStatProfiles => 'Облачные аккаунты';

  @override
  String get platformStatBlockedProfiles => 'Заблокированные аккаунты';

  @override
  String get platformStatAdmins => 'Активные супер-администраторы';

  @override
  String get platformOverviewHint =>
      'Аккаунт попадает в «Пользователи» после первого входа с кассы или в консоль.';

  @override
  String get platformStoresSearch => 'Поиск по названию или ID';

  @override
  String get platformOnlyBlocked => 'Только заблокированные';

  @override
  String get platformCreateStore => 'Создать магазин для клиента';

  @override
  String get platformStoresEmpty => 'Магазинов пока нет';

  @override
  String get platformStoresEmptyHint =>
      'Магазин появляется, когда касса создаёт его в облаке, или когда вы создаёте его для клиента.';

  @override
  String platformSearchLoadedOnly(String count) {
    return 'Поиск по загруженным магазинам ($count). Загрузите ещё, чтобы искать дальше.';
  }

  @override
  String get platformLoadMore => 'Загрузить ещё';

  @override
  String get platformStoreNoName => 'Без названия';

  @override
  String platformStoreFacts(String devices, String changes, String date) {
    return 'Касс: $devices · Изменений: $changes · Создан: $date';
  }

  @override
  String get platformStore => 'Магазин';

  @override
  String get platformStoreId => 'ID магазина';

  @override
  String get platformStoreOwner => 'Владелец';

  @override
  String get platformCreatedAt => 'Создан';

  @override
  String get platformLastActivity => 'Последняя активность';

  @override
  String get platformDevicesCount => 'Касс зарегистрировано';

  @override
  String get platformChangesCount => 'Изменений в журнале';

  @override
  String get platformPlan => 'Заметка о тарифе';

  @override
  String get platformNotes => 'Заметки';

  @override
  String get platformEditPlan => 'Заметка о тарифе';

  @override
  String get platformEditNotes => 'Изменить заметки';

  @override
  String get platformPlanTitle => 'Заметка о тарифе магазина';

  @override
  String get platformNotesTitle => 'Заметки о магазине';

  @override
  String get platformSaved => 'Сохранено';

  @override
  String get platformBlock => 'Заблокировать';

  @override
  String get platformUnblock => 'Разблокировать';

  @override
  String get platformBlocked => 'Заблокирован';

  @override
  String get platformStoreIsBlocked =>
      'Магазин заблокирован: его кассы не синхронизируются и не могут подключаться.';

  @override
  String platformLastUnblock(String date) {
    return 'Разблокирован: $date';
  }

  @override
  String platformReasonValue(String reason) {
    return 'Причина: $reason';
  }

  @override
  String platformBlockedAt(String date) {
    return 'Когда: $date';
  }

  @override
  String get platformBlockStoreTitle => 'Заблокировать магазин?';

  @override
  String platformBlockStoreMessage(String name) {
    return 'Кассы магазина $name перестанут продавать в течение нескольких минут (без интернета — при следующем подключении) и не смогут синхронизироваться. Данные не удаляются.';
  }

  @override
  String get platformUnblockStoreTitle => 'Разблокировать магазин?';

  @override
  String platformUnblockStoreMessage(String name) {
    return 'Кассы магазина $name снова смогут синхронизироваться.';
  }

  @override
  String platformStoreBlockedToast(String name) {
    return 'Магазин $name заблокирован';
  }

  @override
  String platformStoreUnblockedToast(String name) {
    return 'Магазин $name разблокирован';
  }

  @override
  String get platformReason => 'Причина *';

  @override
  String get platformReasonHelp =>
      'Сохраняется в облаке и видна администраторам платформы.';

  @override
  String get platformMembers => 'Участники';

  @override
  String get platformMembersHint => 'Облачные аккаунты с доступом к магазину';

  @override
  String get platformMembersEmpty => 'Участников нет.';

  @override
  String get platformMemberOwner => 'Владелец';

  @override
  String get platformMemberAdmin => 'Администратор';

  @override
  String get platformMemberRole => 'Роль в облаке';

  @override
  String platformMemberAddedAt(String date) {
    return 'Добавлен: $date';
  }

  @override
  String platformMemberRemovedInfo(String date, String reason) {
    return 'Убран: $date · Причина: $reason';
  }

  @override
  String get platformMemberRemovedBadge => 'Убран';

  @override
  String get platformAccountBlockedBadge => 'Аккаунт заблокирован';

  @override
  String get platformAddMember => 'Добавить участника';

  @override
  String get platformAddMemberTitle => 'Добавить участника';

  @override
  String get platformAddMemberHint =>
      'Аккаунт с этим e-mail должен хотя бы раз войти в DreamPOS (с кассы или в консоль).';

  @override
  String platformMemberAdded(String email) {
    return '$email добавлен в магазин';
  }

  @override
  String get platformRemoveMember => 'Убрать';

  @override
  String get platformRemoveMemberTitle => 'Убрать участника?';

  @override
  String platformRemoveMemberMessage(String email, String store) {
    return '$email потеряет доступ к магазину $store. Запись участника сохранится с отметкой «Убран», его можно вернуть.';
  }

  @override
  String platformMemberRemoved(String email) {
    return '$email убран из магазина';
  }

  @override
  String get platformRestoreMember => 'Вернуть';

  @override
  String get platformRestoreMemberTitle => 'Вернуть участника?';

  @override
  String platformRestoreMemberMessage(String email) {
    return '$email снова получит доступ к магазину.';
  }

  @override
  String get platformDevices => 'Кассы';

  @override
  String get platformDevicesEmpty => 'Касс ещё нет.';

  @override
  String get platformDeviceNoName => 'Касса';

  @override
  String platformDeviceLastSeen(String date) {
    return 'Последняя синхронизация: $date';
  }

  @override
  String platformDeviceRegistered(String date) {
    return 'Зарегистрирована: $date';
  }

  @override
  String get platformCreateStoreTitle => 'Магазин для клиента';

  @override
  String get platformCreateStoreHint =>
      'Клиент станет владельцем магазина и увидит его в списке при подключении кассы («Подключить к существующему»). Аккаунт клиента должен хотя бы раз войти в DreamPOS.';

  @override
  String get platformClientEmail => 'E-mail клиента *';

  @override
  String get platformStoreName => 'Название магазина *';

  @override
  String get platformEnvironment => 'Тип магазина';

  @override
  String platformStoreCreated(String name) {
    return 'Магазин $name создан';
  }

  @override
  String get platformUsersSearch => 'Поиск по началу e-mail';

  @override
  String get platformUsersEmpty => 'Аккаунтов пока нет';

  @override
  String get platformUsersEmptyHint =>
      'Аккаунт появляется здесь после первого входа с кассы или в консоль.';

  @override
  String platformLastSeen(String date) {
    return 'Последний вход: $date';
  }

  @override
  String get platformAccount => 'Облачный аккаунт';

  @override
  String get platformEmail => 'E-mail';

  @override
  String get platformDisplayName => 'Имя';

  @override
  String get platformRegisteredAt => 'Зарегистрирован';

  @override
  String get platformLastSeenLabel => 'Последний вход';

  @override
  String get platformUserIsBlocked =>
      'Аккаунт заблокирован: его кассы не синхронизируются, он не может создавать магазины.';

  @override
  String get platformSelfHint => 'Это ваш аккаунт: его нельзя заблокировать.';

  @override
  String get platformBlockUserTitle => 'Заблокировать аккаунт?';

  @override
  String platformBlockUserMessage(String email) {
    return 'Кассы, вошедшие под $email, перестанут синхронизироваться, аккаунт не сможет создавать магазины. Работа на кассах продолжится без облака. Данные не удаляются.';
  }

  @override
  String get platformUnblockUserTitle => 'Разблокировать аккаунт?';

  @override
  String platformUnblockUserMessage(String email) {
    return 'Кассы, вошедшие под $email, снова смогут синхронизироваться.';
  }

  @override
  String platformUserBlockedToast(String email) {
    return 'Аккаунт $email заблокирован';
  }

  @override
  String platformUserUnblockedToast(String email) {
    return 'Аккаунт $email разблокирован';
  }

  @override
  String get platformUserStores => 'Магазины аккаунта';

  @override
  String get platformUserStoresEmpty =>
      'Аккаунт не участник ни одного магазина.';

  @override
  String get platformAdminsIntro =>
      'Супер-администраторы видят все магазины и аккаунты и управляют ими, но не другими администраторами. Назначать и отключать их может только владелец платформы.';

  @override
  String get platformAppoint => 'Назначить супер-администратора';

  @override
  String get platformAppointTitle => 'Новый супер-администратор';

  @override
  String get platformAppointHint =>
      'Аккаунт с этим e-mail должен хотя бы раз войти в DreamPOS (например, в эту консоль) и подтвердить свой e-mail. Отключённый администратор включается снова.';

  @override
  String get platformAdminName => 'Имя (необязательно)';

  @override
  String get platformAppointSubmit => 'Назначить';

  @override
  String platformAdminAppointed(String email) {
    return '$email — супер-администратор';
  }

  @override
  String get platformRoleOwnerYou => 'Владелец платформы (вы)';

  @override
  String get platformAdminsEmpty => 'Супер-администраторов пока нет';

  @override
  String get platformAdminsEmptyHint =>
      'Назначьте сотрудника, который будет помогать управлять магазинами.';

  @override
  String get platformAdminActive => 'Активен';

  @override
  String get platformAdminInactive => 'Отключён';

  @override
  String platformAppointedAt(String date) {
    return 'Назначен: $date';
  }

  @override
  String get platformAdminDeactivate => 'Отключить';

  @override
  String get platformAdminReactivate => 'Включить';

  @override
  String get platformAdminDeactivateTitle => 'Отключить супер-администратора?';

  @override
  String platformAdminDeactivateMessage(String email) {
    return '$email сразу потеряет доступ к консоли платформы. Запись сохранится, доступ можно включить снова.';
  }

  @override
  String get platformAdminReactivateTitle => 'Включить супер-администратора?';

  @override
  String platformAdminReactivateMessage(String email) {
    return '$email снова получит доступ к консоли платформы.';
  }

  @override
  String platformAdminDeactivated(String email) {
    return '$email отключён';
  }

  @override
  String platformAdminReactivated(String email) {
    return '$email снова активен';
  }

  @override
  String get platformTitleShort => 'Платформа';

  @override
  String platformAdminDeactivatedAt(String date) {
    return 'Отключён: $date';
  }

  @override
  String platformVerifyHint(String email) {
    return 'E-mail $email не подтверждён. Супер-администратором можно назначить только аккаунт с подтверждённым e-mail. Отправьте себе письмо, откройте ссылку из него и нажмите «Проверить снова».';
  }

  @override
  String get platformVerifySend => 'Отправить письмо для подтверждения';

  @override
  String platformVerifySent(String email) {
    return 'Письмо отправлено на $email';
  }

  @override
  String get platformEmailUnverified => 'E-mail не подтверждён';

  @override
  String get platformEmailVerified => 'Подтверждён';

  @override
  String get platformEmailStatus => 'Подтверждение e-mail';

  @override
  String platformUnverifiedMessage(String email, String uid) {
    return 'Аккаунт $email (UID: $uid) не подтвердил свой e-mail: этот адрес мог зарегистрировать кто угодно. Продолжайте, только если уверены, что это аккаунт вашего клиента.';
  }

  @override
  String get platformUnverifiedOk => 'Всё равно продолжить';

  @override
  String platformMemberRoleChanged(String email) {
    return 'Роль $email в магазине изменена';
  }

  @override
  String platformMemberAlready(String email) {
    return '$email уже участник магазина с этой ролью';
  }

  @override
  String get platformColStatus => 'Статус';

  @override
  String get platformColEmployee => 'Сотрудник';

  @override
  String get platformColUser => 'Пользователь';

  @override
  String get platformColMember => 'Участник';

  @override
  String get platformColRole => 'Роль';

  @override
  String get platformColDevice => 'Касса';

  @override
  String get platformColDevices => 'Кассы';

  @override
  String get platformColChanges => 'Изменения';

  @override
  String get platformColRegistered => 'Регистрация';

  @override
  String get platformFacts => 'Сведения';

  @override
  String get platformBackToLogin => 'Вернуться ко входу в магазин';

  @override
  String get platformBackToSetup => 'Вернуться к настройке магазина';

  @override
  String get platformUpdatesTitle => 'Обновления этого устройства';

  @override
  String get platformUpdatesHint =>
      'Тестовый канал получает новые версии раньше магазинов — проверьте версию сами, прежде чем выпускать её в основной канал. Переключается только это устройство; магазины остаются на основном канале.';

  @override
  String platformUpdatesDefault(String channel) {
    return 'Как у магазинов: $channel';
  }

  @override
  String get platformUpdatesTest => 'Тестовый канал';

  @override
  String platformUpdatesSwitched(String channel) {
    return 'Канал обновлений этого устройства: $channel';
  }

  @override
  String get platformUpdatesNoUrl =>
      'В этой сборке не задан сервер обновлений (DREAMPOS_UPDATE_URL).';

  @override
  String get platformColTariff => 'Подписка';

  @override
  String get platformSubTitle => 'Подписка';

  @override
  String get platformSubHint =>
      'Тариф, сроки и функции магазина. Каждое изменение записывается в историю.';

  @override
  String get platformSubNone =>
      'Подписки нет: магазин работает как «Пилот» — всё включено, без срока.';

  @override
  String get platformSubTariff => 'Тариф';

  @override
  String get platformSubStatus => 'Статус';

  @override
  String get platformSubPaidUntil => 'Оплачено до';

  @override
  String get platformSubTrialUntil => 'Пробный период до';

  @override
  String get platformSubNoTerm => 'Без срока';

  @override
  String get platformSubGraceDays => 'Льготный период, дней';

  @override
  String get platformSubSelling => 'Продажи после окончания';

  @override
  String get platformSubSellingHint =>
      'Включено: после окончания подписки касса продолжает продавать, недоступны только новые документы бэк-офиса.';

  @override
  String get platformSubAllowed => 'Разрешены';

  @override
  String get platformSubForbidden => 'Запрещены';

  @override
  String get platformSubContact => 'Контакт для оплаты';

  @override
  String get platformSubContactHint =>
      'Магазин видит его в сообщении «Доступно в тарифе …», например телефон.';

  @override
  String get platformSubNote => 'Заметка';

  @override
  String get platformSubChangeTariff => 'Сменить тариф';

  @override
  String get platformSubExtend => 'Продлить';

  @override
  String get platformSubExtendTitle => 'Продлить подписку';

  @override
  String get platformSubExtendHint =>
      'Срок считается от сегодняшнего дня или от текущей даты окончания, если она позже.';

  @override
  String get platformSubMonths => 'Месяцев';

  @override
  String get platformSubTrial => 'Пробный период';

  @override
  String get platformSubTrialDays => 'Дней пробного периода (0 — завершить)';

  @override
  String get platformSubRecordPayment => 'Записать оплату';

  @override
  String get platformSubPaymentHint =>
      'Оплата записывается вручную — платёжная система не подключена.';

  @override
  String get platformSubAmount => 'Сумма';

  @override
  String get platformSubPaidAt => 'Дата оплаты';

  @override
  String get platformSubMethod => 'Способ оплаты';

  @override
  String get platformSubMethodHint => 'Например: наличные, перевод на карту';

  @override
  String get platformSubComment => 'Комментарий';

  @override
  String get platformSubPaymentMonths => 'Продлить на (мес.)';

  @override
  String get platformSubFeatures => 'Функции';

  @override
  String get platformSubFeaturesHint =>
      'Переключатель меняет функцию только для этого магазина. «По тарифу» возвращает значение тарифа.';

  @override
  String get platformSubByTariff => 'По тарифу';

  @override
  String get platformSubOverridden => 'Изменено для магазина';

  @override
  String get platformSubLimits => 'Ограничения';

  @override
  String get platformSubUnlimited => 'Без ограничений';

  @override
  String get platformSubLimitHint => 'Пусто — как в тарифе.';

  @override
  String get platformSubEdit => 'Изменить';

  @override
  String get platformSubPayments => 'Оплаты';

  @override
  String get platformSubPaymentsEmpty => 'Оплат пока нет';

  @override
  String get platformSubHistory => 'История подписки';

  @override
  String get platformSubHistoryEmpty => 'Изменений пока нет';

  @override
  String get platformSubSaved => 'Подписка сохранена';

  @override
  String get platformSubPaymentSaved => 'Оплата записана';

  @override
  String platformSubPaymentLine(String date, String method) {
    return '$date · $method';
  }

  @override
  String platformSubPaymentExtended(String months) {
    return '+$months мес.';
  }

  @override
  String platformSubLogTariff(String tariff) {
    return 'Тариф: $tariff';
  }

  @override
  String platformSubLogExtend(String months, String date) {
    return 'Продлено на $months мес., до $date';
  }

  @override
  String platformSubLogTrial(String date) {
    return 'Пробный период до $date';
  }

  @override
  String get platformSubLogTrialEnd => 'Пробный период завершён';

  @override
  String platformSubLogPayment(String amount, String method) {
    return 'Оплата $amount ($method)';
  }

  @override
  String platformSubLogFeatureOn(String feature) {
    return 'Включено: $feature';
  }

  @override
  String platformSubLogFeatureOff(String feature) {
    return 'Выключено: $feature';
  }

  @override
  String platformSubLogFeatureDefault(String feature) {
    return 'По тарифу: $feature';
  }

  @override
  String platformSubLogLimit(String limit, String value) {
    return '$limit: $value';
  }

  @override
  String platformSubLogSelling(String value) {
    return 'Продажи после окончания: $value';
  }

  @override
  String platformSubLogGrace(String days) {
    return 'Льготный период: $days дн.';
  }

  @override
  String platformSubLogContact(String value) {
    return 'Контакт для оплаты: $value';
  }

  @override
  String get platformSubOnlyExpiring => 'Истекают / просрочены';

  @override
  String platformSubInvalidNumber(String min, String max) {
    return 'Введите целое число от $min до $max';
  }

  @override
  String get platformSubOn => 'Вкл.';

  @override
  String get platformSubOff => 'Выкл.';

  @override
  String get platformApprove => 'Подтвердить магазин';

  @override
  String get platformApproveHint =>
      'Пока магазин не подтверждён, его кассы не продают.';

  @override
  String get platformApproveTariff => 'Тариф';

  @override
  String get platformApproveTrial => 'Пробный период';

  @override
  String get platformApprovePaid => 'Оплаченный срок';

  @override
  String get platformApprovePilot => 'Пилот — бесплатно, без срока';

  @override
  String get platformApproveDays => 'Дней';

  @override
  String platformApproveLog(String summary) {
    return 'Магазин подтверждён: $summary';
  }

  @override
  String get platformApproveSaved =>
      'Магазин подтверждён: кассы начнут продавать в течение нескольких минут';

  @override
  String get platformSubOnlyPending => 'Ожидают подтверждения';

  @override
  String get platformApproveAlready =>
      'Магазин уже подтверждён (в другой вкладке или другим администратором). Карточка обновлена.';

  @override
  String get platformNavClients => 'Клиенты';

  @override
  String get platformNavMoney => 'Деньги';

  @override
  String get platformNavPlatform => 'Платформа';

  @override
  String get platformNavSubscriptions => 'Подписки';

  @override
  String get platformNavPayments => 'Оплаты';

  @override
  String get platformNavIncome => 'Поступления';

  @override
  String get platformNavUpdates => 'Обновления';

  @override
  String platformMenuCountPending(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ждут подтверждения',
      many: '$count ждут подтверждения',
      few: '$count ждут подтверждения',
      one: '$count ждёт подтверждения',
    );
    return '$_temp0';
  }

  @override
  String platformMenuCountNeedPayment(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count требуют оплаты',
      many: '$count требуют оплаты',
      few: '$count требуют оплаты',
      one: '$count требует оплаты',
    );
    return '$_temp0';
  }

  @override
  String get platformMenuOpen => 'Открыть меню';

  @override
  String get platformMenuClose => 'Закрыть меню';

  @override
  String get platformRoleOwner => 'Владелец платформы';

  @override
  String get platformRoleSuperAdmin => 'Супер-администратор';

  @override
  String get platformEnvProdHint =>
      'Рабочее окружение: изменения затрагивают магазины';

  @override
  String get platformEnvTestHint =>
      'Тестовое окружение: рабочие магазины не затронуты';

  @override
  String get platformEnvDevHint => 'Сборка разработчика';

  @override
  String platformCloudOnline(String time) {
    return 'Облако на связи · $time';
  }

  @override
  String get platformCloudLoading => 'Обновление…';

  @override
  String get platformCloudOffline => 'Нет связи с облаком';

  @override
  String platformCloudOfflineAt(String time) {
    return 'Нет связи · данные на $time';
  }

  @override
  String get platformCloudError => 'Облако ответило ошибкой';

  @override
  String platformDataAt(String time) {
    return 'данные на $time';
  }

  @override
  String get platformUpdatesPageHint =>
      'Канал обновлений этого устройства: проверьте новую версию сами раньше магазинов.';

  @override
  String get platformOpRetry => 'Отправить ещё раз';

  @override
  String get platformPayMethodCash => 'Наличные';

  @override
  String get platformPayMethodTransfer => 'Перевод';

  @override
  String get platformPayMethodCard => 'Карта';

  @override
  String platformPayFor(String store) {
    return 'Магазин: $store';
  }

  @override
  String get platformPayTermUnchanged => 'Срок не меняется';

  @override
  String platformPayTermUntil(String date) {
    return 'Будет оплачено до $date';
  }

  @override
  String get platformBucketAll => 'Все';

  @override
  String get platformBucketPending => 'Ожидают подтверждения';

  @override
  String get platformBucketTrial => 'Пробный период';

  @override
  String get platformBucketActive => 'Активные';

  @override
  String get platformBucketPilot => 'Пилот';

  @override
  String get platformBucketGrace => 'Льготный период';

  @override
  String get platformBucketExpired => 'Истекли';

  @override
  String get platformBucketBlocked => 'Заблокированы';

  @override
  String get platformHealthOk => 'В порядке';

  @override
  String get platformHealthWarn => 'Внимание';

  @override
  String get platformHealthBad => 'Проблема';

  @override
  String get platformHealthBlocked => 'магазин заблокирован';

  @override
  String get platformHealthExpired => 'подписка истекла';

  @override
  String get platformHealthOwnerBlocked => 'аккаунт владельца заблокирован';

  @override
  String get platformHealthPendingLong => 'ждёт подтверждения больше 3 дн.';

  @override
  String get platformHealthPending => 'ждёт подтверждения';

  @override
  String get platformHealthGrace => 'льготный период, оплата просрочена';

  @override
  String get platformHealthEndingSoon => 'срок скоро закончится';

  @override
  String get platformHealthNoUpload => 'нет выгрузки больше 3 дн.';

  @override
  String get platformHealthTillsOverLimit => 'касс больше, чем в тарифе';

  @override
  String get platformHealthOwnerUnverified => 'e-mail владельца не подтверждён';

  @override
  String get platformExport => 'Экспорт';

  @override
  String platformExportSaved(String count, String path) {
    return 'Выгружено строк: $count. Файл: $path';
  }

  @override
  String platformExportCopied(String count, String path) {
    return 'Выгружено строк: $count. Файл: $path. Таблица также скопирована в буфер обмена.';
  }

  @override
  String get platformExportEmpty => 'Нечего выгружать';

  @override
  String get platformLastUpload => 'Последняя выгрузка';

  @override
  String get platformLastUploadHint =>
      'Когда касса в последний раз отправила изменения в облако (по часам кассы). Касса без продаж это время не обновляет.';

  @override
  String get platformAgoJustNow => 'только что';

  @override
  String platformAgoMinutes(String n) {
    return '$n мин назад';
  }

  @override
  String platformAgoHours(String n) {
    return '$n ч назад';
  }

  @override
  String platformAgoDays(String n) {
    return '$n дн. назад';
  }

  @override
  String get platformOpUnsurePayment =>
      'Связь с облаком оборвалась во время записи: оплата могла сохраниться. Проверьте «Оплаты» в карточке магазина, прежде чем вводить её снова.';

  @override
  String get platformOpUnsureExtend =>
      'Связь с облаком оборвалась во время записи: продление могло сохраниться. Проверьте историю подписки в карточке магазина, прежде чем продлевать снова.';

  @override
  String get platformApproveSaving => 'Подтверждаем магазин…';

  @override
  String get platformSubPhoneShopHint =>
      'Память, ОЗУ, цвет и варианты телефонов в каталоге этого магазина. Не входит ни в один тариф.';

  @override
  String platformQuoted(String name) {
    return '«$name»';
  }

  @override
  String get platformEmailField => 'E-mail *';

  @override
  String get platformSubPaymentMonthsHint => '0 — не продлевать';

  @override
  String platformMoneyPaymentsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count оплаты',
      many: '$count оплат',
      few: '$count оплаты',
      one: '$count оплата',
    );
    return '$_temp0';
  }

  @override
  String platformMoneyStoresCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count магазина',
      many: '$count магазинов',
      few: '$count магазина',
      one: '$count магазин',
    );
    return '$_temp0';
  }

  @override
  String platformMoneyForPeriod(String amount) {
    return '$amount за период';
  }

  @override
  String get platformMoneyPeriodThisMonth => 'Этот месяц';

  @override
  String get platformMoneyPeriodLastMonth => 'Прошлый месяц';

  @override
  String get platformMoneyPeriodDays90 => '90 дней';

  @override
  String get platformMoneyPeriodYear => 'С начала года';

  @override
  String get platformMoneyPeriodAll => 'Всё время';

  @override
  String get platformMoneyPeriodLabel => 'Период оплат';

  @override
  String get platformMoneyKpiReceived => 'Получено за период';

  @override
  String get platformMoneyKpiCount => 'Оплат';

  @override
  String get platformMoneyKpiStores => 'Магазинов заплатили';

  @override
  String get platformMoneyKpiAverage => 'Средняя оплата';

  @override
  String get platformMoneySearch => 'Магазин или ID';

  @override
  String get platformMoneyMethodAll => 'Все способы';

  @override
  String platformMoneyFound(String shown, String total) {
    return 'Найдено $shown из $total';
  }

  @override
  String get platformMoneyColMethod => 'Способ';

  @override
  String get platformMoneyColMonths => '+мес.';

  @override
  String get platformMoneyColRecorded => 'Записано';

  @override
  String get platformMoneyCurrency => 'Валюта';

  @override
  String get platformMoneyMonthsExtended => 'Продлено, мес.';

  @override
  String get platformMoneyEmptyTitle => 'За этот период оплат нет';

  @override
  String get platformMoneyEmptyHint =>
      'Оплаты записываются вручную: «Записать оплату» здесь или в карточке магазина.';

  @override
  String get platformMoneyShowAllTime => 'Показать всё время';

  @override
  String get platformMoneyPickLead =>
      'Выберите магазин. Оплату можно записать только подтверждённому и не заблокированному магазину.';

  @override
  String get platformMoneyPickEmpty =>
      'Нет подтверждённых магазинов без блокировки';

  @override
  String get platformMoneyPickPendingHint =>
      'Нет нужного магазина? Магазин, который ждёт подтверждения, подтверждают в его карточке: «Магазины» → магазин → «Подтвердить магазин».';

  @override
  String platformMoneyLastPayment(String date) {
    return 'Последняя оплата: $date';
  }

  @override
  String get platformMoneyIncomeFacts =>
      'по записанным оплатам · не MRR: цены тарифов в программе не хранятся';

  @override
  String get platformMoneyKpiThisMonth => 'Поступило в этом месяце';

  @override
  String get platformMoneyVsLastMonth => 'к прошлому месяцу';

  @override
  String get platformMoneyNoLastMonth => 'в прошлом месяце оплат не было';

  @override
  String get platformMoneyKpiYear => 'За 12 месяцев';

  @override
  String get platformMoneyKpiEstimate => '≈ в месяц по последним оплатам';

  @override
  String platformMoneyEstimateStores(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'по $count магазинам с оплаченным сроком',
      many: 'по $count магазинам с оплаченным сроком',
      few: 'по $count магазинам с оплаченным сроком',
      one: 'по $count магазину с оплаченным сроком',
    );
    return '$_temp0';
  }

  @override
  String get platformMoneyKpiPaying => 'Платящих магазинов за 90 дней';

  @override
  String get platformMoneyKpiPayingHint => 'хотя бы одна записанная оплата';

  @override
  String get platformMoneyChartTitle => 'Поступления по месяцам';

  @override
  String get platformMoneyChartHint =>
      '12 месяцев по дате оплаты, текущий выделен';

  @override
  String get platformMoneyViewChart => 'График';

  @override
  String get platformMoneyViewTable => 'Таблица';

  @override
  String get platformMoneyChartEmpty => 'За 12 месяцев оплат не было';

  @override
  String get platformMoneyColMonth => 'Месяц';

  @override
  String get platformMoneyColPayments => 'Оплат';

  @override
  String get platformMoneyByTariff => 'По тарифам';

  @override
  String get platformMoneyByTariffHint =>
      'Магазины с оплаченным сроком: активные и в льготном периоде';

  @override
  String get platformMoneyColStores => 'Магазинов';

  @override
  String get platformMoneyColMonthly => '≈ в месяц';

  @override
  String get platformMoneyColShare => 'Доля';

  @override
  String get platformMoneyByTariffEmpty => 'Нет магазинов с оплаченным сроком';

  @override
  String get platformMoneyByStore => 'Месячный эквивалент по магазинам';

  @override
  String get platformMoneyByStoreHint =>
      'Последняя оплата с продлением ÷ число месяцев. Оценка, не MRR.';

  @override
  String get platformMoneyColPayment => 'Оплата';

  @override
  String get platformMoneyColMonthsShort => 'Мес.';

  @override
  String platformMoneyPerMonths(String amount, String months) {
    return '$amount за $months мес.';
  }

  @override
  String get platformMoneyByStoreEmpty => 'Нет оплат с продлением срока';

  @override
  String get platformMoneyMonthJan => 'янв';

  @override
  String get platformMoneyMonthFeb => 'фев';

  @override
  String get platformMoneyMonthMar => 'мар';

  @override
  String get platformMoneyMonthApr => 'апр';

  @override
  String get platformMoneyMonthMay => 'май';

  @override
  String get platformMoneyMonthJun => 'июн';

  @override
  String get platformMoneyMonthJul => 'июл';

  @override
  String get platformMoneyMonthAug => 'авг';

  @override
  String get platformMoneyMonthSep => 'сен';

  @override
  String get platformMoneyMonthOct => 'окт';

  @override
  String get platformMoneyMonthNov => 'ноя';

  @override
  String get platformMoneyMonthDec => 'дек';

  @override
  String platformOverviewStores(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count магазина',
      many: '$count магазинов',
      few: '$count магазина',
      one: '$count магазин',
    );
    return '$_temp0';
  }

  @override
  String get platformOverviewPendingHint => 'их кассы не продают';

  @override
  String get platformOverviewNeedPayment => 'Требуют оплаты';

  @override
  String platformOverviewNeedPaymentHint(String grace, String expired) {
    return 'льготный период: $grace · истекли: $expired';
  }

  @override
  String get platformOverviewEnding => 'Истекают за 7 дней';

  @override
  String get platformOverviewEndingHint => 'пробные и оплаченные сроки';

  @override
  String get platformOverviewThisMonth => 'Поступило в этом месяце';

  @override
  String platformOverviewLastMonth(String amount) {
    return 'в прошлом месяце $amount';
  }

  @override
  String platformOverviewDelta(String value) {
    return '$value %';
  }

  @override
  String get platformOverviewMonthly => '≈ в месяц по последним оплатам';

  @override
  String get platformOverviewTrials => 'Пробные';

  @override
  String get platformOverviewEndingTitle => 'Истекают в ближайшие 7 дней';

  @override
  String get platformOverviewEndingEmpty =>
      'В ближайшие 7 дней ни один срок не заканчивается';

  @override
  String get platformOverviewNeedPaymentEmpty => 'Просроченных оплат нет';

  @override
  String get platformOverviewColEnds => 'Заканчивается';

  @override
  String get platformOverviewColLeft => 'Осталось';

  @override
  String get platformOverviewColLastPayment => 'Последняя оплата';

  @override
  String get platformOverviewNoPayments => 'оплат не было';

  @override
  String platformOverviewLastPaymentLine(String date, String amount) {
    return 'последняя оплата: $date · $amount';
  }

  @override
  String platformOverviewCreatedAgo(String ago) {
    return 'создан $ago';
  }

  @override
  String platformOverviewTills(String count) {
    return 'касс: $count';
  }

  @override
  String get platformOverviewIncomeTitle => 'Поступления за 6 месяцев';

  @override
  String platformOverviewIncomeHint(String amount) {
    return 'По записанным оплатам · всего $amount';
  }

  @override
  String platformOverviewMonth(String month) {
    String _temp0 = intl.Intl.selectLogic(month, {
      'm1': 'янв',
      'm2': 'фев',
      'm3': 'мар',
      'm4': 'апр',
      'm5': 'май',
      'm6': 'июн',
      'm7': 'июл',
      'm8': 'авг',
      'm9': 'сен',
      'm10': 'окт',
      'm11': 'ноя',
      'm12': 'дек',
      'other': '—',
    });
    return '$_temp0';
  }

  @override
  String platformOverviewShowAll(String count) {
    return 'Показать все ($count)';
  }

  @override
  String platformOverviewDays(String days) {
    return '$days дн.';
  }

  @override
  String platformOverviewLeft(String days) {
    return 'осталось $days дн.';
  }

  @override
  String platformOverviewWaits(String days) {
    return 'ждёт $days дн.';
  }

  @override
  String platformOverviewPilotAside(String count) {
    return 'ещё в пилоте: $count';
  }

  @override
  String platformRegistryStoresCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count магазина',
      many: '$count магазинов',
      few: '$count магазина',
      one: '$count магазин',
    );
    return '$_temp0';
  }

  @override
  String get platformRegistrySearch => 'Название, ID или e-mail владельца';

  @override
  String platformRegistryFound(String shown, String total) {
    return 'Найдено $shown из $total';
  }

  @override
  String get platformRegistryHealthAll => 'Здоровье: все';

  @override
  String get platformRegistryHealthBad => 'Здоровье: проблема';

  @override
  String get platformRegistryHealthAttention => 'Здоровье: проблема/внимание';

  @override
  String get platformRegistrySortName => 'По названию';

  @override
  String get platformRegistrySortCreated => 'Сначала новые';

  @override
  String get platformRegistrySortDaysLeft => 'По оставшимся дням';

  @override
  String get platformRegistrySortUpload => 'По последней выгрузке';

  @override
  String get platformRegistryColStatus => 'Статус и тариф';

  @override
  String get platformRegistryColLastPayment => 'Последняя оплата';

  @override
  String get platformRegistryColHealth => 'Здоровье';

  @override
  String get platformRegistryColUpload => 'Выгрузка';

  @override
  String get platformRegistryStatusPending => 'Ждёт подтверждения';

  @override
  String platformRegistryDaysLeft(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'ещё $days дн.',
    );
    return '$_temp0';
  }

  @override
  String platformRegistryDaysOverdue(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days дн. долга',
    );
    return '$_temp0';
  }

  @override
  String get platformRegistryTrial => 'пробный период';

  @override
  String get platformRegistryOwnerUnverified => 'Не подтверждён';

  @override
  String platformRegistryTillsActive(String total, String active) {
    return 'Касс зарегистрировано: $total · активных за 30 дн.: $active';
  }

  @override
  String platformRegistryTillsLimit(String limit) {
    return 'Лимит по тарифу: $limit';
  }

  @override
  String get platformRegistryTillsOverridden =>
      '* лимит изменён для этого магазина';

  @override
  String platformRegistryRowFacts(String tills, String upload) {
    return 'Касс: $tills · выгрузка: $upload';
  }

  @override
  String get platformRegistryOpen => 'Открыть';

  @override
  String get platformRegistryCopyId => 'Скопировать ID';

  @override
  String platformRegistryIdCopied(String id) {
    return 'ID скопирован: $id';
  }

  @override
  String platformRegistryRange(String from, String to, String total) {
    return '$from–$to из $total';
  }

  @override
  String get platformRegistryNext => 'Вперёд';

  @override
  String get platformRegistryEmptyTab => 'В этой вкладке магазинов нет';

  @override
  String get platformRegistryCsvOwnerEmail => 'E-mail владельца';

  @override
  String get platformRegistryCsvDaysLeft => 'Осталось дней';

  @override
  String get platformRegistryCsvLastPaymentDate => 'Последняя оплата, дата';

  @override
  String get platformRegistryCsvLastPaymentAmount => 'Последняя оплата, сумма';

  @override
  String get platformRegistryCsvCurrency => 'Валюта';

  @override
  String get platformRegistryCsvTillsActive => 'Активных касс за 30 дн.';

  @override
  String get platformRegistryCsvTillsLimit => 'Лимит касс';

  @override
  String get platformRegistryCsvHealthReasons => 'Причины';

  @override
  String platformSubsConfirmed(String count) {
    return '$count подтверждено';
  }

  @override
  String platformSubsMonthly(String amount) {
    return '≈ $amount в месяц по последним оплатам';
  }

  @override
  String get platformSubsTabs => 'Статус подписки';

  @override
  String get platformSubsTabNeedPayment => 'Требуют оплаты';

  @override
  String platformSubsTabEndingSoon(String days) {
    return 'Истекают ≤ $days дн.';
  }

  @override
  String get platformSubsTabTrial => 'Пробные';

  @override
  String platformSubsRemindTitle(String names) {
    return 'Кому напомнить сегодня: $names';
  }

  @override
  String platformSubsRemindMore(String count) {
    return 'и ещё $count';
  }

  @override
  String get platformSubsColUntil => 'Срок до';

  @override
  String get platformSubsColTrialUntil => 'Пробный до';

  @override
  String get platformSubsColGraceEnd => 'Конец льготы';

  @override
  String get platformSubsColLastPayment => 'Последняя оплата';

  @override
  String get platformSubsColMonthly => '≈ в месяц';

  @override
  String platformSubsDaysLeft(String days) {
    return 'осталось $days дн.';
  }

  @override
  String platformSubsOverdue(String days) {
    return 'просрочено $days дн.';
  }

  @override
  String platformSubsWaiting(String days) {
    return 'ждёт $days дн.';
  }

  @override
  String get platformSubsSellingYes => 'затем продаёт';

  @override
  String get platformSubsSellingNo => 'затем не продаёт';

  @override
  String platformSubsPerMonth(String amount) {
    return '≈ $amount в месяц';
  }

  @override
  String platformSubsLastPayment(String date, String amount) {
    return 'Последняя оплата $date · $amount';
  }

  @override
  String platformSubsGraceUntil(String date) {
    return 'льгота до $date';
  }

  @override
  String platformSubsTills(String count) {
    return 'Касс: $count';
  }

  @override
  String get platformSubsConfirm => 'Подтвердить';

  @override
  String get platformSubsEmptyNeedPayment => 'Должников нет';

  @override
  String get platformSubsEmptyNeedPaymentHint =>
      'Все подтверждённые магазины оплачены, в пробном периоде или на пилоте.';

  @override
  String platformSubsEmptyEndingSoon(String days) {
    return 'Ни у кого срок не заканчивается в ближайшие $days дн.';
  }

  @override
  String get platformSubsEmptyTrial => 'Пробных периодов нет';

  @override
  String get platformSubsEmptyPilot => 'Магазинов на пилоте нет';

  @override
  String get platformSubsEmptyPending => 'Все магазины подтверждены';

  @override
  String get platformSubsEmptyPendingHint =>
      'Новый магазин появится здесь, когда касса создаст его в облаке. Его кассы не продают, пока вы его не подтвердите.';

  @override
  String get platformSubsCsvDaysLeft => 'Осталось дней';

  @override
  String get platformSubsCsvDaysOverdue => 'Просрочено дней';

  @override
  String get platformSubsCsvLastAmount => 'Сумма последней оплаты';

  @override
  String get platformSubsCsvCurrency => 'Валюта';

  @override
  String get platformSubsCsvMonthly => '≈ в месяц по последней оплате';

  @override
  String get platformSubsRemindOwnerHint =>
      'Автоматических напоминаний нет: SMS и e-mail требуют сервера. Свяжитесь сами: e-mail владельца — в строке и в карточке магазина.';

  @override
  String posNotFound(String code) {
    return 'Не найдено: $code';
  }

  @override
  String get posShiftNotOpenSell =>
      'Смена не открыта. Откройте смену, чтобы продавать';

  @override
  String get posHints =>
      'F2 поиск · F4 клиент · F8 отложить · F9 отложенные · F12 / Ctrl+Enter оплата · Del удалить · +/− количество · ↑↓ выбор позиции · Esc очистить поиск · 3*код — несколько штук';

  @override
  String get posShiftNotOpenBanner => 'Смена не открыта — продажи недоступны';

  @override
  String get posShiftNotOpenAskManager =>
      'Смена не открыта. Попросите менеджера открыть смену';

  @override
  String get posOpenShift => 'Открыть смену';

  @override
  String get posCartEmpty => 'Чек пуст';

  @override
  String posTotalPositions(String count) {
    return 'Итого · $count поз.';
  }

  @override
  String posReceiptPositions(String count) {
    return 'Чек · $count поз.';
  }

  @override
  String get posParkedReceipts => 'Отложенные чеки';

  @override
  String get posCartActions => 'Действия с чеком';

  @override
  String get posPark => 'Отложить чек';

  @override
  String get posSeller => 'Продавец';

  @override
  String get posSellGiftCard => 'Продать сертификат';

  @override
  String get posClearCart => 'Очистить чек';

  @override
  String get posNoSellPerm => 'Нет права продавать';

  @override
  String get posNeedOpenShift => 'Нужна открытая смена';

  @override
  String posProductInactive(String name) {
    return 'Товар «$name» снят с продажи';
  }

  @override
  String get posBadMultiplier => 'Неверный множитель. Пример: 3*4780000000011';

  @override
  String get posMultipleFound =>
      'Найдено несколько товаров — выберите нужный в списке';

  @override
  String posProductNotFound(String code) {
    return 'Товар «$code» не найден';
  }

  @override
  String get posNoPricePerm => 'Нет права изменять цены';

  @override
  String get posLineDiscount => 'Скидка на позицию';

  @override
  String posLineDiscountFor(String name) {
    return 'Скидка на «$name»';
  }

  @override
  String get posOrderDiscount => 'Скидка на чек';

  @override
  String get posPromoCode => 'Промокод';

  @override
  String get posCode => 'Код';

  @override
  String get posClearCartQ => 'Очистить чек?';

  @override
  String posClearCartMessage(String count) {
    return 'Все $count поз. будут удалены из чека.';
  }

  @override
  String get posNothingToPark => 'Нечего откладывать — чек пуст';

  @override
  String get posParkNote => 'Комментарий (имя покупателя и т.п.)';

  @override
  String get posParkedDone => 'Чек отложен (F9 — список отложенных)';

  @override
  String get posAutoParked => 'Автоматически отложен';

  @override
  String posRestoredRepriced(String count) {
    return 'Чек восстановлен. Цены обновлены по прайсу: $count поз.';
  }

  @override
  String get posRestored => 'Чек восстановлен';

  @override
  String get posGiftNeedShift => 'Откройте смену, чтобы продать сертификат';

  @override
  String get posShiftNotOpen => 'Смена не открыта';

  @override
  String get posGiftNeedShiftDot => 'Откройте смену, чтобы продать сертификат.';

  @override
  String get posNoShiftPerm =>
      'Нет права открывать смену — обратитесь к менеджеру';

  @override
  String get posShiftOpened => 'Смена открыта. Можно продавать';

  @override
  String get posCartEmptyAdd => 'Чек пуст — добавьте товары';

  @override
  String posPromoInvalid(String code) {
    return 'Промокод «$code» недействителен — удалите или исправьте его';
  }

  @override
  String get posManualDiscounts => 'Ручные скидки в чеке';

  @override
  String get posManualOverLimit =>
      'Ручные скидки превышают ваш лимит — нужно подтверждение менеджера или уменьшите скидку';

  @override
  String posQtyIntegerOnly(String unit) {
    return 'Для «$unit» только целое количество';
  }

  @override
  String get posQtyTooSmall => 'Слишком маленькое количество';

  @override
  String get posLineNotFound => 'Позиция не найдена';

  @override
  String get posDiscountNegative => 'Скидка не может быть отрицательной';

  @override
  String get posDiscountOver100 => 'Скидка не может превышать 100%';

  @override
  String get posDiscountOverLine => 'Скидка больше суммы позиции';

  @override
  String get posDiscountOverCart => 'Скидка больше суммы чека';

  @override
  String get posCartEmptyHint =>
      'Отсканируйте штрихкод или выберите товар в каталоге';

  @override
  String posPositions(String count) {
    return '$count поз.';
  }

  @override
  String get posSellerTooltip => 'Продавец-консультант (для мотивации)';

  @override
  String get posParkedTooltip => 'Отложенные чеки (F9)';

  @override
  String get posParkedShort => 'Отложенные';

  @override
  String get posCustomerF4 => 'Клиент (F4)';

  @override
  String posCustDiscount(String percent) {
    return 'скидка $percent%';
  }

  @override
  String posCustBonus(String amount) {
    return 'бонусы $amount';
  }

  @override
  String posCustDebt(String amount) {
    return 'долг $amount';
  }

  @override
  String posCustDebtLimit(String amount) {
    return 'лимит $amount';
  }

  @override
  String get posDetachCustomer => 'Убрать клиента из чека';

  @override
  String get posPromotion => 'Акция';

  @override
  String get posManualDiscount => 'Ручная скидка';

  @override
  String get posApprovedMark => '(подтв.)';

  @override
  String posOrderDiscountLine(String amount) {
    return 'Скидка на чек: −$amount';
  }

  @override
  String posOnlyInStock(String qty) {
    return 'На складе только $qty';
  }

  @override
  String get posLess => 'Меньше (−)';

  @override
  String get posMore => 'Больше (+)';

  @override
  String get posEditPrice => 'Изменить цену';

  @override
  String get posRemoveLine => 'Удалить позицию (Del)';

  @override
  String posPromoInvalidChip(String code) {
    return '$code — недействителен';
  }

  @override
  String get posRemovePromo => 'Убрать промокод';

  @override
  String posOrderDiscountValue(String value) {
    return 'Скидка на чек $value';
  }

  @override
  String get posRemoveDiscount => 'Убрать скидку';

  @override
  String get posSubtotal => 'Подытог';

  @override
  String get posVatIncluded => 'в т.ч. НДС';

  @override
  String posDiscountCalcFailed(String error) {
    return 'Не удалось рассчитать скидки: $error';
  }

  @override
  String get posOpenShiftToSell => 'Откройте смену, чтобы продавать';

  @override
  String get posAddProducts => 'Добавьте товары в чек';

  @override
  String get posPayTooltip => 'Оплата (F12 или Ctrl+Enter)';

  @override
  String get posPay => 'Оплатить';

  @override
  String get posPayF12 => 'Оплатить  ·  F12';

  @override
  String posNonCashOver(String amount) {
    return 'Безналичная оплата больше суммы чека на $amount';
  }

  @override
  String posMissing(String amount) {
    return 'Не хватает $amount';
  }

  @override
  String get posCashNotNeeded => 'Наличные не нужны — чек уже оплачен';

  @override
  String get posDebtDue => 'Срок возврата долга';

  @override
  String posDays(String days) {
    return '$days дн.';
  }

  @override
  String get posPickDate => 'Выбрать дату';

  @override
  String posUntil(String date) {
    return 'до $date';
  }

  @override
  String posBonusMax(String amount) {
    return 'Бонусами можно оплатить не более $amount';
  }

  @override
  String posCreditExceeded(String amount) {
    return 'Превышен кредитный лимит: доступно $amount';
  }

  @override
  String get posCheckGiftCode => 'Проверьте код сертификата';

  @override
  String posGiftOnly(String amount) {
    return 'На сертификате только $amount';
  }

  @override
  String get posEnterGiftCode => 'Введите код сертификата';

  @override
  String get posGiftNotFound => 'Сертификат не найден';

  @override
  String posGiftInactive(String status) {
    return 'Сертификат не активен ($status)';
  }

  @override
  String get posGiftUsed => 'использован';

  @override
  String posGiftExpired(String date) {
    return 'Срок действия истёк $date';
  }

  @override
  String get posGiftEmpty => 'На сертификате нет средств';

  @override
  String get posAll => 'Всё';

  @override
  String get posToPay => 'К оплате';

  @override
  String posRounding(String amount) {
    return 'Округление: −$amount';
  }

  @override
  String posCustomerValue(String name) {
    return 'Клиент: $name';
  }

  @override
  String get posCloseEsc => 'Закрыть (Esc)';

  @override
  String get posCashReceived => 'Наличными получено';

  @override
  String posCashNeeded(String amount) {
    return 'Нужно наличными: $amount';
  }

  @override
  String get posNoChange => 'Без сдачи';

  @override
  String get posByCard => 'Картой';

  @override
  String get posByTransfer => 'Переводом';

  @override
  String get posMixed => 'Смешанная оплата';

  @override
  String get posTransferRef => '№ операции / комментарий (необязательно)';

  @override
  String posBonusHelper(String balance, String max) {
    return 'Баланс $balance · можно списать до $max';
  }

  @override
  String posDebtNoLimit(String debt) {
    return 'Долг $debt · лимит не задан';
  }

  @override
  String posDebtHelper(String debt, String limit, String available) {
    return 'Долг $debt из $limit · доступно $available';
  }

  @override
  String get posSelectCustomerForDebt =>
      'Для оплаты в долг или бонусами выберите клиента';

  @override
  String get posSelectCustomerForDebtF4 =>
      'Для оплаты в долг или бонусами выберите клиента (F4)';

  @override
  String get posGiftCode => 'Код сертификата';

  @override
  String posGiftBalance(String amount) {
    return 'Баланс $amount';
  }

  @override
  String get posCheck => 'Проверить';

  @override
  String get posPayByGift => 'Оплата сертификатом';

  @override
  String get posProcessing => 'Проводим…';

  @override
  String get posConfirmPay => 'Провести оплату';

  @override
  String get posConfirmPayEnter => 'Провести оплату (Enter)';

  @override
  String get posNonCashOverpay => 'Переплата безналом';

  @override
  String get posMissingLabel => 'Не хватает';

  @override
  String get posQtyWeight => 'Количество / вес';

  @override
  String get posQtyExample => 'Например: 0,75';

  @override
  String get posSalePrice => 'Цена продажи';

  @override
  String posListPrice(String amount) {
    return 'Цена по прайсу: $amount';
  }

  @override
  String get posNewPrice => 'Новая цена';

  @override
  String get posRestoreListPrice => 'Вернуть цену прайса';

  @override
  String get posNotMore100 => 'Не больше 100%';

  @override
  String posMoreThanAmount(String amount) {
    return 'Больше суммы ($amount)';
  }

  @override
  String posAmountValue(String amount) {
    return 'Сумма: $amount';
  }

  @override
  String get posPercentSeg => 'Процент, %';

  @override
  String get posDiscountPct => 'Скидка, %';

  @override
  String get posDiscountAmount => 'Скидка, сумма';

  @override
  String posDiscountSummary(String amount, String percent, String due) {
    return 'Скидка: $amount ($percent%) · к оплате $due';
  }

  @override
  String posOverLimit(String limit) {
    return 'Превышает ваш лимит $limit% — потребуется PIN менеджера';
  }

  @override
  String posYourLimit(String limit) {
    return 'Ваш лимит скидки: $limit%';
  }

  @override
  String posApproverNoPerm(String name) {
    return '$name: нет права подтверждать скидки';
  }

  @override
  String posApproverLimitNotHigher(String name) {
    return '$name: лимит скидки не выше, чем у кассира';
  }

  @override
  String posApproverLimit(String name, String limit, String requested) {
    return 'Лимит $name — $limit%, запрошено $requested%';
  }

  @override
  String get posOtherPinNeeded =>
      'Нужен PIN другого сотрудника (менеджера или владельца)';

  @override
  String get posManagerApproval => 'Подтверждение менеджера';

  @override
  String posApprovalMessage(String what, String percent, String limit) {
    return '$what: $percent% — больше лимита кассира ($limit%).\nМенеджер или владелец вводит свой PIN.';
  }

  @override
  String get posOpenShiftHint =>
      'Пересчитайте наличные в денежном ящике и введите сумму размена.';

  @override
  String get posOpeningCash => 'Размен в кассе';

  @override
  String get posOpeningCashHelper => 'Можно 0, если ящик пуст';

  @override
  String get posSellerConsultant => 'Продавец-консультант';

  @override
  String get posCashierDefault => 'Кассир (по умолчанию)';

  @override
  String get posNoParked => 'Нет отложенных чеков';

  @override
  String get posNoParkedHint =>
      'Отложите текущий чек (F8), чтобы обслужить следующего покупателя';

  @override
  String get posParkedTapHint => 'Нажмите на чек, чтобы вернуть его в кассу';

  @override
  String posAndMore(String count) {
    return 'и ещё $count';
  }

  @override
  String posReceiptFrom(String time) {
    return 'Чек от $time';
  }

  @override
  String get posDeleteParked => 'Удалить отложенный чек';

  @override
  String get posDeleteParkedQ => 'Удалить отложенный чек?';

  @override
  String get posDeleteParkedMessage => 'Товары из этого чека будут потеряны.';

  @override
  String get posSearchHintShort => 'Штрихкод или название';

  @override
  String get posSearchHint => 'Сканируйте штрихкод или введите название (F2)';

  @override
  String get posClearEsc => 'Очистить (Esc)';

  @override
  String get posFavorites => 'Избранное';

  @override
  String posNoResults(String query) {
    return 'По запросу «$query» нет товаров. Проверьте название или отсканируйте штрихкод.';
  }

  @override
  String get posCategoryEmpty => 'В категории нет товаров';

  @override
  String get posCatalogEmpty => 'Каталог пуст';

  @override
  String get posCatalogEmptyHint =>
      'Добавьте товары в разделе «Товары», чтобы продавать';

  @override
  String get posNoStockTracking => 'без учёта остатка';

  @override
  String posPrintFailed(String error) {
    return 'Не удалось напечатать чек: $error';
  }

  @override
  String posSaleDone(String number) {
    return 'Чек №$number проведён';
  }

  @override
  String posReceiptSum(String amount) {
    return 'Сумма чека: $amount';
  }

  @override
  String posDiscountValue(String amount) {
    return 'Скидка: $amount';
  }

  @override
  String posBonusEarned(String amount) {
    return 'Начислено бонусов: $amount';
  }

  @override
  String get posPrintAgain => 'Ещё раз';

  @override
  String get posPrintReceipt => 'Печать чека';

  @override
  String get posNewSale => 'Новая продажа (Enter)';

  @override
  String posTileInCart(String qty) {
    return 'В чеке: $qty';
  }

  @override
  String posTileStock(String qty) {
    return 'Остаток $qty';
  }

  @override
  String posTileLow(String qty) {
    return 'Мало: $qty';
  }

  @override
  String get posTileOut => 'Нет в наличии';

  @override
  String get posHintSearch => 'поиск';

  @override
  String get posHintCustomer => 'клиент';

  @override
  String get posHintPark => 'отложить';

  @override
  String get posHintParked => 'отложенные';

  @override
  String get posHintPay => 'оплата';

  @override
  String get posHintDelete => 'удалить';

  @override
  String get posHintQty => 'количество';

  @override
  String get posHintSelect => 'выбор позиции';

  @override
  String get posHintClear => 'очистить поиск';

  @override
  String get posHintApply => 'применить';

  @override
  String get posHintConfirm => 'провести';

  @override
  String get posHintClose => 'закрыть';

  @override
  String get posHintMultiplyKey => '3*код';

  @override
  String get posHintMultiply => 'несколько штук';

  @override
  String posSellerValue(String name) {
    return 'Продавец: $name';
  }

  @override
  String get posNewReceipt => 'Новый чек';

  @override
  String get posRecalculating => 'Пересчитываем акции…';

  @override
  String get posSplitComplete => 'Распределено полностью';

  @override
  String get posNextScanHint => 'Следующий скан сразу откроет новый чек';

  @override
  String get posReceiptPrinted => 'Чек напечатан';

  @override
  String get posReceivedLabel => 'Получено';

  @override
  String get posReceiptTotalLabel => 'Итого по чеку';

  @override
  String get posBonusEarnedLabel => 'Начислено бонусов';

  @override
  String get posPayMethods => 'Способ оплаты';

  @override
  String posPriceDeviation(String percent, String amount) {
    return 'Отклонение $percent % · $amount';
  }

  @override
  String posItemsCount(String count) {
    return 'Товаров: $count шт.';
  }

  @override
  String posVatIncludedRate(String percent) {
    return 'В т. ч. НДС $percent %';
  }

  @override
  String get posMenuTitle => 'Меню кассы';

  @override
  String get posMenuTooltip => 'Меню кассы (Ctrl+K)';

  @override
  String get posMenuSearchHint => 'Найти действие или раздел';

  @override
  String get posMenuShift => 'Смена';

  @override
  String get posMenuOther => 'Прочее';

  @override
  String get posHintMenu => 'меню';

  @override
  String posApprovalLead(String name) {
    return '$name: это действие подтверждает менеджер или владелец своим PIN-кодом';
  }

  @override
  String get posApprovalWhat => 'Что подтвердить';

  @override
  String get posApprovalWho => 'Кто подтверждает';

  @override
  String get posApprovalNoApprovers =>
      'На этой кассе нет сотрудника, который может подтвердить';

  @override
  String posApprovalPinOf(String name) {
    return 'PIN — $name';
  }

  @override
  String get posApprovalPinAny => 'PIN менеджера или владельца';

  @override
  String get posApprovalPickApprover => 'Выберите, кто подтверждает';

  @override
  String get posApprovalNote =>
      'Сеанс кассира не меняется. Подтверждение действует только на эту операцию.';

  @override
  String get posApproverSelf =>
      'Подтверждающий не может быть кассиром этого чека';

  @override
  String posApprovalUpToPct(String value) {
    return 'до $value %';
  }

  @override
  String posApprovalDecreasePct(String value) {
    return 'снижение цены до $value %';
  }

  @override
  String get posApprovalIncrease => 'повышение цены';

  @override
  String get posApprovalHintPick => 'выбор';

  @override
  String get posApprovalKeyDiscount => 'Ручная скидка';

  @override
  String get posApprovalKeyReturn => 'Возврат по чеку';

  @override
  String get posApprovalKeyMethod => 'Возврат иным способом';

  @override
  String get posApprovalKeyVoid => 'Аннулирование чека';

  @override
  String get posApprovalKeyDebt => 'Продажа в долг';

  @override
  String get posApprovalKeyPrice => 'Изменение цены';

  @override
  String posApprovalDiscountReason(String what, String percent, String limit) {
    return '$what: $percent % — больше лимита кассира ($limit %)';
  }

  @override
  String get posApprovalHintConfirm => 'подтвердить';

  @override
  String get posPriceNeedsPin => 'Изменить цену — нужен PIN менеджера';

  @override
  String posApprovalPriceReason(String name, String from, String to) {
    return '$name: цена $from → $to';
  }

  @override
  String get posPayRemaining => 'Осталось распределить';

  @override
  String posPayAllocated(String amount) {
    return 'Распределено: $amount';
  }

  @override
  String get posPayRest => 'Остаток';

  @override
  String get posPayRestTooltip => 'Поставить весь остаток на этот способ';

  @override
  String get posPayPickCustomer => 'Выбрать покупателя';

  @override
  String get posPayChangeCustomer => 'Сменить';

  @override
  String get posPayDebtNeedsCustomer => 'Для долга нужен клиент';

  @override
  String get posPayDebtNow => 'Долг сейчас';

  @override
  String get posPayDebtLimit => 'Лимит';

  @override
  String get posPayDebtAvailable => 'Доступно';

  @override
  String get posPayDebtNoLimitShort => 'лимит не задан';

  @override
  String posPayTotalRecalculated(String from, String to) {
    return 'Сумма пересчитана со скидкой клиента: $from → $to';
  }

  @override
  String get posPayNonCash => 'Безнал и бонусы';

  @override
  String get posHintMethod => 'способ оплаты';

  @override
  String get posCatalog => 'Каталог';

  @override
  String get posAllProducts => 'Все товары';

  @override
  String get posAllCategories => 'Все категории';

  @override
  String get posInStockOnly => 'В наличии';

  @override
  String posFoundCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Найдено: $count товара',
      many: 'Найдено: $count товаров',
      few: 'Найдено: $count товара',
      one: 'Найдено: $count товар',
    );
    return '$_temp0';
  }

  @override
  String posShownOf(String shown, String total) {
    return 'Показано $shown из $total';
  }

  @override
  String get posViewGrid => 'Сетка';

  @override
  String get posViewList => 'Список';

  @override
  String get posViewTable => 'Таблица';

  @override
  String get posSortTooltip => 'Сортировка';

  @override
  String get posSortNameAsc => 'По названию А–Я';

  @override
  String get posSortNameDesc => 'По названию Я–А';

  @override
  String get posSortPriceAsc => 'Сначала дешёвые';

  @override
  String get posSortPriceDesc => 'Сначала дорогие';

  @override
  String get posAdd => 'Добавить';

  @override
  String get posWeigh => 'Взвесить';

  @override
  String posInCartMore(String qty) {
    return 'В чеке · $qty — ещё +1';
  }

  @override
  String posInCartWeigh(String qty) {
    return 'В чеке · $qty — ещё';
  }

  @override
  String posMoreShort(String qty) {
    return 'Ещё · $qty';
  }

  @override
  String get posOutShort => 'Нет';

  @override
  String posSku(String sku) {
    return 'Арт. $sku';
  }

  @override
  String get posSkuMissing => 'Артикул не указан';

  @override
  String get posNoPhoto => 'Нет фото';

  @override
  String posAdded(String name) {
    return 'Добавлено: $name';
  }

  @override
  String get posOpenCart => 'Открыть';

  @override
  String posSearchResults(String q) {
    return 'Результаты: «$q»';
  }

  @override
  String get posResetFilters => 'Сбросить фильтры';

  @override
  String get posKeyView => 'вид';

  @override
  String get posCollapseCategories => 'Свернуть категории';

  @override
  String get posExpandCategories => 'Развернуть категории';

  @override
  String get posScrollBack => 'Предыдущие категории';

  @override
  String get posScrollForward => 'Следующие категории';

  @override
  String get posColSku => 'Артикул';

  @override
  String get posColName => 'Наименование';

  @override
  String get posColStock => 'Наличие';

  @override
  String get posColPrice => 'Цена';

  @override
  String get posKeyViewHelp => 'Товары: сетка или таблица';

  @override
  String get posScanRefused => 'Скан не принят — сначала закройте окно';

  @override
  String posScanRefusedIn(String window) {
    return 'Скан не принят — сначала закройте «$window»';
  }

  @override
  String get posScannerReady => 'Сканер готов · клик не нужен';

  @override
  String get posScannerInactive => 'Окно не активно — скан не дойдёт';

  @override
  String posScannerLast(String code, String qty) {
    return 'Скан $code → +$qty';
  }

  @override
  String get posSearchHintCode => 'Название или код';

  @override
  String get posScanMissedInactive =>
      'Пока окно было не активно, сканы не принимались — проверьте чек';

  @override
  String get posCameraScan => 'Сканировать';

  @override
  String get posCameraTitle => 'Сканирование в чек';

  @override
  String posCameraAdded(String added, String name, String total) {
    return '+$added $name · в чеке $total';
  }

  @override
  String posCameraInCart(String name, String total) {
    return '$name · в чеке $total';
  }

  @override
  String posCameraLaterWeight(String name) {
    return '$name: вес спросим, когда закроете камеру';
  }

  @override
  String posCameraLaterImei(String name) {
    return '$name: IMEI спросим, когда закроете камеру — или наведите на IMEI сейчас';
  }

  @override
  String posCameraLaterCode(String code) {
    return 'IMEI $code: проверим, когда закроете камеру';
  }

  @override
  String posCameraLaterChoice(String code) {
    return '«$code»: несколько товаров — выберете, когда закроете камеру';
  }

  @override
  String get posShareReceipt => 'Поделиться чеком';

  @override
  String posShareFailed(String error) {
    return 'Не удалось поделиться чеком: $error';
  }

  @override
  String get posPreCheck => 'Пречек';

  @override
  String get posPreCheckTooltip => 'Пречек (Shift+F12)';

  @override
  String get posSharePreCheck => 'Поделиться пречеком';

  @override
  String get posHintPreCheck => 'пречек';

  @override
  String get posPreCheckBusy => 'Пречек уже готовится или ждёт в окне печати';

  @override
  String posPreCheckPrintFailed(String error) {
    return 'Не удалось напечатать пречек: $error';
  }

  @override
  String posPreCheckShareFailed(String error) {
    return 'Не удалось поделиться пречеком: $error';
  }

  @override
  String posScanIsSerial(String code) {
    return '$code похож на серийный номер (S/N). Сканируйте штрихкод товара или IMEI';
  }

  @override
  String posCameraImeiFor(String imei, String name) {
    return 'IMEI $imei — для «$name»: проверим, когда закроете камеру';
  }

  @override
  String posCameraBoxInCart(String name) {
    return '$name: этот телефон уже в чеке по IMEI';
  }

  @override
  String posCameraLaterAlready(String code) {
    return '$code: уже ждёт — проверим, когда закроете камеру';
  }

  @override
  String posLeaveParks(String count) {
    return 'В чеке позиций: $count. Чек будет отложен — вернуть его можно кнопкой «Отложенные» (F9).';
  }

  @override
  String posNotFoundSerial(String code) {
    return 'Это S/N, не штрихкод: $code';
  }

  @override
  String get prodRoundNearest => 'До ближайшего';

  @override
  String get prodRoundUp => 'Вверх';

  @override
  String get prodRoundDown => 'Вниз';

  @override
  String get prodRoundNone => 'Без округления';

  @override
  String prodRoundTo(String amount) {
    return 'До $amount';
  }

  @override
  String get prodStockAll => 'Все остатки';

  @override
  String get prodStockIn => 'В наличии';

  @override
  String get prodStockLow => 'Мало';

  @override
  String get prodStockOut => 'Нет в наличии';

  @override
  String get prodStockNegative => 'Минус';

  @override
  String get prodActive => 'Активные';

  @override
  String get prodArchive => 'Архив';

  @override
  String get prodSortName => 'По названию';

  @override
  String get prodSortPrice => 'По цене';

  @override
  String get prodSortStock => 'По остатку';

  @override
  String get prodSortMargin => 'По марже';

  @override
  String get prodSortUpdated => 'По изменению';

  @override
  String get prodUnitShort => 'Ед.';

  @override
  String get prodDelimTab => 'табуляция';

  @override
  String get prodDelimSemicolon => 'точка с запятой';

  @override
  String get prodDelimComma => 'запятая';

  @override
  String prodImpErrMissing(String field) {
    return '$field: не указана';
  }

  @override
  String prodImpErrNegative(String field) {
    return '$field: не может быть отрицательной';
  }

  @override
  String prodImpErrNotNumber(String field, String value) {
    return '$field: «$value» — не число';
  }

  @override
  String get prodImpErrNoName => 'Не указано название';

  @override
  String get prodNameTooLong => 'Название длиннее 200 символов';

  @override
  String prodImpErrBarcodeSci(String code) {
    return 'Штрихкод «$code» испорчен Excel (экспоненциальный формат)';
  }

  @override
  String prodImpErrBarcodeDup(String code, String line) {
    return 'Штрихкод $code повторяется (строка $line)';
  }

  @override
  String get prodEan13BadCheck => 'Неверная контрольная цифра EAN-13';

  @override
  String prodImpErrUnit(String unit) {
    return 'Неизвестная ед. изм. «$unit» (шт, кг, г, л, м, уп)';
  }

  @override
  String prodImpErrStockNotNumber(String value) {
    return 'Остаток: «$value» — не число';
  }

  @override
  String get prodImpErrStockNegative => 'Остаток не может быть отрицательным';

  @override
  String prodImpErrStockInteger(String unit) {
    return 'Остаток для «$unit» должен быть целым';
  }

  @override
  String get prodPriceBelowCost => 'Цена ниже себестоимости';

  @override
  String get prodMoveReceipt => 'Приход';

  @override
  String get prodMoveReceiptReversal => 'Сторно прихода';

  @override
  String get prodMoveWriteoff => 'Списание';

  @override
  String get prodMoveAdjustment => 'Корректировка';

  @override
  String get prodMoveInventory => 'Инвентаризация';

  @override
  String get prodMoveTransfer => 'Перемещение';

  @override
  String get prodErrEnterName => 'Введите название товара';

  @override
  String get prodErrPriceNegative => 'Цена не может быть отрицательной';

  @override
  String get prodErrCostNegative => 'Себестоимость не может быть отрицательной';

  @override
  String get prodErrWholesaleNegative =>
      'Оптовая цена не может быть отрицательной';

  @override
  String get prodErrVatRange => 'НДС должен быть от 0 до 100%';

  @override
  String get prodErrMinStockNegative =>
      'Минимальный остаток не может быть отрицательным';

  @override
  String get prodErrInitStockNegative =>
      'Начальный остаток не может быть отрицательным';

  @override
  String prodErrBarcodeUsedBy(String code, String name) {
    return 'Штрихкод $code уже используется товаром «$name»';
  }

  @override
  String prodErrInitStockInteger(String unit) {
    return 'Начальный остаток для «$unit» должен быть целым';
  }

  @override
  String get prodNoPricePerm => 'Нет права менять цены';

  @override
  String prodErrBarcodeUsedOther(String code) {
    return 'Штрихкод $code уже используется другим товаром';
  }

  @override
  String get prodErrAlreadyDeleted => 'Товар уже удалён';

  @override
  String prodErrFractionalStock(String qty, String unit) {
    return 'Остаток $qty дробный — сначала исправьте его в разделе «Склад», затем меняйте единицу на «$unit»';
  }

  @override
  String get prodErrHasHistory =>
      'По товару есть операции (продажи, движения). Его можно только архивировать.';

  @override
  String prodErrPriceNegativeFor(String name) {
    return 'Цена не может быть отрицательной: $name';
  }

  @override
  String get prodErrEnterCategoryName => 'Введите название категории';

  @override
  String get prodErrCategoryNameTooLong => 'Название длиннее 120 символов';

  @override
  String prodErrCategoryExists(String name) {
    return 'Категория «$name» уже существует';
  }

  @override
  String prodErrCategoryInUse(String count) {
    return 'В категории $count товаров — выберите, куда их перенести';
  }

  @override
  String get prodErrPickOtherCategory => 'Выберите другую категорию';

  @override
  String get prodImpNoteStockUnchanged =>
      'Остаток не меняется — используйте «Склад»';

  @override
  String prodImpNoteBarcodeTaken(String name) {
    return 'Штрихкод уже у товара «$name»';
  }

  @override
  String get prodNotFoundTitle => 'Товар не найден';

  @override
  String prodBarcodeNotInCatalog(String code) {
    return 'Штрихкода $code нет в каталоге. Создать новый товар с этим штрихкодом?';
  }

  @override
  String get prodCategories => 'Категории';

  @override
  String get prodImportFromCsv => 'Импорт из CSV';

  @override
  String get prodExportToCsv => 'Экспорт в CSV';

  @override
  String get prodByCurrentFilter => 'по текущему фильтру';

  @override
  String get prodWholeCatalog => 'весь каталог';

  @override
  String get prodNewProduct => 'Новый товар';

  @override
  String get prodNoCategory => 'Без категории';

  @override
  String get prodSearchHintShort => 'Название, артикул, штрихкод';

  @override
  String get prodSearchHint => 'Название, артикул или штрихкод (Ctrl+F)';

  @override
  String get prodAllCategories => 'Все категории';

  @override
  String get prodFavorites => 'Избранные';

  @override
  String get prodSortTooltip =>
      'Сортировка (повторный выбор — обратный порядок)';

  @override
  String prodCountLabel(String count) {
    return 'Товаров: $count';
  }

  @override
  String get prodSelect => 'Выбрать';

  @override
  String get prodNoEditPerm => 'Нет права редактировать товары';

  @override
  String get prodPricesPercent => 'Цены, %';

  @override
  String get prodPriceLabels => 'Ценники';

  @override
  String get prodToArchive => 'В архив';

  @override
  String get prodRestore => 'Вернуть';

  @override
  String get prodCancelSelection => 'Отменить выбор (Esc)';

  @override
  String prodSelectedCount(String count) {
    return 'Выбрано: $count';
  }

  @override
  String get prodTryOtherFilters => 'Попробуйте изменить фильтры';

  @override
  String prodNoResultsFor(String query) {
    return 'По запросу «$query» товаров нет';
  }

  @override
  String get prodResetFilters => 'Сбросить фильтры';

  @override
  String get prodCatalogEmpty => 'Каталог пуст';

  @override
  String get prodEmptyHintEditor =>
      'Добавьте первый товар или загрузите список из Excel (CSV).';

  @override
  String get prodEmptyHintViewer =>
      'Товары добавляет менеджер или администратор.';

  @override
  String get prodImportCsv => 'Импорт CSV';

  @override
  String get prodStockUntracked => 'Остаток не учитывается';

  @override
  String prodStockLowTip(String qty) {
    return 'Мало: минимум $qty';
  }

  @override
  String get prodStockNegativeTip =>
      'Отрицательный остаток — проверьте приход/инвентаризацию';

  @override
  String prodSkuShort(String sku) {
    return 'арт. $sku';
  }

  @override
  String get prodCostShort => 'Себест.';

  @override
  String get prodMargin => 'Маржа';

  @override
  String get prodArchiveOneQ => 'Архивировать товар?';

  @override
  String prodArchiveManyQ(String count) {
    return 'Архивировать товары ($count)?';
  }

  @override
  String get prodArchiveMessage =>
      'Архивные товары не продаются и не видны на кассе. История продаж сохраняется. Вернуть можно в любой момент (фильтр «Архив»).';

  @override
  String get prodRestored => 'Товары возвращены в продажу';

  @override
  String get prodArchived => 'Перемещено в архив';

  @override
  String get prodCannotDeleteArchived =>
      'По товару есть операции — удалить нельзя, он уже в архиве';

  @override
  String get prodCannotDeleteTitle => 'Удалить нельзя';

  @override
  String prodCannotDeleteMessage(String name) {
    return 'По товару «$name» есть продажи или движения по складу — для отчётов он должен остаться в базе. Переместить его в архив?';
  }

  @override
  String get prodMovedToArchive => 'Товар перемещён в архив';

  @override
  String prodDeleteQ(String name) {
    return 'Удалить «$name»?';
  }

  @override
  String get prodDeleteMessage =>
      'Товар без операций будет удалён из каталога.';

  @override
  String get prodDeleted => 'Товар удалён';

  @override
  String get prodNotFoundOrDeleted => 'Товар не найден или удалён';

  @override
  String get prodPriceLabel => 'Ценник';

  @override
  String get prodDuplicate => 'Дублировать';

  @override
  String get prodUnfavorited => 'Убрано из избранного';

  @override
  String get prodFavorited => 'Добавлено в избранное';

  @override
  String get prodUnfavorite => 'Убрать из избранного';

  @override
  String get prodFavorite => 'В избранное';

  @override
  String get prodRestoreFromArchive => 'Вернуть из архива';

  @override
  String get prodFavoriteChip => 'Избранное';

  @override
  String get prodNoStockTracking => 'Без учёта остатка';

  @override
  String get prodNoReceiptsYet => 'приходов не было';

  @override
  String get prodToday => 'сегодня';

  @override
  String prodDaysAgo(String days) {
    return '$days дн. назад';
  }

  @override
  String prodWholesaleShort(String price) {
    return 'опт. $price';
  }

  @override
  String prodPerUnit(String unit) {
    return 'за 1 $unit';
  }

  @override
  String prodMarginLower(String pct) {
    return 'маржа $pct';
  }

  @override
  String get prodUntrackedLower => 'без учёта';

  @override
  String prodMinShort(String qty) {
    return 'мин. $qty';
  }

  @override
  String get prodMinNotSet => 'минимум не задан';

  @override
  String get prodSold => 'Продано';

  @override
  String get prodLast30Days => 'за 30 дней';

  @override
  String prodLast30DaysReceipts(String count) {
    return 'за 30 дней · чеков: $count';
  }

  @override
  String get prodRevenue => 'Выручка';

  @override
  String get prodLastReceipt => 'Последний приход';

  @override
  String get prodSpecs => 'Характеристики';

  @override
  String get prodWholesalePrice => 'Оптовая цена';

  @override
  String get prodNoVatLower => 'без НДС';

  @override
  String get prodNegativeSale => 'Продажа в минус';

  @override
  String get prodAllowed => 'разрешена';

  @override
  String get prodForbidden => 'запрещена';

  @override
  String get prodWarranty => 'Гарантия';

  @override
  String get prodNoneLower => 'нет';

  @override
  String prodMonthsShort(String count) {
    return '$count мес.';
  }

  @override
  String get prodUpdatedAt => 'Изменён';

  @override
  String get prodMovements => 'Движение товара';

  @override
  String get prodLast50 => 'последние 50';

  @override
  String get prodNoMovements =>
      'Движений пока не было. Приход оформляется в разделе «Склад» или «Закупки».';

  @override
  String prodStockAfterShort(String qty) {
    return 'ост. $qty';
  }

  @override
  String prodCopySuffix(String name) {
    return '$name (копия)';
  }

  @override
  String get prodReplaceBarcodeQ => 'Заменить штрихкод?';

  @override
  String prodReplaceBarcodeMessage(String code) {
    return 'Текущий штрихкод $code будет заменён внутренним. Старые этикетки перестанут сканироваться.';
  }

  @override
  String get prodReplace => 'Заменить';

  @override
  String get prodCloseUnsavedQ => 'Закрыть без сохранения?';

  @override
  String get prodUnsavedLost => 'Внесённые изменения будут потеряны.';

  @override
  String get prodCheckFields => 'Проверьте выделенные поля';

  @override
  String prodBarcodeInUseBy(String name) {
    return 'Уже используется: «$name»';
  }

  @override
  String prodBarcodeAssignedTo(String code, String name) {
    return 'Штрихкод $code уже присвоен товару «$name»';
  }

  @override
  String prodPriceBelowCostMessage(String price, String cost) {
    return 'Цена $price меньше себестоимости $cost. Каждая продажа будет убыточной. Сохранить?';
  }

  @override
  String get prodZeroPrice => 'Нулевая цена';

  @override
  String get prodZeroPriceMessage =>
      'Товар будет продаваться бесплатно. Продолжить?';

  @override
  String prodCreated(String name) {
    return 'Товар «$name» создан';
  }

  @override
  String get prodChangesSaved => 'Изменения сохранены';

  @override
  String get prodCopyTitle => 'Копия товара';

  @override
  String get prodEditTitle => 'Редактирование товара';

  @override
  String get prodCreateProduct => 'Создать товар';

  @override
  String get prodCloseEsc => 'Закрыть (Esc)';

  @override
  String get prodEditorShortcuts => 'Ctrl+S — сохранить, Esc — закрыть';

  @override
  String get prodSectionBasic => 'Основное';

  @override
  String get prodNameRequired => 'Название *';

  @override
  String get prodNewCategory => 'Новая категория';

  @override
  String get prodUnitLabel => 'Единица измерения';

  @override
  String get prodFractionalHint => 'Дробное количество (весовой товар)';

  @override
  String get prodDescription => 'Описание';

  @override
  String get prodActiveSwitch => 'Активен (продаётся)';

  @override
  String get prodFavoriteSwitch => 'Избранное на кассе';

  @override
  String get prodSectionPrices => 'Цены';

  @override
  String get prodRetailPriceRequired => 'Розничная цена *';

  @override
  String get prodRetailPrice => 'Розничная цена';

  @override
  String get prodCostHintNew => 'Для начального остатка';

  @override
  String get prodCostHintAvg => 'Средняя, по приходам';

  @override
  String get prodMarginColon => 'Маржа: ';

  @override
  String get prodMarkupColon => 'Наценка: ';

  @override
  String get prodProfitPerUnitColon => 'Прибыль с единицы: ';

  @override
  String get prodVatIncluded => 'НДС (включён в цену)';

  @override
  String get prodNoVat => 'Без НДС';

  @override
  String get prodVatOther => 'Другой';

  @override
  String get prodInternalEan => 'Внутренний EAN-13';

  @override
  String get prodSectionCodes => 'Коды';

  @override
  String get prodScanOrType => 'Отсканируйте или введите';

  @override
  String get prodGenerateBarcode =>
      'Сгенерировать штрихкод магазина (EAN-13, 201…)';

  @override
  String get prodBarcodeTooLong => 'Слишком длинный штрихкод';

  @override
  String get prodBarcodeNoSpaces => 'Штрихкод не должен содержать пробелы';

  @override
  String get prodSkuLabel => 'Артикул (SKU)';

  @override
  String prodSkuFree(String sku) {
    return 'Свободный: $sku';
  }

  @override
  String prodSkuUse(String sku) {
    return 'Подставить $sku';
  }

  @override
  String get prodSectionStock => 'Склад';

  @override
  String get prodTrackStock => 'Учитывать остаток';

  @override
  String get prodAllowNegative => 'Разрешить продажу в минус';

  @override
  String get prodMinStock => 'Минимальный остаток';

  @override
  String get prodMinStockHint => 'Ниже — товар помечается «Мало»';

  @override
  String get prodEnterNonNegative => 'Введите число ≥ 0';

  @override
  String get prodInitialStock => 'Начальный остаток';

  @override
  String get prodInitialStockHint => 'Оприходуется как «Начальный остаток»';

  @override
  String get prodCurrentStock => 'Текущий остаток';

  @override
  String get prodCurrentStockHint =>
      'Изменяется в разделе «Склад»: приход, списание, инвентаризация';

  @override
  String get prodSectionWarranty => 'Гарантия и поставщик';

  @override
  String get prodMonthsSuffix => 'мес.';

  @override
  String get prodWarrantyHint => '0 — без гарантии';

  @override
  String get prodWarrantyRange => 'От 0 до 240 месяцев';

  @override
  String get prodSuppliersHint => 'Поставщики добавляются в разделе «Закупки»';

  @override
  String get prodNotSpecified => 'Не указан';

  @override
  String get prodUnitNamePcs => 'Штука (шт)';

  @override
  String get prodUnitNameKg => 'Килограмм (кг)';

  @override
  String get prodUnitNameG => 'Грамм (г)';

  @override
  String get prodUnitNameL => 'Литр (л)';

  @override
  String get prodUnitNameM => 'Метр (м)';

  @override
  String get prodUnitNamePack => 'Упаковка (уп)';

  @override
  String prodBulkCategoryTitle(String count) {
    return 'Категория для $count товаров';
  }

  @override
  String prodBulkCategoryDone(String count) {
    return 'Категория изменена у $count товаров';
  }

  @override
  String get prodBulkPriceTitle => 'Изменить цены на %';

  @override
  String get prodBulkPctError =>
      'Введите процент от −99 до 1000, например 10 или −5';

  @override
  String get prodBulkNoChange =>
      'Цены не изменятся — попробуйте другой процент или округление';

  @override
  String prodBulkPriceConfirmQ(String count) {
    return 'Изменить цены у $count товаров?';
  }

  @override
  String get prodBulkPriceConfirmMessage =>
      'Каждое изменение будет записано в журнал аудита. Ценники нужно будет перепечатать.';

  @override
  String get prodChangePrices => 'Изменить цены';

  @override
  String prodBulkPriceDone(String count) {
    return 'Цены обновлены у $count товаров';
  }

  @override
  String get prodChangePct => 'Изменение, %';

  @override
  String get prodChangePctHint => 'например 10 или -5';

  @override
  String get prodChangePctHelper => 'Плюс — подорожание, минус — скидка';

  @override
  String get prodChangePctRange => 'От −99 до 1000';

  @override
  String get prodRounding => 'Округление';

  @override
  String prodWillChange(String count) {
    return 'Изменится: $count';
  }

  @override
  String prodBelowCostCount(String count) {
    return 'Ниже себестоимости: $count';
  }

  @override
  String prodCostMarginLine(String cost, String margin) {
    return 'себест. $cost · маржа $margin';
  }

  @override
  String prodApplyTo(String count) {
    return 'Применить к $count';
  }

  @override
  String get prodErrEnterNameShort => 'Введите название';

  @override
  String get prodColor => 'Цвет';

  @override
  String prodDeleteCategoryQ(String name) {
    return 'Удалить категорию «$name»?';
  }

  @override
  String get prodCategoryEmptyMsg => 'В категории нет товаров.';

  @override
  String get prodCategoryDeleted => 'Категория удалена';

  @override
  String prodCategoryMoveQ(String count) {
    return 'В категории $count товаров. Куда их перенести?';
  }

  @override
  String get prodMoveTo => 'Перенести в';

  @override
  String get prodMoveAndDelete => 'Перенести и удалить';

  @override
  String get prodCategoryDeletedMoved => 'Категория удалена, товары перенесены';

  @override
  String get prodNoCategoriesYet => 'Категорий пока нет';

  @override
  String get prodCategoriesHint =>
      'Категории помогают быстро находить товары на кассе и в отчётах.';

  @override
  String prodCategoriesFooter(String count) {
    return 'Перетащите, чтобы изменить порядок на кассе. Без категории: $count товаров.';
  }

  @override
  String get prodImportTitle => 'Импорт товаров из CSV';

  @override
  String get prodImpEnterPath => 'Введите путь к файлу .csv';

  @override
  String prodImpFileNotFound(String path) {
    return 'Файл не найден: $path';
  }

  @override
  String get prodImpFileTooBig => 'Файл больше 20 МБ';

  @override
  String prodImpFileLoaded(String name) {
    return 'Файл загружен: $name';
  }

  @override
  String get prodImpPasteOrLoad =>
      'Вставьте данные из Excel или загрузите файл';

  @override
  String get prodImpNoRows => 'Нет строк с данными';

  @override
  String prodImpTooManyRows(String count) {
    return 'Слишком много строк ($count). Разбейте файл на части до 20 000 строк.';
  }

  @override
  String get prodImpNothing =>
      'Нечего импортировать — исправьте ошибки в данных';

  @override
  String prodImpDone(String created, String updated) {
    return 'Создано $created, обновлено $updated';
  }

  @override
  String prodImpDoneSkipped(String count) {
    return ', пропущено $count';
  }

  @override
  String prodImpDoneCategories(String count) {
    return ', новых категорий $count';
  }

  @override
  String get prodImpIntro =>
      'Скопируйте строки из Excel / Google Таблиц и вставьте ниже, либо укажите путь к файлу .csv. Колонки: название; штрихкод; артикул; категория; цена; себестоимость; ед.; остаток. Заголовок и разделитель (; , табуляция) определяются автоматически.';

  @override
  String get prodImpPasteHint => 'Вставьте данные (Ctrl+V)…';

  @override
  String get prodImpOrPath => 'Или путь к файлу';

  @override
  String get prodImpPathHint => 'C:\\Users\\...\\товары.csv';

  @override
  String get prodImpLoad => 'Загрузить';

  @override
  String get prodImpUpdateExisting =>
      'Обновлять существующие товары по штрихкоду';

  @override
  String get prodImpUpdateExistingHint =>
      'Иначе строки с уже известным штрихкодом пропускаются. Остаток существующих товаров не меняется.';

  @override
  String get prodImpSample => 'Пример';

  @override
  String get prodImpCheck => 'Проверить';

  @override
  String prodImpRows(String count) {
    return 'Строк: $count';
  }

  @override
  String prodImpNew(String count) {
    return 'Новых: $count';
  }

  @override
  String prodImpUpdateCount(String count) {
    return 'Обновить: $count';
  }

  @override
  String prodImpSkipErrors(String count) {
    return 'Пропуск/ошибки: $count';
  }

  @override
  String prodImpNewCategories(String count) {
    return 'Новых категорий: $count';
  }

  @override
  String prodImpDelimiterWithHeader(String delimiter) {
    return 'Разделитель: $delimiter, с заголовком';
  }

  @override
  String prodImpDelimiterNoHeader(String delimiter) {
    return 'Разделитель: $delimiter, без заголовка';
  }

  @override
  String get prodImpNoPricePerm =>
      'У вас нет права менять цены: цены существующих товаров не обновятся.';

  @override
  String get prodImpUpdate => 'Обновить';

  @override
  String get prodImpSkip => 'Пропуск';

  @override
  String get prodImpNoName => '(без названия)';

  @override
  String get prodImpBackToData => 'Назад к данным';

  @override
  String prodImpImportN(String count) {
    return 'Импортировать $count';
  }

  @override
  String get prodExpNothing => 'Нет товаров для экспорта по текущему фильтру';

  @override
  String get prodExpFileStem => 'товары';

  @override
  String prodExpDoneTitle(String count) {
    return 'Экспортировано товаров: $count';
  }

  @override
  String get prodExpCopied =>
      'Данные скопированы в буфер обмена — вставьте их в Excel (Ctrl+V).';

  @override
  String get prodExpSaved => 'Файл сохранён:';

  @override
  String prodExpSaveFailed(String error) {
    return 'Файл сохранить не удалось: $error';
  }

  @override
  String get prodExpCopyPath => 'Копировать путь';

  @override
  String get prodLabelSmall => 'Маленькие 4×10 (52×29 мм)';

  @override
  String get prodLabelMedium => 'Средние 3×8 (70×37 мм)';

  @override
  String get prodLabelLarge => 'Крупные 2×5 (105×59 мм)';

  @override
  String get prodPrintLabelsTitle => 'Печать ценников';

  @override
  String get prodCopiesRange => 'Количество копий — от 1 до 100';

  @override
  String prodLabelsIntro(String count) {
    return 'Товаров: $count. Формат A4, линии реза пунктиром.';
  }

  @override
  String get prodLabelSize => 'Размер ценника';

  @override
  String get prodCopiesEach => 'Копий каждого';

  @override
  String prodLabelsTotal(String total, String pages) {
    return 'Всего ценников: $total\nСтраниц A4: $pages';
  }

  @override
  String get prodPrintBarcode => 'Печатать штрихкод';

  @override
  String get prodPreparingPdf => 'Готовим PDF…';

  @override
  String get prodOnSale => 'В продаже';

  @override
  String get prodColOperation => 'Операция';

  @override
  String get prodColWas => 'Было';

  @override
  String get prodColNow => 'Станет';

  @override
  String get prodColDiff => 'Изменение';

  @override
  String get prodImpStepData => 'Данные';

  @override
  String get prodImpStepCheck => 'Проверка';

  @override
  String get prodImpColLine => 'Строка';

  @override
  String get prodImpColIssue => 'Что не так';

  @override
  String get prodPhoto => 'Фото';

  @override
  String get prodPhotoAdd => 'Добавить фото';

  @override
  String get prodPhotoReplace => 'Заменить';

  @override
  String get prodPhotoHint => 'JPG, PNG или WebP. Фото уменьшается до 400 px';

  @override
  String prodPhotoErrRead(String name) {
    return 'Не удалось открыть изображение «$name»';
  }

  @override
  String get prodPhotoFileTypes => 'Изображения';

  @override
  String get prodPhotoErrPick => 'Не удалось открыть выбор файла';

  @override
  String prodPhotoErrSave(String name) {
    return 'Товар «$name» сохранён, но фото не сохранено. Откройте товар и добавьте фото ещё раз';
  }

  @override
  String prodCheckFieldNamed(String field) {
    return 'Проверьте поле «$field»';
  }

  @override
  String prodPhotoErrUnreadable(String name) {
    return 'Не удалось прочитать файл «$name». Скопируйте его в обычную папку на компьютере и выберите ещё раз';
  }

  @override
  String prodPhotoErrTooLarge(String name, String mb, String mp, String px) {
    return 'Фото «$name» слишком большое: нужен файл до $mb МБ, не больше $mp Мп и не больше $px пикселей по длинной стороне';
  }

  @override
  String prodErrBarcodeDeviceRange(String code) {
    return 'Код кассы «$code» не подходит для штрихкодов магазина. Обратитесь в поддержку DreamPOS';
  }

  @override
  String get prodErrBarcodeRangeFull =>
      'Свободные штрихкоды этой кассы закончились (999 999). Обратитесь в поддержку DreamPOS';

  @override
  String get prodGenBarcodes => 'Сгенерировать штрихкоды';

  @override
  String get prodGenBarcodesAll => 'Штрихкоды для товаров без кода';

  @override
  String get prodGenBarcodesAllSub => 'Существующие штрихкоды не меняются';

  @override
  String get prodGenBarcodesQ => 'Сгенерировать штрихкоды?';

  @override
  String prodGenBarcodesMessage(String count) {
    return 'Товаров без штрихкода: $count. Они получат штрихкоды магазина (EAN-13, начинаются с 201). Товары, у которых штрихкод уже есть, не меняются.';
  }

  @override
  String get prodGenBarcodesNone =>
      'Товаров без штрихкода нет, ничего не изменено';

  @override
  String prodGenBarcodesDone(String count) {
    return 'Создано штрихкодов: $count';
  }

  @override
  String get prodGenBarcodesDoneMessage =>
      'Напечатайте ценники и наклейте их на товары, чтобы касса сканировала новые коды.';

  @override
  String get prodGenBarcodesPrint => 'Печать ценников';

  @override
  String get prodErrBarcodeSyncFirst =>
      'База восстановлена из резервной копии и ещё не синхронизирована. Синхронизируйте её («Настройки → Синхронизация»), затем создавайте штрихкоды — иначе они могут повториться с кодами других касс.';

  @override
  String get prodSimilarTitle => 'Похожие товары уже есть';

  @override
  String get prodSimilarStrongTitle => 'Похоже, такой товар уже есть';

  @override
  String get prodSimilarHint =>
      'Проверьте, чтобы не завести дубль. Если это он — выберите его.';

  @override
  String get prodSimilarUse => 'Это он';

  @override
  String get prodSimilarUseRestore => 'Это он, вернуть из архива';

  @override
  String get prodSimilarUseLink => 'Это он, привязать штрихкод';

  @override
  String get prodSimilarArchived => 'в архиве';

  @override
  String get prodSimilarSameCode => 'тот же код';

  @override
  String get prodSimilarCreateAnyway => 'Всё равно создать';

  @override
  String get prodSimilarConfirmMessage =>
      'В каталоге уже есть похожий товар. Если это он — выберите его, чтобы не было дубля.';

  @override
  String prodSimilarChosen(String name) {
    return 'Выбран товар «$name»';
  }

  @override
  String prodSimilarRestored(String name) {
    return 'Товар «$name» возвращён из архива';
  }

  @override
  String prodSimilarLinked(String code, String name) {
    return 'Штрихкод $code привязан к товару «$name»';
  }

  @override
  String prodImpSimilarNote(String name) {
    return 'Похож на «$name»';
  }

  @override
  String prodImpSimilarCount(String count) {
    return 'Похожих: $count';
  }

  @override
  String get prodPhoneSpecs => 'Характеристики телефона';

  @override
  String get prodPhoneSpecsHint =>
      'Память, ОЗУ и цвет выбираются из списков и добавляются к названию.';

  @override
  String get prodPhoneModel => 'Модель *';

  @override
  String get prodPhoneModelHint => 'Например, iPhone 15 или Samsung Galaxy A55';

  @override
  String get prodPhoneStorage => 'Память';

  @override
  String get prodPhoneRam => 'ОЗУ';

  @override
  String get prodPhoneColor => 'Цвет';

  @override
  String get prodPhoneColorOther => 'Другой цвет';

  @override
  String prodPhoneNamePreview(String name) {
    return 'Название в каталоге и чеке: $name';
  }

  @override
  String prodPhoneGb(String n) {
    return '$n ГБ';
  }

  @override
  String prodPhoneTb(String n) {
    return '$n ТБ';
  }

  @override
  String prodPhoneRamPart(String size) {
    return 'ОЗУ $size';
  }

  @override
  String get prodColorBlack => 'Чёрный';

  @override
  String get prodColorWhite => 'Белый';

  @override
  String get prodColorGray => 'Серый';

  @override
  String get prodColorSilver => 'Серебристый';

  @override
  String get prodColorGold => 'Золотой';

  @override
  String get prodColorBlue => 'Синий';

  @override
  String get prodColorLightBlue => 'Голубой';

  @override
  String get prodColorGreen => 'Зелёный';

  @override
  String get prodColorRed => 'Красный';

  @override
  String get prodColorPink => 'Розовый';

  @override
  String get prodColorPurple => 'Фиолетовый';

  @override
  String get prodColorYellow => 'Жёлтый';

  @override
  String get prodColorOrange => 'Оранжевый';

  @override
  String get prodColorTitanium => 'Титановый';

  @override
  String get prodPrintSpecs => 'Характеристики телефона (память, ОЗУ, цвет)';

  @override
  String get prodGapFilter => 'Не заполнено';

  @override
  String get prodGapAll => 'Все товары';

  @override
  String get prodGapNoCost => 'Без себестоимости';

  @override
  String get prodGapBelowCost => 'Цена ниже себестоимости';

  @override
  String get prodGapNoPrice => 'Без цены';

  @override
  String get prodGapNoBarcode => 'Без штрихкода';

  @override
  String get prodGapNoCategory => 'Без категории';

  @override
  String get prodGapNoPhoto => 'Без фото';

  @override
  String get prodGapTooltip => 'Товары, в карточке которых чего-то не хватает';

  @override
  String prodGapMissing(String list) {
    return 'Не заполнено: $list';
  }

  @override
  String get prodSpecCardPrint => 'Печать характеристик';

  @override
  String get prodSpecCardIntro =>
      'Карточка для витрины: фото, характеристики, цена и штрихкод.';

  @override
  String get prodSpecCardFormat => 'Формат';

  @override
  String get prodSpecCardA4 => 'Одна на листе A4';

  @override
  String get prodSpecCardA5 => 'Одна на листе A5';

  @override
  String get prodSpecCardA6 => 'Четыре на листе A4, метки реза';

  @override
  String get prodSpecCardWholesale => 'Показать оптовую цену';

  @override
  String prodSpecCardSheets(String count, String sheets) {
    return 'Товаров: $count · листов: $sheets';
  }

  @override
  String get prodSpecCardPreview => 'Предпросмотр';

  @override
  String prodSpecCardStore(String name) {
    return 'Вверху — название магазина из настроек: $name';
  }

  @override
  String get prodSpecCardNoStore =>
      'Название магазина не задано в настройках — карточка печатается без него.';

  @override
  String get prodCardPrice => 'Цена';

  @override
  String prodCardWholesale(String price) {
    return 'Оптом: $price';
  }

  @override
  String prodCardPrinted(String date) {
    return 'Напечатано $date';
  }

  @override
  String get prodDescriptionHint =>
      'Строки «Ключ: значение» печатаются таблицей в карточке характеристик.';

  @override
  String get prodPhoneTemplate => 'Шаблон телефона';

  @override
  String get prodPhoneTemplateTip =>
      'Добавить в описание типичные характеристики телефона';

  @override
  String get prodTplScreen => 'Экран';

  @override
  String get prodTplCpu => 'Процессор';

  @override
  String get prodTplMainCamera => 'Основная камера';

  @override
  String get prodTplFrontCamera => 'Фронтальная камера';

  @override
  String get prodTplBattery => 'Аккумулятор';

  @override
  String get prodTplSim => 'SIM';

  @override
  String get prodTplOs => 'ОС';

  @override
  String get prodAddVariant => 'Добавить вариант';

  @override
  String get prodVariantTitle => 'Новый вариант';

  @override
  String get prodVariantHint =>
      'Та же модель с другой памятью или цветом: выберите их, отсканируйте штрихкод этого варианта и проверьте цену.';

  @override
  String get prodPhoneNamesAction => 'Привести телефоны к формату';

  @override
  String get prodPhoneNamesActionSub =>
      '8/256 black → 256 ГБ, ОЗУ 8 ГБ, Чёрный';

  @override
  String get prodPhoneNamesIntro =>
      'Названия станут такими же, как у телефонов, заведённых кнопками памяти, ОЗУ и цвета. Штрихкоды, цены и остатки не меняются.';

  @override
  String prodPhoneNamesSure(String count) {
    return 'Распознано: $count';
  }

  @override
  String prodPhoneNamesUnsure(String count) {
    return 'Не уверен: $count';
  }

  @override
  String get prodPhoneNamesUnsureHint =>
      'Проверьте новое название и отметьте, если оно верное.';

  @override
  String get prodPhoneNamesNone =>
      'Нечего приводить: в названиях телефонов нет памяти вида «8/256» или «128GB», или они уже в формате.';

  @override
  String prodPhoneNamesDone(String count) {
    return 'Переименовано товаров: $count';
  }

  @override
  String prodPhoneNamesSkipped(String done, String skipped) {
    return 'Переименовано: $done. Пропущено $skipped: их уже изменили.';
  }

  @override
  String get prodPhoneDoubtBare => 'число без «ГБ»';

  @override
  String get prodPhoneDoubtOneSize => 'одно число: память или ОЗУ?';

  @override
  String get prodPhoneDoubtTwoSizes => 'два разных размера памяти';

  @override
  String get prodPhoneDoubtOrder => 'сначала память, потом ОЗУ?';

  @override
  String prodPhoneDoubtWord(String words) {
    return 'непонятное слово: $words';
  }

  @override
  String get prodPhoneDoubtAccessory => 'похоже на аксессуар';

  @override
  String get prodPhoneDoubtSameName => 'такое название уже есть';

  @override
  String get prodScanTitle => 'Найти товар по коду';

  @override
  String get prodScanNotFoundTitle => 'Товара нет в каталоге';

  @override
  String prodScanNotFoundMessage(String code) {
    return 'Код $code не найден ни у одного товара.';
  }

  @override
  String get prodSortCreated => 'Дата добавления';

  @override
  String get prodAddedChip => 'Новые';

  @override
  String get prodAddedAny => 'Добавлены: любая дата';

  @override
  String get prodAddedToday => 'Добавлены сегодня';

  @override
  String get prodAdded3 => 'За 3 дня';

  @override
  String get prodAdded7 => 'За неделю';

  @override
  String get prodAdded30 => 'За месяц';

  @override
  String get prodSelectAll => 'Выбрать все';

  @override
  String get prodLabelSheetA4 => 'Лист A4';

  @override
  String get prodLabelRoll => 'Принтер наклеек';

  @override
  String get prodLabelRollSize => 'Размер наклейки';

  @override
  String prodLabelMm(String size) {
    return '$size мм';
  }

  @override
  String get prodLabelCustom => 'Свой размер';

  @override
  String get prodLabelWidthMm => 'Ширина, мм';

  @override
  String get prodLabelHeightMm => 'Высота, мм';

  @override
  String prodLabelSizeRange(String min, String max) {
    return 'Размер наклейки — от $min до $max мм';
  }

  @override
  String get prodLabelPrinterNone =>
      'Принтер наклеек не выбран — откроется окно печати';

  @override
  String prodLabelPrinterIs(String printer) {
    return 'Печать сразу на: $printer';
  }

  @override
  String get prodLabelPrinterPick => 'Выбрать принтер';

  @override
  String get prodLabelPrinterChange => 'Сменить';

  @override
  String get prodLabelRollHint =>
      'На компьютере размер наклейки берётся из настроек самого принтера: «Принтеры» → Xprinter → «Настройки печати» → размер бумаги = размер вашей этикетки (например, 58 × 30 мм). Поставьте его один раз — тогда наклейка печатается ровно по этикетке.';

  @override
  String get prodLabelRollHintPhone =>
      'Каждая наклейка печатается отдельной страницей этого размера. На телефоне принтер наклеек виден, только если для него установлена служба печати Android; проще печатать с компьютера, где установлен драйвер принтера.';

  @override
  String prodLabelsTotalRoll(String count) {
    return 'Наклеек: $count';
  }

  @override
  String get prodPhotoTake => 'Снять фото';

  @override
  String get prodPhotoErrCameraDenied =>
      'Нет доступа к камере. Разрешите DreamPOS пользоваться камерой в настройках телефона';

  @override
  String get prodPhotoErrNoCamera =>
      'На устройстве нет приложения камеры. Выберите готовое фото из галереи';

  @override
  String get prodPhotoErrCamera =>
      'Не удалось открыть камеру. Попробуйте ещё раз';

  @override
  String get prodPhotoErrShot => 'Не удалось прочитать снимок. Снимите ещё раз';

  @override
  String prodPhotoErrShotTooLarge(String mp, String px) {
    return 'Снимок слишком большой: нужно не больше $mp Мп и не больше $px пикселей по длинной стороне. Уменьшите разрешение в настройках камеры и снимите ещё раз';
  }

  @override
  String prodLabelsIntroRoll(String count) {
    return 'Товаров: $count. Каждая наклейка — отдельная страница своего размера.';
  }

  @override
  String prodLabelPrinterGone(String printer) {
    return 'Принтер «$printer» не найден на этом компьютере — выберите принтер в окне печати';
  }

  @override
  String prodLabelPrintFailed(String printer) {
    return 'Не удалось напечатать на «$printer». Проверьте, что принтер включён и подключён, или нажмите «Сменить»';
  }

  @override
  String get prodSpecStickerTitle => 'Характеристики на наклейке';

  @override
  String get prodStickerContent => 'Что печатать на наклейке';

  @override
  String get prodStickerPrice => 'Цена';

  @override
  String get prodStickerSpecs => 'Характеристики';

  @override
  String get prodSpecStickerOpen => 'На наклейку';

  @override
  String prodBarcodeIsImei(String code) {
    return '$code — это IMEI телефона, а не штрихкод товара. Отсканируйте штрихкод EAN на коробке';
  }

  @override
  String get profilesSwitch => 'Сменить магазин';

  @override
  String get profilesAdd => 'Добавить магазин';

  @override
  String get profilesTitle => 'Магазины на этом устройстве';

  @override
  String get profilesLead =>
      'У каждого магазина свои данные: товары, продажи, сотрудники, резервные копии и подключение к облаку. При переходе приложение перезапускается.';

  @override
  String get profilesCurrent => 'Открыт сейчас';

  @override
  String profilesUnnamed(String n) {
    return 'Магазин $n';
  }

  @override
  String profilesPosition(String n, String total) {
    return 'Магазин $n из $total';
  }

  @override
  String profilesSwitchTitle(String name) {
    return 'Перейти в «$name»?';
  }

  @override
  String get profilesSwitchText =>
      'Приложение закроется и откроется снова с данными этого магазина. Данные текущего магазина остаются на месте.';

  @override
  String get profilesSwitchOk => 'Перейти';

  @override
  String get profilesAddTitle => 'Добавить магазин на это устройство?';

  @override
  String profilesAddText(String name) {
    return 'Для нового магазина создаётся отдельная база на этом устройстве, данные «$name» не меняются. Приложение перезапустится: создайте новый магазин или подключитесь к существующему через облако.';
  }

  @override
  String get profilesAddOk => 'Добавить и перезапустить';

  @override
  String profilesReturn(String name) {
    return 'Вернуться к «$name»';
  }

  @override
  String get profilesNoticeUnreadable =>
      'Список магазинов на этом устройстве не прочитан — открыт основной магазин. Другие магазины найдены по их папкам, проверьте названия в «Настройки → Данные».';

  @override
  String get profilesNoticeMissing =>
      'Папка выбранного магазина не найдена — открыт основной магазин.';

  @override
  String get profilesRename => 'Переименовать в списке';

  @override
  String get profilesRenameTitle => 'Название в списке магазинов';

  @override
  String get profilesHide => 'Скрыть из списка';

  @override
  String get profilesShow => 'Показать в списке';

  @override
  String get profilesHidden => 'Скрыт, данные сохранены';

  @override
  String get profilesSwitchWhere =>
      'Сменить магазин можно на экране входа: «Заблокировать», затем «Сменить магазин».';

  @override
  String get profilesLeftoverHint =>
      'Нет доступа к этому магазину (он удалён или вас отключили)? Добавьте на устройство другой магазин — данные этого останутся в своей папке.';

  @override
  String get purActCopied => 'Акт сверки скопирован — вставьте в Excel';

  @override
  String get purActCopyCsv => 'Копировать CSV';

  @override
  String get purActFilePrefix => 'Акт_сверки';

  @override
  String get purActFileSupplier => 'поставщик';

  @override
  String get purActLegend =>
      'Приход (+) увеличивает долг магазина перед поставщиком, расход (−) уменьшает его. Положительный баланс — долг магазина, отрицательный — аванс у поставщика.';

  @override
  String get purActPrint => 'Печать / PDF';

  @override
  String get purActSaveCsv => 'Сохранить CSV (Excel)';

  @override
  String get purActShare => 'Отправить PDF';

  @override
  String get purActShort => 'Акт сверки';

  @override
  String get purActTitle => 'Акт сверки взаиморасчётов';

  @override
  String get purActive => 'Активные';

  @override
  String get purAddOneProduct => 'Добавьте хотя бы один товар';

  @override
  String get purAddSupplier => 'Добавить поставщика';

  @override
  String get purAddToOrder => 'Добавить в заказ';

  @override
  String purAdjustDone(String amount) {
    return 'Корректировка $amount проведена';
  }

  @override
  String get purAdjustReasonHint => 'Например: по акту сверки от …';

  @override
  String get purAdjustTitle => 'Корректировка баланса';

  @override
  String get purAdvanceLower => 'аванс';

  @override
  String purAdvanceLowerValue(String amount) {
    return 'аванс $amount';
  }

  @override
  String purAdvanceSuffix(String amount) {
    return '$amount аванс';
  }

  @override
  String purAdvanceValue(String amount) {
    return 'Аванс у поставщика: $amount';
  }

  @override
  String get purAdvanceWithSupplier => 'Аванс у поставщика';

  @override
  String purAfterAdjust(String value) {
    return 'После корректировки: $value';
  }

  @override
  String get purAllAsOrdered => 'Всё по заказу';

  @override
  String get purAllReceived => 'Все позиции заказа уже приняты';

  @override
  String get purAllTimeLower => 'всё время';

  @override
  String get purAmountRequired => 'Сумма *';

  @override
  String purBalanceLower(String value) {
    return 'баланс $value';
  }

  @override
  String get purBuyer => 'Покупатель';

  @override
  String get purCancelCashHint =>
      'Наличную оплату можно отменить только пока открыта её смена.';

  @override
  String get purCancelOrder => 'Отменить заказ';

  @override
  String purCancelOrderTitle(String number) {
    return 'Отменить заказ №$number?';
  }

  @override
  String get purCancelPayment => 'Отменить оплату';

  @override
  String purCancelPaymentMessage(String date, String method) {
    return 'Оплата от $date ($method) останется в истории с отметкой «Отменена», долг поставщику увеличится на эту сумму.';
  }

  @override
  String purCancelPaymentTitle(String amount) {
    return 'Отменить оплату $amount?';
  }

  @override
  String get purCancelReasonLabel => 'Причина отмены *';

  @override
  String purCancelledAt(String date) {
    return 'Отменена $date';
  }

  @override
  String get purCancelledFem => 'Отменена';

  @override
  String get purCashNeedsShift =>
      'Оплата наличными из кассы требует открытой смены. Откройте смену или выберите другой способ.';

  @override
  String purCashOutFromShift(String number) {
    return 'Будет учтено как выплата из кассы смены №$number';
  }

  @override
  String get purChangesSaved => 'Изменения сохранены';

  @override
  String get purCheckPhone => 'Проверьте номер телефона';

  @override
  String get purChooseAnotherPeriod => 'Выберите другой период';

  @override
  String purCloseOrderTitle(String number) {
    return 'Закрыть заказ №$number без остатка?';
  }

  @override
  String get purCloseWithoutRest => 'Закрыть без остатка';

  @override
  String get purClosingBalance => 'Сальдо на конец периода';

  @override
  String get purClosingShort => 'Сальдо на конец';

  @override
  String purConclusionNone(String at) {
    return 'На $at задолженность между сторонами отсутствует.';
  }

  @override
  String purConclusionStoreOwes(
    String at,
    String store,
    String supplier,
    String amount,
  ) {
    return 'На $at задолженность «$store» перед «$supplier» составляет $amount.';
  }

  @override
  String purConclusionSupplierOwes(
    String at,
    String supplier,
    String store,
    String amount,
  ) {
    return 'На $at задолженность «$supplier» перед «$store» (аванс) составляет $amount.';
  }

  @override
  String get purContactPerson => 'Контактное лицо';

  @override
  String purCoverDays(String days) {
    return 'хватит на $days дн.';
  }

  @override
  String get purCreateOrder => 'Создать заказ';

  @override
  String get purCreateOrders => 'Создать заказы';

  @override
  String purCreatedOn(String date) {
    return 'создан $date';
  }

  @override
  String purDaysShort(String n) {
    return '$n дн.';
  }

  @override
  String get purDaysSuffix => 'дн.';

  @override
  String get purDebtOnly => 'Только с долгом';

  @override
  String get purDecrease => 'Расход (−)';

  @override
  String get purDecreaseDebt => 'Уменьшить долг';

  @override
  String get purDeleteLine => 'Удалить строку';

  @override
  String get purDeleteSupplierMessage =>
      'Поставщик будет скрыт из списков. История заказов и оплат сохранится.';

  @override
  String purDeleteSupplierTitle(String name) {
    return 'Удалить поставщика «$name»?';
  }

  @override
  String get purDeletedProduct => 'Удалённый товар';

  @override
  String get purDeliveryDate => 'Дата поставки';

  @override
  String purDeliveryOn(String date) {
    return 'Поставка $date';
  }

  @override
  String get purDraftSaved => 'Черновик заказа сохранён';

  @override
  String get purEditorEmptyHint =>
      'Добавьте товары: сканером, кнопкой «Товар» или из вкладки «Автозаказ»';

  @override
  String purEditorTotal(String amount, String count) {
    return 'Итого: $amount · позиций $count';
  }

  @override
  String get purEnterAdjustReason => 'Укажите причину корректировки';

  @override
  String get purEnterPrice => 'Укажите цену';

  @override
  String get purEnterReason => 'Укажите причину';

  @override
  String get purEnterSupplierName => 'Введите название поставщика';

  @override
  String get purErrAddOneProduct => 'Добавьте в заказ хотя бы один товар';

  @override
  String get purErrAlreadyClosed => 'Заказ уже закрыт';

  @override
  String get purErrAlreadySent => 'Заказ уже отправлен';

  @override
  String purErrDeleteNonZeroBalance(String balance) {
    return 'Нельзя удалить поставщика с ненулевым балансом ($balance)';
  }

  @override
  String get purErrDuplicateProduct =>
      'Товар повторяется в заказе — объедините строки';

  @override
  String get purErrEnterQtyOneLine =>
      'Укажите количество хотя бы по одной позиции';

  @override
  String get purErrLineNotFound => 'Позиция не найдена в заказе';

  @override
  String purErrLinePriceNegative(String name) {
    return '«$name»: цена не может быть отрицательной';
  }

  @override
  String get purErrLineTwice => 'Позиция заказа указана дважды';

  @override
  String get purErrNameTooLong => 'Название слишком длинное';

  @override
  String get purErrNoLines => 'В заказе нет позиций';

  @override
  String get purErrNothingToOrder => 'Нет позиций для заказа';

  @override
  String get purErrOnlyDraftEditable => 'Изменять можно только черновик заказа';

  @override
  String purErrOrderAlreadyStatus(String number, String status) {
    return 'Заказ №$number уже $status';
  }

  @override
  String purErrReceiveAtMost(String name, String qty) {
    return '«$name»: можно принять не больше $qty';
  }

  @override
  String purErrSupplierExists(String name) {
    return 'Поставщик «$name» уже есть';
  }

  @override
  String purErrSupplierHasOpenOrders(String n) {
    return 'У поставщика есть незакрытые заказы ($n)';
  }

  @override
  String get purErrSupplierNameRequired => 'Укажите название поставщика';

  @override
  String purErrWholeQty(String name) {
    return '«$name»: только целое количество';
  }

  @override
  String purExpectedOn(String date) {
    return 'ожидается $date';
  }

  @override
  String get purFromBuyer => 'От покупателя';

  @override
  String get purFromSupplier => 'От поставщика';

  @override
  String get purFullyReceivedSuffix => ' — заказ получен полностью';

  @override
  String purHeadingAllTime(String period) {
    return 'за $period';
  }

  @override
  String purHeadingPeriod(String period) {
    return 'за период $period';
  }

  @override
  String get purIncrease => 'Приход (+)';

  @override
  String get purIncreaseDebt => 'Увеличить долг';

  @override
  String get purInvalid => 'Неверно';

  @override
  String purInvoiceShort(String number) {
    return 'накл. $number';
  }

  @override
  String purItemProgress(String ordered, String received) {
    return 'заказано $ordered · принято $received';
  }

  @override
  String purItemRestSuffix(String qty) {
    return ' · осталось $qty';
  }

  @override
  String purLastReceipt(String date, String count) {
    return 'последний приход $date · приходов $count';
  }

  @override
  String get purLedgerAdjustment => 'Корректировка';

  @override
  String get purLedgerEmpty => 'Взаиморасчётов ещё не было';

  @override
  String get purLedgerEmptyMessage =>
      'Здесь появятся приходы, оплаты и корректировки с текущим балансом';

  @override
  String get purLedgerEmptyPeriod => 'Операций за период нет';

  @override
  String purLedgerOpNumbered(String op, String number) {
    return '$op №$number';
  }

  @override
  String get purLedgerOpening => 'Начальный остаток';

  @override
  String get purLedgerPaymentCancel => 'Отмена оплаты';

  @override
  String get purLedgerPeriodHelp => 'Период взаиморасчётов';

  @override
  String get purLedgerReceipt => 'Приход';

  @override
  String get purLedgerReceiptReversal => 'Сторно прихода';

  @override
  String get purMarkOrdered => 'Отметить заказанным';

  @override
  String get purMax160Chars => 'Не длиннее 160 символов';

  @override
  String purMaxQty(String qty) {
    return 'Макс. $qty';
  }

  @override
  String get purMethodTransfer => 'Перечисление';

  @override
  String purMinValue(String qty) {
    return 'мин. $qty';
  }

  @override
  String get purNameRequiredLabel => 'Название *';

  @override
  String get purNewOrder => 'Новый заказ';

  @override
  String get purNewPo => 'Новый заказ поставщику';

  @override
  String get purNewSupplier => 'Новый поставщик';

  @override
  String get purNoAccess => 'Нет доступа';

  @override
  String get purNoAccessMessage =>
      'Закупки доступны кладовщику, менеджеру и владельцу';

  @override
  String get purNoCashOutPermission => 'Нет права на выдачу наличных из кассы';

  @override
  String get purNoCashPermission => 'Нет права на операции с наличными';

  @override
  String get purNoChange => 'без изменений';

  @override
  String get purNoDebt => 'нет долга';

  @override
  String get purNoLinesAdded => 'Позиции не добавлены';

  @override
  String get purNoOrders => 'Заказов поставщикам пока нет';

  @override
  String get purNoOrdersForFilter => 'Нет заказов по фильтру';

  @override
  String get purNoOrdersMessage =>
      'Создайте заказ вручную или воспользуйтесь вкладкой «Автозаказ»';

  @override
  String get purNoOrdersYet => 'Заказов ещё не было';

  @override
  String get purNoPaymentsYet => 'Оплат ещё не было';

  @override
  String get purNoProductsForFilter => 'Нет товаров по фильтру';

  @override
  String get purNoReceiptsYet => 'Товар по заказу ещё не принимали';

  @override
  String get purNoSales => 'продаж не было';

  @override
  String get purNoSupplier => 'Без поставщика';

  @override
  String get purNoSupplierHelper =>
      'У этих товаров поставщик не указан в карточке';

  @override
  String get purNoSuppliers => 'Поставщиков пока нет';

  @override
  String get purNoSuppliersMessage =>
      'Добавьте поставщиков, чтобы вести заказы и учитывать долги';

  @override
  String purNowValue(String value) {
    return 'Сейчас: $value';
  }

  @override
  String get purNumberGeZero => 'Число ≥ 0';

  @override
  String purOnOrderValue(String qty) {
    return 'уже в заказах $qty';
  }

  @override
  String purReorderTargetValue(String qty) {
    return 'цель $qty';
  }

  @override
  String get purOpeningBalance => 'Сальдо на начало периода';

  @override
  String get purOpeningShort => 'Сальдо на начало';

  @override
  String get purOperation => 'Операция';

  @override
  String purOrderAmount(String amount) {
    return 'Сумма заказа $amount';
  }

  @override
  String get purOrderButton => 'Заказ';

  @override
  String get purOrderCancelled => 'Заказ отменён';

  @override
  String get purOrderClosed => 'Заказ закрыт';

  @override
  String get purOrderFromSupplier => 'Заказать у поставщика';

  @override
  String purOrderListTitle(String number, String supplier) {
    return '№$number · $supplier';
  }

  @override
  String get purOrderNotFound => 'Заказ не найден';

  @override
  String purOrderNumber(String number) {
    return 'Заказ №$number';
  }

  @override
  String get purOrderReceipts => 'Приходы по заказу';

  @override
  String get purOrderSavedSent => 'Заказ сохранён и отмечен как отправленный';

  @override
  String purOrderSent(String number) {
    return 'Заказ №$number отправлен поставщику';
  }

  @override
  String purOrderedRest(String ordered, String rest) {
    return 'заказано $ordered · осталось $rest';
  }

  @override
  String get purOurDebtLower => 'наш долг';

  @override
  String purOurDebtLowerValue(String amount) {
    return 'наш долг $amount';
  }

  @override
  String get purOurDebtToSupplier => 'Наш долг поставщику';

  @override
  String purOurDebtValue(String amount) {
    return 'Наш долг: $amount';
  }

  @override
  String purOverpayMessage(String debt, String amount, String advance) {
    return 'Долг поставщику: $debt.\nПосле оплаты $amount образуется аванс $advance. Продолжить?';
  }

  @override
  String get purOverpayTitle => 'Сумма больше долга';

  @override
  String purPaidAmount(String amount) {
    return 'Оплачено $amount';
  }

  @override
  String get purPay => 'Оплатить';

  @override
  String get purPayWithAdvance => 'Оплатить с авансом';

  @override
  String purPaymentCancelled(String amount) {
    return 'Оплата $amount отменена';
  }

  @override
  String get purPaymentCommentLabel => 'Комментарий (№ платёжки…)';

  @override
  String purPaymentDone(String amount) {
    return 'Оплата $amount проведена';
  }

  @override
  String get purPaymentTitle => 'Оплата поставщику';

  @override
  String get purPeriodAll => 'Всё время';

  @override
  String get purPeriodCustom => 'Период…';

  @override
  String get purPeriodLastMonth => 'Прошлый месяц';

  @override
  String get purPeriodQuarter => 'Квартал';

  @override
  String get purPeriodThisMonth => 'Этот месяц';

  @override
  String purPeriodUntil(String date) {
    return 'по $date';
  }

  @override
  String get purPoColBarcode => 'Штрихкод / арт.';

  @override
  String get purPoColNo => '№';

  @override
  String get purPoColQty => 'Кол-во';

  @override
  String get purPoColReceived => 'Получено';

  @override
  String purPoDated(String date, String status) {
    return 'от $date · $status';
  }

  @override
  String purPoExpected(String date) {
    return 'Ожидаемая дата поставки: $date';
  }

  @override
  String purPoNote(String note) {
    return 'Примечание: $note';
  }

  @override
  String purPoOrderedBy(String line) {
    return 'Заказал: $line';
  }

  @override
  String purPoPrintName(String number) {
    return 'Заказ поставщику $number';
  }

  @override
  String get purPoShort => 'Заказ поставщику';

  @override
  String purPoSupplier(String name) {
    return 'Поставщик: $name';
  }

  @override
  String purPoTitle(String number) {
    return 'Заказ поставщику №$number';
  }

  @override
  String purPoTotal(String amount) {
    return 'Итого: $amount';
  }

  @override
  String get purPostAdjust => 'Провести корректировку';

  @override
  String get purPriceRiseChip => 'Рост > 10%';

  @override
  String get purPriceRiseFilter => 'Рост цены > 10%';

  @override
  String get purPricesEmpty => 'Приходов за период нет';

  @override
  String get purPricesEmptyMessage =>
      'История закупочных цен строится по приходам товара';

  @override
  String purPricesSummary(String count, String spikes) {
    return 'Товаров с приходами: $count · подорожали более чем на 10%: $spikes';
  }

  @override
  String purProductNotFound(String code) {
    return 'Товар «$code» не найден';
  }

  @override
  String get purPurchasePrice => 'Цена закупки';

  @override
  String get purQtyMoreThanZero => 'больше 0';

  @override
  String get purQtyMoreThanZeroCap => 'Больше 0';

  @override
  String get purQtyWhole => 'целое';

  @override
  String get purQtyWholeCap => 'Целое';

  @override
  String get purReasonRequired => 'Причина *';

  @override
  String get purRecalculate => 'Пересчитать';

  @override
  String purReceiptNumber(String number) {
    return 'Приход №$number';
  }

  @override
  String purReceiptPosted(String number, String amount) {
    return 'Приход №$number проведён на $amount';
  }

  @override
  String purReceiveConfirmMessage(String count, String amount) {
    return 'Позиций: $count на сумму $amount.\nОстатки увеличатся, долг поставщику вырастет на эту сумму.';
  }

  @override
  String get purReceiveConfirmTitle => 'Принять товар?';

  @override
  String get purReceiveEnterQty =>
      'Укажите принятое количество хотя бы по одной позиции';

  @override
  String get purReceiveGoods => 'Принять товар';

  @override
  String get purReceiveShort => 'Принять';

  @override
  String get purReceiveStaysOpen =>
      'Заказ останется открытым — недопоставку можно принять позже.';

  @override
  String purReceiveTitle(String number) {
    return 'Приёмка по заказу №$number';
  }

  @override
  String get purReceiveWillClose => 'Заказ будет закрыт как полученный.';

  @override
  String purReceivedAmount(String amount) {
    return 'Получено на сумму $amount';
  }

  @override
  String get purReceivedField => 'Принято';

  @override
  String purReceivedOn(String date) {
    return 'получен $date';
  }

  @override
  String get purReorderAssignSupplier =>
      'Выберите поставщика для товаров без поставщика';

  @override
  String purReorderConfirmHead(String count) {
    return 'Будет создано черновиков: $count';
  }

  @override
  String purReorderConfirmLine(String name, String count) {
    return '• $name: $count поз.';
  }

  @override
  String get purReorderConfirmTitle => 'Создать заказы?';

  @override
  String purReorderCreated(String count) {
    return 'Создано черновиков заказов: $count. Проверьте их во вкладке «Заказы»';
  }

  @override
  String get purReorderDaysInvalid => 'Укажите запас от 1 до 365 дней';

  @override
  String get purReorderDaysLabel => 'Запас на, дней';

  @override
  String get purReorderEmpty => 'Заказывать нечего';

  @override
  String get purReorderEmptyMessage =>
      'Запасов хватает на выбранный период. Задайте минимальные остатки в карточках товаров.';

  @override
  String purReorderHint(String lead) {
    return 'Средний расход — продажи за 28 дней минус возвраты (новые товары — с даты создания, не меньше 7 дней). Цель — большее из минимума и расхода × ($lead дн. поставки + запас); учтены остаток и уже заказанное.';
  }

  @override
  String get purReorderNothingSelected => 'Не выбрано ни одной позиции';

  @override
  String purReorderSkipped(String count) {
    return '$count поз. без поставщика пропущены';
  }

  @override
  String purRetailSuffix(String price) {
    return ' · розница $price';
  }

  @override
  String purSalesPerDay(String value) {
    return 'продаж/день $value';
  }

  @override
  String get purSaveAndSend => 'Сохранить и отправить';

  @override
  String get purSaveDraft => 'Сохранить черновик';

  @override
  String get purSearchOrder => 'Поиск заказа';

  @override
  String get purSelectOrder => 'Выберите заказ';

  @override
  String get purSelectOrderMessage =>
      'Откройте заказ из списка слева или создайте новый';

  @override
  String get purSelectSupplier => 'Выберите поставщика';

  @override
  String purSelectedCount(String count) {
    return 'Выбрано позиций: $count';
  }

  @override
  String get purShiftClosedNoCash =>
      'Смена закрыта — наличные из кассы выдать нельзя';

  @override
  String get purSignatureCaption => 'подпись                         ФИО';

  @override
  String get purStampPlace => 'М.П.';

  @override
  String get purStatusCancelled => 'Отменён';

  @override
  String get purStatusDraft => 'Черновик';

  @override
  String get purStatusOrdered => 'Заказан';

  @override
  String get purStatusPartial => 'Частично получен';

  @override
  String get purStatusReceived => 'Получен';

  @override
  String purStockValue(String qty) {
    return 'остаток $qty';
  }

  @override
  String get purStore => 'Магазин';

  @override
  String get purSupplierAdded => 'Поставщик добавлен';

  @override
  String get purSupplierDeleted => 'Поставщик удалён';

  @override
  String get purSupplierInvoiceNo => '№ накладной поставщика';

  @override
  String get purSupplierNotFound => 'Поставщик не найден или удалён';

  @override
  String get purSupplierRequired => 'Поставщик *';

  @override
  String get purTabLedger => 'Взаиморасчёты';

  @override
  String get purTabOrders => 'Заказы';

  @override
  String get purTabPayments => 'Оплаты';

  @override
  String get purTabPrices => 'Закупочные цены';

  @override
  String get purTabReorder => 'Автозаказ';

  @override
  String get purTabSuppliers => 'Поставщики';

  @override
  String get purTaxId => 'ИНН';

  @override
  String get purTaxIdInvalid => 'ИНН — от 9 до 14 цифр';

  @override
  String purTaxIdValue(String taxId) {
    return 'ИНН $taxId';
  }

  @override
  String get purTitle => 'Закупки';

  @override
  String purToPost(String amount) {
    return 'К оприходованию: $amount';
  }

  @override
  String get purTurnover => 'Обороты за период';

  @override
  String get purUrgent => 'Срочно';

  @override
  String purWeOwe(String amount) {
    return 'Мы должны: $amount';
  }

  @override
  String get purZeroAll => 'Обнулить';

  @override
  String get purWeOweSuppliers => 'Мы должны поставщикам';

  @override
  String purSuppliersWithDebt(String count) {
    return 'Поставщиков с долгом: $count';
  }

  @override
  String get purOrderedLabel => 'Заказано';

  @override
  String get purOrderDebtLabel => 'Долг по заказу';

  @override
  String get purStepCreated => 'Создан';

  @override
  String get purStepSent => 'Отправлен поставщику';

  @override
  String get purStepReceiving => 'Приёмка';

  @override
  String get purStepReceived => 'Получен полностью';

  @override
  String purDebtAfter(String amount) {
    return 'Долг после оплаты: $amount';
  }

  @override
  String get purWaitingLabel => 'Ждём';

  @override
  String get purItemsTitle => 'Позиции';

  @override
  String get purSupplierDelivery => 'Поставщик и доставка';

  @override
  String get purChangeLabel => 'Изменение';

  @override
  String get purProductSupplier => 'Товар и поставщик';

  @override
  String get repHeatLess => 'Меньше';

  @override
  String get repHeatMore => 'Больше';

  @override
  String get repAbcHintA => 'Основная выручка (первые 80%)';

  @override
  String get repAbcHintB => 'Средний вклад (следующие 15%)';

  @override
  String get repAbcHintC => 'Малый вклад (последние 5%)';

  @override
  String get repGiftSalesTitle => 'Продажа сертификатов (аванс, не выручка)';

  @override
  String get repGiftSalesHint =>
      'Деньги за проданные сертификаты — аванс. В выручку они попадают при оплате товара сертификатом.';

  @override
  String repGiftSalesSubtitle(String period, String sold, String voided) {
    return '$period · продано $sold, аннулировано $voided';
  }

  @override
  String get repColSold => 'Продано';

  @override
  String get repColVoided => 'Аннулировано';

  @override
  String get repGiftVoidedTooltip =>
      'Возвращено покупателям при аннулировании продажи';

  @override
  String get repPeriodLastMonth => 'Прошлый месяц';

  @override
  String get repPeriodQuarter => 'Квартал';

  @override
  String get repPeriodCustom => 'Произвольный';

  @override
  String get repNoCategory => 'Без категории';

  @override
  String get repNotSpecified => 'Не указан';

  @override
  String get repNoReason => 'Без причины';

  @override
  String get repExportFolder => 'Отчёты';

  @override
  String repForecastTitle(String days) {
    return 'Прогноз спроса и заказ на $days дн.';
  }

  @override
  String repAsOf(String date) {
    return 'на $date';
  }

  @override
  String get repColSalesPerDay => 'Продаж в день';

  @override
  String get repColSalesPerDayTooltip =>
      'Среднее за 28 дней (для новых — за дни с момента создания, не меньше 7)';

  @override
  String get repColTrend7 => 'Тренд 7 дн.';

  @override
  String get repColTrend7Tooltip =>
      'Темп продаж последних 7 дней относительно среднего';

  @override
  String get repColCover => 'Хватит на';

  @override
  String get repColRunsOut => 'Закончится';

  @override
  String get repColToOrder => 'Заказать';

  @override
  String get repColOrderSum => 'Сумма заказа';

  @override
  String repDaysShort(String days) {
    return '$days дн.';
  }

  @override
  String get repAlreadyOut => 'уже нет';

  @override
  String get repOutOfStock => 'Нет в наличии';

  @override
  String get repRisk => 'Риск';

  @override
  String get repNormal => 'Норма';

  @override
  String get repNoSalesShort => 'Нет продаж';

  @override
  String get repRunOutIn7 => 'Закончатся за 7 дней';

  @override
  String get repOutButWanted => 'Нет в наличии, но покупают';

  @override
  String get repItemsToOrder => 'Позиций к заказу';

  @override
  String get repOrderSumAtCost => 'Сумма заказа (по себестоимости)';

  @override
  String get repForecastHow => 'Как считается прогноз';

  @override
  String repForecastHelp(String lead, String horizon, String riskDays) {
    return '• Продаж в день = продано за последние 28 дней минус возвращённое за эти дни (по дате возврата) ÷ 28. Для новых товаров — за дни с момента добавления, но не меньше 7.\n• Хватит на = остаток ÷ продаж в день.\n• Заказать = большее из минимального остатка и продаж в день × ($lead дн. поставки + $horizon дн. запаса), минус остаток и уже заказанное. Так же считает «Автозаказ» в закупках.\n• «Риск» — товар закончится в ближайшие $riskDays дней.';
  }

  @override
  String repNothingToOrder(String days) {
    return 'Нечего заказывать — запасов хватает на $days дн.';
  }

  @override
  String get repNoTrackedProducts => 'Нет товаров с учётом остатков';

  @override
  String get repOnlyToOrder => 'Только требующие заказа';

  @override
  String get repGoToPurchasing => 'Перейти к закупкам';

  @override
  String repInsQuoted(String name) {
    return '«$name»';
  }

  @override
  String repInsWeekExpl(String week, String prev) {
    return 'За последние 7 дней: $week, за 7 дней до этого: $prev (чистая выручка с учётом возвратов).';
  }

  @override
  String repInsRevenueUpTitle(String pct) {
    return 'Выручка за неделю выросла на $pct';
  }

  @override
  String repInsRevenueUpExpl(String base) {
    return '$base Отличный результат — проверьте, хватит ли остатков ходовых товаров.';
  }

  @override
  String repInsRevenueDownTitle(String pct) {
    return 'Выручка за неделю упала на $pct';
  }

  @override
  String repInsRevenueDownExpl(String base) {
    return '$base Проверьте наличие ходовых товаров и запустите акцию.';
  }

  @override
  String get repInsActLaunchPromo => 'Запустить акцию';

  @override
  String repInsOutOfStockOne(String name) {
    return 'Закончился ходовой товар $name';
  }

  @override
  String repInsOutOfStockMany(String items) {
    return '$items с продажами закончились';
  }

  @override
  String repInsOutOfStockExpl(String names) {
    return '$names — остаток 0, а за последние 4 недели их покупали. Каждый день без товара — потерянная выручка.';
  }

  @override
  String get repInsActOrderSupplier => 'Заказать у поставщика';

  @override
  String repInsStockoutTitle(String name, String days) {
    return 'Товар $name закончится через $days';
  }

  @override
  String repInsStockoutExpl(
    String stock,
    String avg,
    String window,
    String reorder,
    String horizon,
  ) {
    return 'Остаток $stock, продаётся в среднем $avg в день (за $window). Рекомендуем заказать $reorder на $horizon.';
  }

  @override
  String get repInsActPurchase => 'Оформить закупку';

  @override
  String get repInsStockoutMoreOne => 'Ещё 1 товар закончится в течение недели';

  @override
  String repInsStockoutMoreMany(String items) {
    return 'Ещё $items закончатся в течение недели';
  }

  @override
  String get repInsStockoutMoreExpl =>
      'См. вкладку «Прогноз спроса» — там рекомендуемое количество к заказу.';

  @override
  String repInsCategoryTitle(String name, String pct) {
    return 'Категория «$name» даёт $pct прибыли';
  }

  @override
  String repInsCategoryExpl(String profit, String total) {
    return 'За 30 дней: $profit из $total валовой прибыли. Держите эту категорию в наличии и на видном месте.';
  }

  @override
  String get repInsActOpenProducts => 'Открыть товары';

  @override
  String repInsLossTitle(String name) {
    return 'Товар $name продаётся в убыток';
  }

  @override
  String repInsLowMarginTitle(String name) {
    return 'Маржа товара $name ниже 5%';
  }

  @override
  String repInsMarginExpl(String revenue, String cost, String margin) {
    return 'За 30 дней: выручка $revenue, себестоимость $cost, маржа $margin%. Поднимите цену или пересмотрите закупочную цену и скидки.';
  }

  @override
  String get repInsActChangePrice => 'Изменить цену';

  @override
  String repInsInactiveTitle(String customers) {
    return '$customers не приходили 60 дней — запустите акцию';
  }

  @override
  String get repInsInactiveExpl =>
      'Эти клиенты раньше покупали, но не возвращались больше 60 дней. Персональная скидка или бонусы часто возвращают 10–20% из них.';

  @override
  String get repInsActCreatePromo => 'Создать акцию';

  @override
  String repInsDiscountsTitle(String pct) {
    return 'Скидки съели $pct выручки';
  }

  @override
  String repInsDiscountsExpl(String discounts, String subtotal) {
    return 'За 30 дней скидки составили $discounts от $subtotal до скидок. Проверьте акции и ручные скидки кассиров (вкладка «Сотрудники»).';
  }

  @override
  String get repInsActCheckPromos => 'Проверить акции';

  @override
  String repInsReturnsTitle(String pct) {
    return 'Возвраты — $pct от продаж';
  }

  @override
  String repInsReturnsExpl(String returns, String amount) {
    return 'За 30 дней $returns на $amount. Норма для розницы — до 3–5%. Проверьте качество товара и причины возвратов.';
  }

  @override
  String get repInsActOpenReceipts => 'Открыть чеки';

  @override
  String repInsPeakTitle(String from, String to) {
    return 'Пиковые часы $from–$to — поставьте второго кассира';
  }

  @override
  String repInsPeakExpl(String from, String to, String pct) {
    return 'С $from:00 до $to:00 приходится $pct всех чеков за 30 дней. Второй кассир в это время сократит очереди и потерянные продажи.';
  }

  @override
  String get repInsActStaff => 'Сотрудники';

  @override
  String repInsDeadTitle(String items) {
    return '$items не продавались 60 дней';
  }

  @override
  String repInsDeadExplCost(String amount) {
    return 'В них заморожено $amount по себестоимости. Сделайте уценку или акцию, чтобы освободить деньги.';
  }

  @override
  String get repInsDeadExpl =>
      'Сделайте уценку или акцию, чтобы освободить деньги и место на полке.';

  @override
  String get repInsActOpenInventory => 'Открыть склад';

  @override
  String repInsOverdueTitle(String customers) {
    return 'Просроченные долги: $customers';
  }

  @override
  String repInsOverdueExpl(String amount) {
    return 'Просрочено $amount — срок оплаты этих долгов прошёл. Напомните клиентам и не продавайте им в долг до погашения.';
  }

  @override
  String get repInsActOpenCustomers => 'Открыть клиентов';

  @override
  String repInsTopTitle(String name) {
    return 'Хит недели — $name';
  }

  @override
  String repInsTopExpl(String amount, String pct) {
    return 'Выручка $amount за 7 дней ($pct всех продаж). Следите, чтобы он не заканчивался.';
  }

  @override
  String get repInsActCheckStock => 'Проверить остатки';

  @override
  String get repSevCritical => 'Срочно';

  @override
  String get repSevWarning => 'Внимание';

  @override
  String get repSevInfo => 'Совет';

  @override
  String get repSevPositive => 'Хорошо';

  @override
  String get repInsightsIntro =>
      'Подсказки по вашим данным за последние 30 дней. Считаются на этом устройстве, без интернета; каждая объясняет, откуда взялись цифры.';

  @override
  String get repRefresh => 'Обновить';

  @override
  String get repInsightsEmptyTitle => 'Пока нечего подсказать';

  @override
  String get repInsightsEmptyMessage =>
      'Подсказки появятся, когда накопятся продажи хотя бы за неделю. Проблем с остатками, долгами и маржой не найдено.';

  @override
  String get repByProducts => 'По товарам';

  @override
  String get repByCategories => 'По категориям';

  @override
  String get repSalesByCategory => 'Продажи по категориям';

  @override
  String get repColProducts => 'Товаров';

  @override
  String get repColQty => 'Кол-во';

  @override
  String get repColRevenue => 'Выручка';

  @override
  String get repColRevenueShare => 'Доля выручки';

  @override
  String get repProfitByCategory => 'Прибыль по категориям';

  @override
  String get repRevenueByCategory => 'Выручка по категориям';

  @override
  String get repSalesByProduct => 'Продажи по товарам';

  @override
  String get repColShare => 'Доля';

  @override
  String get repAbcTooltip =>
      'A — 80% выручки, B — следующие 15%, C — последние 5%';

  @override
  String repAbcClass(String cls, String hint) {
    return 'Класс $cls — $hint';
  }

  @override
  String repProductsShort(String count) {
    return '$count тов.';
  }

  @override
  String repRevenueSharePct(String pct) {
    return '$pct% выручки';
  }

  @override
  String get repNoSales => 'Нет продаж за период';

  @override
  String get repSearchProduct => 'Поиск товара';

  @override
  String get repNoDataForPeriod => 'Нет данных за период';

  @override
  String repShowMore(String shown, String total) {
    return 'Показать ещё (показано $shown из $total)';
  }

  @override
  String get repNoSort => 'Без сортировки';

  @override
  String repSortBy(String column) {
    return 'Сортировка: $column';
  }

  @override
  String get repCopyCsv => 'Копировать CSV';

  @override
  String get repSaveCsv => 'Сохранить CSV (Excel)';

  @override
  String get repSavePdf => 'Сохранить PDF';

  @override
  String get repTableCopied =>
      'Таблица скопирована — вставьте в Excel или сообщение';

  @override
  String get repFileSaved => 'Файл сохранён';

  @override
  String get repCopyPath => 'Копировать путь';

  @override
  String get repNoSalesInPeriod => 'За выбранный период продаж нет';

  @override
  String get repPickAnotherPeriod => 'Выберите другой период вверху экрана.';

  @override
  String repPrevPeriod(String amount) {
    return 'пред. период: $amount';
  }

  @override
  String get repNetRevenue => 'Чистая выручка';

  @override
  String get repNetRevenueTooltip =>
      'Продажи минус возвраты за период (аннулированные чеки не учитываются)';

  @override
  String get repReturns => 'Возвраты';

  @override
  String repReturnsHint(String count, String pct) {
    return '$count шт. · $pct от продаж';
  }

  @override
  String get repDiscounts => 'Скидки';

  @override
  String repDiscountsHint(String pct) {
    return '$pct от суммы до скидок';
  }

  @override
  String get repReceipts => 'Чеков';

  @override
  String repVoidedCount(String count) {
    return 'аннулировано: $count';
  }

  @override
  String get repNoVoids => 'аннулирований нет';

  @override
  String get repAvgCheck => 'Средний чек';

  @override
  String get repGrossProfit => 'Валовая прибыль';

  @override
  String get repGrossProfitTooltip =>
      'Чистая выручка минус себестоимость проданного (с учётом возвратов на склад), без операционных расходов';

  @override
  String get repGrossProfitNoExpenses => 'без операционных расходов';

  @override
  String get repMargin => 'Маржа';

  @override
  String repCostHint(String amount) {
    return 'себестоимость: $amount';
  }

  @override
  String get repSalesByDay => 'Продажи по дням';

  @override
  String get repProfit => 'Прибыль';

  @override
  String get repNetRevenueByDay => 'Чистая выручка по дням';

  @override
  String repTipNetRevenue(String amount) {
    return 'Чистая выручка: $amount';
  }

  @override
  String repTipReceipts(String count) {
    return 'Чеков: $count';
  }

  @override
  String repTipReturns(String amount) {
    return 'Возвраты: $amount';
  }

  @override
  String get repSalesByHour => 'Продажи по часам';

  @override
  String get repHour => 'Час';

  @override
  String get repReceiptsPerDay => 'Чеков в день';

  @override
  String get repReceiptsPerDayTooltip =>
      'Среднее количество чеков в этот час за день';

  @override
  String get repReceiptsShare => 'Доля чеков';

  @override
  String get repLoadByHour => 'Загрузка по часам';

  @override
  String repPeak(String from, String to) {
    return 'Пик: $from:00–$to:00';
  }

  @override
  String get repLoadByHourHint =>
      'Сколько чеков пробивается в каждый час — помогает планировать смены и второго кассира.';

  @override
  String repTipReceiptsPerDay(String count, String perDay) {
    return 'Чеков: $count (≈$perDay в день)';
  }

  @override
  String repTipSales(String amount) {
    return 'Продажи: $amount';
  }

  @override
  String get repByWeekday => 'По дням недели';

  @override
  String repTipReceiptsLower(String count) {
    return 'чеков: $count';
  }

  @override
  String get repTitle => 'Отчёты';

  @override
  String get repTabSales => 'Продажи';

  @override
  String get repTabStaff => 'Сотрудники';

  @override
  String get repTabPayments => 'Оплаты';

  @override
  String get repTabStock => 'Склад';

  @override
  String get repTabForecast => 'Прогноз спроса';

  @override
  String get repTabInsights => 'AI-аналитика';

  @override
  String get repForecastSubtitle => 'По продажам за последние 28 дней';

  @override
  String get repLast30Days => 'Последние 30 дней';

  @override
  String repPeriodTooltip(String period) {
    return 'Период: $period';
  }

  @override
  String get repPeriodCustomMenu => 'Произвольный…';

  @override
  String get repPickPeriod => 'Выберите период';

  @override
  String get repFrom => 'С';

  @override
  String get repTo => 'По';

  @override
  String get repWdMon => 'Пн';

  @override
  String get repWdTue => 'Вт';

  @override
  String get repWdWed => 'Ср';

  @override
  String get repWdThu => 'Чт';

  @override
  String get repWdFri => 'Пт';

  @override
  String get repWdSat => 'Сб';

  @override
  String get repWdSun => 'Вс';

  @override
  String get repDeltaNew => 'новое';

  @override
  String get repSalesByCashier => 'Продажи по кассирам';

  @override
  String get repSalesBySeller => 'Продажи по продавцам';

  @override
  String get repStaffDiscountsTooltip =>
      'Сумма скидок в чеках сотрудника и доля от суммы до скидок';

  @override
  String get repStaffReturnsTooltip =>
      'Возвраты по чекам этого сотрудника, оформленные в периоде';

  @override
  String get repColVoidedShort => 'Аннулир.';

  @override
  String get repVoidedReceipts => 'Аннулированные чеки';

  @override
  String get repCashiers => 'Кассиры';

  @override
  String get repSellers => 'Продавцы';

  @override
  String get repNetRevenueByStaff => 'Чистая выручка по сотрудникам';

  @override
  String get repPaymentsByMethod => 'Оплаты по способам';

  @override
  String get repColReceived => 'Получено';

  @override
  String get repColRefunded => 'Возвращено';

  @override
  String get repPaymentsStructure => 'Структура оплат';

  @override
  String get repNoPayments => 'Нет оплат за период';

  @override
  String get repCustomerDebts => 'Долги клиентов';

  @override
  String get repDebtIssued => 'Выдано в долг';

  @override
  String get repDebtCollected => 'Погашено';

  @override
  String get repDebtAdjusted => 'Корректировки (возвраты, аннулирования)';

  @override
  String get repDebtChange => 'Изменение долга за период';

  @override
  String repDebtOutstanding(String count) {
    return 'Текущий долг клиентов ($count)';
  }

  @override
  String get repStockByCategory => 'Остатки по категориям (на сейчас)';

  @override
  String get repColPositions => 'Позиций';

  @override
  String get repColAtCost => 'По себестоимости';

  @override
  String get repColAtRetail => 'По рознице';

  @override
  String get repColPotentialProfit => 'Потенц. прибыль';

  @override
  String get repPositionsInStock => 'Позиций в наличии';

  @override
  String repCategoriesCount(String count) {
    return 'категорий: $count';
  }

  @override
  String get repStockAtCost => 'Склад по себестоимости';

  @override
  String get repStockAtCostTooltip => 'Сколько денег вложено в товар на складе';

  @override
  String get repStockAtCostHint => 'вложено в товар';

  @override
  String get repStockAtRetail => 'Склад по розничным ценам';

  @override
  String get repStockAtRetailHint => 'если продать всё по текущим ценам';

  @override
  String get repPotentialProfit => 'Потенциальная прибыль';

  @override
  String repAvgMarkup(String pct) {
    return 'наценка в среднем $pct';
  }

  @override
  String get repNoStock => 'На складе нет товаров с положительным остатком';

  @override
  String repDeadStockTitle(String days) {
    return 'Неликвид: нет продаж $days дней';
  }

  @override
  String get repColFrozen => 'Заморожено';

  @override
  String get repColLastSale => 'Последняя продажа';

  @override
  String get repNeverSold => 'не продавался';

  @override
  String get repNoDeadStock => 'Отлично — неликвидных товаров нет';

  @override
  String repDeadStockHint(String days) {
    return 'Товары с остатком, которые не продавались $days дней. Сделайте уценку, акцию или верните поставщику.';
  }

  @override
  String get repWriteOffsByReason => 'Списания по причинам';

  @override
  String get repColOperations => 'Операций';

  @override
  String get repNoWriteOffs => 'Списаний за период нет';

  @override
  String get salesStatusCompleted => 'Проведён';

  @override
  String get salesStatusPartial => 'Частичный возврат';

  @override
  String get salesStatusReturned => 'Возвращён';

  @override
  String get salesStatusHeld => 'Отложен';

  @override
  String get salesPeriodWeek => '7 дней';

  @override
  String get salesPeriodAll => 'Всё время';

  @override
  String get salesPeriodCustom => 'Период…';

  @override
  String get salesRefundHintCash => 'Выдать деньги из кассы';

  @override
  String get salesRefundHintCard => 'Вернуть на карту через терминал';

  @override
  String get salesRefundHintTransfer => 'Вернуть переводом';

  @override
  String get salesRefundHintDebt => 'Уменьшить долг клиента';

  @override
  String get salesRefundHintBonus => 'Начислить на бонусный счёт клиента';

  @override
  String salesReturnPeriodExpired(String days) {
    return 'Срок возврата ($days дн.) истёк';
  }

  @override
  String get salesVoidAlready => 'Чек уже аннулирован';

  @override
  String get salesVoidOnlyNoReturns =>
      'Аннулировать можно только чек без возвратов';

  @override
  String get salesVoidShiftClosed => 'Смена чека закрыта — оформите возврат';

  @override
  String get salesVoidOtherShift => 'Чек из другой смены — оформите возврат';

  @override
  String get salesReasonDefect => 'Брак';

  @override
  String get salesReasonNotFit => 'Не подошёл';

  @override
  String get salesReasonCashierError => 'Ошибка кассира';

  @override
  String get salesReasonOther => 'Другое';

  @override
  String get salesPickPeriod => 'Выберите период';

  @override
  String salesSlipTitle(String number) {
    return 'АКТ ВОЗВРАТА ТОВАРА №$number';
  }

  @override
  String get salesSlipBySale => 'По чеку';

  @override
  String salesSlipSaleRef(String number, String date) {
    return '№$number от $date';
  }

  @override
  String get salesSlipBuyer => 'Покупатель';

  @override
  String get salesSlipMethod => 'Способ возврата';

  @override
  String get salesSlipRestock => 'На склад';

  @override
  String get salesSlipYes => 'да';

  @override
  String get salesSlipNoRestock => 'нет (брак / не подлежит продаже)';

  @override
  String get salesSlipQty => 'Кол-во';

  @override
  String salesSlipTotal(String amount) {
    return 'Итого к возврату: $amount';
  }

  @override
  String salesSlipIssued(String name) {
    return 'Выдал: $name ____________';
  }

  @override
  String get salesSlipReceived => 'Получил: ____________';

  @override
  String salesSlipJobName(String number) {
    return 'Возврат $number';
  }

  @override
  String salesReturnWizardTitle(String number) {
    return 'Возврат по чеку №$number';
  }

  @override
  String salesNotMore(String qty) {
    return 'Не больше $qty';
  }

  @override
  String get salesIntegerOnly => 'Только целое';

  @override
  String get salesCheckQty => 'Проверьте количество в отмеченных строках';

  @override
  String get salesSelectItems => 'Выберите товары и количество для возврата';

  @override
  String get salesEnterReason => 'Укажите причину возврата';

  @override
  String get salesOpenShiftForCash => 'Для возврата наличными откройте смену';

  @override
  String get salesConfirmReturnTitle => 'Оформить возврат?';

  @override
  String salesConfirmReturnMessage(
    String method,
    String amount,
    String count,
    String restock,
  ) {
    return '$method: $amount\nПозиций: $count. $restock';
  }

  @override
  String get salesRestockYes => 'Товар вернётся на склад.';

  @override
  String get salesRestockNo => 'Товар НЕ вернётся на склад.';

  @override
  String get salesDoReturn => 'Оформить возврат';

  @override
  String get salesAllReturned => 'Все товары уже возвращены';

  @override
  String salesReturnExpiredBanner(String reason, String date) {
    return '$reason. Возврат по чеку от $date невозможен — для брака оформите гарантийную заявку.';
  }

  @override
  String get salesWhatToReturn => 'Что возвращаем';

  @override
  String get salesReturnAll => 'Вернуть всё';

  @override
  String get salesHowToRefund => 'Как вернуть деньги';

  @override
  String get salesNoShiftNoCash =>
      'Смена не открыта — возврат наличными невозможен';

  @override
  String salesDebtExcess(String debt, String excess) {
    return 'Долг клиента $debt — излишек $excess станет авансом клиента';
  }

  @override
  String salesPaidList(String list) {
    return 'Оплачено: $list';
  }

  @override
  String get salesRestockTitle => 'Вернуть товар на склад';

  @override
  String get salesRestockOn => 'Остаток увеличится на возвращаемое количество';

  @override
  String get salesRestockOff =>
      'Товар не вернётся в остаток (брак). После возврата можно оформить гарантийную заявку';

  @override
  String get salesReasonLabel => 'Причина возврата *';

  @override
  String get salesReasonRequired => 'Укажите причину';

  @override
  String salesBonusClawback(String amount) {
    return 'С клиента будет списано до $amount начисленных бонусов';
  }

  @override
  String get salesToRefund => 'К возврату';

  @override
  String salesBought(String qty) {
    return 'куплено $qty';
  }

  @override
  String salesReturnedQty(String qty) {
    return 'возвращено $qty';
  }

  @override
  String salesPaidAmount(String amount) {
    return 'оплачено $amount';
  }

  @override
  String get salesLess => 'Меньше';

  @override
  String get salesMore => 'Больше';

  @override
  String salesOfQty(String qty) {
    return 'из $qty';
  }

  @override
  String get salesReceiptNotFound => 'Чек не найден';

  @override
  String get salesReceiptVoided => 'Чек аннулирован';

  @override
  String get salesReceiptCopy => 'Копия чека';

  @override
  String get salesReceiptText => 'Текст чека';

  @override
  String get salesVoid => 'Аннулировать';

  @override
  String salesReturnsSection(String count) {
    return 'Возвраты ($count)';
  }

  @override
  String salesReceiptNo(String number) {
    return 'Чек №$number';
  }

  @override
  String salesShiftNo(String number) {
    return 'смена №$number';
  }

  @override
  String salesVoidedReason(String reason) {
    return 'Аннулирован: $reason';
  }

  @override
  String get salesParticipants => 'Участники';

  @override
  String get salesSeller => 'Продавец';

  @override
  String get salesNoCustomer => 'без клиента';

  @override
  String get salesPromoCode => 'Промокод';

  @override
  String salesItemsSection(String count) {
    return 'Товары ($count)';
  }

  @override
  String get salesSubtotal => 'Сумма без скидки';

  @override
  String get salesVatIncluded => 'в т.ч. НДС';

  @override
  String get salesBonusEarned => 'Начислено бонусов';

  @override
  String get salesRefunded => 'Возвращено';

  @override
  String get salesReceiptTextCopied => 'Текст чека скопирован';

  @override
  String get salesCopy => 'Копировать';

  @override
  String salesVoidPromptTitle(String number) {
    return 'Аннулировать чек №$number';
  }

  @override
  String get salesReasonRequiredLabel => 'Причина *';

  @override
  String get salesVoidConfirmTitle => 'Аннулировать чек?';

  @override
  String salesVoidConfirmMessage(String number, String amount) {
    return 'Чек №$number на $amount будет отменён целиком: товар вернётся на склад, оплата — по исходным способам. Действие необратимо.';
  }

  @override
  String salesVoidDone(String number) {
    return 'Чек №$number аннулирован';
  }

  @override
  String salesReturnDoneTitle(String number) {
    return 'Возврат №$number оформлен';
  }

  @override
  String get salesNotRestockedHint =>
      'Товар не возвращён на склад. Если это брак по гарантии — оформите гарантийную заявку.';

  @override
  String get salesWarrantyClaim => 'Гарантийная заявка';

  @override
  String get salesReturnSlip => 'Акт возврата';

  @override
  String salesItemDiscount(String amount) {
    return 'скидка $amount';
  }

  @override
  String salesItemWarranty(String date) {
    return 'гарантия до $date';
  }

  @override
  String salesReturnHeader(String number, String date) {
    return 'Возврат №$number · $date';
  }

  @override
  String get salesToStock => 'на склад';

  @override
  String get salesNoRestock => 'без возврата на склад';

  @override
  String salesReasonValue(String reason) {
    return 'Причина: $reason';
  }

  @override
  String salesReceiptNoNotFound(String number) {
    return 'Чек №$number не найден';
  }

  @override
  String get salesTitle => 'Чеки';

  @override
  String get salesSubtitle => 'История продаж и возвраты';

  @override
  String get salesTabReturns => 'Возвраты';

  @override
  String get salesNoShiftReceipts =>
      'Смена не открыта. Вы видите только чеки текущей смены.';

  @override
  String salesShiftReceipts(String number) {
    return 'Показаны чеки текущей смены №$number';
  }

  @override
  String get salesSelectReceipt => 'Выберите чек';

  @override
  String get salesSelectReceiptHint =>
      'Здесь появятся состав чека, оплаты, возвраты и действия';

  @override
  String get salesNoReceipts => 'Чеков не найдено';

  @override
  String get salesNoReceiptsFiltered =>
      'Измените условия поиска или сбросьте фильтры';

  @override
  String get salesNoSalesInShift => 'В текущей смене продаж пока нет';

  @override
  String get salesNoSalesInPeriod => 'За выбранный период продаж нет';

  @override
  String get salesResetFilters => 'Сбросить фильтры';

  @override
  String get salesShowAllTime => 'Показать за всё время';

  @override
  String get salesShowMore => 'Показать ещё';

  @override
  String get salesSearchHint => 'Номер чека, клиент или товар';

  @override
  String get salesAnyFem => 'Любая';

  @override
  String get salesReceiptsLabel => 'Чеков';

  @override
  String get salesSalesLabel => 'Продажи';

  @override
  String get salesVoidedLabel => 'Аннулировано';

  @override
  String salesPositionsShort(String n) {
    return '$n поз.';
  }

  @override
  String get salesNoReturns => 'Возвратов нет';

  @override
  String get salesChangeSearch => 'Измените условия поиска';

  @override
  String get salesNoReturnsHint =>
      'Возвраты оформляются из карточки чека во вкладке «Чеки»';

  @override
  String salesReturnTitle(String number, String sale) {
    return 'Возврат №$number · чек №$sale';
  }

  @override
  String get salesReturnsSearchHint => 'Номер, клиент или причина';

  @override
  String get salesMethodLabel => 'Способ';

  @override
  String get salesAnyMasc => 'Любой';

  @override
  String get salesNoShiftReturns =>
      'Смена не открыта. Вы видите только возвраты текущей смены.';

  @override
  String salesShiftReturns(String number) {
    return 'Показаны возвраты текущей смены №$number';
  }

  @override
  String get salesReturnsCountLabel => 'Возвратов';

  @override
  String get salesSumLabel => 'На сумму';

  @override
  String get salesSelectReturn => 'Выберите возврат';

  @override
  String get salesSelectReturnHint =>
      'Здесь появятся чек, состав возврата и акт для печати';

  @override
  String get salesColReceipt => 'Чек · время';

  @override
  String get salesColCustomer => 'Покупатель · кассир';

  @override
  String get salesColItems => 'Поз.';

  @override
  String salesColSum(String currency) {
    return 'Сумма, $currency';
  }

  @override
  String get salesColReturn => 'Возврат · основание';

  @override
  String get salesColMethodWhen => 'Способ · когда';

  @override
  String get salesColWho => 'Кто · покупатель';

  @override
  String salesAvgCheck(String sum) {
    return 'средний чек $sum';
  }

  @override
  String salesBySaleNo(String number) {
    return 'По чеку №$number';
  }

  @override
  String get salesRefundHintGiftCard =>
      'Вернуть на сертификат, которым оплачен чек';

  @override
  String get salesNeedManagerPin => 'Нужен PIN менеджера';

  @override
  String salesRefundableAmount(String amount) {
    return 'можно вернуть $amount';
  }

  @override
  String get salesRefundWithPin => 'с PIN менеджера';

  @override
  String salesRefundDebtOver(String debt) {
    return 'Долг клиента $debt меньше суммы возврата — выберите другой способ';
  }

  @override
  String get salesRefundCashShort => 'В кассе недостаточно наличных';

  @override
  String salesRefundCashShortAmount(String cash) {
    return 'В кассе недостаточно наличных: в кассе $cash';
  }

  @override
  String get salesReturnPinNext =>
      'Возврат у кассира — с PIN менеджера. Окно подтверждения откроется после оформления возврата.';

  @override
  String get salesVoidWhatHappens => 'Что произойдёт';

  @override
  String get salesVoidSum => 'Сумма чека';

  @override
  String salesVoidGiveCash(String amount) {
    return 'Выдайте покупателю $amount наличными';
  }

  @override
  String salesVoidRefundBy(String method, String amount) {
    return '$method: вернуть $amount';
  }

  @override
  String salesVoidBonusBack(String amount) {
    return '$amount бонусов вернутся на счёт клиента';
  }

  @override
  String salesVoidBonusEarnedBack(String amount) {
    return 'Начисленные за чек бонусы ($amount) спишутся';
  }

  @override
  String salesVoidDebtBack(String amount) {
    return 'Долг клиента уменьшится на $amount';
  }

  @override
  String salesVoidGiftBack(String amount, String code) {
    return '$amount вернутся на сертификат $code';
  }

  @override
  String salesVoidStockBack(String count) {
    return 'Товары вернутся на склад: позиций $count';
  }

  @override
  String get salesVoidReasonRefused => 'Покупатель отказался';

  @override
  String get salesVoidComment => 'Комментарий';

  @override
  String get salesVoidCommentRequired => 'Для «Другое» комментарий обязателен';

  @override
  String get salesVoidPinNext =>
      'Аннулирование у кассира — с PIN менеджера, он откроется следующим шагом';

  @override
  String get salesVoidKeep => 'Не аннулировать';

  @override
  String get salesReceiptShare => 'Поделиться';

  @override
  String get settingsTitle => 'Настройки';

  @override
  String get settingsNoAccess => 'Нет доступа';

  @override
  String get settingsNoAccessMessage =>
      'Настройки может менять только владелец или администратор.';

  @override
  String get settingsSecStore => 'Магазин';

  @override
  String get settingsSecStoreHint => 'Название, реквизиты, чек';

  @override
  String get settingsSecCurrency => 'Валюта и налоги';

  @override
  String get settingsSecCurrencyHint => 'Валюта учёта, НДС';

  @override
  String get settingsSecSales => 'Продажи';

  @override
  String get settingsSecSalesHint => 'Смены, возвраты, оплата';

  @override
  String get settingsSecLoyalty => 'Лояльность';

  @override
  String get settingsSecLoyaltyHint => 'Бонусная программа';

  @override
  String get settingsSecDevices => 'Кассы и устройства';

  @override
  String get settingsSecDevicesHint => 'Кассы, принтер, сканер';

  @override
  String get settingsSecAppearance => 'Внешний вид';

  @override
  String get settingsSecAppearanceHint => 'Светлая и тёмная тема';

  @override
  String get settingsSecBackup => 'Резервное копирование';

  @override
  String get settingsSecBackupHint => 'Копии и восстановление';

  @override
  String get settingsSecData => 'Данные';

  @override
  String get settingsSecDataHint => 'Демо-режим, экспорт';

  @override
  String get settingsSecAbout => 'О программе';

  @override
  String get settingsSecAboutHint => 'Версия, лицензия, помощь';

  @override
  String get settingsDiscardTitle => 'Отменить изменения?';

  @override
  String get settingsDiscardMessage =>
      'В разделе есть несохранённые изменения. Если уйти, они будут потеряны.';

  @override
  String get settingsDiscardOk => 'Не сохранять';

  @override
  String get settingsUnsavedBar =>
      'Есть несохранённые изменения (Ctrl+S — сохранить)';

  @override
  String get settingsCancelVerb => 'Отменить';

  @override
  String get settingsSaved => 'Настройки сохранены';

  @override
  String settingsSwitchOn(String title) {
    return '«$title» — включено';
  }

  @override
  String settingsSwitchOff(String title) {
    return '«$title» — выключено';
  }

  @override
  String get settingsCopied => 'Скопировано';

  @override
  String settingsErrPercentRange(String min, String max) {
    return 'Укажите значение от $min до $max';
  }

  @override
  String get settingsErrPercentNumber => 'Введите число, например 2 или 2,5';

  @override
  String settingsErrPercentAllowed(String min, String max) {
    return 'Допустимо от $min до $max %';
  }

  @override
  String get settingsErrTwoDecimals => 'Не больше двух знаков после запятой';

  @override
  String get settingsErrReturnDaysEmpty =>
      'Укажите количество дней (0 — без ограничения)';

  @override
  String get settingsErrReturnDaysInt => 'Введите целое число дней';

  @override
  String get settingsErrNotNegative => 'Не может быть отрицательным';

  @override
  String get settingsErrReturnDaysMax => 'Не больше 3650 дней (10 лет)';

  @override
  String get settingsErrStoreNameRequired =>
      'Название магазина обязательно — оно печатается в чеке';

  @override
  String settingsErrMaxLength(String max) {
    return 'Не длиннее $max символов';
  }

  @override
  String get settingsErrPhoneChars => 'Только цифры, пробел, +, - и скобки';

  @override
  String get settingsErrPhoneDigits => 'Проверьте номер: от 5 до 15 цифр';

  @override
  String get settingsErrTaxIdDigits => 'ИНН состоит только из цифр';

  @override
  String get settingsErrTaxIdLength => 'ИНН должен содержать от 9 до 14 цифр';

  @override
  String get settingsErrFooterLines => 'Не больше 6 строк';

  @override
  String settingsErrBanknoteNotNumber(String value) {
    return '«$value» — не число. Дробную часть пишите через точку';
  }

  @override
  String settingsErrBanknoteNoFraction(String value, String code) {
    return '«$value»: у $code нет дробных единиц';
  }

  @override
  String settingsErrBanknoteTooManyDecimals(String value) {
    return '«$value»: слишком много знаков после точки';
  }

  @override
  String settingsErrBanknotePositive(String value) {
    return '«$value» — номинал должен быть больше нуля';
  }

  @override
  String settingsErrBanknoteTooBig(String value) {
    return '«$value» — слишком большой номинал';
  }

  @override
  String settingsErrBanknoteDuplicate(String value) {
    return 'Номинал «$value» указан дважды';
  }

  @override
  String settingsErrBanknotesMax(String max) {
    return 'Не больше $max номиналов — кнопки должны помещаться на экране';
  }

  @override
  String get settingsErrRegisterNameEmpty => 'Введите название кассы';

  @override
  String get settingsErrRegisterDuplicate => 'Касса с таким названием уже есть';

  @override
  String get settingsCurrencyLocked =>
      'Валюту нельзя менять: в базе уже есть продажи';

  @override
  String get settingsRegisterBusy =>
      'На этой кассе открыта смена. Сначала закройте смену, затем отключайте или удаляйте кассу.';

  @override
  String get settingsRoundingNone => 'Без округления';

  @override
  String settingsRoundingStep(String amount) {
    return 'Кратно $amount';
  }

  @override
  String settingsLoyaltyExample(
    String purchase,
    String earned,
    String symbol,
    String percent,
    String redeem,
  ) {
    return 'С покупки $purchase начислится $earned бонусов (1 бонус = 1 $symbol). Бонусами можно оплатить до $percent% чека — до $redeem.';
  }

  @override
  String settingsBytes(String n) {
    return '$n Б';
  }

  @override
  String settingsKilobytes(String n) {
    return '$n КБ';
  }

  @override
  String settingsMegabytes(String n) {
    return '$n МБ';
  }

  @override
  String settingsGigabytes(String n) {
    return '$n ГБ';
  }

  @override
  String get settingsSampleCashier => 'Образец';

  @override
  String get settingsSampleItemMilk => 'Молоко 2,5% 1 л';

  @override
  String get settingsSampleItemBread => 'Хлеб белый';

  @override
  String get settingsSampleItemTea => 'Чай чёрный 100 г';

  @override
  String settingsDiagPlatform(String value) {
    return 'Платформа: $value';
  }

  @override
  String settingsDiagStore(String value) {
    return 'Магазин: $value';
  }

  @override
  String settingsCurrencyValue(String value) {
    return 'Валюта: $value';
  }

  @override
  String settingsDiagDemo(String value) {
    return 'Демо-режим: $value';
  }

  @override
  String get settingsYesLower => 'да';

  @override
  String get settingsNoLower => 'нет';

  @override
  String settingsDiagDbSize(String value) {
    return 'Размер базы: $value';
  }

  @override
  String settingsDiagProducts(String value) {
    return 'Товаров: $value';
  }

  @override
  String settingsDiagSales(String value) {
    return 'Продаж: $value';
  }

  @override
  String settingsDiagCustomers(String value) {
    return 'Клиентов: $value';
  }

  @override
  String settingsDiagUsers(String value) {
    return 'Сотрудников: $value';
  }

  @override
  String settingsDiagLastBackup(String value) {
    return 'Последняя резервная копия: $value';
  }

  @override
  String settingsDiagGenerated(String value) {
    return 'Сформировано: $value';
  }

  @override
  String get settingsErrBackupFailed => 'Не удалось создать резервную копию';

  @override
  String settingsErrNotBackup(String name) {
    return 'Файл «$name» не является резервной копией DreamPOS';
  }

  @override
  String get settingsCsvName => 'Наименование';

  @override
  String get settingsCsvMinStock => 'Мин. остаток';

  @override
  String get settingsCsvVatPercent => 'НДС %';

  @override
  String get settingsCsvActive => 'Активен';

  @override
  String get settingsCsvCard => 'Карта';

  @override
  String get settingsCsvDiscountPercent => 'Скидка %';

  @override
  String get settingsCsvDebtLimit => 'Лимит долга';

  @override
  String get settingsCsvTotalSpent => 'Покупок на сумму';

  @override
  String get settingsCsvVisits => 'Визитов';

  @override
  String settingsVersion(String version) {
    return 'Версия $version';
  }

  @override
  String get settingsAboutTagline =>
      'Касса и учёт для розничных магазинов. Работает без интернета.';

  @override
  String get settingsLicense => 'Лицензия';

  @override
  String get settingsPlan => 'Тариф: «Магазин» (1 точка)';

  @override
  String get settingsTrialExpired => 'Пробный период истёк';

  @override
  String get settingsTrial => 'Пробный период';

  @override
  String get settingsTrialEnded =>
      'Пробный период закончился. Свяжитесь с поддержкой для продления — данные сохранены.';

  @override
  String settingsTrialLeft(int count, String total, String date) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Осталось $count дня из $total · установлено $date',
      many: 'Осталось $count дней из $total · установлено $date',
      few: 'Осталось $count дня из $total · установлено $date',
      one: 'Осталось $count день из $total · установлено $date',
    );
    return '$_temp0';
  }

  @override
  String get settingsSupport => 'Связаться с поддержкой';

  @override
  String get settingsSupportHint =>
      'При обращении в поддержку приложите сведения ниже — они помогут быстрее разобраться. Личные данные клиентов в них не входят.';

  @override
  String get settingsInfoCopied => 'Сведения скопированы';

  @override
  String get settingsCopyInfo => 'Копировать сведения';

  @override
  String get settingsRefresh => 'Обновить';

  @override
  String get settingsAppearanceDesc =>
      'Тема оформления применяется сразу на всех экранах этой программы.';

  @override
  String get settingsTheme => 'Тема';

  @override
  String get settingsThemeAuto => 'Авто';

  @override
  String get settingsThemeLight => 'Светлая';

  @override
  String get settingsThemeDark => 'Тёмная';

  @override
  String get settingsThemeHint =>
      '«Авто» — как в настройках Windows/Android. Тёмная тема снижает нагрузку на глаза в вечернюю смену и экономит заряд на телефонах с OLED-экраном. Светлая лучше читается при ярком освещении торгового зала.';

  @override
  String settingsBackupCreated(String name, String size) {
    return 'Копия создана: $name ($size)';
  }

  @override
  String get settingsBackupDeleteTitle => 'Удалить копию?';

  @override
  String settingsBackupDeleteMessage(String name, String date, String size) {
    return '$name\n$date · $size\n\nФайл будет удалён с диска без возможности восстановления.';
  }

  @override
  String get settingsBackupDeleted => 'Копия удалена';

  @override
  String get settingsRestoreTitle => 'Восстановить данные из копии?';

  @override
  String settingsRestoreMessage(String date) {
    return 'Копия от $date заменит ВСЕ текущие данные: товары, продажи, клиентов, смены и настройки. Всё, что сделано после этой даты, пропадёт.\n\nПеред восстановлением будет автоматически создана копия текущих данных.\n\nДанные заменятся при следующем запуске программы.';
  }

  @override
  String get settingsRestore => 'Восстановить';

  @override
  String get settingsRestartTitle => 'Перезапустите программу';

  @override
  String get settingsRestartMessage =>
      'Восстановление подготовлено.\n\n1. Закройте DreamPOS на этом устройстве.\n2. Запустите программу снова — данные будут заменены копией.\n3. Войдите и проверьте товары и последние продажи.\n\nДо перезапуска не проводите продажи: они будут потеряны.';

  @override
  String get settingsGotIt => 'Понятно';

  @override
  String get settingsRestoreCancelled => 'Восстановление отменено';

  @override
  String get settingsBackupDesc =>
      'Копия базы данных защищает от потери данных при поломке компьютера, вирусе или ошибке. Храните копии также на флешке или в облаке.';

  @override
  String get settingsRestorePending =>
      'Восстановление из копии подготовлено. Перезапустите программу, чтобы заменить данные.';

  @override
  String get settingsLastBackup => 'Последняя копия';

  @override
  String get settingsNeverBackedUp => 'ещё не создавалась';

  @override
  String get settingsBackupWeekly =>
      'Рекомендуем делать копию хотя бы раз в неделю';

  @override
  String get settingsBackupCreateNow => 'Создать копию сейчас';

  @override
  String get settingsAutoBackup => 'Ежедневная автоматическая копия';

  @override
  String get settingsAutoBackupHint =>
      'Создаётся раз в сутки при запуске программы';

  @override
  String get settingsBackupFolder => 'Папка с копиями';

  @override
  String get settingsCopyPath => 'Копировать путь';

  @override
  String get settingsPathCopied => 'Путь скопирован';

  @override
  String get settingsBackups => 'Копии';

  @override
  String get settingsNoBackups =>
      'Копий пока нет. Нажмите «Создать копию сейчас».';

  @override
  String get settingsRestoreInfo =>
      'Восстановление заменяет все данные программы содержимым копии и требует перезапуска. Перед восстановлением автоматически создаётся копия текущих данных.';

  @override
  String get settingsCurUzs => 'Узбекский сум';

  @override
  String get settingsCurTjs => 'Таджикский сомони';

  @override
  String get settingsCurKzt => 'Казахстанский тенге';

  @override
  String get settingsCurKgs => 'Киргизский сом';

  @override
  String get settingsCurRub => 'Российский рубль';

  @override
  String get settingsCurUsd => 'Доллар США';

  @override
  String settingsCurChangeTitle(String code) {
    return 'Сменить валюту на $code?';
  }

  @override
  String settingsCurChangeSymbol(String symbol) {
    return 'Все суммы будут показываться в «$symbol».';
  }

  @override
  String settingsCurChangeRescale(String products, String from, String to) {
    return 'Внимание: у вас уже заведено товаров: $products. Цены хранятся в минимальных единицах, поэтому цена $from станет $to. Проверьте и исправьте цены после смены валюты.';
  }

  @override
  String get settingsCurChangeResetsCash =>
      'Номиналы купюр быстрой оплаты и округление наличных будут сброшены на стандартные для новой валюты (раздел «Продажи»).';

  @override
  String get settingsCurChangeFinal =>
      'После первой продажи валюту изменить будет нельзя.';

  @override
  String get settingsCurChangeOk => 'Сменить валюту';

  @override
  String get settingsCurrencyDesc =>
      'Валюта, в которой ведётся учёт, и ставка НДС по умолчанию для новых товаров.';

  @override
  String get settingsCurBase => 'Валюта учёта';

  @override
  String get settingsCurLockedTooltip =>
      'Валюта зафиксирована после первой продажи';

  @override
  String get settingsCurLockedBanner =>
      'Валюта зафиксирована: в базе уже есть продажи. Все суммы в чеках, отчётах, долгах и бонусах хранятся в этой валюте — её смена исказила бы всю историю.';

  @override
  String settingsCurCheckFailed(String error) {
    return 'Не удалось проверить наличие продаж: $error';
  }

  @override
  String settingsCurExampleCents(String amount) {
    return 'Пример: $amount · с копейками';
  }

  @override
  String settingsCurExampleNoCents(String amount) {
    return 'Пример: $amount · без копеек';
  }

  @override
  String get settingsVatDefault => 'НДС по умолчанию для новых товаров';

  @override
  String get settingsVatHelper => '0 — если магазин не плательщик НДС';

  @override
  String get settingsVatInfo =>
      'Цены товаров указываются с НДС. Сумма НДС выделяется из цены по ставке товара и печатается в чеке строкой «в т.ч. НДС». Ставку можно изменить в карточке товара.';

  @override
  String settingsFileSaved(String path) {
    return 'Файл сохранён: $path';
  }

  @override
  String get settingsDataDesc =>
      'Демо-режим и выгрузка справочников в файлы для Excel.';

  @override
  String get settingsMode => 'Режим работы';

  @override
  String get settingsDemoMode => 'Демо-режим';

  @override
  String get settingsLiveDb => 'Рабочая база';

  @override
  String get settingsDemoText =>
      'Сейчас в базе демонстрационные товары, клиенты и продажи. Они нужны, чтобы познакомиться с программой. Не смешивайте их с реальной торговлей.';

  @override
  String get settingsLiveText =>
      'Программа работает с реальными данными магазина.';

  @override
  String get settingsDemoWarning =>
      'Удалить демо-данные кнопкой нельзя: это необратимо и затронуло бы отчёты, остатки и журнал. Чтобы начать работу с чистой базой:';

  @override
  String get settingsDemoStep1 =>
      'Создайте резервную копию (раздел «Резервное копирование») — на случай, если демо-данные ещё понадобятся.';

  @override
  String get settingsDemoStep2 => 'Закройте программу.';

  @override
  String get settingsDemoStep3 =>
      'Удалите файл базы данных и, если есть, файлы рядом с ним, имя которых оканчивается на «wal» или «shm».';

  @override
  String settingsDbFile(String path) {
    return 'Файл базы: $path';
  }

  @override
  String get settingsDemoStep4 =>
      'Запустите DreamPOS — откроется мастер первоначальной настройки. Не отмечайте «Демо-данные».';

  @override
  String get settingsCopyDbPath => 'Копировать путь к базе';

  @override
  String get settingsExportProductsHint =>
      'Наименование, штрихкод, цены, остатки';

  @override
  String get settingsExportCustomersHint => 'Контакты, скидки, бонусы и долги';

  @override
  String get settingsExportInfo =>
      'Файлы сохраняются в папку «Документы/DreamPOS/exports» в формате CSV (разделитель «;», кодировка UTF-8) — открываются в Excel и Google Таблицах. Файл клиентов содержит телефоны и долги — не пересылайте его посторонним.';

  @override
  String get settingsLastFile => 'Последний файл';

  @override
  String get settingsDevicesDesc =>
      'Кассовые места магазина, привязка этого компьютера к кассе, сканер и принтер чеков.';

  @override
  String settingsRegisterAdded(String name) {
    return 'Касса «$name» добавлена';
  }

  @override
  String get settingsRegisterSaved => 'Касса сохранена';

  @override
  String settingsRegisterDeleteTitle(String name) {
    return 'Удалить кассу «$name»?';
  }

  @override
  String get settingsRegisterDeleteMessage =>
      'Касса исчезнет из списка. Проданные на ней чеки и отчёты сохранятся.';

  @override
  String get settingsRegisterDeleted => 'Касса удалена';

  @override
  String get settingsRegisters => 'Кассы';

  @override
  String get settingsNoRegisters =>
      'Касс пока нет. Добавьте кассу, если в магазине несколько кассовых мест — тогда в отчётах будет видно, где пробит чек.';

  @override
  String get settingsRegisterDisabled => 'Отключена';

  @override
  String get settingsThisDevice => 'Этот компьютер';

  @override
  String settingsRegisterDefaultName(String number) {
    return 'Касса $number';
  }

  @override
  String get settingsNewRegister => 'Новая касса';

  @override
  String get settingsRegister => 'Касса';

  @override
  String get settingsRegisterNameHint => 'Касса 1, Склад, Отдел №2';

  @override
  String get settingsRegisterActive => 'Активна';

  @override
  String get settingsRegisterActiveHint =>
      'Отключённую кассу нельзя выбрать для работы';

  @override
  String get settingsThisDeviceHint =>
      'Выберите, какой кассой работает это устройство. Настройка хранится только на этом компьютере и не переносится на другие.';

  @override
  String get settingsAddRegisterFirst =>
      'Сначала добавьте хотя бы одну активную кассу.';

  @override
  String get settingsDeviceRegister => 'Касса этого устройства';

  @override
  String get settingsNotSelected => 'Не выбрана';

  @override
  String get settingsDeviceRegisterSet => 'Касса для этого устройства выбрана';

  @override
  String get settingsDeviceRegisterGone =>
      'Ранее выбранная касса удалена или отключена — выберите другую.';

  @override
  String get settingsTestPrintTitle => 'ТЕСТОВАЯ ПЕЧАТЬ';

  @override
  String get settingsNotFiscal => 'Не является фискальным документом';

  @override
  String get settingsTestReceiptJob => 'Тестовый чек';

  @override
  String get settingsPrinter => 'Принтер чеков';

  @override
  String settingsPrinterHint(String width) {
    return 'Чек печатается через системный диалог печати. Установите драйвер принтера и выберите его принтером по умолчанию. Ширина ленты сейчас: $width мм (меняется в разделе «Магазин»).';
  }

  @override
  String get settingsPrintTest => 'Напечатать тестовый чек';

  @override
  String get settingsScanner => 'Сканер штрихкодов';

  @override
  String get settingsScannerTip1 =>
      'Подключите USB‑сканер — он работает как клавиатура, драйвер обычно не нужен.';

  @override
  String get settingsScannerTip2 =>
      'Сканер должен отправлять Enter после кода (суффикс CR). Так настроено у большинства моделей.';

  @override
  String get settingsScannerTip3 =>
      'Раскладка клавиатуры: если вместо цифр печатаются другие символы, переключите раскладку на EN или настройте сканер на «цифровой» режим.';

  @override
  String get settingsScannerTip4 =>
      'Проверка: на кассе отсканируйте штрихкод, не щёлкая в поле поиска — товар добавится в чек, а незнакомый код целиком появится в строке «Не найдено».';

  @override
  String get settingsScannerTip5 =>
      'Беспроводные сканеры работают так же; держите базу в пределах 10 м от кассы.';

  @override
  String get settingsLoyaltyDesc =>
      'Бонусная программа: клиент получает бонусы с покупок и оплачивает ими часть следующих покупок. 1 бонус = 1 единица валюты.';

  @override
  String get settingsLoyaltyEnabled => 'Бонусная программа включена';

  @override
  String get settingsLoyaltyEnabledHint =>
      'Бонусы начисляются только покупателям, выбранным в чеке';

  @override
  String get settingsRules => 'Правила';

  @override
  String get settingsLoyaltyOff =>
      'Программа выключена: бонусы не начисляются и не списываются. Накопленные балансы клиентов сохраняются.';

  @override
  String get settingsEarnLabel => 'Начислять с покупки';

  @override
  String get settingsPercentRangeHelper => 'От 0 до 100';

  @override
  String get settingsRedeemLabel => 'Оплата бонусами, не больше';

  @override
  String get settingsRedeemSuffix => '% чека';

  @override
  String get settingsLoyaltyEnterPercents =>
      'Введите проценты от 0 до 100, чтобы увидеть пример.';

  @override
  String get settingsLoyaltyReturnInfo =>
      'При возврате товара начисленные за него бонусы списываются пропорционально. Новые проценты действуют для следующих продаж; прошлые чеки не пересчитываются.';

  @override
  String get settingsShiftOffTitle => 'Разрешить продажи без смены?';

  @override
  String get settingsShiftOffMessage =>
      'Не рекомендуется. Без открытой смены:\n• не будет контроля наличных в кассе и Z-отчёта;\n• продажи не попадут ни в одну смену, расхождения не найти;\n• кассиры смогут продавать, не пересчитав размен.\n\nОтключайте, только если касса не принимает наличные.';

  @override
  String get settingsShiftOffOk => 'Всё равно отключить';

  @override
  String get settingsNegativeTitle => 'Разрешить продажу при нулевом остатке?';

  @override
  String get settingsNegativeMessage =>
      'Остаток сможет уйти в минус. Это удобно, если приход оформляют позже продажи, но скрывает пересорт и недостачи. Отрицательные остатки нужно регулярно исправлять приходом или инвентаризацией.';

  @override
  String get settingsAllow => 'Разрешить';

  @override
  String get settingsSalesDesc =>
      'Правила, которые касса проверяет при каждой продаже и возврате.';

  @override
  String get settingsControl => 'Контроль';

  @override
  String get settingsRequireShift => 'Продавать только при открытой смене';

  @override
  String get settingsRequireShiftHint =>
      'Рекомендуется: контроль наличных и Z-отчёт по каждой смене';

  @override
  String get settingsAllowNegative => 'Разрешить продажу при нулевом остатке';

  @override
  String get settingsAllowNegativeHint =>
      'Остаток может уйти в минус (для всех товаров)';

  @override
  String get settingsDebtLimit => 'В долг — только клиентам с лимитом';

  @override
  String get settingsDebtLimitHint =>
      'Продажа в долг клиенту без установленного лимита будет запрещена';

  @override
  String get settingsReturns => 'Возвраты';

  @override
  String get settingsReturnDays => 'Срок возврата, дней';

  @override
  String get settingsDaysSuffix => 'дн.';

  @override
  String get settingsReturnNoLimit => 'Без ограничения срока';

  @override
  String settingsReturnWithin(String days) {
    return 'Возврат по чеку возможен в течение $days дней. 0 — без ограничения';
  }

  @override
  String get settingsQuickCash => 'Быстрая оплата наличными';

  @override
  String get settingsBanknotesLabel => 'Номиналы купюр на экране оплаты';

  @override
  String settingsBanknotesHelper(String max) {
    return 'Через запятую, до $max штук. Пусто — стандартный набор';
  }

  @override
  String get settingsPosButtons => 'Кнопки на кассе:';

  @override
  String get settingsCashRounding => 'Округление наличных';

  @override
  String get settingsRoundingLabel => 'Округлять итог при оплате наличными';

  @override
  String settingsRoundingChanged(String value) {
    return 'Округление: $value';
  }

  @override
  String get settingsRoundingOff => 'Итог к оплате наличными не округляется.';

  @override
  String settingsRoundingExample(String from, String to) {
    return 'Пример: $from → $to. Округляется вниз, в пользу покупателя, только при оплате наличными.';
  }

  @override
  String get settingsStoreName => 'Название магазина *';

  @override
  String get settingsStoreNameHelper =>
      'Печатается в шапке чека и на экране входа';

  @override
  String get settingsAddressHint => 'г. Ташкент, ул. Навои, 12';

  @override
  String get settingsTaxId => 'ИНН / БИН';

  @override
  String get settingsTaxIdHelper => 'Только цифры, 9–14 знаков';

  @override
  String get settingsFooter => 'Текст внизу чека';

  @override
  String get settingsFooterHint =>
      'Спасибо за покупку!\nОбмен и возврат в течение 14 дней';

  @override
  String get settingsPaperWidth => 'Ширина ленты';

  @override
  String get settingsPaperWidthHint =>
      'Смотрите в инструкции принтера: 58 мм — компактные, 80 мм — стандартные';

  @override
  String settingsMm(String width) {
    return '$width мм';
  }

  @override
  String get settingsAutoPrint => 'Печатать чек автоматически';

  @override
  String get settingsAutoPrintHint => 'Сразу после оплаты, без вопроса кассиру';

  @override
  String get settingsStoreDesc =>
      'Реквизиты магазина и оформление чека. Изменения сразу видны в образце чека.';

  @override
  String get settingsReceiptSample => 'Образец чека';

  @override
  String get settingsSecSync => 'Синхронизация';

  @override
  String get settingsSecSyncHint => 'Несколько касс, облако';

  @override
  String get settingsGroupProfile => 'Профиль';

  @override
  String get settingsLoginGroup => 'PIN и вход на кассе';

  @override
  String get settingsLoginPinOnly => 'Вход только по PIN';

  @override
  String get settingsLoginPinOnlyHint =>
      'PIN сам определяет сотрудника, ошибки считаются по устройству. Выключите — на экране входа появятся плитки сотрудников, ошибки будут считаться по сотруднику';

  @override
  String get settingsLoginPinOnlyBanner =>
      'Блокировка сотрудника после неверных PIN выключена, пока включён вход только по PIN';

  @override
  String get settingsLoginLockTitle => 'После 5 неверных PIN';

  @override
  String get settingsLoginLockHint =>
      'Пауза растёт: 5, затем 15, затем 60 минут. На третий раз управляющий получит уведомление';

  @override
  String get settingsLoginLockSteps => '5 → 15 → 60 мин';

  @override
  String settingsVersionBuild(String version, String build) {
    return 'Версия $version · сборка $build';
  }

  @override
  String get settingsDataVersion => 'Версия данных';

  @override
  String settingsDataVersionValue(String schema, String proto) {
    return 'схема v$schema · протокол синхронизации $proto';
  }

  @override
  String get settingsUpdates => 'Обновления';

  @override
  String get settingsUpdateCheckTitle => 'Проверка обновлений';

  @override
  String get settingsUpdateCheck => 'Проверить обновления';

  @override
  String get settingsUpdateNoChannel =>
      'Канал обновлений не задан в этой сборке';

  @override
  String get settingsUpdateNotChecked => 'Ещё не проверялось';

  @override
  String get settingsUpdateChecking => 'Проверяем…';

  @override
  String settingsUpdateLatest(String time) {
    return 'Установлена последняя версия · проверено $time';
  }

  @override
  String settingsUpdateLastCheck(String time) {
    return 'Проверено $time';
  }

  @override
  String get settingsUpdateErrNetwork =>
      'Нет связи с сервером обновлений. Попробуйте позже.';

  @override
  String get settingsUpdateErrServer =>
      'Сервер обновлений ответил ошибкой. Попробуйте позже.';

  @override
  String get settingsUpdateErrManifest =>
      'Сервер обновлений прислал неверный список версий';

  @override
  String get settingsUpdateErrChecksum =>
      'Загруженный файл повреждён (контрольная сумма не совпала) и удалён. Скачайте ещё раз.';

  @override
  String get settingsUpdateErrIo =>
      'Не удалось сохранить файл обновления на диск';

  @override
  String settingsUpdateAvailable(String version, String build) {
    return 'Доступна версия $version (сборка $build)';
  }

  @override
  String get settingsUpdateBeforeNote =>
      'Перед обновлением синхронизируйте все кассы. Перед установкой создадим резервную копию.';

  @override
  String settingsUpdateDownloading(String percent) {
    return 'Загрузка… $percent %';
  }

  @override
  String get settingsUpdateVerified =>
      'Обновление загружено, контрольная сумма SHA-256 совпала';

  @override
  String settingsUpdatePrepared(String backup, String path) {
    return 'Резервная копия создана: $backup. Установщик проверен и готов: $path';
  }

  @override
  String get settingsUpdateCopyPath => 'Скопировать путь';

  @override
  String get settingsUpdateDownload => 'Скачать';

  @override
  String get settingsUpdateInstall => 'Установить';

  @override
  String get settingsUpdateLaunch => 'Запустить установку';

  @override
  String settingsUpdateLaunchConfirm(String version) {
    return 'DreamPOS закроется, установит версию $version и откроется снова. Windows попросит разрешение на установку.';
  }

  @override
  String get settingsUpdateBlockedTitle => 'Установить обновление сейчас?';

  @override
  String get settingsUpdateBlockedShift =>
      'На этой кассе открыта смена — лучше обновиться после закрытия смены.';

  @override
  String get settingsUpdateBlockedOutbox =>
      'Не все изменения этой кассы отправлены в облако.';

  @override
  String get settingsUpdateInstallAnyway => 'Всё равно установить';

  @override
  String get settingsCrashLog => 'Журнал сбоев';

  @override
  String get settingsCrashLogHint =>
      'Ошибки программы записываются на этом компьютере. Сохраните журнал и отправьте поддержке.';

  @override
  String get settingsCrashLogOff => 'Журнал сбоев не ведётся';

  @override
  String settingsCrashLogCount(String n) {
    return 'Записей за 7 дней: $n';
  }

  @override
  String get settingsCrashLogPrivacy =>
      'Без паролей, телефонов, e-mail и номеров карт';

  @override
  String get settingsCrashLogSave => 'Сохранить журнал';

  @override
  String get settingsCrashLogClear => 'Очистить';

  @override
  String get settingsCrashLogClearTitle => 'Очистить журнал сбоев?';

  @override
  String settingsCrashLogSaved(String n) {
    return 'Журнал сохранён: записей $n';
  }

  @override
  String get settingsUpdateChannel => 'Канал обновлений';

  @override
  String get settingsUpdateChannelStable => 'Стабильный';

  @override
  String get settingsUpdateChannelBeta => 'Бета';

  @override
  String get settingsUpdateChannelPilot => 'Основной (магазины)';

  @override
  String get settingsUpdateChannelTest => 'Тестовый';

  @override
  String get settingsUpdateChannelTestHint =>
      'Это устройство переключено владельцем платформы на тестовый канал и получает новые версии раньше магазинов.';

  @override
  String get settingsUpdateChannelBack => 'Вернуться на основной канал';

  @override
  String settingsUpdateChecksum(String sha) {
    return 'SHA-256 файла: $sha';
  }

  @override
  String settingsUpdateSize(String size) {
    return 'Размер: $size МБ';
  }

  @override
  String get settingsUpdateCopyLink => 'Скопировать ссылку';

  @override
  String get settingsUpdateErrUnpack =>
      'Не удалось распаковать обновление. Скачайте его ещё раз или установите вручную со страницы загрузки.';

  @override
  String get settingsUpdateErrPermission =>
      'Android не разрешил DreamPOS устанавливать обновления';

  @override
  String get settingsUpdatePermissionTitle => 'Разрешите установку обновления';

  @override
  String get settingsUpdatePermissionMessage =>
      'Android устанавливает приложения только из разрешённых источников. Сейчас откроются настройки: включите «Разрешить установку из этого источника» для DreamPOS, вернитесь в приложение и нажмите «Запустить установку» ещё раз. Данные приложения при обновлении сохраняются.';

  @override
  String get settingsUpdatePermissionOpen => 'Открыть настройки';

  @override
  String settingsUpdateLaunchConfirmAndroid(String version) {
    return 'Откроется установщик Android для версии $version. Подтвердите установку: DreamPOS обновится, данные сохранятся.';
  }

  @override
  String get settingsUpdateAndroidOpened =>
      'Установщик Android открыт — подтвердите установку';

  @override
  String get settingsUpdateWebReload => 'Обновить страницу';

  @override
  String get settingsUpdateWebHint =>
      'Новая версия загрузится после обновления страницы. Несохранённые изменения на открытых экранах будут потеряны.';

  @override
  String get settingsUpdateCartOpen =>
      'В кассе открыт чек. Оплатите, отложите или очистите его, затем запустите установку.';

  @override
  String get settingsScanPrefix => 'Префикс медленного сканера';

  @override
  String settingsScanPrefixHelp(String ms) {
    return 'Для Bluetooth‑сканера, который передаёт символы медленнее $ms мс: запрограммируйте в сканере префикс и выберите здесь тот же — скан узнаётся по префиксу, а не по скорости.';
  }

  @override
  String get settingsScanPrefixNone => 'Нет';

  @override
  String get settingsScanInterval => 'Скорость сканера';

  @override
  String get settingsScanIntervalHelp =>
      'Символы чаще, чем через это время, с Enter в конце — скан; реже — набор с клавиатуры.';

  @override
  String settingsScanMs(String ms) {
    return '$ms мс';
  }

  @override
  String get settingsScanMinLength => 'Наименьшая длина кода';

  @override
  String get settingsScanMinLengthHelp =>
      'Более короткий быстрый набор с Enter считается набором с клавиатуры.';

  @override
  String get settingsScanCheck => 'Проверить сканер';

  @override
  String get settingsScanCheckHelp =>
      'Отсканируйте штрихкод — DreamPOS покажет, что получил и как его узнал.';

  @override
  String get settingsScanCheckPrompt =>
      'Отсканируйте любой штрихкод. Щёлкать никуда не нужно.';

  @override
  String get settingsScanCheckOk => 'Скан принят';

  @override
  String settingsScanCheckLength(String n) {
    return 'длина $n';
  }

  @override
  String get settingsScanCheckBySpeed => 'узнан по скорости';

  @override
  String get settingsScanCheckByPrefix => 'узнан по префиксу';

  @override
  String get settingsScanCheckMarking => 'код маркировки GS1';

  @override
  String settingsScanCheckSlow(String text) {
    return 'Символы пришли медленно, как с клавиатуры: «$text». Это не скан. Если это сканер, задайте ему префикс.';
  }

  @override
  String settingsScanCheckShort(String min, String text) {
    return 'Символы пришли быстро, но код короче наименьшей длины ($min): «$text». Уменьшите «Наименьшую длину кода».';
  }

  @override
  String settingsErrBackupNewer(String name, String file, String schema) {
    return 'Копия «$name» сделана более новой версией DreamPOS (схема v$file, эта версия — v$schema). Восстановить её здесь нельзя: сначала установите новую версию DreamPOS';
  }

  @override
  String get settingsRestartNow => 'Перезапустить сейчас';

  @override
  String get settingsRestartLater => 'Позже';

  @override
  String settingsFileSavedPhone(String path) {
    return 'Таблица скопирована — вставьте её в сообщение или заметку. Файл сохранён в памяти приложения: $path';
  }

  @override
  String get settingsBackupPhoneNote =>
      'На телефоне копии хранятся в памяти приложения: их не видно в «Файлах», и они удаляются вместе с приложением. Данные магазина защищает синхронизация с облаком.';

  @override
  String get settingsScanCheckImei => 'IMEI телефона (не штрихкод товара)';

  @override
  String get settingsScanCheckSerial =>
      'похоже на серийный номер S/N (не штрихкод товара)';

  @override
  String get settingsScannerCameraTip =>
      'Камера телефона: на коробке смартфона рядом штрихкод товара, IMEI и S/N — приблизьте (1×/2×/3×), выберите узкую рамку или нажмите на нужный код на экране.';

  @override
  String get shiftClosingTitle => 'Закрытие смены';

  @override
  String get shiftClosed => 'Смена закрыта';

  @override
  String get shiftCloseConfirmTitle => 'Закрыть смену?';

  @override
  String shiftCountedValue(String amount) {
    return 'Пересчитано: $amount';
  }

  @override
  String shiftExpectedValue(String amount) {
    return 'Ожидалось: $amount';
  }

  @override
  String get shiftShortage => 'Недостача';

  @override
  String get shiftSurplus => 'Излишек';

  @override
  String shiftCollectionAtCloseValue(String amount) {
    return 'Инкассация при закрытии: $amount';
  }

  @override
  String get shiftCloseConfirmMessage =>
      'После закрытия продажи будут недоступны до открытия новой смены.';

  @override
  String get shiftCloseAction => 'Закрыть смену';

  @override
  String get shiftCountCashHint => 'Пересчитайте наличные в денежном ящике.';

  @override
  String get shiftByDenomination => 'По купюрам';

  @override
  String get shiftByTotal => 'Общей суммой';

  @override
  String get shiftCashInDrawer => 'Наличные в кассе';

  @override
  String get shiftExpectedInDrawer => 'Ожидается в кассе';

  @override
  String get shiftInclGiftCash => 'в т.ч. сертификаты (нал.)';

  @override
  String get shiftCounted => 'Пересчитано';

  @override
  String get shiftDifference => 'Расхождение';

  @override
  String get shiftDiffReasonLabel => 'Причина расхождения *';

  @override
  String get shiftNoteOptional => 'Примечание (необязательно)';

  @override
  String get shiftCollectionAtClose => 'Инкассация при закрытии';

  @override
  String shiftCollectionSummary(String collect, String leave) {
    return 'Сдать $collect, оставить $leave на размен';
  }

  @override
  String get shiftCollectionHint =>
      'Сдать часть выручки и оставить размен на следующую смену';

  @override
  String get shiftCollectionAmount => 'Сумма инкассации';

  @override
  String get shiftCollectAll => 'Сдать всё';

  @override
  String get shiftNoDifference => 'без расхождений';

  @override
  String get shiftShortageLower => 'недостача';

  @override
  String get shiftSurplusLower => 'излишек';

  @override
  String shiftOpenedToast(String amount) {
    return 'Смена открыта. Размен: $amount';
  }

  @override
  String get shiftOpenHint =>
      'Чтобы начать продавать, откройте смену и укажите сумму размена в кассе.';

  @override
  String get shiftOpeningCash => 'Размен на начало смены';

  @override
  String get shiftOpeningSuggested => 'Предложено: остаток после прошлой смены';

  @override
  String get shiftOpeningCashNow => 'Наличные в денежном ящике сейчас';

  @override
  String get shiftNoRightOpen => 'Нет права открывать смену';

  @override
  String get shiftOpenAction => 'Открыть смену';

  @override
  String get shiftSales => 'Продажи';

  @override
  String shiftSalesHint(String receipts, String avg) {
    return '$receipts · средний $avg';
  }

  @override
  String get shiftReturns => 'Возвраты';

  @override
  String get shiftNoReturns => 'Возвратов не было';

  @override
  String get shiftGrossProfit => 'Валовая прибыль';

  @override
  String get shiftGrossProfitNoExpenses => 'без операционных расходов';

  @override
  String get shiftGrossProfitPrinted =>
      'Валовая прибыль (без операционных расходов)';

  @override
  String get shiftNetRevenue => 'Выручка без возвратов';

  @override
  String shiftRevenueValue(String amount) {
    return 'Выручка $amount';
  }

  @override
  String shiftExpectedHint(String amount) {
    return 'Наличные · размен $amount';
  }

  @override
  String get shiftXReport => 'X-отчёт';

  @override
  String get shiftZReport => 'Z-отчёт';

  @override
  String shiftNumber(String number) {
    return 'Смена №$number';
  }

  @override
  String get shiftStatusOpen => 'Открыта';

  @override
  String shiftOpenedAt(String date) {
    return 'Открыта $date';
  }

  @override
  String get shiftJustNow => 'только что';

  @override
  String shiftRunning(String duration) {
    return 'идёт $duration';
  }

  @override
  String shiftHoursMinutes(String hours, String minutes) {
    return '$hours ч $minutes мин';
  }

  @override
  String shiftMinutes(String minutes) {
    return '$minutes мин';
  }

  @override
  String get shiftCloseTooltip => 'Пересчитать кассу и закрыть смену (Z-отчёт)';

  @override
  String get shiftNoRightClose => 'Нет права закрывать смену';

  @override
  String get shiftCashOperations => 'Кассовые операции';

  @override
  String get shiftNoRightCash => 'Нет права на кассовые операции';

  @override
  String get shiftOperationsList => 'Операции за смену';

  @override
  String get shiftNoOperations => 'Внесений и выплат ещё не было';

  @override
  String shiftNumberOpen(String number) {
    return 'Смена №$number открыта';
  }

  @override
  String get shiftTabCurrent => 'Текущая смена';

  @override
  String get shiftTabHistory => 'История смен';

  @override
  String get shiftOnlyMine => 'Только мои смены';

  @override
  String get shiftHistoryEmptyTitle => 'Смен пока нет';

  @override
  String get shiftHistoryEmptyMessage =>
      'Закрытые смены и их Z-отчёты появятся здесь';

  @override
  String get shiftPickShift => 'Выберите смену';

  @override
  String get shiftPickShiftMessage =>
      'Здесь будет её отчёт с возможностью печати';

  @override
  String get shiftNow => 'сейчас';

  @override
  String get shiftEnterCountedCash => 'Введите сумму наличных в кассе';

  @override
  String get shiftAmountNegative => 'Сумма не может быть отрицательной';

  @override
  String get shiftCollectionNegative =>
      'Сумма инкассации не может быть отрицательной';

  @override
  String get shiftCollectionTooBig =>
      'Инкассация не может превышать пересчитанную сумму';

  @override
  String get shiftEnterDiffReason => 'Укажите причину расхождения';

  @override
  String get shiftKindPayIn => 'Внесение';

  @override
  String get shiftKindPayOut => 'Выплата';

  @override
  String get shiftKindExpense => 'Расход';

  @override
  String get shiftKindCollection => 'Инкассация';

  @override
  String get shiftExpRent => 'Аренда';

  @override
  String get shiftExpSalary => 'Зарплата';

  @override
  String get shiftExpSupplies => 'Хозтовары';

  @override
  String get shiftExpTransport => 'Транспорт';

  @override
  String get shiftExpUtilities => 'Коммунальные';

  @override
  String get shiftExpOther => 'Прочее';

  @override
  String get shiftKindPayInHint => 'Размен, возврат подотчёта и т.п.';

  @override
  String get shiftKindPayOutHint =>
      'Выдача наличных из кассы (подотчёт, аванс)';

  @override
  String get shiftKindExpenseHint => 'Оплата расходов магазина из кассы';

  @override
  String get shiftKindCollectionHint => 'Сдача выручки владельцу / в банк';

  @override
  String get shiftPickExpenseCategory => 'Выберите категорию расхода';

  @override
  String shiftCashInDrawerNow(String amount) {
    return 'В кассе сейчас: $amount';
  }

  @override
  String get shiftEnterAmount => 'Введите сумму';

  @override
  String shiftOnlyInDrawer(String amount) {
    return 'В кассе только $amount';
  }

  @override
  String get shiftExpenseCategory => 'Категория расхода';

  @override
  String get shiftReasonRequired => 'Основание / комментарий *';

  @override
  String get shiftPayOutHint => 'Кому и зачем выданы деньги';

  @override
  String get shiftEnterReason => 'Укажите основание';

  @override
  String get shiftSaving => 'Сохранение…';

  @override
  String get shiftPost => 'Провести';

  @override
  String get shiftZShiftNo => 'Смена №';

  @override
  String get shiftZOpened => 'Открыта';

  @override
  String get shiftZClosed => 'Закрыта';

  @override
  String get shiftZReceipts => 'Чеков';

  @override
  String get shiftZSalesTotal => 'Сумма продаж';

  @override
  String shiftZIncl(String method) {
    return 'в т.ч. $method';
  }

  @override
  String get shiftZDiscounts => 'Скидки';

  @override
  String get shiftZAvgCheck => 'Средний чек';

  @override
  String get shiftZVoidedReceipts => 'Аннулировано чеков';

  @override
  String get shiftZReturnsCount => 'Возвратов';

  @override
  String get shiftZReturnsTotal => 'Сумма возвратов';

  @override
  String get shiftZGiftCards => 'Сертификаты';

  @override
  String get shiftZSold => 'Продано';

  @override
  String get shiftZGiftSalesTotal => 'Сумма продаж (аванс)';

  @override
  String get shiftZVoided => 'Аннулировано';

  @override
  String get shiftZRefundedToBuyers => 'Возвращено покупателям';

  @override
  String get shiftZCashImpact => 'Влияние на кассу (нал.)';

  @override
  String get shiftZAdvanceNote => 'аванс, не входит в выручку';

  @override
  String get shiftZSummary => 'Итог';

  @override
  String get shiftZNetRevenue => 'Выручка (за вычетом возвратов)';

  @override
  String get shiftZCash => 'Касса (наличные)';

  @override
  String get shiftZOpeningCash => 'Размен на начало';

  @override
  String get shiftZCashSales => 'Наличные продажи';

  @override
  String get shiftZCashRefunds => 'Наличные возвраты';

  @override
  String get shiftZDebtCash => 'Погашение долгов (нал.)';

  @override
  String get shiftZDebtNonCash => 'Погашение долгов (безнал.)';

  @override
  String get shiftZSupplierPaid => 'Оплаты поставщикам';

  @override
  String get shiftZGiftCash => 'Сертификаты (нал., аванс)';

  @override
  String get shiftZActual => 'Фактически';

  @override
  String shiftZPrinted(String date) {
    return 'Печать: $date';
  }

  @override
  String get shiftZCashierSign => 'Кассир';

  @override
  String get shiftZReceivedSign => 'Принял';

  @override
  String shiftZTitleA4(String title, String number) {
    return '$title — смена №$number';
  }

  @override
  String shiftZGenerated(String date) {
    return 'Сформирован: $date';
  }

  @override
  String shiftZFileName(String title, String number) {
    return '$title смена $number';
  }

  @override
  String get shiftPrintUnavailable => 'Печать недоступна';

  @override
  String get shiftRoll80 => 'Чековая лента 80 мм';

  @override
  String get shiftSheetA4 => 'Лист A4';

  @override
  String shiftReportHeader(String title, String number) {
    return '$title · смена №$number';
  }

  @override
  String get shiftReportTitle => 'Отчёт по смене';

  @override
  String get shiftColOpened => 'Открыта · кто';

  @override
  String shiftColSales(String currency) {
    return 'Продажи, $currency';
  }

  @override
  String get shiftCheckTitle => 'Проверки перед закрытием смены';

  @override
  String shiftCheckParked(String count, String amount) {
    return 'Отложено чеков: $count на $amount';
  }

  @override
  String shiftCheckParkedMore(String count) {
    return 'и ещё $count';
  }

  @override
  String get shiftCheckParkedHint =>
      'Они останутся на кассе до следующей смены. Откройте их, чтобы провести или удалить.';

  @override
  String get shiftOpenParked => 'Открыть отложенные';

  @override
  String get shiftCloseAnyway => 'Закрыть смену всё равно';

  @override
  String get staffTitle => 'Сотрудники';

  @override
  String get staffNoAccess => 'Нет доступа';

  @override
  String get staffNoAccessHint => 'Раздел доступен владельцу и администратору';

  @override
  String get staffTabTime => 'Рабочее время';

  @override
  String get staffTabMotivation => 'Мотивация';

  @override
  String get staffTabRoles => 'Роли и права';

  @override
  String get staffTabAudit => 'Журнал действий';

  @override
  String get staffRolesHint =>
      'Права ролей заданы системой. Чтобы изменить доступ сотрудника, смените его роль.';

  @override
  String get staffPermColumn => 'Право';

  @override
  String get staffErrLastOwner =>
      'Это единственный активный владелец. Сначала назначьте другого владельца';

  @override
  String get staffErrNameTooLong => 'Имя слишком длинное';

  @override
  String get staffErrSetPin => 'Задайте PIN';

  @override
  String get staffErrMaxDiscountRange => 'Макс. скидка — от 0 до 100%';

  @override
  String get staffErrCommissionRange => 'Комиссия — от 0 до 100%';

  @override
  String get staffErrPlanNegative => 'План не может быть отрицательным';

  @override
  String get staffErrPhoneFormat => 'Неверный формат телефона';

  @override
  String get staffErrOwnerRoleOnlyOwner =>
      'Назначить роль «Владелец» может только владелец';

  @override
  String get staffErrOwnerEditOnlyOwner =>
      'Изменять данные владельца может только владелец';

  @override
  String get staffErrCannotDeactivateSelf =>
      'Нельзя деактивировать собственную учётную запись';

  @override
  String get staffErrActivateNeedsPin =>
      'Для активации задайте сотруднику новый PIN';

  @override
  String staffDurationMin(String m) {
    return '$m мин';
  }

  @override
  String staffDurationHm(String h, String m) {
    return '$h ч $m мин';
  }

  @override
  String staffErrAlreadyClockedIn(String time) {
    return 'Приход уже отмечен в $time';
  }

  @override
  String get staffErrClockInFirst => 'Сначала отметьте приход';

  @override
  String get staffErrEndBeforeStart =>
      'Время ухода должно быть позже времени прихода';

  @override
  String get staffErrStartInFuture => 'Время прихода не может быть в будущем';

  @override
  String get staffErrEndInFuture => 'Время ухода не может быть в будущем';

  @override
  String get staffErrTooLong => 'Смена не может длиться больше 24 часов';

  @override
  String staffErrOverlap(String from, String to) {
    return 'Пересекается с другой записью ($from — $to)';
  }

  @override
  String get staffNow => 'сейчас';

  @override
  String get staffErrOpenExists => 'У сотрудника уже есть незавершённая запись';

  @override
  String get staffPermSell => 'Продажа (касса)';

  @override
  String get staffPermApplyDiscount => 'Ручные скидки';

  @override
  String get staffPermVoidSale => 'Аннулирование чеков';

  @override
  String get staffPermRefund => 'Возвраты';

  @override
  String get staffPermOpenCloseShift => 'Открытие/закрытие смены';

  @override
  String get staffPermCashInOut => 'Внесения и выплаты';

  @override
  String get staffPermViewProducts => 'Просмотр товаров';

  @override
  String get staffPermEditProducts => 'Редактирование товаров';

  @override
  String get staffPermEditPrices => 'Изменение цен';

  @override
  String get staffPermViewCost => 'Себестоимость и прибыль';

  @override
  String get staffPermStockOps => 'Складские операции';

  @override
  String get staffPermPurchasing => 'Закупки';

  @override
  String get staffPermViewCustomers => 'Просмотр клиентов';

  @override
  String get staffPermEditCustomers => 'Редактирование клиентов';

  @override
  String get staffPermManageDebts => 'Долги клиентов';

  @override
  String get staffPermManagePromotions => 'Акции и маркетинг';

  @override
  String get staffPermViewReports => 'Отчёты';

  @override
  String get staffPermViewAllShifts => 'Все смены';

  @override
  String get staffPermManageStaff => 'Управление сотрудниками';

  @override
  String get staffPermManageSettings => 'Настройки';

  @override
  String get staffPermViewAudit => 'Журнал действий';

  @override
  String get staffAuditAuthLogin => 'Вход в систему';

  @override
  String get staffAuditAuthFail => 'Неверный PIN';

  @override
  String get staffAuditAuthLogout => 'Выход из системы';

  @override
  String get staffAuditSaleDiscount => 'Скидка в чеке';

  @override
  String get staffAuditSaleReturn => 'Возврат';

  @override
  String get staffAuditSaleVoid => 'Аннулирование чека';

  @override
  String get staffAuditSaleCreate => 'Продажа';

  @override
  String get staffAuditShiftOpen => 'Открытие смены';

  @override
  String get staffAuditShiftClose => 'Закрытие смены';

  @override
  String get staffAuditCashPayIn => 'Внесение в кассу';

  @override
  String get staffAuditCashPayOut => 'Выплата из кассы';

  @override
  String get staffAuditCashExpense => 'Расход из кассы';

  @override
  String get staffAuditCashCollection => 'Инкассация';

  @override
  String get staffAuditStockReceive => 'Приход товара';

  @override
  String get staffAuditStockWriteoff => 'Списание товара';

  @override
  String get staffAuditStockAdjust => 'Корректировка остатка';

  @override
  String get staffAuditStockSet => 'Установка остатка';

  @override
  String get staffAuditUserCreate => 'Создан сотрудник';

  @override
  String get staffAuditUserUpdate => 'Изменены данные сотрудника';

  @override
  String get staffAuditUserRole => 'Изменена роль сотрудника';

  @override
  String get staffAuditUserPinChange => 'Смена PIN';

  @override
  String get staffAuditUserActivate => 'Сотрудник активирован';

  @override
  String get staffAuditUserDeactivate => 'Сотрудник деактивирован';

  @override
  String get staffAuditProductPrice => 'Изменение цены';

  @override
  String get staffAuditDebtPayment => 'Погашение долга';

  @override
  String get staffAuditBonusAdjust => 'Корректировка бонусов';

  @override
  String get staffAuditInventoryComplete => 'Инвентаризация проведена';

  @override
  String get staffAuditDiscountOverride => 'Скидка сверх лимита';

  @override
  String get staffAuditDiscountApprove => 'Скидка подтверждена менеджером';

  @override
  String get staffAuditAuthApproveFail => 'Неверный PIN подтверждения';

  @override
  String get staffAuditBackupAuto => 'Автоматическая резервная копия';

  @override
  String get staffAuditTimeClockIn => 'Приход на работу';

  @override
  String get staffAuditTimeClockOut => 'Уход с работы';

  @override
  String get staffAuditTimeAdd => 'Добавлена запись рабочего времени';

  @override
  String get staffAuditTimeEdit => 'Изменена запись рабочего времени';

  @override
  String get staffAuditTimeDelete => 'Удалена запись рабочего времени';

  @override
  String get staffAuditStockReceipt => 'Приход товара';

  @override
  String get staffAuditProductCreate => 'Создан товар';

  @override
  String get staffAuditProductUpdate => 'Изменён товар';

  @override
  String get staffAuditProductDelete => 'Удалён товар';

  @override
  String get staffAuditProductCost => 'Изменение себестоимости';

  @override
  String get staffAuditProductImport => 'Импорт товаров';

  @override
  String get staffAuditProductBulkPrice => 'Массовое изменение цен';

  @override
  String get staffAuditProductBulkCategory => 'Массовая смена категории';

  @override
  String get staffAuditCategoryDelete => 'Удалена категория';

  @override
  String get staffAuditCustomerCreate => 'Создан клиент';

  @override
  String get staffAuditCustomerDelete => 'Удалён клиент';

  @override
  String get staffAuditCustomerTerms => 'Изменены условия клиента';

  @override
  String get staffAuditSupplierPayment => 'Оплата поставщику';

  @override
  String get staffAuditSupplierDelete => 'Удалён поставщик';

  @override
  String get staffAuditPoOrdered => 'Заказ поставщику отправлен';

  @override
  String get staffAuditPoReceive => 'Приёмка заказа поставщика';

  @override
  String get staffAuditPromotionCreate => 'Создана акция';

  @override
  String get staffAuditPromotionUpdate => 'Изменена акция';

  @override
  String get staffAuditPromotionDelete => 'Удалена акция';

  @override
  String get staffAuditGiftCardIssue => 'Выпущен подарочный сертификат';

  @override
  String get staffAuditWarrantyCreate => 'Гарантийное обращение';

  @override
  String get staffAuditWarrantyStatus => 'Статус гарантийного обращения';

  @override
  String get staffAuditInventoryCreate => 'Начата инвентаризация';

  @override
  String get staffAuditInventoryCancel => 'Инвентаризация отменена';

  @override
  String get staffAuditPosPriceEdit => 'Изменение цены в чеке';

  @override
  String get staffAuditPosCartClear => 'Очистка чека';

  @override
  String get staffAuditSettingsChange => 'Изменены настройки';

  @override
  String get staffAuditRegisterDelete => 'Удалена касса';

  @override
  String get staffAuditRegisterBindDevice => 'Привязка устройства к кассе';

  @override
  String get staffAuditDataExport => 'Экспорт данных';

  @override
  String get staffAuditBackupCreate => 'Создана резервная копия';

  @override
  String get staffAuditBackupDelete => 'Удалена резервная копия';

  @override
  String get staffAuditBackupRestoreScheduled => 'Запланировано восстановление';

  @override
  String get staffAuditBackupRestoreCancelled => 'Восстановление отменено';

  @override
  String get staffAuditBackupRestoreApplied => 'Данные восстановлены из копии';

  @override
  String get staffGroupAuth => 'Вход';

  @override
  String get staffGroupSale => 'Продажи';

  @override
  String get staffGroupShift => 'Смены';

  @override
  String get staffGroupCash => 'Касса';

  @override
  String get staffGroupStock => 'Склад';

  @override
  String get staffGroupInventory => 'Инвентаризация';

  @override
  String get staffGroupUser => 'Сотрудники';

  @override
  String get staffGroupTime => 'Рабочее время';

  @override
  String get staffGroupProduct => 'Товары';

  @override
  String get staffGroupDebt => 'Долги';

  @override
  String get staffGroupBonus => 'Бонусы';

  @override
  String get staffGroupDiscount => 'Скидки';

  @override
  String get staffGroupPos => 'Касса (чек)';

  @override
  String get staffGroupCustomer => 'Клиенты';

  @override
  String get staffGroupSupplier => 'Поставщики';

  @override
  String get staffGroupPo => 'Закупки';

  @override
  String get staffGroupPromotion => 'Акции';

  @override
  String get staffGroupSettings => 'Настройки';

  @override
  String get staffGroupBackup => 'Резервные копии';

  @override
  String get staffDetailDiscount => 'скидка';

  @override
  String get staffDetailTotal => 'сумма';

  @override
  String get staffDetailOpening => 'размен';

  @override
  String get staffDetailExpected => 'ожидалось';

  @override
  String get staffDetailCounted => 'пересчитано';

  @override
  String get staffDetailManual => 'ручная скидка';

  @override
  String get staffDetailMethod => 'способ';

  @override
  String get staffMethodCash => 'наличные';

  @override
  String get staffMethodCard => 'карта';

  @override
  String get staffMethodDebt => 'в долг';

  @override
  String get staffMethodBonus => 'бонусы';

  @override
  String get staffMethodTransfer => 'перевод';

  @override
  String get staffMethodGiftCard => 'сертификат';

  @override
  String staffDetailPromos(String list) {
    return 'акции: $list';
  }

  @override
  String staffDetailReturnNo(String number) {
    return 'чек возврата №$number';
  }

  @override
  String get staffSearchHint => 'Имя или телефон';

  @override
  String get staffInactiveFilter => 'Неактивные';

  @override
  String get staffInactiveFilterTip => 'Показать деактивированных сотрудников';

  @override
  String get staffAddUser => 'Добавить сотрудника';

  @override
  String get staffEmpty => 'Сотрудников пока нет';

  @override
  String get staffNobodyFound => 'Никого не найдено';

  @override
  String get staffEmptyHint =>
      'Добавьте кассиров и менеджеров, чтобы они могли входить по PIN';

  @override
  String staffDeactivateTitle(String name) {
    return 'Деактивировать $name?';
  }

  @override
  String get staffDeactivateMessage =>
      'Сотрудник не сможет входить в систему, его открытая отметка рабочего времени будет закрыта. История продаж и смен сохранится. Активировать можно в любой момент.';

  @override
  String get staffDeactivate => 'Деактивировать';

  @override
  String staffDeactivated(String name) {
    return '$name деактивирован(а)';
  }

  @override
  String staffActivateTitle(String name) {
    return 'Активировать $name';
  }

  @override
  String get staffActivateMessage =>
      'Задайте новый PIN — старый мог быть выдан другому сотруднику.';

  @override
  String staffReactivated(String name) {
    return '$name снова активен(на)';
  }

  @override
  String get staffNeverLoggedIn => 'ещё не входил(а)';

  @override
  String staffLastLogin(String date) {
    return 'вход $date';
  }

  @override
  String get staffYou => 'Вы';

  @override
  String get staffInactiveChip => 'Неактивен';

  @override
  String get staffAtWork => 'На работе';

  @override
  String get staffTodayLower => 'сегодня';

  @override
  String get staffEditAction => 'Редактировать';

  @override
  String get staffActivate => 'Активировать';

  @override
  String get staffNewUser => 'Новый сотрудник';

  @override
  String staffUserTitle(String name) {
    return 'Сотрудник: $name';
  }

  @override
  String get staffDemoteTitle => 'Понизить собственную роль?';

  @override
  String staffDemoteMessage(String role) {
    return 'После сохранения у вас («$role») не будет доступа к разделу «Сотрудники». Вернуть права сможет только владелец или администратор.';
  }

  @override
  String get staffDemote => 'Понизить';

  @override
  String get staffUserAdded => 'Сотрудник добавлен';

  @override
  String get staffChangesSaved => 'Изменения сохранены';

  @override
  String get staffFrom0To100 => 'От 0 до 100';

  @override
  String get staffNameLabel => 'Имя *';

  @override
  String get staffOwnerRoleLocked =>
      'Изменить роль владельца может только владелец';

  @override
  String get staffRoleLabel => 'Роль *';

  @override
  String get staffPinSection => 'PIN для входа';

  @override
  String get staffResetPin => 'Сбросить PIN';

  @override
  String get staffResetPinHint => 'Сотрудник будет входить с новым PIN';

  @override
  String get staffPinLabel => 'PIN *';

  @override
  String get staffPinRepeatLabel => 'PIN ещё раз *';

  @override
  String get staffPinMismatch => 'PIN не совпадает';

  @override
  String get staffPinHint => '4–8 цифр, уникальный для каждого сотрудника';

  @override
  String get staffLimitsSection => 'Ограничения и мотивация';

  @override
  String get staffMaxDiscount => 'Макс. скидка';

  @override
  String get staffMaxDiscountHelper => 'без согласования';

  @override
  String get staffCommission => 'Комиссия';

  @override
  String get staffCommissionHelper => 'от чистой выручки';

  @override
  String get staffSalesPlan => 'План продаж на месяц';

  @override
  String get staffSalesPlanHelper => '0 или пусто — без плана';

  @override
  String get staffSaving => 'Сохранение…';

  @override
  String get staffEnterPin => 'Введите PIN';

  @override
  String get staffPinMin4 => 'Минимум 4 цифры';

  @override
  String get staffNewPin => 'Новый PIN';

  @override
  String get staffPin4to8 => 'От 4 до 8 цифр';

  @override
  String get staffRepeatPin => 'Повторите PIN';

  @override
  String get staffNoPlan => 'без плана';

  @override
  String get staffClockIn => 'Отметить начало работы';

  @override
  String staffClockedIn(String time) {
    return 'Начало работы отмечено в $time';
  }

  @override
  String get staffClockInShort => 'Начать работу';

  @override
  String get staffClockOutTitle => 'Отметить уход?';

  @override
  String staffClockOutMessage(String time, String duration) {
    return 'На работе с $time ($duration).';
  }

  @override
  String get staffClockOut => 'Отметить уход';

  @override
  String get staffClockedOut => 'Уход отмечен';

  @override
  String staffClockOutTip(String time) {
    return 'На работе с $time · отметить уход';
  }

  @override
  String staffAtWorkSince(String time) {
    return 'На работе с $time';
  }

  @override
  String staffClockOutShortDur(String duration) {
    return 'Уход · $duration';
  }

  @override
  String staffClockOutDur(String duration) {
    return 'Отметить уход · $duration';
  }

  @override
  String get staffThisWeek => 'Эта неделя';

  @override
  String get staffThisMonth => 'Этот месяц';

  @override
  String get staffLastMonth => 'Прошлый месяц';

  @override
  String get staffAllEmployees => 'Все сотрудники';

  @override
  String get staffEntryShort => 'Запись';

  @override
  String get staffAddEntry => 'Добавить запись';

  @override
  String get staffNoMarks => 'Нет отметок за период';

  @override
  String get staffNoMarksHint =>
      'Сотрудники отмечают приход и уход кнопкой «Отметить начало работы»';

  @override
  String get staffAtWorkLower => 'на работе';

  @override
  String get staffNewEntryTitle => 'Новая запись рабочего времени';

  @override
  String get staffEntryTitle => 'Запись рабочего времени';

  @override
  String get staffSelectEmployee => 'Выберите сотрудника';

  @override
  String get staffEntrySaved => 'Запись сохранена';

  @override
  String get staffDeleteEntryTitle => 'Удалить запись?';

  @override
  String get staffDeleteEntryMessage => 'Действие будет записано в журнал.';

  @override
  String get staffEntryDeleted => 'Запись удалена';

  @override
  String get staffEmployeeRequired => 'Сотрудник *';

  @override
  String get staffClockInField => 'Приход';

  @override
  String get staffClockOutField => 'Уход';

  @override
  String get staffStillAtWorkLower => 'ещё на работе';

  @override
  String get staffStillAtWork => 'Ещё на работе';

  @override
  String get staffEndBeforeStartShort => 'Уход раньше прихода';

  @override
  String staffDurationLabel(String duration) {
    return 'Длительность: $duration';
  }

  @override
  String get staffEntryNote => 'Комментарий (причина правки)';

  @override
  String get staffMonth1 => 'Январь';

  @override
  String get staffMonth2 => 'Февраль';

  @override
  String get staffMonth3 => 'Март';

  @override
  String get staffMonth4 => 'Апрель';

  @override
  String get staffMonth5 => 'Май';

  @override
  String get staffMonth6 => 'Июнь';

  @override
  String get staffMonth7 => 'Июль';

  @override
  String get staffMonth8 => 'Август';

  @override
  String get staffMonth9 => 'Сентябрь';

  @override
  String get staffMonth10 => 'Октябрь';

  @override
  String get staffMonth11 => 'Ноябрь';

  @override
  String get staffMonth12 => 'Декабрь';

  @override
  String get staffPrevMonth => 'Предыдущий месяц';

  @override
  String get staffNextMonth => 'Следующий месяц';

  @override
  String get staffCurrentMonth => 'Текущий';

  @override
  String get staffMotivationHint =>
      'Выручка продавца без аннулированных чеков, за вычетом возвратов, сделанных в этом месяце';

  @override
  String get staffNoSellers => 'Нет продавцов';

  @override
  String get staffNoSellersHint =>
      'Задайте сотрудникам план продаж и комиссию в карточке сотрудника';

  @override
  String get staffNetRevenue => 'Чистая выручка';

  @override
  String staffPlanValue(String amount) {
    return 'План $amount';
  }

  @override
  String get staffCommissionDue => 'Комиссия к выплате';

  @override
  String get staffRevenue => 'Выручка';

  @override
  String get staffRefunds => 'Возвраты';

  @override
  String get staffReceiptsLabel => 'Чеков';

  @override
  String get staffAvgCheck => 'Средний чек';

  @override
  String staffCommissionPct(String pct) {
    return 'Комиссия $pct%';
  }

  @override
  String staffPlanLeft(String done, String plan, String left) {
    return '$done из $plan · осталось $left';
  }

  @override
  String staffPlanDone(String done, String plan) {
    return '$done из $plan · план выполнен';
  }

  @override
  String get staffActionLabel => 'Действие';

  @override
  String get staffAllActions => 'Все действия';

  @override
  String get staffNoRecords => 'Записей не найдено';

  @override
  String get staffNoRecordsHint => 'Измените период или фильтры';

  @override
  String staffAuditLimit(String n) {
    return 'Показаны последние $n записей — уточните фильтр';
  }

  @override
  String get staffSystem => 'система';

  @override
  String get staffColRole => 'Роль';

  @override
  String get staffColNow => 'Сейчас';

  @override
  String get staffColLastLogin => 'Последний вход';

  @override
  String get staffColDetails => 'Детали';

  @override
  String get staffColSeller => 'Продавец';

  @override
  String get staffColPlan => 'План';

  @override
  String get staffColCompletion => 'Выполнение';

  @override
  String get staffPlanFactTitle => 'План и факт по продавцам';

  @override
  String staffLockedUntil(String time) {
    return 'Заблокирован до $time';
  }

  @override
  String get staffUnlock => 'Разблокировать';

  @override
  String staffUnlocked(String name) {
    return '$name: блокировка снята';
  }

  @override
  String get staffAuditProductBarcodeGenerate => 'Генерация штрихкодов';

  @override
  String get staffAuditSerialStatusChange => 'IMEI: изменение';

  @override
  String get staffAuditPosPrecheckPrint => 'Пречек';

  @override
  String get subscriptionTariffStart => 'Старт';

  @override
  String get subscriptionTariffBusiness => 'Бизнес';

  @override
  String get subscriptionTariffNetwork => 'Сеть';

  @override
  String get subscriptionTariffPilot => 'Пилот';

  @override
  String get subscriptionFeatureMobileStock => 'Склад на телефоне';

  @override
  String get subscriptionFeatureCrmLoyalty => 'Клиенты, бонусы и акции';

  @override
  String get subscriptionFeatureCredit => 'Продажа в долг';

  @override
  String get subscriptionFeatureReportsAdvanced => 'Расширенные отчёты';

  @override
  String get subscriptionFeaturePurchasing => 'Закупки у поставщиков';

  @override
  String get subscriptionFeatureWarranty => 'Гарантия и сервис';

  @override
  String get subscriptionFeatureMultiStore => 'Несколько магазинов';

  @override
  String get subscriptionLimitRegisters => 'Кассы (устройства)';

  @override
  String get subscriptionLimitStaff => 'Сотрудники';

  @override
  String get subscriptionStatusPilot => 'Пилот';

  @override
  String get subscriptionStatusTrial => 'Пробный период';

  @override
  String get subscriptionStatusActive => 'Активна';

  @override
  String get subscriptionStatusGrace => 'Льготный период';

  @override
  String get subscriptionStatusExpired => 'Истекла';

  @override
  String get subscriptionStatusBlocked => 'Заблокирован';

  @override
  String subscriptionDaysLeft(String days) {
    return 'Осталось $days дн.';
  }

  @override
  String get subscriptionLockedTitle => 'Недоступно в вашем тарифе';

  @override
  String subscriptionLockedMessage(
    String feature,
    String tariff,
    String current,
  ) {
    return '«$feature» доступно в тарифе «$tariff». Ваш тариф — «$current». Данные, созданные раньше, сохранены.';
  }

  @override
  String get subscriptionContactDefault =>
      'Чтобы подключить, обратитесь к администратору платформы DreamPOS.';

  @override
  String subscriptionContact(String contact) {
    return 'Чтобы подключить, обратитесь: $contact';
  }

  @override
  String subscriptionEndingSoon(String days) {
    return 'Подписка заканчивается через $days дн. Продлите её заранее: после окончания новые документы станут недоступны (данные сохранятся).';
  }

  @override
  String subscriptionTrialEnding(String days) {
    return 'Пробный период заканчивается через $days дн.';
  }

  @override
  String subscriptionGrace(String days) {
    return 'Оплата просрочена: льготный период — ещё $days дн. Затем новые документы станут недоступны (данные сохранятся).';
  }

  @override
  String get subscriptionExpired =>
      'Подписка истекла: новые документы (приёмка, инвентаризация, списания, цены) недоступны. Все данные сохранены, продажи работают.';

  @override
  String get subscriptionExpiredNoSelling =>
      'Подписка истекла: продажи и новые документы недоступны. Все данные сохранены и доступны для просмотра.';

  @override
  String subscriptionStale(String days) {
    return 'Подписку не удаётся проверить уже $days дн. — подключитесь к интернету и синхронизируйте.';
  }

  @override
  String get subscriptionErrReadOnly =>
      'Подписка истекла: новые документы этого вида недоступны. Данные сохранены; продлите подписку.';

  @override
  String get subscriptionErrSelling =>
      'Подписка истекла, и продажи для магазина приостановлены. Продлите подписку; данные сохранены.';

  @override
  String subscriptionErrFeature(String feature, String tariff) {
    return '«$feature» не входит в ваш тариф. Доступно в тарифе «$tariff».';
  }

  @override
  String get subscriptionPosBlockedTitle => 'Продажи приостановлены';

  @override
  String subscriptionStaffLimit(String limit) {
    return 'По тарифу можно не больше $limit активных сотрудников. Отключите неиспользуемых или смените тариф.';
  }

  @override
  String get subscriptionSettingsRow => 'Подписка';

  @override
  String subscriptionSettingsValue(String tariff, String status) {
    return '$tariff · $status';
  }

  @override
  String subscriptionUntil(String date) {
    return 'до $date';
  }

  @override
  String subscriptionNavLocked(String label) {
    return '$label — недоступно в тарифе';
  }

  @override
  String subscriptionErrFeatureDisabled(String feature) {
    return '«$feature» отключено администратором платформы для вашего магазина.';
  }

  @override
  String subscriptionDisabledForStore(String feature) {
    return '«$feature» входит в ваш тариф, но администратор платформы отключил эту функцию для вашего магазина. Данные, созданные раньше, сохранены.';
  }

  @override
  String get subscriptionLimitedNote =>
      'Новые записи недоступны; всё, что создано раньше, можно открыть и довести до конца (например, принять оплату долга).';

  @override
  String get subscriptionLicenceTitleNotConnected =>
      'Подключите магазин к DreamPOS';

  @override
  String get subscriptionLicenceMsgNotConnected =>
      'Магазин работает только подключённым к DreamPOS и подтверждённым владельцем платформы. Войдите в аккаунт и нажмите «Создать магазин в облаке» (или подключитесь к своему магазину).';

  @override
  String get subscriptionLicenceMsgNotConnectedCashier =>
      'Магазин не подключён к DreamPOS. Обратитесь к владельцу магазина.';

  @override
  String get subscriptionLicenceTitleUnchecked => 'Проверка магазина';

  @override
  String get subscriptionLicenceMsgUnchecked =>
      'Касса ещё не проверила магазин в DreamPOS. Подключите интернет и нажмите «Проверить сейчас».';

  @override
  String get subscriptionLicenceTitlePending => 'Магазин ожидает подтверждения';

  @override
  String subscriptionLicenceMsgPending(String store, String email) {
    return 'Владелец DreamPOS должен подтвердить магазин «$store». Сообщите ему e‑mail аккаунта: $email. После подтверждения продажи откроются сами.';
  }

  @override
  String get subscriptionLicenceTitleBlocked => 'Магазин заблокирован';

  @override
  String subscriptionLicenceMsgBlocked(String reason) {
    return 'Владелец DreamPOS заблокировал магазин. Причина: $reason';
  }

  @override
  String get subscriptionLicenceMsgBlockedNoReason =>
      'Владелец DreamPOS заблокировал магазин.';

  @override
  String get subscriptionLicenceTitleOffline => 'Нет связи с DreamPOS';

  @override
  String subscriptionLicenceMsgOffline(String days) {
    return 'Касса не проверяла магазин в DreamPOS больше $days дн. Подключите интернет и нажмите «Проверить сейчас»: продажи откроются после проверки.';
  }

  @override
  String get subscriptionLicenceTitleClockBack =>
      'Неверное время на устройстве';

  @override
  String get subscriptionLicenceMsgClockBack =>
      'Часы устройства переведены назад. Исправьте дату и время, подключите интернет и нажмите «Проверить сейчас».';

  @override
  String get subscriptionLicenceCheckNow => 'Проверить сейчас';

  @override
  String get subscriptionLicenceConnect => 'Подключить магазин';

  @override
  String get subscriptionLicenceStillAllowed =>
      'Данные, отчёты, возвраты и закрытие смены доступны.';

  @override
  String subscriptionLicenceOfflineWarning(String left) {
    return 'Нет связи с DreamPOS больше 2 дней: подключите интернет, иначе через $left дн. продажи остановятся.';
  }

  @override
  String subscriptionLicenceStripStopped(String reason) {
    return 'Продажи остановлены: $reason.';
  }

  @override
  String get subscriptionLicenceShortNotConnected =>
      'магазин не подключён к DreamPOS';

  @override
  String get subscriptionLicenceShortUnchecked =>
      'магазин ещё не проверен в DreamPOS';

  @override
  String get subscriptionLicenceShortPending =>
      'магазин ожидает подтверждения владельцем DreamPOS';

  @override
  String get subscriptionLicenceShortBlocked =>
      'магазин заблокирован владельцем DreamPOS';

  @override
  String get subscriptionLicenceShortOffline =>
      'нет связи с DreamPOS больше 3 дней';

  @override
  String get subscriptionLicenceShortClockBack =>
      'время на устройстве переведено назад';

  @override
  String get subscriptionLicenceChecked => 'Магазин проверен';

  @override
  String get subscriptionLicenceTitleSignIn => 'Войдите в аккаунт DreamPOS';

  @override
  String get subscriptionLicenceMsgSignIn =>
      'Касса не может проверить магазин: вход в аккаунт DreamPOS истёк. Нажмите «Подключить магазин» и войдите снова.';

  @override
  String get subscriptionLicenceMsgSignInCashier =>
      'Касса не может проверить магазин: вход в аккаунт DreamPOS истёк. Обратитесь к владельцу магазина.';

  @override
  String get subscriptionLicenceSetupAllowed =>
      'Пока магазин не подтверждён, можно заводить товары, цены и приёмку — продажи откроются после подтверждения. Данные, отчёты и закрытие смены доступны.';

  @override
  String get subscriptionFeaturePhoneShop => 'Магазин телефонов';

  @override
  String get syncErrNetwork =>
      'Нет связи с сервером синхронизации. Проверьте интернет.';

  @override
  String get syncErrAuth =>
      'Неверный email или пароль, либо сессия истекла. Войдите снова.';

  @override
  String get syncErrForbidden => 'Нет доступа к этому магазину.';

  @override
  String get syncErrEnvironmentMismatch =>
      'Демо-база может подключаться только к тестовому магазину.';

  @override
  String get syncErrNotEmpty =>
      'В этой базе уже есть данные (товары, продажи, клиенты). Подключить её к существующему магазину нельзя: две базы не объединяются. Используйте чистую установку.';

  @override
  String get syncErrServer => 'Ошибка сервера синхронизации.';

  @override
  String get syncErrNotConfigured => 'Синхронизация не настроена.';

  @override
  String get syncErrNotSignedIn => 'Сначала войдите в аккаунт синхронизации.';

  @override
  String get syncErrInvalidProject =>
      'Неверный ID проекта: только строчные латинские буквы, цифры и дефис, от 6 до 30 символов.';

  @override
  String get syncErrInvalidApiKey =>
      'Неверный Web API key. Скопируйте его заново из настроек проекта Firebase.';

  @override
  String get syncErrProjectMismatch =>
      'Web API key относится к другому проекту Firebase. Скопируйте ID проекта и Web API key из настроек одного и того же проекта.';

  @override
  String get syncErrSignInDisabled =>
      'В проекте Firebase не включён вход по email и паролю (Authentication › Sign-in method › Email/Password).';

  @override
  String get syncErrAccountDisabled =>
      'Этот аккаунт отключён в проекте Firebase.';

  @override
  String get syncErrTooManyAttempts =>
      'Слишком много попыток входа. Подождите несколько минут и попробуйте снова.';

  @override
  String get syncErrProtocol => 'Неожиданный ответ сервера синхронизации.';

  @override
  String get syncErrStoreNotFound => 'Магазин не найден.';

  @override
  String get syncErrAlreadyConnected =>
      'Эта база уже подключена к магазину. Сначала отключите синхронизацию.';

  @override
  String get syncPhaseOff => 'Выключена';

  @override
  String get syncPhaseIdle => 'Синхронизировано';

  @override
  String get syncPhaseSyncing => 'Синхронизация…';

  @override
  String get syncPhaseError => 'Ошибка синхронизации';

  @override
  String get syncPhaseOffline => 'Нет связи';

  @override
  String get syncEnvTest => 'Тестовый магазин';

  @override
  String get syncEnvProduction => 'Рабочий магазин';

  @override
  String syncConflictTitle(String subject) {
    return 'Конфликт синхронизации: $subject';
  }

  @override
  String syncConflictSubjectBarcode(String code) {
    return 'штрихкод $code';
  }

  @override
  String syncConflictSubjectCard(String code) {
    return 'карта клиента $code';
  }

  @override
  String syncConflictSubjectGiftCard(String code) {
    return 'сертификат $code';
  }

  @override
  String syncConflictSubjectStock(String name) {
    return 'остаток «$name»';
  }

  @override
  String syncConflictSubjectBonus(String name) {
    return 'бонусы «$name»';
  }

  @override
  String syncConflictBarcodeBody(String code, String winner, String loser) {
    return 'Штрихкод $code был назначен двум товарам на разных кассах. Он оставлен у товара «$winner», у товара «$loser» штрихкод очищен.';
  }

  @override
  String syncConflictCardBody(String code, String winner, String loser) {
    return 'Номер карты $code был назначен двум клиентам на разных кассах. Он оставлен у клиента «$winner», у клиента «$loser» номер карты очищен.';
  }

  @override
  String syncConflictGiftCodeBody(String code, String newCode) {
    return 'Код сертификата $code совпал на разных кассах. Дубликат заблокирован и получил код $newCode.';
  }

  @override
  String syncConflictStockBody(String name, String qty) {
    return 'Остаток товара «$name» стал отрицательным ($qty) после продаж на разных кассах. Проверьте остаток.';
  }

  @override
  String syncConflictGiftBalanceBody(String code, String amount) {
    return 'Сертификат $code списан на разных кассах больше номинала: баланс $amount.';
  }

  @override
  String syncConflictBonusBody(String name, String amount) {
    return 'Бонусы клиента «$name» стали отрицательными ($amount) после операций на разных кассах.';
  }

  @override
  String get syncSectionDesc =>
      'Несколько касс одного магазина работают с общими товарами, клиентами и продажами через облако. Без интернета касса продолжает работать, изменения отправятся при появлении связи.';

  @override
  String get syncUnavailable =>
      'В этой версии программы синхронизация недоступна.';

  @override
  String get syncOffTitle => 'Синхронизация выключена';

  @override
  String get syncOffMessage =>
      'Эта касса работает отдельно. Подключите её к магазину в облаке, чтобы все кассы видели общие данные.';

  @override
  String get syncConnect => 'Подключить';

  @override
  String get syncSyncNow => 'Синхронизировать сейчас';

  @override
  String get syncDisconnect => 'Отключить';

  @override
  String get syncSignInAgain => 'Войти снова';

  @override
  String get syncStoreLabel => 'Магазин';

  @override
  String get syncDeviceCode => 'Код кассы';

  @override
  String syncDeviceCodeExample(String example) {
    return 'номера чеков: $example';
  }

  @override
  String get syncPending => 'Ожидают отправки';

  @override
  String get syncLastSync => 'Последняя синхронизация';

  @override
  String get syncNever => 'ещё не было';

  @override
  String get syncAccount => 'Аккаунт';

  @override
  String syncNextRetry(String time) {
    return 'Следующая попытка в $time';
  }

  @override
  String syncDoneToast(String pushed, String pulled) {
    return 'Синхронизация завершена: отправлено $pushed, получено $pulled';
  }

  @override
  String get syncDisconnectTitle => 'Отключить синхронизацию?';

  @override
  String syncDisconnectMessage(String store) {
    return 'Касса перестанет обмениваться данными с магазином «$store». Все данные на этой кассе сохранятся, номера чеков останутся уникальными. Подключиться снова можно в любой момент.';
  }

  @override
  String get syncDisconnectedToast =>
      'Синхронизация отключена. Данные на кассе сохранены.';

  @override
  String get syncConnectTitle => 'Подключение к облаку';

  @override
  String get syncSignInIntro =>
      'Введите ID проекта Firebase, Web API key и данные аккаунта владельца магазина.';

  @override
  String get syncProjectId => 'ID проекта Firebase *';

  @override
  String get syncProjectIdHint => 'например, dreampos-1a2b3';

  @override
  String get syncProjectIdHelp =>
      'Firebase › Настройки проекта › Общие › ID проекта';

  @override
  String get syncApiKey => 'Web API key *';

  @override
  String get syncApiKeyHelp => 'Там же: Web API key (начинается с AIza)';

  @override
  String get syncEmail => 'Email *';

  @override
  String get syncPassword => 'Пароль *';

  @override
  String get syncPasswordShow => 'Показать пароль';

  @override
  String get syncPasswordHide => 'Скрыть пароль';

  @override
  String get syncPasswordNote => 'Пароль не сохраняется на кассе.';

  @override
  String get syncSignIn => 'Войти';

  @override
  String get syncInvalidEmail => 'Неверный email';

  @override
  String syncSignedInAs(String email) {
    return 'Вход выполнен: $email';
  }

  @override
  String get syncChooseAction => 'Что сделать с этой кассой?';

  @override
  String get syncCreateStore => 'Создать магазин в облаке';

  @override
  String get syncCreateStoreHint =>
      'Эта касса станет первой. Все её данные будут загружены в облако.';

  @override
  String get syncJoinStore => 'Подключить к существующему';

  @override
  String get syncJoinStoreHint =>
      'Данные магазина будут загружены на эту кассу. Только для пустой базы.';

  @override
  String get syncStoreName => 'Название магазина *';

  @override
  String get syncEnvironment => 'Тип магазина';

  @override
  String get syncEnvTestHint =>
      'Для обучения и проверки. Демо-база может подключаться только сюда.';

  @override
  String get syncEnvProductionHint =>
      'Для реальной работы. Тип нельзя изменить позже.';

  @override
  String get syncEnvProductionDemo => 'Недоступно для демо-базы';

  @override
  String get syncCreateAndUpload => 'Создать и загрузить';

  @override
  String get syncChooseStore => 'Выберите магазин';

  @override
  String get syncNoStores =>
      'У этого аккаунта нет магазинов. Создайте магазин на первой кассе или попросите владельца добавить вас.';

  @override
  String get syncUploading => 'Загружаем данные в облако…';

  @override
  String get syncDownloading => 'Загружаем данные магазина…';

  @override
  String syncConnectedToast(String store, String code) {
    return 'Касса подключена к магазину «$store». Код кассы: $code';
  }

  @override
  String get syncIntegrityTitle => 'Проверка целостности';

  @override
  String get syncIntegrityDesc =>
      'Сверяет остатки, долги, бонусы и балансы с журналами движений. Ничего не меняет.';

  @override
  String get syncIntegrityRun => 'Проверить';

  @override
  String get syncIntegrityNotRun => 'Проверка ещё не запускалась.';

  @override
  String get syncIntegrityOk =>
      'Расхождений нет: все остатки и балансы совпадают с журналами.';

  @override
  String syncIntegrityFound(String count) {
    return 'Найдено расхождений: $count';
  }

  @override
  String syncIntegrityValues(String cached, String derived) {
    return 'сохранено $cached · по журналу $derived';
  }

  @override
  String get syncCacheStock => 'Остаток товара';

  @override
  String get syncCacheDebt => 'Долг клиента';

  @override
  String get syncCacheBonus => 'Бонусы клиента';

  @override
  String get syncCacheSupplierBalance => 'Баланс поставщика';

  @override
  String get syncCacheGiftBalance => 'Баланс сертификата';

  @override
  String get syncCacheGiftStatus => 'Статус сертификата';

  @override
  String get syncCachePoPaid => 'Оплачено по заказу';

  @override
  String get syncCachePoReceived => 'Получено по позиции заказа';

  @override
  String get syncCacheSaleRefunded => 'Возвращено по чеку';

  @override
  String get syncCacheSaleStatus => 'Статус чека';

  @override
  String get syncCacheReturnedQty => 'Возвращено по позиции чека';

  @override
  String get syncConflictsTitle => 'Конфликты синхронизации';

  @override
  String get syncConflictsSubtitle =>
      'Что пришлось решить автоматически при обмене данными между кассами';

  @override
  String get syncConflictsEmpty => 'Конфликтов нет';

  @override
  String get syncConflictsShowResolved => 'Показать просмотренные';

  @override
  String get syncConflictsMarkAll => 'Отметить все просмотренными';

  @override
  String get syncConflictMarkRead => 'Отметить просмотренным';

  @override
  String get syncConflictKindBarcode => 'Совпадение штрихкода';

  @override
  String get syncConflictKindCard => 'Совпадение номера карты';

  @override
  String get syncConflictKindGiftCode => 'Совпадение кода сертификата';

  @override
  String get syncConflictKindStock => 'Отрицательный остаток';

  @override
  String get syncConflictKindGiftBalance => 'Отрицательный баланс сертификата';

  @override
  String get syncConflictKindBonus => 'Отрицательные бонусы';

  @override
  String get syncConflictKindNormalize => 'Выравнивание при обновлении';

  @override
  String get syncConflictKindOther => 'Конфликт';

  @override
  String syncIndicatorTooltip(String state, String count) {
    return '$state. Ожидают отправки: $count. Нажмите, чтобы синхронизировать.';
  }

  @override
  String syncSubjectReceipt(String number) {
    return 'Чек №$number';
  }

  @override
  String syncSubjectOrder(String number) {
    return 'Заказ №$number';
  }

  @override
  String get syncErrTestData =>
      'Эта база была подключена к тестовому магазину и может содержать тестовые данные других касс. Создать из неё рабочий магазин нельзя: используйте базу без тестовых данных.';

  @override
  String syncConflictSubjectSale(String number) {
    return 'чек №$number';
  }

  @override
  String syncConflictSubjectDocNumber(String number) {
    return 'номер документа $number';
  }

  @override
  String get syncConflictSubjectDevice => 'код кассы';

  @override
  String syncConflictNumberBody(String number, String newNumber) {
    return 'Номер $number оказался у двух разных документов (например, после восстановления резервной копии на подключённой кассе). Более новый документ получил номер $newNumber.';
  }

  @override
  String syncConflictVoidReturnBody(String number, String amount) {
    return 'Чек №$number аннулирован на одной кассе, а на другой по нему оформлен возврат на $amount. Деньги и товар учтены дважды: проверьте кассу и остатки.';
  }

  @override
  String syncConflictOverReturnBody(
    String number,
    String refunded,
    String total,
  ) {
    return 'По чеку №$number на разных кассах вернули больше, чем было продано: возвраты на $refunded при сумме чека $total. Проверьте кассу и остатки.';
  }

  @override
  String syncConflictIdentityBody(String oldCode, String newCode) {
    return 'Эта база оказалась копией кассы $oldCode, которая продолжала работать (восстановлена резервная копия или база скопирована на другой компьютер). Данные, которых не было в копии, загружены из облака, а касса получила новый код $newCode, чтобы номера документов не повторялись.';
  }

  @override
  String get syncConflictKindNumber => 'Совпадение номера документа';

  @override
  String get syncConflictKindVoidReturn => 'Возврат по аннулированному чеку';

  @override
  String get syncConflictKindOverReturn => 'Возврат больше продажи';

  @override
  String get syncConflictKindIdentity => 'Копия базы кассы';

  @override
  String get syncConflictKindDoubleVoid => 'Двойное аннулирование сертификата';

  @override
  String syncConflictDoubleVoidBody(
    String code,
    String number,
    String amount,
    String shift,
  ) {
    return 'Продажа сертификата $code (№$number) аннулирована на двух кассах, и деньги ($amount) вернули дважды. Учтено одно аннулирование: в отчёте смены №$shift этого возврата нет. Проверьте кассу.';
  }

  @override
  String get syncConflictKindVoidRedeem => 'Оплата аннулированным сертификатом';

  @override
  String syncConflictVoidRedeemBody(String code, String amount) {
    return 'Сертификат $code аннулирован на одной кассе (деньги возвращены), а на другой им оплатили $amount. Сумма учтена дважды: проверьте кассу.';
  }

  @override
  String syncJoinRejoinHint(String name) {
    return 'В базе уже есть данные, поэтому подключиться можно только к магазину «$name», от которого эта касса была отключена.';
  }

  @override
  String get syncConflictKindJoinUsers => 'Сотрудники этой кассы отключены';

  @override
  String get syncConflictSubjectJoinUsers => 'сотрудники этой кассы';

  @override
  String syncConflictJoinUsersBody(String names) {
    return 'При подключении к магазину сотрудники, созданные на этой кассе до подключения, отключены: $names. Их PIN-коды могли совпасть с PIN-кодами сотрудников магазина. Входите PIN-кодами сотрудников магазина; нужного сотрудника можно включить заново с новым PIN-кодом.';
  }

  @override
  String get syncConflictKindRejected => 'Изменение из облака пропущено';

  @override
  String syncConflictRejectedBody(String entity, String id) {
    return 'Изменение записи $entity ($id) пришло из облака повреждённым или от несовместимой версии программы, поэтому оно пропущено. Остальные данные синхронизируются как обычно. Проверьте, что на всех кассах установлена одна версия DreamPOS.';
  }

  @override
  String get syncConflictKindPhoto => 'Фото товара не синхронизировано';

  @override
  String syncConflictSubjectPhoto(String name) {
    return 'фото «$name»';
  }

  @override
  String syncConflictPhotoRejectedBody(String name) {
    return 'Фото товара «$name» пришло из облака повреждённым или от несовместимой версии программы, поэтому оно пропущено: на этой кассе осталось прежнее фото. Остальные данные синхронизируются как обычно.';
  }

  @override
  String syncConflictPhotoNotSentBody(String name) {
    return 'Фото товара «$name» не удалось подготовить к отправке (файл повреждён или не читается), поэтому на другие кассы оно не отправлено. Выберите фото товара заново.';
  }

  @override
  String syncConflictPhotoNotSavedBody(String name) {
    return 'Фото товара «$name» пришло из облака, но на этой кассе его не удалось записать (файл занят другой программой или только для чтения, либо нет места), поэтому здесь осталось прежнее фото. Остальные данные синхронизируются как обычно.';
  }

  @override
  String get syncErrEmailExists =>
      'Аккаунт с этим email уже есть. Войдите с ним («Войти») или укажите другой email.';

  @override
  String get syncErrWeakPassword =>
      'Облако не приняло пароль: он слишком простой. Придумайте пароль длиннее (не менее 8 символов, буквы и цифры).';

  @override
  String get syncErrInvalidEmail =>
      'Облако не приняло этот email. Проверьте адрес.';

  @override
  String get syncErrSignUpDisabled =>
      'В проекте Firebase отключена регистрация новых аккаунтов (Authentication › Settings › User actions › Enable create (sign-up)). Создайте аккаунт в консоли Firebase (Authentication › Users › Add user) и войдите с ним или временно включите регистрацию.';

  @override
  String get syncErrSignUpTooManyAttempts =>
      'Слишком много попыток регистрации с этого устройства. Подождите несколько минут и попробуйте снова.';

  @override
  String get syncAuthModeSignIn => 'Войти';

  @override
  String get syncAuthModeSignUp => 'Создать аккаунт владельца';

  @override
  String get syncSignUpIntro =>
      'В вашем проекте Firebase будет создан новый аккаунт владельца магазина. Затем вы создадите магазин в облаке или подключитесь к существующему.';

  @override
  String get syncPasswordNewHelp =>
      'Не менее 8 символов. Пароль не сохраняется на кассе.';

  @override
  String get syncPasswordRepeat => 'Повторите пароль *';

  @override
  String get syncPasswordTooShort => 'Не менее 8 символов';

  @override
  String get syncPasswordMismatch => 'Пароли не совпадают';

  @override
  String get syncSignUpSubmit => 'Создать аккаунт';

  @override
  String get syncNoAccountSignUp => 'Нет аккаунта? Зарегистрироваться';

  @override
  String get syncHaveAccountSignIn => 'Уже есть аккаунт? Войти';

  @override
  String syncAccountCreated(String email) {
    return 'Аккаунт создан: $email';
  }

  @override
  String get syncNewAccountNoStores =>
      'У нового аккаунта пока нет магазинов. Нажмите «Создать новый магазин», настройте его, затем в разделе Настройки › Синхронизация войдите этим аккаунтом и выберите «Создать магазин в облаке».';

  @override
  String get syncErrPasswordPolicy =>
      'Пароль не подходит под требования к паролям вашего проекта Firebase (Authentication › Settings › Password policy): например, нужны заглавные буквы, цифры или символы. Придумайте пароль, который им соответствует.';

  @override
  String get syncSignUpDisableHint =>
      'Аккаунт владельца создан. Теперь закройте самостоятельную регистрацию в консоли Firebase: Authentication › Settings › User actions — снимите «Enable create (sign-up)». Иначе любой, кто знает Web API key, сможет заводить аккаунты.';

  @override
  String get syncSignInWithThisEmail => 'Войти с этим email';

  @override
  String get syncErrStoreBlocked =>
      'Магазин заблокирован администратором платформы. Синхронизация остановлена, работа на этой кассе продолжается без облака. Обратитесь в поддержку DreamPOS.';

  @override
  String get syncErrAccountBlocked =>
      'Аккаунт заблокирован администратором платформы. Синхронизация остановлена, работа на этой кассе продолжается без облака. Обратитесь в поддержку DreamPOS.';

  @override
  String get syncErrPlatformCodeInvalid => 'Неверный код владельца платформы.';

  @override
  String get syncErrPlatformClaimed => 'У платформы уже есть владелец.';

  @override
  String get syncErrNotPlatformAdmin =>
      'Нет доступа: этот аккаунт не администратор платформы.';

  @override
  String get syncErrProfileNotFound =>
      'Аккаунт с этим email не найден. Пользователь должен хотя бы раз войти в облако DreamPOS этим email.';

  @override
  String get syncErrPlatformSelf =>
      'Это действие нельзя применить к своему аккаунту.';

  @override
  String get syncErrPlatformAdminProtected =>
      'Администратора платформы нельзя заблокировать.';

  @override
  String get syncErrProfileUnverified =>
      'Этот аккаунт не подтвердил свой email. Пусть владелец аккаунта войдёт в «Платформа DreamPOS», отправит себе письмо для подтверждения и откроет ссылку из него.';

  @override
  String get syncErrProfileAmbiguous =>
      'Этот email записан у нескольких облачных аккаунтов, выбрать один нельзя. Пусть владелец нужного аккаунта ещё раз войдёт в DreamPOS (данные обновятся), затем повторите.';

  @override
  String get syncErrProfileBlocked =>
      'Аккаунт заблокирован. Сначала разблокируйте его в разделе «Пользователи».';

  @override
  String get syncEndpointFromBuild => 'Задан в этой сборке DreamPOS';

  @override
  String get syncErrMigrated =>
      'Магазин переведён на новую версию — обновите DreamPOS';

  @override
  String get syncConflictKindClockSkew => 'Часы кассы';

  @override
  String syncConflictClockSkewBody(
    String minutes,
    String server,
    String local,
  ) {
    return 'Часы кассы расходятся с сервером на $minutes мин (сервер: $server, касса: $local). Проверьте дату, время и часовой пояс компьютера.';
  }

  @override
  String syncClockSkew(String minutes) {
    return 'Часы кассы расходятся с сервером на $minutes мин. Проверьте дату, время и часовой пояс компьютера.';
  }

  @override
  String get syncErrTariffRegisters =>
      'Тариф магазина не позволяет подключить ещё одну кассу. Отключите неиспользуемую кассу или обратитесь к администратору платформы.';

  @override
  String get syncDisconnectStopsSelling =>
      'Касса перестанет продавать, пока магазин снова не подключат к DreamPOS.';

  @override
  String get syncConflictKindImeiDoubleSale => 'IMEI продан дважды';

  @override
  String get syncConflictKindImeiDoubleReceipt => 'IMEI оприходован дважды';

  @override
  String syncConflictSubjectImei(String imei) {
    return 'IMEI $imei';
  }

  @override
  String syncConflictImeiDoubleSaleBody(String name, String imei) {
    return 'Телефон «$name» с IMEI $imei продан на двух кассах без связи. Проверьте чеки и оформите возврат лишней продажи.';
  }

  @override
  String syncConflictImeiDoubleReceiptBody(String name, String imei) {
    return 'Телефон «$name» с IMEI $imei оприходован на двух кассах без связи: остаток больше на 1. Сторнируйте лишний приход.';
  }

  @override
  String get warrantyTitle => 'Гарантия';

  @override
  String get warrantySubtitle => 'Гарантийные и сервисные заявки';

  @override
  String get warrantyStatusReceived => 'Принят';

  @override
  String get warrantyStatusInRepair => 'В ремонте';

  @override
  String get warrantyStatusReplaced => 'Замена';

  @override
  String get warrantyStatusRefunded => 'Возврат денег';

  @override
  String get warrantyStatusRejected => 'Отказ';

  @override
  String get warrantyStatusReturned => 'Выдан клиенту';

  @override
  String get warrantyActionInRepair => 'Передать в ремонт';

  @override
  String get warrantyActionReplace => 'Заменить товар';

  @override
  String get warrantyActionRefund => 'Вернуть деньги';

  @override
  String get warrantyActionReject => 'Отказать';

  @override
  String get warrantyActionReturn => 'Выдать клиенту';

  @override
  String get warrantyGroupOpen => 'В работе';

  @override
  String get warrantyGroupResolved => 'Решены';

  @override
  String get warrantyGroupClosed => 'Выданы';

  @override
  String get warrantyNotSet => 'не установлена';

  @override
  String warrantyActUntilActive(String date) {
    return 'до $date (действует)';
  }

  @override
  String warrantyActUntilExpired(String date) {
    return 'до $date (истекла)';
  }

  @override
  String get warrantyActTitle =>
      'АКТ ПРИЁМА ТОВАРА НА ГАРАНТИЙНОЕ ОБСЛУЖИВАНИЕ';

  @override
  String warrantyActNumber(String number, String date) {
    return '№$number от $date';
  }

  @override
  String get warrantySerialNumber => 'Серийный номер';

  @override
  String get warrantyActPurchaseDoc => 'Документ покупки';

  @override
  String get warrantyActNotPresented => 'не предъявлен';

  @override
  String warrantyReceiptRef(String number, String date) {
    return 'чек №$number от $date';
  }

  @override
  String get warrantyWarranty => 'Гарантия';

  @override
  String get warrantyActProblem => 'Заявленная неисправность';

  @override
  String get warrantyActCompleteness => 'Комплектность и внешний вид';

  @override
  String get warrantyResolution => 'Решение';

  @override
  String get warrantyActTerms =>
      'Срок рассмотрения заявки — в соответствии с законодательством о защите прав потребителей. Товар выдаётся при предъявлении настоящего акта.';

  @override
  String get warrantyActHandedBy => 'Сдал (клиент):';

  @override
  String get warrantyActReceivedBy => 'Принял (сотрудник):';

  @override
  String warrantyActJobName(String number) {
    return 'Гарантия $number';
  }

  @override
  String warrantyClaimAccepted(String number) {
    return 'Заявка №$number принята';
  }

  @override
  String get warrantyPrintActQuestion =>
      'Распечатать акт приёма для подписи клиента?';

  @override
  String get warrantyPrintAct => 'Печать акта';

  @override
  String get warrantySearchHintWide =>
      'Номер заявки или чека, клиент, серийный номер, товар';

  @override
  String get warrantySearchHint => 'Заявка, чек, клиент, S/N, товар';

  @override
  String get warrantyNewClaim => 'Новая заявка';

  @override
  String get warrantyClaimFab => 'Заявка';

  @override
  String get warrantySelectClaim => 'Выберите заявку';

  @override
  String get warrantySelectClaimHint =>
      'Карточка заявки, смена статуса и печать акта';

  @override
  String get warrantyEmptyTitle => 'Заявок пока нет';

  @override
  String get warrantyEmptyFiltered =>
      'Измените поиск или выберите другой статус';

  @override
  String get warrantyEmptyHint =>
      'Примите товар на гарантию по номеру чека или вручную';

  @override
  String get warrantyShowMore => 'Показать ещё';

  @override
  String get warrantyNoProduct => 'товар не указан';

  @override
  String warrantyReceiptShort(String number) {
    return 'чек №$number';
  }

  @override
  String warrantyDaysShort(String days) {
    return '$days дн.';
  }

  @override
  String get warrantyClaimTitle => 'Гарантийная заявка';

  @override
  String get warrantyClaimNotFound => 'Заявка не найдена';

  @override
  String warrantyClaimNumber(String number) {
    return 'Заявка №$number';
  }

  @override
  String warrantyAcceptedAt(String date) {
    return 'принята $date';
  }

  @override
  String get warrantyActButton => 'Акт приёма';

  @override
  String get warrantyProductName => 'Наименование';

  @override
  String get warrantyPurchase => 'Покупка';

  @override
  String get warrantyNoReceipt => 'без чека';

  @override
  String get warrantyOpenReceipt => 'Открыть чек';

  @override
  String warrantyUntil(String date) {
    return 'до $date';
  }

  @override
  String warrantyExpiredOn(String date) {
    return 'истекла $date';
  }

  @override
  String get warrantyNotSpecified => 'не указан';

  @override
  String get warrantyProblem => 'Неисправность';

  @override
  String get warrantyHistory => 'История';

  @override
  String get warrantyHistoryCreated => 'Заявка принята';

  @override
  String warrantyStatusChanged(String status) {
    return 'Статус: $status';
  }

  @override
  String warrantyStatusChangedWriteOff(String status) {
    return 'Статус: $status · 1 ед. списана';
  }

  @override
  String get warrantyRefundTitle => 'Оформите возврат денег';

  @override
  String get warrantyRefundMessage =>
      'Деньги возвращаются только через возврат по чеку в разделе «Чеки» — так касса, склад и отчёты останутся верными. Перейти к оформлению?';

  @override
  String get warrantyOpenReceipts => 'Открыть «Чеки»';

  @override
  String warrantyOpenReceiptNumber(String number) {
    return 'Открыть чек №$number';
  }

  @override
  String get warrantyRefundHint =>
      'Решение — возврат денег. Оформите возврат по чеку (без возврата на склад).';

  @override
  String get warrantyToReceipt => 'К чеку';

  @override
  String get warrantyHintInRepair => 'Сервисный центр, ориентировочный срок';

  @override
  String get warrantyHintReplaced => 'Например: заменён на новый, серийный № …';

  @override
  String get warrantyHintRefunded =>
      'Например: дефект подтверждён, возврат денег';

  @override
  String get warrantyHintRejected =>
      'Причина отказа: следы удара, вскрытие, нарушение условий…';

  @override
  String get warrantyHintReturned => 'Кому и когда выдано';

  @override
  String warrantyTransition(String number, String from, String to) {
    return 'Заявка №$number: $from → $to';
  }

  @override
  String get warrantyResolutionRequired => 'Решение *';

  @override
  String get warrantyEnterResolution => 'Укажите решение';

  @override
  String get warrantyWriteOffOne => 'Списать 1 ед. со склада';

  @override
  String get warrantyWriteOffHint =>
      'Причина: «Гарантийная замена» — выданный клиенту товар уйдёт из остатка';

  @override
  String get warrantyWriteOffUnavailable =>
      'Недоступно: нет прав на складские операции или не указан товар';

  @override
  String get warrantyRefundNote =>
      'Статус не двигает деньги. После сохранения оформите возврат по чеку в разделе «Чеки».';

  @override
  String get warrantyNewClaimTitle => 'Новая гарантийная заявка';

  @override
  String get warrantyEnterReceiptDigits => 'Введите номер чека цифрами';

  @override
  String warrantyReceiptNotFound(String number) {
    return 'Чек №$number не найден';
  }

  @override
  String get warrantyBlockVoided => 'чек аннулирован';

  @override
  String get warrantyBlockReturned => 'товар возвращён';

  @override
  String get warrantyExpiredTitle => 'Гарантия истекла';

  @override
  String get warrantyNotSetTitle => 'Гарантия не установлена';

  @override
  String get warrantyPaidRepairQuestion =>
      'Заявку можно принять как платный ремонт или на экспертизу. Принять?';

  @override
  String get warrantyAccept => 'Принять';

  @override
  String get warrantyDuplicateTitle => 'Уже есть открытая заявка';

  @override
  String warrantyDuplicateMessage(String number, String status) {
    return 'По этому товару из чека уже принята заявка №$number ($status). Создать ещё одну?';
  }

  @override
  String get warrantyFindReceiptAndItem =>
      'Найдите чек и выберите товар из него';

  @override
  String get warrantySelectProduct => 'Выберите товар';

  @override
  String get warrantyByReceipt => 'По чеку';

  @override
  String get warrantyWithoutReceipt => 'Без чека';

  @override
  String get warrantySerialImei => 'Серийный номер / IMEI';

  @override
  String get warrantyProblemLabel => 'Описание неисправности *';

  @override
  String get warrantyProblemHint =>
      'Что не работает, когда проявилось, внешний вид, комплектность';

  @override
  String get warrantyDescribeProblem => 'Опишите неисправность';

  @override
  String get warrantySubmit => 'Принять заявку';

  @override
  String get warrantyReceiptNumber => 'Номер чека';

  @override
  String get warrantyFind => 'Найти';

  @override
  String warrantyReceiptPickItem(String number, String date) {
    return 'Чек №$number от $date — выберите товар';
  }

  @override
  String get warrantyReceiptVoided =>
      'Чек аннулирован — принять товар по нему нельзя. Используйте режим «Без чека».';

  @override
  String get warrantyNoWarranty => 'без гарантии';

  @override
  String warrantyChipUntil(String date) {
    return 'гарантия до $date';
  }

  @override
  String warrantyChipExpired(String date) {
    return 'гарантия истекла $date';
  }

  @override
  String warrantyBannerActive(String date) {
    return 'На гарантии до $date';
  }

  @override
  String warrantyBannerExpired(String date) {
    return 'Гарантия истекла $date. Заявку можно принять как платный ремонт.';
  }

  @override
  String get warrantyBannerNone => 'На этот товар гарантия не установлена';

  @override
  String get warrantySelectProductRequired => 'Выберите товар *';

  @override
  String get warrantyRequiredNoReceipt => 'Обязательно для заявки без чека';

  @override
  String get warrantyManualHint =>
      'Для товара без чека или проданного вне системы';

  @override
  String get warrantyCustomerOptional => 'Клиент (необязательно)';

  @override
  String get warrantyCustomerHint => 'Нужен для связи о готовности';

  @override
  String get warrantyRemoveCustomer => 'Убрать клиента';

  @override
  String get warrantyReceiptLineNotFound => 'Позиция чека не найдена';

  @override
  String warrantyCannotTransition(String from, String to) {
    return 'Нельзя перевести заявку из «$from» в «$to»';
  }

  @override
  String get warrantyEnterClaimResolution => 'Укажите решение по заявке';

  @override
  String get warrantyWriteOffOnlyReplace =>
      'Списание возможно только при замене';

  @override
  String get warrantyNoProductInClaim => 'В заявке не указан товар';

  @override
  String get warrantyStockUnavailable => 'Склад недоступен';

  @override
  String get warrantyChangedByOther =>
      'Заявка уже изменена другим пользователем';

  @override
  String get warrantyStepAccepted => 'Принята';

  @override
  String get warrantyStepDecision => 'Решение';

  @override
  String get warrantyStepIssued => 'Выдана клиенту';

  @override
  String warrantyReplaceNoStock(String qty) {
    return 'Нет товара для замены: остаток $qty';
  }

  @override
  String get warrantyReplaceUntracked =>
      'Товар без учёта остатков нельзя выдать на замену';

  @override
  String warrantyReplaceWillWriteOff(String qty) {
    return 'Будет списана 1 ед. со склада (остаток $qty)';
  }

  @override
  String get warrantyReplaceNeedsStockRight =>
      'Для замены нужно право «Склад»: единица списывается со склада';

  @override
  String get webReload => 'Обновить страницу';

  @override
  String get webChooseFile => 'Выбрать файл…';

  @override
  String get webDownload => 'Скачать';

  @override
  String get webAllFiles => 'Все файлы';

  @override
  String get webFileDownloadedTitle => 'Файл скачан';

  @override
  String webFileDownloaded(String name) {
    return 'Файл «$name» скачан в папку «Загрузки» браузера.';
  }

  @override
  String get webDownloadedAs => 'Файл скачан в папку «Загрузки» браузера:';

  @override
  String get webCameraHelp => 'Как разрешить камеру';

  @override
  String get webCameraHelpTitle => 'Доступ к камере';

  @override
  String get webCameraHelpIos =>
      'На iPhone: нажмите «аА» слева в адресной строке → «Настройки веб-сайта» → «Камера» → «Разрешить». Или откройте Настройки → Safari → Камера. Затем вернитесь и нажмите «Повторить».';

  @override
  String get webCameraHelpOther =>
      'Нажмите значок слева от адреса сайта → «Разрешения» (или «Настройки сайтов») → «Камера» → «Разрешить». Затем нажмите «Повторить».';

  @override
  String get webScanNoDecoder =>
      'Этот браузер не умеет распознавать штрихкоды с камеры. Введите код вручную или используйте сканер штрихкодов.';

  @override
  String get webScanManualApply => 'Ввести';

  @override
  String get webBackupDesc =>
      'В браузере данные хранятся в памяти этого сайта. Регулярно скачивайте копию и подключите облачную синхронизацию — тогда данные не пропадут при очистке браузера.';

  @override
  String get webBackupDownload => 'Скачать копию';

  @override
  String get webBackupFiles => 'Копии DreamPOS';

  @override
  String get webBackupNoAuto =>
      'Автоматическая ежедневная копия в браузере невозможна: сайт не может сам сохранять файлы на компьютер. Данные защищает облачная синхронизация, а копию скачивайте вручную.';

  @override
  String get webRestoreFromFile => 'Восстановить из файла';

  @override
  String get webRestoreFromFileHint =>
      'Файл .sqlite — копия, скачанная из браузера или сделанная на кассе Windows.';

  @override
  String webRestoreNewer(String name) {
    return 'Копия «$name» сделана более новой версией DreamPOS. Обновите страницу и попробуйте снова.';
  }

  @override
  String webRestoreConfirm(String name) {
    return 'Все текущие данные в этом браузере будут заменены данными из «$name». Текущие данные сохранятся как «копия до восстановления». После этого страница перезагрузится.';
  }

  @override
  String get webRestorePending =>
      'Восстановление из файла подготовлено и будет выполнено при следующей загрузке страницы.';

  @override
  String get webRestoreReloadTitle => 'Нужно обновить страницу';

  @override
  String get webRestoreReloadMessage =>
      'Данные из копии будут загружены после обновления страницы.';

  @override
  String get webBeforeRestoreCopy => 'Копия до восстановления';

  @override
  String webBeforeRestoreCopyHint(String date, String size) {
    return 'Данные, которые были в браузере перед восстановлением $date ($size). Ключ облака из копии убран.';
  }

  @override
  String get webRestoreInfo =>
      'После восстановления вход в облако нужно выполнить заново: копии не содержат ключ доступа к облаку.';

  @override
  String get webStorageTitle => 'Хранилище браузера';

  @override
  String get webStorageHint => 'Где этот браузер хранит базу данных DreamPOS.';

  @override
  String get webStorageMode => 'Способ хранения';

  @override
  String get webStoragePersisted => 'Браузер обещал не удалять данные сайта';

  @override
  String get webStorageNotPersisted => 'Браузер может удалить данные сайта';

  @override
  String get webStorageNotPersistedHint =>
      'При нехватке места или после долгого перерыва браузер может стереть данные. Подключите облачную синхронизацию и скачивайте копии. На iPhone добавьте DreamPOS на экран «Домой».';

  @override
  String get webStorageUnsafe =>
      'Этот браузер не даёт надёжного хранилища: данные могут пропасть после закрытия вкладки. Используйте свежую версию Chrome, Edge или Safari.';

  @override
  String get webUpdateAuto => 'Веб-версия обновляется сама';

  @override
  String get webUpdateHint =>
      'Новая версия загружается при обновлении страницы. Установщик не нужен.';

  @override
  String webUpdateAvailable(String version, String build) {
    return 'Доступна версия $version (сборка $build)';
  }

  @override
  String webNewVersion(String version) {
    return 'Вышла новая версия DreamPOS $version. Обновите страницу, когда будет удобно.';
  }

  @override
  String get webPrintHint =>
      'В браузере чек печатается через окно печати браузера: выберите принтер чеков, размер бумаги и отключите поля и колонтитулы.';

  @override
  String get webCustNewTooltip => 'Новый клиент (Alt+N)';

  @override
  String get webStartFailedTitle => 'DreamPOS не запустился';

  @override
  String get webStartFailedMessage =>
      'Не удалось открыть базу данных в этом браузере. Обновите страницу. Если не помогает — проверьте, что браузер не в режиме инкогнито и что для сайта разрешено хранение данных.';

  @override
  String get webExportInfo =>
      'Файлы в формате CSV (разделитель «;», кодировка UTF-8) скачиваются в папку «Загрузки» браузера и открываются в Excel и Google Таблицах. Файл клиентов содержит телефоны и долги — не пересылайте его посторонним.';

  @override
  String get webDemoStep2 => 'Закройте все вкладки с DreamPOS.';

  @override
  String get webDemoStep3 =>
      'Удалите данные этого сайта в браузере: значок слева от адреса → «Настройки сайтов» (на iPhone: Настройки → Safari → Дополнения → Данные сайтов) → удалить данные.';

  @override
  String get webDemoStep4 =>
      'Откройте страницу DreamPOS снова — откроется мастер первоначальной настройки. Не отмечайте «Демо-данные».';

  @override
  String webBeforeRestoreDeleteConfirm(String date) {
    return 'Удалить копию данных до восстановления от $date? Её нельзя будет вернуть.';
  }

  @override
  String get webBeforeRestoreUnsafe =>
      'Эта копия повреждена, и из неё не удалось убрать ключ облака. Скачивание отменено.';

  @override
  String webRestoreDamaged(String name) {
    return 'Файл «$name» повреждён или скачан не полностью. Выберите другую копию.';
  }

  @override
  String get webRestoreAborted =>
      'Восстановление не выполнено: не удалось сохранить копию текущих данных. Данные в браузере не изменены.';

  @override
  String get webRestoreRolledBack =>
      'Восстановленная копия не открылась, поэтому возвращены данные, которые были до восстановления. Войдите в облако заново.';

  @override
  String get webStorageLostBanner =>
      'Данные НЕ сохраняются в этом браузере: после закрытия или обновления вкладки всё пропадёт. Не продавайте здесь — откройте DreamPOS в обычном окне свежего Chrome, Edge или Safari.';

  @override
  String get webStorageUnsafeBanner =>
      'Этот браузер хранит данные ненадёжно. Подключите облако и регулярно скачивайте копию (Настройки → Резервное копирование).';

  @override
  String get webStorageNotPersistedBanner =>
      'Браузер может удалить данные DreamPOS. Подключите облако и скачивайте копии. На iPhone добавьте DreamPOS на экран «Домой».';

  @override
  String get webStoresOneHint =>
      'В браузере DreamPOS работает с одним магазином: добавить или сменить магазин здесь нельзя. Чтобы вести другой магазин, откройте DreamPOS в другом браузере или в другом профиле браузера.';
}
