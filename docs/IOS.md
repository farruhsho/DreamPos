# DreamPOS для iPhone (нативное приложение)

Этот документ для того, кто будет собирать приложение для iPhone. Сейчас **iPhone
поддерживается через браузер** (`docs/WEB.md`: Safari, «На экран Домой»). Нативное
приложение — следующий этап: собрать его на Windows нельзя, нужен Mac.

## 1. Что уже подготовлено в репозитории

| Что | Значение |
|---|---|
| Идентификатор приложения (bundle id) | `uz.dreamdev.dreampos` (как `applicationId` на Android) |
| Название на экране | DreamPOS (`CFBundleDisplayName`) |
| Минимальная iOS | **14.0**: `tesseract_ocr 0.6.0` требует 14.0, `mobile_scanner 7.5.0` — 12.0, Flutter 3.38 — 13.0 (`ios/Podfile`, `IPHONEOS_DEPLOYMENT_TARGET` в `project.pbxproj`) |
| Камера | `NSCameraUsageDescription` (по-русски): сканирование штрихкодов и фото накладных |
| Галерея | `NSPhotoLibraryUsageDescription` (по-русски): фото накладных и товаров |
| Язык по умолчанию | `CFBundleDevelopmentRegion` = `ru` |
| CocoaPods | `ios/Podfile`: `SwiftyTesseract401` по `:podspec` и `libtesseract` по `:path` из папки плагина `tesseract_ocr` (`ios/.symlinks/plugins/tesseract_ocr/ios`) |

Поведение в коде на iOS (Dart, без своего кода на Swift):

* **Камера-сканер** (`mobile_scanner`, нативный) включён: `cameraScanSupportProvider`
  = Android или iOS.
* **Блокировка по бездействию** включена, как на Android.
* **Фото накладной и распознавание выключены**: подготовка снимка (поворот, уменьшение,
  серый) и копирование языковых данных сделаны на Android в Kotlin
  (`MainActivity.kt`, канал `uz.dreamdev.dreampos/device`), для iOS их нет. Включить
  можно позже: либо написать тот же канал на Swift, либо перенести подготовку на Dart
  (пакет `image`, нужен отдельный запрос на загрузку пакета).
* Писк после сканирования и кнопка «Открыть настройки» — только Android (на iOS
  ничего не делают, ошибки нет).
* Обновление приложения — через App Store / TestFlight, встроенный установщик только
  для Windows.

**Ничего из этого не проверено на устройстве** — на Windows iOS-сборка невозможна.

## 2. Что нужно

1. **Mac** с macOS 14+ и Xcode 16+ (или облачный сборщик, см. 4).
2. **Apple Developer Program** — $99 в год, на организацию или физлицо. Без него нельзя
   ставить на чужие iPhone и выкладывать в TestFlight/App Store. Для организации нужен
   D-U-N-S номер (бесплатно, оформление 1–2 недели).
3. Flutter 3.38.7 (как в проекте), CocoaPods (`sudo gem install cocoapods` или Homebrew).
4. Файл **`libtesseract.xcframework`** (не входит в pub и в репозиторий):
   `libtesseract-0.2.0.xcframework.zip` со страницы
   https://github.com/SwiftyTesseract/libtesseract/releases/tag/0.2.0 — распаковать и
   положить папку `libtesseract.xcframework` в папку плагина
   `ios/.symlinks/plugins/tesseract_ocr/ios/` (это ссылка на кэш pub; после
   `flutter pub cache clean` положить снова). Без неё `pod install` остановится с
   понятной ошибкой. Это отдельная загрузка — нужно согласие владельца.

## 3. Сборка на Mac

```sh
git clone <репозиторий> && cd dreampos
cp config/env.example.json config/env.prod.json   # заполнить; файл не в git
flutter pub get
# положить libtesseract.xcframework (раздел 2, пункт 4)
cd ios && pod install && cd ..
open ios/Runner.xcworkspace   # Xcode → Runner → Signing & Capabilities:
                              # Team = ваша команда Apple, bundle id uz.dreamdev.dreampos
flutter build ipa --release --dart-define-from-file=config/env.prod.json
```

Готовый `.ipa` — в `build/ios/ipa/`. Загрузка в App Store Connect: Xcode → Organizer →
Distribute App, или `xcrun altool` / Transporter. Дальше TestFlight: до 10 000
тестировщиков по ссылке, проверка Apple первой сборки — обычно 1–2 дня.

Иконки: `ios/Runner/Assets.xcassets/AppIcon.appiconset` пока шаблонные Flutter —
заменить на иконку DreamPOS (1024×1024 без прозрачности) перед отправкой в App Store.

## 4. Без своего Mac

| Вариант | Цена | Как |
|---|---|---|
| **Codemagic** | есть бесплатные минуты для Flutter | подключить репозиторий, в настройках сборки iOS указать команду из раздела 3, сертификаты — через App Store Connect API ключ (Codemagic подписывает сам). Шаг перед `pod install`: скачать и распаковать `libtesseract.xcframework` в папку плагина |
| **GitHub Actions, `macos-14`** | бесплатные минуты для публичных, платные для приватных репозиториев | `subosito/flutter-action` с версией 3.38.7, затем шаги раздела 3; сертификат и профиль — в секретах репозитория |
| Аренда Mac в облаке (MacStadium, AWS EC2 Mac) | почасовая/помесячная | как свой Mac |

Секреты (`config/env.prod.json`, сертификаты, ключ App Store Connect) хранить только в
секретах сервиса сборки, не в репозитории.

## 5. Проверить на iPhone после первой сборки

1. Первый запуск, создание магазина или подключение к существующему через облако.
2. Касса: продажа, печать чека (AirPrint / «Поделиться» PDF).
3. «Склад» → «Сканировать»: запрос доступа к камере (русский текст из `Info.plist`),
   сканирование EAN-13 и QR.
4. Блокировка: свернуть приложение на 5+ минут → экран PIN.
5. Синхронизация с кассой Windows в обе стороны.
6. Резервная копия: на iPhone папки «Документы» как на Windows нет — проверить, куда
   пишет `path_provider` (папка приложения, видна в «Файлах», если включить
   `UIFileSharingEnabled` и `LSSupportsOpeningDocumentsInPlace` — решение за владельцем).
