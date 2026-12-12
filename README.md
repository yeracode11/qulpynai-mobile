# Qulpynai — мобильное приложение

Flutter-приложение пекарни Qulpynai для iOS и Android. Работает только с боевым бэкендом: ORDR External API
(`https://api-v2.qulpynai.kz/api/v2/external/`) и сайт `https://qulpynai.darasoft.kz/` (баннеры главной).
Моков в приложении нет; фейковые данные есть только в `test/support/` для тестов.

## Запуск

Один раз положите боевой ключ ORDR в `config/ordr.json` (файл в .gitignore, образец — `config/ordr.example.json`):

```json
{ "ORDR_API_KEY": "ordr_…" }
```

Если ключ уже лежит в `env/prod.json`, достаточно `cp env/prod.json config/ordr.json`. После этого:

```bash
flutter pub get
flutter run                     # боевой API, без флагов
flutter build ipa --release --build-number=N
flutter test                    # тесты на фейках из test/support, сеть не нужна
```

Без ключа приложение не открывается, а показывает экран «Нет ключа ORDR» с подсказкой. Ключ попадает в сборку
как ассет, так же как раньше попадал через `--dart-define`.

Тестовый стенд по-прежнему можно собрать флагами: `flutter run --dart-define-from-file=env/stand.json`
(флаги важнее файла `config/ordr.json`). Прод — это настоящие заказы, SMS и оплаты.

Флаги для сборки (все необязательные):

| Флаг | Что делает |
|---|---|
| `--dart-define=HOME_VARIANT=bento\|catalog\|editorial` | какой из трёх вариантов главной открыть (1a / 1b / 1c) |
| `--dart-define=DEV_MENU=true` | показать переключатель вариантов главной в профиле и в release-сборке |
| `--dart-define=API_BASE_URL=…` | другой адрес ORDR (по умолчанию прод) |
| `--dart-define=ORDR_API_KEY=ordr_…` | ключ ORDR вместо `config/ordr.json` |
| `--dart-define=ORDR_CITY_ID=1` | город по умолчанию, чьё меню и филиалы показывать |
| `--dart-define=SITE_API_URL=…` | другой адрес сайта для баннеров (по умолчанию `https://qulpynai.darasoft.kz/`) |

Всё берётся из ORDR (`lib/data/ordr/`): города, меню, карточка товара с модификаторами, поиск, магазины, вход (Telegram и
код по SMS), профиль, бонусы, корзина на сервере, оформление, оплата (Kaspi, карта), заказы и их статус, «Повторить заказ».
Чего в API ORDR нет: баннеры приходят из админки сайта, зоны доставки на карте — реальные зоны сайта, вшитые в
`assets/zones/almaty.json`, отзывы скрыты, уведомлений пока нет (экран пустой).

## Экраны

| Макет | Маршрут | Файл |
|---|---|---|
| 1f Онбординг · язык | `/onboarding` | `features/onboarding/onboarding_screen.dart` |
| 1g Вход по номеру | `/login` | `features/auth/login_screen.dart` |
| 1h Код из SMS | `/otp` | `features/auth/otp_screen.dart` |
| 1a / 1b / 1c Главная | `/home` | `features/home/home_screen.dart` |
| Меню (плитки из 1b) | `/menu` | `features/menu/menu_screen.dart` |
| 1i Категория | `/menu/category/:id` | `features/menu/category_screen.dart` |
| 1d Карточка товара | `/product/:id` | `features/product/product_screen.dart` |
| 1q Отзывы | `/product/:id/reviews` | `features/product/reviews_screen.dart` |
| 1e Торт на заказ | `/custom-cake` | `features/product/custom_cake_screen.dart` |
| 1j Корзина | `/cart` | `features/cart/cart_screen.dart` |
| 1k Оформление | `/checkout` | `features/checkout/checkout_screen.dart` |
| 1l Оплата | `/payment` | `features/checkout/payment_screen.dart` |
| 1m Карта доставки | `/address` | `features/checkout/address_map_screen.dart` |
| 1n Магазины | `/stores` | `features/stores/stores_screen.dart` |
| 1o Мои заказы | `/profile/orders` | `features/orders/orders_screen.dart` |
| 1p Профиль | `/profile` | `features/profile/profile_screen.dart` |

## Устройство

```
lib/
  app/            MaterialApp, go_router (табы через StatefulShellRoute), плавающий таб-бар
  core/theme/     цвета, шрифты (Lora / Raleway / Gilroy + ₸), тема
  core/widgets/   общие компоненты: кнопки, чипсы, сегменты, карточки товаров, заглушки
  core/state/     язык, вариант главной, доставка/самовывоз (Riverpod)
  data/models/    модели; тексты с бэкенда — LocalizedText (ru + kk)
  data/api/       HTTP-клиент ORDR и настройки (адрес прода, ключ из config/ordr.json)
  data/ordr/      реализации репозиториев поверх ORDR
  data/repositories/  интерфейсы репозиториев
  data/providers.dart Riverpod-провайдеры, всё подключено к ORDR
  features/       экраны по фичам
  l10n/           app_ru.arb (шаблон) и app_kk.arb
```

- **Бэкенд.** Только ORDR. В тестах репозитории подменяются фейками из `test/support/fake_backend.dart`
  (`ProviderContainer(overrides: fakeBackend())`).
- **Языки.** Русский и казахский (`kk`). Строки интерфейса — в ARB, тексты товаров — в `LocalizedText`.
  Переключатель RU/KZ на онбординге, в профиле и бейдж «РУС/ҚАЗ» на главной.
- **Корзина** хранится на устройстве и синхронизируется с корзиной ORDR (`data/ordr/ordr_cart.dart`).
- Иконки — Material Icons, близкие к макету. Фото, которых нет, — полосатые плашки как в дизайне.

## Шрифты и ассеты

Основной шрифт — Onest (OFL, Google Fonts): полная поддержка казахской кириллицы (ә, ғ, қ, ң, ө, ұ, ү, һ, і) и знака ₸,
табличные цифры для цен. Из вариативного файла нарезаны статические начертания 400–800 в `assets/fonts`.
Логотип взят из репозитория `qulpynai` (frontend/public).