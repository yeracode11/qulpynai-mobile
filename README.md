# Qulpynai — мобильное приложение

Flutter-приложение пекарни Qulpynai для iOS и Android. Сейчас это вёрстка всех экранов из дизайна
«Дизайн мобильного приложения Qulpynai» с заглушками и мок-данными, без реального бэкенда.

## Запуск

```bash
flutter pub get
flutter run                     # на подключённом устройстве / симуляторе
flutter test                    # smoke-тесты: каждый экран на 390×844, RU и KZ
```

Проще держать настройки в файле: скопируйте `env/stand.example.json` в `env/stand.json` (он в .gitignore), впишите ключ и запускайте

```
flutter run --dart-define-from-file=env/stand.json
flutter build ipa --release --build-number=N --dart-define-from-file=env/stand.json
```

Для прода: скопируйте `env/prod.example.json` в `env/prod.json` (адрес `https://api-v2.qulpynai.kz/api/v2/external/` уже в нём) и впишите боевой ключ. Прод — это настоящие заказы и оплаты.

Флаги для сборки:

| Флаг | Что делает |
|---|---|
| `--dart-define=HOME_VARIANT=bento\|catalog\|editorial` | какой из трёх вариантов главной открыть (1a / 1b / 1c) |
| `--dart-define=DEV_MENU=true` | показать переключатель вариантов главной в профиле и в release-сборке |
| `--dart-define=API_BASE_URL=https://api.ordr.kz/api/v2/external/` | брать меню и магазины из ORDR (без флага всё на моках) |
| `--dart-define=ORDR_API_KEY=ordr_…` | ключ приложения ORDR (`X-Api-Key`); в git не хранится |
| `--dart-define=ORDR_CITY_ID=1` | город, чьё меню и филиалы показывать (1 = Алматы на тестовом стенде) |
| `--dart-define=SITE_API_URL=https://qulpynai.darasoft.kz/` | адрес сайта, откуда брать баннеры главной (админка «Мобильное приложение → Баннеры на главной», `GET api/mobile/banners/`). С `API_BASE_URL` по умолчанию `https://qulpynai.darasoft.kz/`, на моках без флага баннеры из моков |

С ORDR работает всё, что покрывает его API (`lib/data/ordr/`): города, меню, карточка товара с модификаторами (надпись на торте), поиск, магазины, вход (Telegram и код по номеру), профиль и имя, бонусы, корзина на сервере, оформление (доставка или самовывоз, адрес по точке на карте, время, промокод, комментарий), оплата (Kaspi, карта, наличные), заказ, его статус и история, «Повторить заказ». Время заказа берётся из настроек филиала (часы, шаг слота, дни вперёд, отсечка), поиск идёт через `menu/search`, режим «В зале» показывается, если город его поддерживает (`mode_master`). На моках остаётся то, чего в API нет: баннеры (на моках), отзывы, конструктор торта, зоны доставки на карте, уведомления.

Тестовый код из SMS: **1234**.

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
  data/mock/      мок-данные
  data/repositories/  интерфейсы репозиториев + Mock-реализации (с задержкой 350 мс)
  data/providers.dart Riverpod-провайдеры; здесь мок меняется на реальный API
  features/       экраны по фичам
  l10n/           app_ru.arb (шаблон) и app_kk.arb
```

- **Бэкенд.** Каждый репозиторий — интерфейс с `Mock…`-реализацией. Чтобы подключить API, добавьте
  реализацию и замените её в `data/providers.dart`; экраны менять не нужно.
- **Языки.** Русский и казахский (`kk`). Строки интерфейса — в ARB, тексты товаров — в `LocalizedText`.
  Переключатель RU/KZ на онбординге, в профиле и бейдж «РУС/ҚАЗ» на главной.
- **Корзина** локальная (`features/cart/cart_controller.dart`), при старте заполнена товарами из макета.
- **Заглушки:** карты (2GIS / Яндекс), поиск, избранное, уведомления, поддержка, звонок, маршрут,
  «Повторить заказ», «Оставить отзыв», реальная оплата Kaspi/картой. Нажатие показывает «Заглушка».
- Иконки — Material Icons, близкие к макету. Фото, которых нет, — полосатые плашки как в дизайне.

## Шрифты и ассеты

Основной шрифт — Onest (OFL, Google Fonts): полная поддержка казахской кириллицы (ә, ғ, қ, ң, ө, ұ, ү, һ, і) и знака ₸,
табличные цифры для цен. Из вариативного файла нарезаны статические начертания 400–800 в `assets/fonts`.
Логотип взят из репозитория `qulpynai` (frontend/public).