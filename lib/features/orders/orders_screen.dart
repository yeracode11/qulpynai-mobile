import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/tab_bar.dart';
import '../../core/widgets/pull_to_refresh.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/utils/format.dart';
import '../../core/utils/l10n.dart';
import '../../core/utils/launch.dart';
import '../../core/widgets/async_view.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/chips.dart';
import '../../core/widgets/visuals.dart';
import '../../data/models/models.dart';
import '../../data/api/api_client.dart';
import '../../data/ordr/ordr_problems.dart';
import '../../data/ordr/ordr_cart.dart';
import '../../data/providers.dart';
import '../cart/cart_controller.dart';

/// 1o — my orders with live tracking of the active one.
class OrdersScreen extends ConsumerStatefulWidget {
  const OrdersScreen({super.key});

  @override
  ConsumerState<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends ConsumerState<OrdersScreen> {
  bool _history = false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: AsyncView(
          value: ref.watch(ordersProvider),
          builder: (orders) {
            final active = orders.where((o) => o.isActive).toList();
            final past = orders.where((o) => !o.isActive).toList();
            return PullToRefresh(
              onRefresh: () => refreshOrders(ref),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(16, 4, 16, tabBarClearance(context)),
                children: [
                  ScreenHeader(title: l10n.orders, horizontalPadding: 0),
                  const SizedBox(height: 16),
                  Segmented(
                    height: 44,
                    value: _history,
                    onChanged: (v) => setState(() => _history = v),
                    options: [(false, '${l10n.active} · ${active.length}'), (true, l10n.history)],
                  ),
                  const SizedBox(height: 14),
                  if (!_history) ...[
                    if (active.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(24),
                        child: Center(
                          child: Text(l10n.noActiveOrders, style: AppText.ui(14, color: AppColors.muted)),
                        ),
                      ),
                    for (final o in active)
                      _OpenDetails(
                        order: o,
                        child: _ActiveOrderCard(order: o),
                      ),
                    const SizedBox(height: 20),
                    Padding(
                      padding: const EdgeInsetsDirectional.only(start: 4, bottom: 10),
                      child: Text(l10n.history, style: AppText.ui(16, weight: FontWeight.w700)),
                    ),
                  ],
                  for (final o in past)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _OpenDetails(
                        order: o,
                        child: _PastOrderTile(order: o),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Tapping an order card opens its details; buttons inside keep their own taps.
class _OpenDetails extends StatelessWidget {
  const _OpenDetails({required this.order, required this.child});

  final Order order;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final kk = Localizations.localeOf(context).languageCode == 'kk';
    return Semantics(
      button: true,
      label: kk ? 'Тапсырыс № ${order.number}, толығырақ' : 'Заказ № ${order.number}, подробнее',
      child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => context.push('/profile/orders/${Uri.encodeComponent(order.id ?? '${order.number}')}'), child: child),
    );
  }
}

class _ActiveOrderCard extends ConsumerWidget {
  const _ActiveOrderCard({required this.order});

  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final steps = order.pickup
        ? [l10n.stAccepted, l10n.stBaking, l10n.stReady, l10n.stPickedUp]
        : [l10n.stAccepted, l10n.stBaking, l10n.stWay, l10n.stDone];
    final current = order.status.index;
    final unpaid = order.status == OrderStatus.awaitingPayment;
    // Just back from paying: the bank's answer is on its way.
    final checking = ref.watch(ordersFastPollProvider) != null;
    final kk = Localizations.localeOf(context).languageCode == 'kk';
    final url = order.paymentUrl;
    return QCard(
      radius: 26,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 16,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('№ ${order.number}', style: AppText.num(16)),
              Text(formatTenge(order.total), style: AppText.num(16)),
            ],
          ),
          if (order.etaMinutes != null)
            Text(l10n.courierEta('${order.etaMinutes}'), style: AppText.heading(20, color: AppColors.tealDark, height: 1.2)),
          // Not paid yet: no progress, the kitchen hasn't got it.
          if (unpaid && checking) ...[
            Row(
              spacing: 10,
              children: [
                const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2.4, color: AppColors.tealDark)),
                Flexible(
                  child: Text(kk ? 'Төлемді тексеріп жатырмыз…' : 'Проверяем оплату…', style: AppText.heading(20, color: AppColors.tealDark, height: 1.2)),
                ),
              ],
            ),
            Text(
              kk
                  ? 'Банк жауабы бірнеше минутқа дейін келуі мүмкін. Қайта төлемеңіз, мәртебе өздігінен жаңарады.'
                  : 'Ответ банка может идти до пары минут. Не оплачивайте повторно, статус обновится сам.',
              style: AppText.ui(13, color: AppColors.muted, height: 1.3),
            ),
          ] else if (unpaid) ...[
            Text(kk ? 'Төлем күтілуде' : 'Ожидает оплаты', style: AppText.heading(20, color: AppColors.red, height: 1.2)),
            Text(
              kk
                  ? 'Тапсырыс төленгеннен кейін жұмысқа кетеді. Уақытында төленбесе, өздігінен жойылады.'
                  : 'Заказ уйдёт в работу после оплаты. Если не оплатить вовремя, он отменится сам.',
              style: AppText.ui(13, color: AppColors.muted, height: 1.3),
            ),
            if (url != null)
              PillButton(
                label: kk ? 'Төлеу' : 'Оплатить',
                height: 48,
                shadow: false,
                onPressed: () => context.push(Uri(path: '/pay', queryParameters: {'url': '$url', 'order': '${order.number}'}).toString()),
              ),
          ] else
            Column(
              spacing: 8,
              children: [
                Row(
                  spacing: 4,
                  children: [
                    for (var i = 0; i < steps.length; i++)
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(
                            value: i < current ? 1 : (i == current ? .55 : 0),
                            minHeight: 6,
                            color: AppColors.teal,
                            backgroundColor: AppColors.tealSoft,
                          ),
                        ),
                      ),
                  ],
                ),
                Row(
                  spacing: 4,
                  children: [
                    for (var i = 0; i < steps.length; i++)
                      Expanded(
                        child: Text(
                          steps[i],
                          style: AppText.ui(
                            11,
                            weight: i == current ? FontWeight.w700 : FontWeight.w600,
                            color: i == current ? AppColors.ink : AppColors.muted,
                            height: 1.2,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          const Divider(height: 1, color: AppColors.line),
          Row(
            spacing: 8,
            children: [
              for (final image in _images(ref, order).take(2)) ProductPhoto(asset: image, size: 40),
              if (order.itemsCount > 2)
                Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(color: AppColors.bg, shape: BoxShape.circle),
                  child: Text('+${order.itemsCount - 2}', style: AppText.num(12)),
                ),
              const Spacer(),
              CircleIconButton(
                icon: Icons.call_outlined,
                size: 40,
                background: AppColors.tealSoft,
                foreground: AppColors.tealDark,
                tooltip: l10n.call,
                onPressed: () => callPhone(context, Contacts.phone),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PastOrderTile extends ConsumerWidget {
  const _PastOrderTile({required this.order});

  final Order order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final d = order.date;
    final kk = Localizations.localeOf(context).languageCode == 'kk';
    final date = '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';
    return QCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        spacing: 12,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                Text('№ ${order.number} · ${formatTenge(order.total)}', style: AppText.num(14)),
                Text(switch (order.status) {
                  OrderStatus.cancelled => '$date · ${kk ? 'Жойылды' : 'Отменён'}',
                  OrderStatus.expired => '$date · ${kk ? 'Уақытында төленбеді' : 'Не оплачен вовремя'}',
                  _ => date,
                }, style: AppText.ui(12, weight: FontWeight.w500, color: AppColors.muted)),
              ],
            ),
          ),
          QChip(
            label: l10n.repeat,
            selected: true,
            selectedColor: AppColors.primarySoft,
            selectedForeground: AppColors.primaryInk,
            onTap: () => repeatOrder(context, ref, order),
          ),
        ],
      ),
    );
  }
}

List<String> _images(WidgetRef ref, Order order) {
  final byId = {for (final p in ref.watch(productsProvider(null)).value ?? const <Product>[]) p.id: p};
  // The server's own photo first; no stand-in pictures for unknown items.
  return [for (final l in order.lines) ?(l.image ?? byId[l.productId]?.image)];
}

/// Puts everything from a past order back in the cart and opens the cart.
/// The server rebuilds the cart from the order (`cart/repeat`),
/// replacing what was in it, so a non-empty cart asks first.
Future<void> repeatOrder(BuildContext context, WidgetRef ref, Order order) async {
  final messenger = ScaffoldMessenger.of(context);
  final router = GoRouter.of(context);
  final message = context.l10n.repeatAdded;
  final sync = ref.read(ordrCartSyncProvider.notifier);
  if (order.id != null) {
    final kk = Localizations.localeOf(context).languageCode == 'kk';
    if (!ref.read(cartProvider).isEmpty) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          content: Text(kk ? 'Себеттегі тауарлар осы тапсырыспен ауыстырылады' : 'Товары в корзине заменятся этим заказом'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(kk ? 'Жоқ' : 'Отмена')),
            TextButton(onPressed: () => Navigator.pop(c, true), child: Text(kk ? 'Ауыстыру' : 'Заменить')),
          ],
        ),
      );
      if (ok != true) return;
    }
    try {
      final skipped = await sync.repeat(order.id!);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(skipped.isEmpty ? message : '$message. ${kk ? 'Сатылымда жоқ' : 'Сейчас не продаются'}: ${skipped.join(', ')}'),
          ),
        );
      router.push('/cart');
    } on ApiException catch (e) {
      final text = OrdrProblems.error(e, kk ? 'kk' : 'ru', fallback: kk ? 'Тапсырысты қайталау мүмкін болмады' : 'Не получилось повторить заказ');
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(text)));
    }
    return;
  }
  final all = await ref.read(productsProvider(null).future);
  final byId = {for (final p in all) p.id: p};
  final cart = ref.read(cartProvider.notifier);
  for (final line in order.lines) {
    final product = byId[line.productId];
    if (product != null) cart.add(product, qty: line.qty);
  }
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
  router.push('/cart');
}
