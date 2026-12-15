import '../../core/utils/format.dart';
import '../models/localized_text.dart';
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

  static String text(CartProblem p, String lang) {
    if (p.key == 'delivery.below_min_order') {
      final shortfall = (p.meta['shortfall'] as num?)?.toInt();
      final amount = shortfall == null ? '' : ' ${formatTenge(shortfall)}';
      return lang == 'kk' ? 'Ең аз сомаға дейін тағы$amount қосыңыз' : 'Добавьте ещё$amount до минимальной суммы';
    }
    return (_lookup(p.key) ?? const LocalizedText('Заказ сейчас не оформить', 'Тапсырысты қазір рәсімдеу мүмкін емес')).resolve(lang);
  }

  /// Problems solved on the payment screen, not at checkout.
  static bool isPayment(CartProblem p) =>
      p.key.startsWith('cart.payment') ||
      p.key.startsWith('order.payment') ||
      p.key.startsWith('loyalty.') ||
      p.key == 'order.kaspi_no_account';
}
