import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../profile/bonus_join.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_gloss.dart';
import '../../core/theme/app_text.dart';
import '../../core/utils/format.dart';
import '../../core/utils/l10n.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/visuals.dart';
import '../../data/api/api_client.dart';
import '../../data/ordr/ordr_cart.dart';
import '../../data/ordr/ordr_problems.dart';
import '../../data/providers.dart';

/// 1l — payment: Kaspi / card; bonuses are shown, not spent (until January).
/// The methods, bonuses and sum come from the ORDR server cart and "Pay"
/// places the order (`order/create`).
class PaymentScreen extends ConsumerStatefulWidget {
  const PaymentScreen({super.key});

  @override
  ConsumerState<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends ConsumerState<PaymentScreen> {
  bool _paying = false;

  /// ORDR bonus block; null while loading.
  CartLoyalty? _loyalty;

  OrdrCartSync get _sync => ref.read(ordrCartSyncProvider.notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_loadOrdr()));
  }

  /// Picks the first available payment method if none is set yet and
  /// loads the bonus block.
  Future<void> _loadOrdr() async {
    try {
      var cart = ref.read(ordrCartSyncProvider) ?? await _sync.refresh();
      final options = cart?.paymentMethods.where((m) => m.available).toList() ?? const [];
      if (cart != null && cart.paymentTypeId == null && options.isNotEmpty) {
        cart = await _choose(options.first);
      }
      // Bonuses can't be spent in the app until January: drop any write-off
      // the cart carries (e.g. set on the site).
      if ((cart?.totals.bonus ?? 0) > 0) await _sync.update({'loyalty_spend_amount': 0});
      final loyalty = await _sync.loyalty();
      if (mounted) setState(() => _loyalty = loyalty);
    } on ApiException {
      return;
    }
  }

  Future<ServerCart?> _choose(PaymentOption m) => _sync.update({'payment_method': m.method, 'payment_type_id': m.typeId});

  Future<void> _payOrdr() async {
    if (_paying) return;
    final l10n = context.l10n;
    final lang = Localizations.localeOf(context).languageCode;
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    setState(() => _paying = true);
    final PlacedOrder order;
    try {
      order = await _sync.createOrder();
    } on OrderRefused catch (e) {
      if (!mounted) return;
      setState(() => _paying = false);
      messenger.showSnackBar(SnackBar(content: Text(OrdrProblems.text(e.problems.first, lang))));
      return;
    } on ApiException {
      if (!mounted) return;
      setState(() => _paying = false);
      messenger.showSnackBar(SnackBar(content: Text(l10n.orderFailed)));
      return;
    }
    ref.invalidate(ordersProvider);
    ref.invalidate(profileProvider);
    messenger.showSnackBar(
      SnackBar(
        content: Text(switch (order.flow) {
          'pull' =>
            lang == 'kk' ? 'Тапсырыс №${order.number}: шотты Kaspi.kz-те төлеңіз' : 'Заказ №${order.number}: оплатите счёт в Kaspi.kz',
          'redirect' => lang == 'kk' ? 'Тапсырыс №${order.number}: төлем бетін ашамыз' : 'Заказ №${order.number}: открываем оплату',
          _ => lang == 'kk' ? 'Тапсырыс №${order.number} қабылданды' : 'Заказ №${order.number} принят',
        }),
      ),
    );
    // Card payment opens inside the app over the orders list, which polls
    // the status and shows "paid" once the bank answers.
    router.go('/profile/orders');
    final url = order.paymentUrl;
    if (order.flow == 'redirect' && url != null) {
      unawaited(router.push(Uri(path: '/pay', queryParameters: {'url': '$url', 'order': '${order.number}'}).toString()));
    }
  }

  @override
  Widget build(BuildContext context) {
    return _buildOrdr(context);
  }
}

