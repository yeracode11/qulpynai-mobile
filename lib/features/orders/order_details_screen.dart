import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/utils/format.dart';
import '../../core/utils/l10n.dart';
import '../../core/widgets/async_view.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/pull_to_refresh.dart';
import '../../core/widgets/visuals.dart';
import '../../data/models/models.dart';
import '../../data/providers.dart';
import 'orders_screen.dart';

/// One order from the history: what was ordered with prices, where it went,
/// how it was paid, the sums, and "Repeat". Built from the same ORDR
/// `orders` answer as the list (each entry is the full order, 7.1).
class OrderDetailsScreen extends ConsumerWidget {
  const OrderDetailsScreen({super.key, required this.orderRef});

  /// ORDR order `id` (the payment return link `qulpynai://order/<id>`
  /// carries it) or the customer-facing `order_number` (the history list).
  final String orderRef;

  /// The order [ref] points to: by ORDR id first, then by number.
  static Order? find(List<Order> orders, String ref) =>
      orders.where((o) => o.id == ref).firstOrNull ??
      orders.where((o) => '${o.number}' == ref).firstOrNull;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kk = Localizations.localeOf(context).languageCode == 'kk';
    final loaded = ref.watch(ordersProvider).value;
    final number = (loaded == null ? null : find(loaded, orderRef)?.number) ?? int.tryParse(orderRef);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            ScreenHeader(title: number == null ? (kk ? 'Тапсырыс' : 'Заказ') : '${kk ? 'Тапсырыс' : 'Заказ'} № $number'),
            Expanded(
              child: AsyncView(
                value: ref.watch(ordersProvider),
                onRetry: () => ref.invalidate(ordersProvider),
                builder: (orders) {
                  final order = find(orders, orderRef);
                  if (order == null) {
                    return Center(
                      child: Text(
                        kk ? 'Тапсырыс табылмады' : 'Заказ не найден',
                        style: AppText.ui(14, color: AppColors.muted),
                      ),
                    );
                  }
                  return PullToRefresh(
                    onRefresh: () => refreshOrders(ref),
                    child: _Details(order: order),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Details extends ConsumerWidget {
  const _Details({required this.order});

  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kk = Localizations.localeOf(context).languageCode == 'kk';
    final l10n = context.l10n;
    final byId = {for (final p in ref.watch(productsProvider(null)).value ?? const <Product>[]) p.id: p};
    final stores = ref.watch(storesProvider).value ?? const <Store>[];
    final store = stores.where((s) => s.id == '${order.terminalId}').firstOrNull;
    final subtotal =
        order.subtotal ??
        order.lines.fold<int>(0, (sum, l) => sum + (l.lineTotal ?? (l.unitPrice ?? byId[l.productId]?.price ?? 0) * l.qty));
    final bottom = MediaQuery.paddingOf(context).bottom;

    String place() {
      if (!order.pickup) {
        final flat = order.apartment;
        final address = order.address;
        if (address == null) return '—';
        return flat == null ? address : '$address, ${kk ? 'пәтер' : 'кв.'} $flat';
      }
      if (store == null) return '—';
      return '${store.name}, ${context.tr(store.address)}';
    }

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(16, 4, 16, 24 + bottom),
      children: [
        Text(
          '${_dateTime(order.date)} · ${_status(order, kk, checking: ref.watch(ordersFastPollProvider) != null)}',
          style: AppText.ui(13, weight: FontWeight.w600, color: AppColors.muted),
        ),
        const SizedBox(height: 14),
        QCard(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
          child: Column(
            children: [
              for (final (i, line) in order.lines.indexed) ...[
                if (i > 0) const Divider(height: 1, color: AppColors.line),
                _LineRow(line: line, product: byId[line.productId]),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        QCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              _Info(
                icon: order.pickup ? Icons.storefront_outlined : Icons.location_on_outlined,
                title: order.pickup ? (kk ? 'Өзім алып кету' : 'Самовывоз') : (kk ? 'Жеткізу' : 'Доставка'),
                value: place(),
              ),
              if (order.scheduledAt case final at?)
                _Info(icon: Icons.schedule_rounded, title: kk ? 'Уақытқа' : 'Ко времени', value: _dateTime(at)),
              if (order.paymentMethod case final method?)
                _Info(
                  icon: Icons.credit_card_rounded,
                  title: kk ? 'Төлем' : 'Оплата',
                  value:
                      '${_method(method, kk)} · ${order.paid ? (kk ? 'төленді' : 'оплачен') : (kk ? 'төленбеді' : 'не оплачен')}',
                ),
              if (order.handoverCode case final code? when order.isActive)
                _Info(icon: Icons.pin_outlined, title: kk ? 'Беру коды' : 'Код выдачи', value: code),
              if (order.comment case final comment?)
                _Info(icon: Icons.chat_bubble_outline_rounded, title: kk ? 'Пікір' : 'Комментарий', value: comment),
            ],
          ),
        ),
        const SizedBox(height: 12),
        QCard(
          child: Column(
            spacing: 8,
            children: [
              _Sum(label: kk ? 'Тауарлар' : 'Товары', value: formatTenge(subtotal)),
              if (order.deliveryFee > 0 || !order.pickup)
                _Sum(
                  label: kk ? 'Жеткізу' : 'Доставка',
                  value: order.deliveryFee > 0 ? formatTenge(order.deliveryFee) : (kk ? 'Тегін' : 'Бесплатно'),
                ),
              if (order.serviceFee > 0)
                _Sum(label: kk ? 'Қызмет ақысы' : 'Сервисный сбор', value: formatTenge(order.serviceFee)),
              if (order.paymentFee > 0)
                _Sum(label: kk ? 'Төлем комиссиясы' : 'Комиссия за оплату', value: formatTenge(order.paymentFee)),
              if (order.discount > 0) _Sum(label: kk ? 'Жеңілдік' : 'Скидка', value: '−${formatTenge(order.discount)}'),
              if (order.bonusesSpent > 0)
                _Sum(
                  label: kk ? 'Бонустармен төленді' : 'Оплачено бонусами',
                  value: '−${formatTenge(order.bonusesSpent)}',
                ),
              const Divider(height: 8, color: AppColors.line),
              _Sum(label: kk ? 'Барлығы' : 'Итого', value: formatTenge(order.total), bold: true),
              if (order.bonusesEarned case final b? when b > 0)
                _Sum(
                  label: order.bonusesCredited
                      ? (kk ? 'Бонустар есептелді' : 'Начислено бонусов')
                      : (kk ? 'Бонустар есептеледі' : 'Будет начислено бонусов'),
                  value: '+$b',
                  color: AppColors.tealDark,
                ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        PillButton(label: l10n.repeat, height: 52, onPressed: () => repeatOrder(context, ref, order)),
      ],
    );
  }

  static String _two(int n) => n.toString().padLeft(2, '0');

  static String _dateTime(DateTime d) => '${_two(d.day)}.${_two(d.month)}.${d.year}, ${_two(d.hour)}:${_two(d.minute)}';

  static String _status(Order o, bool kk, {bool checking = false}) => switch (o.status) {
    OrderStatus.awaitingPayment when checking => kk ? 'Төлемді тексеріп жатырмыз…' : 'Проверяем оплату…',
    OrderStatus.awaitingPayment => kk ? 'Төлем күтілуде' : 'Ожидает оплаты',
    OrderStatus.expired => kk ? 'Уақытында төленбеді' : 'Не оплачен вовремя',
    OrderStatus.cancelled => kk ? 'Жойылды' : 'Отменён',
    OrderStatus.delivered => kk ? 'Орындалды' : 'Выполнен',
    OrderStatus.accepted => kk ? 'Қабылданды' : 'Принят',
    OrderStatus.baking => kk ? 'Дайындалуда' : 'Готовится',
    OrderStatus.onTheWay =>
      o.pickup ? (kk ? 'Алуға дайын' : 'Готов к выдаче') : (kk ? 'Курьер жолда' : 'Курьер в пути'),
  };

  static String _method(String m, bool kk) => switch (m) {
    'kaspi' => 'Kaspi',
    'cash' => kk ? 'Қолма-қол' : 'Наличными',
    'card' || 'tiptoppay' || 'cloudpayments' => kk ? 'Карта' : 'Картой',
    _ => m,
  };
}

class _LineRow extends StatelessWidget {
  const _LineRow({required this.line, required this.product});

  final OrderLine line;
  final Product? product;

  @override
  Widget build(BuildContext context) {
    final image = line.image ?? product?.image;
    final name = line.name ?? (product == null ? '—' : context.tr(product!.name));
    final unit = line.unitPrice ?? product?.price;
    final total = line.lineTotal ?? (unit == null ? null : unit * line.qty);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          if (image != null) ProductPhoto(asset: image, size: 52, radius: 14) else const SizedBox.square(dimension: 52),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 3,
              children: [
                Text(name, style: AppText.ui(14, weight: FontWeight.w700, height: 1.25)),
                if (line.options.isNotEmpty)
                  Text(line.options.join(', '), style: AppText.ui(12, color: AppColors.muted, height: 1.3)),
                Text(
                  unit == null ? '× ${line.qty}' : '${line.qty} × ${formatTenge(unit)}',
                  style: AppText.ui(12, weight: FontWeight.w600, color: AppColors.muted),
                ),
              ],
            ),
          ),
          if (total != null) Text(formatTenge(total), style: AppText.num(14)),
        ],
      ),
    );
  }
}

class _Info extends StatelessWidget {
  const _Info({required this.icon, required this.title, required this.value});

  final IconData icon;
  final String title;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 12,
      children: [
        Icon(icon, size: 20, color: AppColors.tealDark),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 2,
            children: [
              Text(
                title,
                style: AppText.ui(12, weight: FontWeight.w600, color: AppColors.muted),
              ),
              Text(value, style: AppText.ui(14, weight: FontWeight.w600, height: 1.3)),
            ],
          ),
        ),
      ],
    );
  }
}

class _Sum extends StatelessWidget {
  const _Sum({required this.label, required this.value, this.bold = false, this.color});

  final String label;
  final String value;
  final bool bold;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final size = bold ? 16.0 : 14.0;
    return Row(
      spacing: 12,
      children: [
        Expanded(
          child: Text(
            label,
            style: AppText.ui(
              size,
              weight: bold ? FontWeight.w700 : FontWeight.w500,
              color: color ?? (bold ? AppColors.ink : AppColors.muted),
            ),
          ),
        ),
        Text(
          value,
          style: bold ? AppText.num(size) : AppText.ui(size, weight: FontWeight.w600, color: color ?? AppColors.ink),
        ),
      ],
    );
  }
}
