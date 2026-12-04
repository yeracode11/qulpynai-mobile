import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/state/app_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/utils/format.dart';
import '../../core/utils/l10n.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/chips.dart';
import '../../core/widgets/visuals.dart';
import '../../data/api/api_client.dart';
import '../../data/ordr/ordr_cart.dart';
import '../../data/ordr/ordr_problems.dart';
import '../../data/providers.dart';
import '../auth/auth_controller.dart';
import '../cart/cart_controller.dart';
import '../cart/cart_screen.dart';
import 'store_picker.dart';

/// 1k — checkout: delivery/pickup, address, time slot, recipient.
/// With ORDR every choice is saved to the server cart, which answers with
/// the total and what still stops the order.
class CheckoutScreen extends ConsumerStatefulWidget {
  const CheckoutScreen({super.key});

  @override
  ConsumerState<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends ConsumerState<CheckoutScreen> {
  int _day = 0;
  int _slot = 0;
  final _comment = TextEditingController();
  final _coupon = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_saveChoices()));
  }

  @override
  void dispose() {
    _comment.dispose();
    _coupon.dispose();
    super.dispose();
  }

  OrdrCartSync get _sync => ref.read(ordrCartSyncProvider.notifier);

  /// ORDR slots for day [day]: as soon as possible (today only) and whole
  /// hours. Mock mode keeps the design's sample labels.
  List<DateTime?> _slotStarts(int day) {
    final now = DateTime.now();
    if (day == 0) {
      final next = DateTime(now.year, now.month, now.day, now.hour + 2);
      return [null, next, next.add(const Duration(hours: 1))];
    }
    final date = DateTime(now.year, now.month, now.day + day);
    return [
      for (final h in [10, 13, 16]) DateTime(date.year, date.month, date.day, h),
    ];
  }

  static String _hh(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:00';

  static String _local(DateTime t) => '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}T${_hh(t)}:00';

  /// Sends mode, place and time to ORDR; quiet on errors (the next choice
  /// sends them again, and problems show under the button).
  Future<void> _saveChoices() async {
    if (!_sync.enabled || ref.read(cartProvider).isEmpty) return;
    final pickup = ref.read(fulfilmentProvider) == FulfilmentMode.pickup;
    final start = _slotStarts(_day)[_slot];
    final fields = <String, Object?>{'mode': pickup ? 'pickup' : 'delivery', 'scheduled_at': start == null ? null : _local(start)};
    if (pickup) {
      final store = await ref.read(pickupStoreProvider.future);
      if (int.tryParse(store?.id ?? '') case final id?) fields['terminal_id'] = id;
    } else {
      final address = (await ref.read(profileProvider.future)).address;
      if (address.location case final p?) {
        fields.addAll({
          'coordinates': [p.lat, p.lng],
          'address': address.street.ru,
          'apartment': address.apartment,
          'floor': address.floor,
        });
      }
    }
    try {
      await _sync.update(fields);
    } on ApiException {
      return;
    }
  }

  /// Applies or clears the promo code; ORDR answers whether it worked.
  Future<void> _applyCoupon() async {
    final code = _coupon.text.trim();
    try {
      await _sync.update({'coupon_code': code.isEmpty ? null : code});
    } on ApiException {
      return;
    }
  }

  Future<void> _toPayment() async {
    final router = GoRouter.of(context);
    final signedIn = ref.read(isSignedInProvider);
    if (_sync.enabled && _comment.text.trim().isNotEmpty) {
      try {
        await _sync.update({'comment': _comment.text.trim()});
      } on ApiException {
        // The comment is optional; don't block payment on it.
      }
    }
    // Paying needs an account: unsigned users sign in first and come back here.
    unawaited(router.push(signedIn ? '/payment' : '/login?next=%2Fpayment'));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final mode = ref.watch(fulfilmentProvider);
    final pickup = mode == FulfilmentMode.pickup;
    final profile = ref.watch(profileProvider).value;
    final cart = ref.watch(cartProvider);
    final ordr = ref.watch(apiClientProvider) != null;
    final server = ref.watch(ordrCartSyncProvider);
    final store = pickup ? ref.watch(pickupStoreProvider).value : null;
    // Payment problems are solved on the next screen.
    final problem = server?.problems.where((p) => !OrdrProblems.isPayment(p)).firstOrNull;
    final total = server != null && server.totals.total > 0 ? server.totals.total : cart.total;
    final now = DateTime.now();
    final dayAfter = now.add(const Duration(days: 2));
    final days = [l10n.today, l10n.tomorrow, '${dayAfter.day.toString().padLeft(2, '0')}.${dayAfter.month.toString().padLeft(2, '0')}'];
    final slots = ordr
        ? [for (final t in _slotStarts(_day)) t == null ? l10n.asap : '${_hh(t)}–${_hh(t.add(const Duration(hours: 1)))}']
        : [l10n.asap, '14:00–15:00', '15:00–16:00'];
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            ScreenHeader(title: l10n.checkout),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                children: [
                  Segmented(
                    value: pickup ? FulfilmentMode.pickup : FulfilmentMode.delivery,
                    onChanged: (m) {
                      ref.read(fulfilmentProvider.notifier).set(m);
                      unawaited(_saveChoices());
                    },
                    options: [(FulfilmentMode.delivery, l10n.delivery), (FulfilmentMode.pickup, l10n.pickup)],
                  ),
                  const SizedBox(height: 12),
                  Material(
                    color: AppColors.white,
                    borderRadius: BorderRadius.circular(22),
                    elevation: 6,
                    shadowColor: const Color(0x401F1A17),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(22),
                      onTap: () async {
                        if (pickup) {
                          if (await pickPickupStore(context, ref) && mounted) unawaited(_saveChoices());
                          return;
                        }
                        await context.push('/address');
                        if (mounted) unawaited(_saveChoices());
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                        child: Row(
                          spacing: 12,
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: const BoxDecoration(color: AppColors.redSoft, shape: BoxShape.circle),
                              child: Icon(pickup ? Icons.storefront_outlined : Icons.place_outlined, size: 20, color: AppColors.red),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                spacing: 4,
                                children: [
                                  Text(
                                    pickup
                                        ? (store == null ? 'Qulpynai' : 'Qulpynai · ${store.name}')
                                        : (profile == null ? '…' : context.tr(profile.address.street)),
                                    style: AppText.ui(15, weight: FontWeight.w700),
                                  ),
                                  Text(
                                    pickup
                                        ? (store == null ? l10n.pickupSub : context.tr(store.address))
                                        : profile == null
                                        ? ''
                                        : l10n.apartment(profile.address.apartment, profile.address.floor),
                                    style: AppText.ui(12, weight: FontWeight.w500, color: AppColors.muted),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  QCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 12,
                      children: [
                        Text(l10n.whenDeliver, style: AppText.ui(15, weight: FontWeight.w700)),
                        Wrap(
                          spacing: 8,
                          children: [
                            for (var i = 0; i < days.length; i++)
                              QChip(
                                label: days[i],
                                selected: i == _day,
                                color: AppColors.bg,
                                selectedColor: AppColors.redSoft,
                                selectedForeground: AppColors.redDark,
                                onTap: () {
                                  setState(() {
                                    _day = i;
                                    if (ordr) _slot = 0;
                                  });
                                  unawaited(_saveChoices());
                                },
                              ),
                          ],
                        ),
                        Row(
                          spacing: 8,
                          children: [
                            for (var i = 0; i < slots.length; i++)
                              Expanded(
                                child: Semantics(
                                  selected: i == _slot,
                                  button: true,
                                  child: GestureDetector(
                                    onTap: () {
                                      setState(() => _slot = i);
                                      unawaited(_saveChoices());
                                    },
                                    child: AnimatedContainer(
                                      duration: const Duration(milliseconds: 150),
                                      height: 44,
                                      alignment: Alignment.center,
                                      padding: const EdgeInsets.symmetric(horizontal: 4),
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(color: i == _slot ? AppColors.red : AppColors.line, width: i == _slot ? 2 : 1.5),
                                      ),
                                      child: Text(
                                        slots[i],
                                        textAlign: TextAlign.center,
                                        style: i == 0
                                            ? AppText.ui(
                                                12,
                                                weight: FontWeight.w700,
                                                color: i == _slot ? AppColors.redDark : AppColors.ink,
                                                height: 1.15,
                                              )
                                            : AppText.num(13, color: i == _slot ? AppColors.redDark : AppColors.ink),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  QCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 10,
                      children: [
                        Text(l10n.recipient, style: AppText.ui(15, weight: FontWeight.w700)),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(
                              child: Text(
                                profile == null ? '' : context.tr(profile.name),
                                style: AppText.ui(14),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Text(profile == null ? '' : formatPhone(profile.phone), style: AppText.num(14, weight: FontWeight.w600)),
                          ],
                        ),
                        TextField(
                          controller: _comment,
                          style: AppText.ui(13, weight: FontWeight.w500),
                          decoration: InputDecoration(
                            hintText: l10n.commentHint,
                            hintStyle: AppText.ui(13, weight: FontWeight.w500, color: AppColors.muted),
                            filled: true,
                            fillColor: AppColors.bg,
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (ordr) ...[
                    const SizedBox(height: 12),
                    QCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 8,
                        children: [
                          Row(
                            spacing: 8,
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _coupon,
                                  textCapitalization: TextCapitalization.characters,
                                  textInputAction: TextInputAction.done,
                                  onSubmitted: (_) => unawaited(_applyCoupon()),
                                  style: AppText.ui(14, weight: FontWeight.w600),
                                  decoration: InputDecoration(
                                    hintText: 'Промокод',
                                    filled: true,
                                    fillColor: AppColors.bg,
                                    isDense: true,
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                                  ),
                                ),
                              ),
                              TextLink(
                                label: Localizations.localeOf(context).languageCode == 'kk' ? 'Қолдану' : 'Применить',
                                color: AppColors.tealDark,
                                onPressed: () => unawaited(_applyCoupon()),
                              ),
                            ],
                          ),
                          if (server?.coupon case final c?)
                            Text(
                              c.message ?? (c.applied ? '−${formatTenge(c.discount)}' : ''),
                              style: AppText.ui(12, weight: FontWeight.w600, color: c.applied ? AppColors.greenText : AppColors.redDark),
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            BottomSheetPanel(
              spacing: 12,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(l10n.total, style: AppText.ui(15)),
                    Text(formatTenge(total), style: AppText.num(22)),
                  ],
                ),
                if (problem != null)
                  Row(
                    spacing: 8,
                    children: [
                      const Icon(Icons.info_outline_rounded, size: 18, color: AppColors.redDark),
                      Expanded(
                        child: Text(
                          OrdrProblems.text(problem, Localizations.localeOf(context).languageCode),
                          style: AppText.ui(13, weight: FontWeight.w600, color: AppColors.redDark),
                        ),
                      ),
                    ],
                  ),
                PillButton(label: l10n.toPay, onPressed: cart.isEmpty || problem != null ? null : _toPayment),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