extension on _PaymentScreenState {
  /// Filled from the ORDR server cart.
  Widget _buildOrdr(BuildContext context) {
    final l10n = context.l10n;
    final kk = Localizations.localeOf(context).languageCode == 'kk';
    final server = ref.watch(ordrCartSyncProvider);
    final options = server?.paymentMethods ?? const <PaymentOption>[];
    final loyalty = _loyalty;
    final amount = server?.totals.payable ?? 0;
    final full = server?.totals.total ?? 0;
    final problem = server?.problems.firstOrNull;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            ScreenHeader(title: l10n.payment),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
                children: [
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(24), boxShadow: AppGloss.card),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 8,
                      children: [
                        Text(l10n.total, style: AppText.ui(13, color: AppColors.white)),
                        Text(formatTenge(amount), style: AppText.num(38, color: AppColors.white)),
                        if (full > amount)
                          Text(
                            formatTenge(full),
                            style: AppText.num(
                              12,
                              weight: FontWeight.w600,
                              color: const Color(0xE6FFFFFF),
                            ).copyWith(decoration: TextDecoration.lineThrough, decorationColor: const Color(0xE6FFFFFF)),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Padding(
                    padding: const EdgeInsets.all(4),
                    child: Text(l10n.payMethod, style: AppText.ui(15, weight: FontWeight.w700)),
                  ),
                  const SizedBox(height: 6),
                  if (server == null) const Center(child: CircularProgressIndicator(color: AppColors.primary, strokeWidth: 2.4)),
                  for (final m in options)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Opacity(
                        opacity: m.available ? 1 : .45,
                        child: _MethodTile(
                          selected: server?.paymentTypeId == m.typeId,
                          onTap: m.available ? () => unawaited(_choose(m).catchError((Object _) => null)) : () {},
                          leading: m.method == 'kaspi'
                              ? ClipRRect(
                                  borderRadius: BorderRadius.circular(6),
                                  child: Image.asset(
                                    'assets/images/kaspi_button_4.jpg',
                                    width: 72,
                                    height: 24,
                                    fit: BoxFit.cover,
                                    semanticLabel: 'Kaspi',
                                  ),
                                )
                              : Container(
                                  width: 72,
                                  height: 24,
                                  decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(6)),
                                  child: Icon(m.method == 'cash' ? Icons.payments_outlined : Icons.credit_card_rounded, size: 18),
                                ),
                          title: context.tr(m.name),
                          subtitle: switch (m.method) {
                            'kaspi' => l10n.kaspiSub,
                            'card' || 'tiptoppay' || 'online' => l10n.cardSub,
                            _ => m.fee > 0 ? '+ ${formatTenge(m.fee)}' : '',
                          },
                        ),
                      ),
                    ),
                  // Until January bonuses are only shown and earned in the app,
                  // never spent. Prod keeps `enabled` false until the customer
                  // joins (the site's sign-up page, opened in the app).
                  if (loyalty != null)
                    if ((!loyalty.enabled || !loyalty.member) && !ref.watch(joinedBonusHereProvider))
                      QCard(
                        padding: EdgeInsets.zero,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(22),
                          onTap: () async {
                            await joinBonusProgramme(context, ref);
                            if (mounted) unawaited(_loadOrdr());
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                            child: Row(
                              spacing: 12,
                              children: [
                                Container(
                                  width: 40,
                                  height: 40,
                                  alignment: Alignment.center,
                                  decoration: const BoxDecoration(color: AppColors.greenSoft, shape: BoxShape.circle),
                                  child: Text('B', style: AppText.num(14, color: AppColors.greenDark)),
                                ),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    spacing: 4,
                                    children: [
                                      Text(
                                        kk ? 'Бонустық бағдарламаға қосылу' : 'Вступить в бонусную программу',
                                        style: AppText.ui(15, weight: FontWeight.w700),
                                      ),
                                      Text(
                                        joinBonusHint(kk, loyalty.joinBonuses),
                                        style: AppText.ui(12, weight: FontWeight.w500, color: AppColors.muted, height: 1.3),
                                      ),
                                    ],
                                  ),
                                ),
                                const Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.outline),
                              ],
                            ),
                          ),
                        ),
                      )
                    else
                      _BonusInfo(
                        title: l10n.bonuses,
                        subtitle: [
                          if (loyalty.willEarn > 0)
                            kk ? 'Тапсырыс үшін +${formatThousands(loyalty.willEarn)}' : '+${formatThousands(loyalty.willEarn)} за заказ',
                          kk ? 'Шотта ${formatThousands(loyalty.balance)}' : 'На счёте ${formatThousands(loyalty.balance)}',
                        ].join(' · '),
                      ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                spacing: 12,
                children: [
                  if (problem != null)
                    Text(
                      OrdrProblems.text(problem, Localizations.localeOf(context).languageCode),
                      textAlign: TextAlign.center,
                      style: AppText.ui(13, weight: FontWeight.w600, color: AppColors.redDark),
                    )
                  else
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      spacing: 6,
                      children: [
                        const Icon(Icons.lock_outline_rounded, size: 14, color: AppColors.muted),
                        Text(
                          l10n.secure,
                          style: AppText.ui(12, weight: FontWeight.w500, color: AppColors.muted),
                        ),
                      ],
                    ),
                  PillButton(
                    label: l10n.pay,
                    trailing: formatTenge(amount),
                    loading: _paying,
                    onPressed: server == null || problem != null ? null : () => unawaited(_payOrdr()),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MethodTile extends StatelessWidget {
  const _MethodTile({required this.selected, required this.onTap, required this.leading, required this.title, required this.subtitle});

  final bool selected;
  final VoidCallback onTap;
  final Widget leading;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      button: true,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: AppColors.white,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: selected ? AppColors.red : Colors.transparent, width: 2),
          ),
          child: Row(
            spacing: 12,
            children: [
              leading,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    Text(title, style: AppText.ui(15, weight: FontWeight.w700)),
                    Text(
                      subtitle,
                      style: AppText.ui(12, weight: FontWeight.w500, color: AppColors.muted),
                    ),
                  ],
                ),
              ),
              RadioDot(selected: selected),
            ],
          ),
        ),
      ),
    );
  }
}

/// Bonus line at payment: information only, nothing to tap.
class _BonusInfo extends StatelessWidget {
  const _BonusInfo({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => QCard(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    child: Row(
      spacing: 12,
      children: [
        Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration: const BoxDecoration(color: AppColors.greenSoft, shape: BoxShape.circle),
          child: Text('B', style: AppText.num(14, color: AppColors.greenDark)),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              Text(title, style: AppText.ui(15, weight: FontWeight.w700)),
              Text(
                subtitle,
                style: AppText.ui(12, weight: FontWeight.w500, color: AppColors.muted, height: 1.3),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
