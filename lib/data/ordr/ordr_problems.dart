import '../../core/utils/format.dart';
import '../models/models.dart';
import '../api/api_client.dart';
import 'ordr_cart.dart';

/// Customer-facing text for ORDR problem and error keys (section 8 of the
/// API document). Unknown keys get a general line.
abstract final class OrdrProblems {
  static const _texts = <String, LocalizedText>{
    'auth_login_attempts_exceeded': LocalizedText(
      'Слишком много попыток входа. Попробуйте через несколько минут',
      'Кіру әрекеттері тым көп. Бірнеше минуттан кейін қайталаңыз',
    ),
    'order.empty_cart': LocalizedText('Корзина пуста', 'Себет бос'),
    'cart.mode_required': LocalizedText('Выберите доставку или самовывоз', 'Жеткізуді немесе алып кетуді таңдаңыз'),
    'cart.address_required': LocalizedText('Укажите адрес доставки', 'Жеткізу мекенжайын көрсетіңіз'),
    'delivery.coordinates_required': LocalizedText('Отметьте адрес на карте', 'Мекенжайды картадан белгілеңіз'),
    'delivery.out_of_zone': LocalizedText('По этому адресу пока не доставляем', 'Бұл мекенжайға әзірге жеткізбейміз'),
    'cart.terminal_required': LocalizedText('Выберите магазин для самовывоза', 'Алып кететін дүкенді таңдаңыз'),
    'order.terminal_unavailable': LocalizedText('Магазин сейчас не принимает заказы', 'Дүкен қазір тапсырыс қабылдамайды'),
    'order.no_serving_terminal': LocalizedText('По этому адресу сейчас никто не доставляет', 'Бұл мекенжайға қазір ешкім жеткізбейді'),
    'order.mode_unavailable': LocalizedText('Этот способ получения сейчас недоступен', 'Бұл алу тәсілі қазір қолжетімсіз'),
    'order.asap_outside_hours': LocalizedText('Сейчас не работаем — выберите время', 'Қазір жұмыс істемейміз — уақытты таңдаңыз'),
    'order.schedule_outside_hours': LocalizedText('Выбранное время недоступно', 'Таңдалған уақыт қолжетімсіз'),
    'order.schedule_expired': LocalizedText('Выбранное время уже прошло', 'Таңдалған уақыт өтіп кетті'),
    'availability.stop_list': LocalizedText(
      'Части товаров сейчас нет в продаже — уберите их в корзине',
      'Кейбір тауарлар қазір сатылымда жоқ — оларды себеттен алып тастаңыз',
    ),
    'availability.reserve': LocalizedText('Столько штук уже нет в наличии', 'Мұнша дана қалмады'),
    'order.modifier_required': LocalizedText('Выберите обязательные опции товара', 'Тауардың міндетті опцияларын таңдаңыз'),
    'cart.payment_required': LocalizedText('Выберите способ оплаты', 'Төлем тәсілін таңдаңыз'),
    'order.payment_method_unavailable': LocalizedText('Этот способ оплаты недоступен', 'Бұл төлем тәсілі қолжетімсіз'),
    'order.payment_method_limit_exceeded': LocalizedText(
      'Сумма больше лимита этого способа оплаты',
      'Сома осы төлем тәсілінің лимитінен асады',
    ),
    'cart.coupon_invalid': LocalizedText('Промокод не подходит', 'Промокод жарамсыз'),
    'loyalty.spend_exceeds_max': LocalizedText('Столько бонусов списать нельзя', 'Мұнша бонусты есептен шығаруға болмайды'),
    'loyalty.disabled': LocalizedText('В этом городе бонусной программы пока нет', 'Бұл қалада бонустық бағдарлама әзірге жоқ'),
    'loyalty.document_outdated': LocalizedText(
      'Документы программы обновились. Прочитайте их и подтвердите согласие ещё раз',
      'Бағдарлама құжаттары жаңартылды. Оларды оқып, келісіміңізді қайта растаңыз',
    ),
    'loyalty.profile_incomplete': LocalizedText('Заполните анкету до конца', 'Сауалнаманы толық толтырыңыз'),
    'loyalty.age_not_allowed': LocalizedText(
      'В программе могут участвовать гости от 14 до 100 лет',
      'Бағдарламаға 14 пен 100 жас аралығындағы қонақтар қатыса алады',
    ),
    'loyalty.card_frozen': LocalizedText('Карта заморожена. Обратитесь в поддержку', 'Карта уақытша тоқтатылған. Қолдау қызметіне хабарласыңыз'),
    'loyalty.phone_required': LocalizedText('Чтобы вступить, войдите по номеру телефона', 'Қосылу үшін телефон нөмірі арқылы кіріңіз'),
    'order.kaspi_no_account': LocalizedText('На этом номере нет Kaspi.kz', 'Бұл нөмірде Kaspi.kz жоқ'),
    'cart.local_only': LocalizedText(
      'Часть товаров в корзине больше нельзя заказать. Уберите их, чтобы заказать остальное',
      'Себеттегі кейбір тауарларға енді тапсырыс беру мүмкін емес. Қалғанына тапсырыс беру үшін оларды алып тастаңыз',
    ),
    'profile.birthday_immutable': LocalizedText(
      'День рождения уже указан, изменить его может только оператор',
      'Туған күн көрсетілген, оны тек оператор өзгерте алады',
    ),
    'error.many_attempts': LocalizedText('Слишком часто. Попробуйте чуть позже', 'Тым жиі. Сәлден кейін көріңіз'),
  };

  /// ORDR requires the customer's first name; the exact key isn't in the
  /// API document yet, so any `*name*` key (not a recipient's) reads as that.
  static const _nameRequired = LocalizedText('Укажите имя', 'Атыңызды көрсетіңіз');

  static LocalizedText? _lookup(String key) => _texts[key] ?? (key.contains('name') && !key.contains('recipient') ? _nameRequired : null);

  /// Whether [p] asks for the customer's name (the payment screen asks it).
  static bool isName(CartProblem p) => _lookup(p.key) == _nameRequired;

  /// Customer text for an ORDR error key, or null when the key is unknown.
  static String? known(String key, String lang) => _lookup(key)?.resolve(lang);

  /// Why one cart line can't be ordered, as a problem whose key says the
  /// real cause: [product] is the catalog's copy (it knows `call_center_only`,
  /// `in_stock` and the reasons), [reason] is the line's `reason` from the cart.
  /// [name] goes into the checkout hint.
  static CartProblem line(Product? product, String reason, {String? name}) {
    final r = reason.toLowerCase();
    final detail = _human(product?.stopReason) ?? _human(product?.availabilityReason) ?? _human(reason);
    final key = switch (r) {
      _ when (product?.callCenterOnly ?? false) || r.contains('call_center') => _callCenter,
      _ when r.contains('reserve') => 'availability.reserve',
      _ when r.contains('stop') || product?.inStock == false => _stopped,
      _ when r.contains('preorder') => _preorder,
      _ when r.contains('hour') || r.contains('time') || r.contains('schedule') || product?.availabilityReason != null => _notNow,
      _ when r.contains('not_found') || r.contains('inactive') || r.contains('deleted') || r.contains('menu') => _gone,
      _ => _unknown,
    };
    return CartProblem(key, {'name': ?name, 'detail': ?detail, 'phone': ?product?.callCenterPhone});
  }

  static const _callCenter = 'line.call_center_only';
  static const _stopped = 'line.stop_list';
  static const _preorder = 'line.preorder_only';
  static const _notNow = 'line.not_now';
  static const _gone = 'line.not_in_menu';
  static const _unknown = 'line.unavailable';

  /// Whether [p] is a line only the call centre can sell.
  static bool isCallCenter(CartProblem p) => p.key == _callCenter;

  static const _lineTexts = <String, LocalizedText>{
    _callCenter: LocalizedText(
      'Этот товар заказывают только через колл-центр, онлайн его оформить нельзя',
      'Бұл тауарға тек колл-орталық арқылы тапсырыс беріледі, онлайн рәсімдеу мүмкін емес',
    ),
    _stopped: LocalizedText('Закончился в магазине, сейчас его не готовят', 'Дүкенде таусылды, қазір дайындалмайды'),
    'availability.reserve': LocalizedText('Столько штук уже нет, уменьшите количество', 'Мұнша дана қалмады, санын азайтыңыз'),
    _preorder: LocalizedText('Только по предзаказу, на сейчас его не оформить', 'Тек алдын ала тапсырыспен, қазірге рәсімдеу мүмкін емес'),
    _notNow: LocalizedText('Сейчас не продаётся, только в другое время', 'Қазір сатылмайды, басқа уақытта ғана'),
    _gone: LocalizedText('Этого товара больше нет в меню', 'Бұл тауар енді мәзірде жоқ'),
    _unknown: LocalizedText('Сейчас нет в продаже', 'Қазір сатылымда жоқ'),
  };

  /// The reason under a cart line (the line already shows the name).
  static String lineText(CartProblem p, String lang) {
    final base = (_lineTexts[p.key] ?? _lineTexts[_unknown]!).resolve(lang);
    final detail = p.meta['detail'];
    final withDetail = detail is String && p.key != _callCenter ? '$base ($detail)' : base;
    if (p.key == 'availability.reserve') return withDetail;
    return lang == 'kk' ? '$withDetail. Себеттен алып тастаңыз' : '$withDetail. Уберите из корзины';
  }

  /// A reason ORDR wrote for people, not a key like `availability.stop_list`.
  static String? _human(String? v) => v == null || RegExp(r'^[A-Za-z0-9_.\-]+$').hasMatch(v) ? null : v;

  static String text(CartProblem p, String lang) {
    if (p.key.startsWith('line.') || (p.key == 'availability.reserve' && p.meta['name'] != null)) {
      final name = p.meta['name'];
      final reason = lineText(p, lang);
      return name is String ? '$name: ${reason[0].toLowerCase()}${reason.substring(1)}' : reason;
    }
    if (p.key == 'delivery.below_min_order') {
      final shortfall = (p.meta['shortfall'] as num?)?.toInt();
      final amount = shortfall == null ? '' : ' ${formatTenge(shortfall)}';
      return lang == 'kk' ? 'Ең аз сомаға дейін тағы$amount қосыңыз' : 'Добавьте ещё$amount до минимальной суммы';
    }
    if (_lookup(p.key) case final known?) return known.resolve(lang);
    // Not in our list: ORDR's own text if it sent one, else the key itself,
    // so the customer (and support) see the real cause, not a guess.
    if (_human(p.meta['message'] as String?) case final text?) return text;
    return _withCode(_generic.resolve(lang), p.key);
  }

  static const _generic = LocalizedText('Заказ сейчас не оформить', 'Тапсырысты қазір рәсімдеу мүмкін емес');

  static String _withCode(String text, String key) => key.trim().isEmpty ? text : '$text (код: $key)';

  /// The customer's line for a failed request: ORDR's key in our words,
  /// ORDR's own text, "no connection", or [fallback] with the key.
  static String error(ApiException e, String lang, {required String fallback}) {
    if (e.isNetwork) {
      return lang == 'kk'
          ? 'Серверге қосылу мүмкін болмады. Интернетті тексеріп, қайталаңыз'
          : 'Нет связи с сервером. Проверьте интернет и попробуйте ещё раз';
    }
    if (_lookup(e.message) case final known?) return known.resolve(lang);
    if (_human(e.meta['message'] as String?) case final text?) return text;
    if (_human(e.message) case final text? when !text.startsWith('HTTP ')) return text;
    if ((e.statusCode ?? 0) >= 500) {
      return lang == 'kk'
          ? 'Тапсырыс қабылдау жүйесінде ақау (${e.statusCode}). Бірнеше минуттан кейін қайталаңыз'
          : 'Сбой на стороне системы заказов (${e.statusCode}). Попробуйте через пару минут';
    }
    return _withCode(fallback, e.message);
  }

  /// Problems solved on the payment screen, not at checkout.
  static bool isPayment(CartProblem p) =>
      p.key.startsWith('cart.payment') ||
      p.key.startsWith('order.payment') ||
      p.key.startsWith('loyalty.') ||
      p.key == 'order.kaspi_no_account';
}
