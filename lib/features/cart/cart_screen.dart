import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/ordr/ordr_cart.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/utils/format.dart';
import '../../core/utils/l10n.dart';
import '../../core/utils/launch.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/visuals.dart';
import '../../data/models/models.dart';
import '../../data/ordr/ordr_problems.dart';
import '../../data/providers.dart';
import '../auth/auth_controller.dart';
import '../fulfilment/fulfilment_sheet.dart';
import 'cart_controller.dart';

/// 1j — cart with upsell and totals.
class CartScreen extends ConsumerWidget {
  const CartScreen({super.key});

  /// Clearing is destructive, so it's undoable instead of asking first.
  void _clearWithUndo(BuildContext context, WidgetRef ref) {
    final ctrl = ref.read(cartProvider.notifier);
    final saved = ref.read(cartProvider);
    ctrl.clear();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(context.l10n.cartCleared),
          action: SnackBarAction(label: context.l10n.undo, textColor: AppColors.white, onPressed: () => ctrl.restore(saved)),
        ),
      );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final cart = ref.watch(cartProvider);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            ScreenHeader(
              title: l10n.cart,
              actions: [
                if (!cart.isEmpty) TextLink(label: l10n.clear, color: AppColors.muted, onPressed: () => _clearWithUndo(context, ref)),
              ],
            ),
            Expanded(child: cart.isEmpty ? const _Empty() : _Lines(cart: cart)),
            if (!cart.isEmpty) _Totals(cart: cart),
          ],
        ),
      ),
    );
  }
}

class _Lines extends ConsumerWidget {
  const _Lines({required this.cart});

  final CartState cart;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final ctrl = ref.read(cartProvider.notifier);
    final upsell = [...?ref.watch(upsellProvider).value?.where((p) => !p.callCenterOnly && p.inStock)];
    // Lines ORDR won't sell now (stop list, out of hours): line id → reason.
    final unavailable = ref.watch(ordrCartSyncProvider)?.unavailable ?? const <String, String>{};
    // The catalog's copy of each product knows why it can't be sold
    // (call centre only, stop list); the saved cart line doesn't.
    final catalog = {for (final p in ref.watch(productsProvider(null)).value ?? const <Product>[]) p.id: p};
    final lang = Localizations.localeOf(context).languageCode;
    final place = fulfilmentLabel(context, ref);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
      children: [
        // Where the order goes: stock in the lines below is for this place.
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: QCard(
            padding: EdgeInsets.zero,
            child: ListTile(
              minTileHeight: 56,
              leading: Icon(
                ref.watch(fulfilmentProvider).atStore ? Icons.storefront_outlined : Icons.local_shipping_outlined,
                color: AppColors.primaryInk,
              ),
              title: Text(place.title, style: AppText.ui(12, weight: FontWeight.w500, color: AppColors.muted)),
              subtitle: Text(place.place, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.ui(15, weight: FontWeight.w700)),
              trailing: Text(lang == 'kk' ? 'Өзгерту' : 'Изменить', style: AppText.ui(13, weight: FontWeight.w700, color: AppColors.primaryInk)),
              onTap: () => unawaited(chooseFulfilment(context, ref)),
            ),
          ),
        ),
        for (final line in cart.lines)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: QCard(
              padding: const EdgeInsets.all(10),
              child: Row(
                spacing: 12,
                children: [
                  Container(
                    decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(18)),
                    child: ProductPhoto(asset: line.product.image, size: 72, radius: 18),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 6,
                      children: [
                        Text(context.tr(line.product.name), style: AppText.ui(14, height: 1.2)),
                        Text(
                          [
                            if (line.weightGrams > 0) formatWeight(line.weightGrams),
                            if (line.note?.isNotEmpty ?? false) '«${line.note}»',
                          ].join(' · '),
                          style: AppText.ui(12, weight: FontWeight.w500, color: AppColors.muted),
                        ),
                        if (unavailable[line.key] case final reason?)
                          _Unavailable(problem: OrdrProblems.line(catalog[line.product.id], reason), lang: lang)
                        else
                          Text(formatTenge(line.total), style: AppText.num(15)),
                      ],
                    ),
                  ),
                  QtyStepper(
                    vertical: true,
                    buttonSize: 36,
                    qty: line.qty,
                    incrementLabel: l10n.increase,
                    decrementLabel: l10n.decrease,
                    onIncrement: () => ctrl.increment(line.key),
                    onDecrement: () => ctrl.decrement(line.key),
                  ),
                ],
              ),
            ),
          ),
        if (upsell.isNotEmpty)
          QCard(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                Text(l10n.upsell, style: AppText.ui(15, weight: FontWeight.w700)),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 10,
                  children: [
                    for (final p in upsell)
                      Expanded(
                        child: Semantics(
                          button: true,
                          label: '${l10n.addToCart}: ${context.tr(p.name)}',
                          child: GestureDetector(
                            onTap: () => ctrl.add(p),
                            child: Column(
                              spacing: 6,
                              children: [
                                SizedBox.square(
                                  dimension: 64,
                                  child: Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      Positioned.fill(child: ProductPhoto(asset: p.image, size: 64)),
                                      Positioned(
                                        right: -4,
                                        bottom: -4,
                                        child: Container(
                                          width: 26,
                                          height: 26,
                                          decoration: const BoxDecoration(color: AppColors.primary, shape: BoxShape.circle),
                                          child: const Icon(Icons.add_rounded, size: 18, color: AppColors.white),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Text(context.tr(p.name), textAlign: TextAlign.center, style: AppText.ui(11, height: 1.2)),
                                Text(formatTenge(p.price), style: AppText.num(12, color: AppColors.muted)),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Totals extends ConsumerWidget {
  const _Totals({required this.cart});

  final CartState cart;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    // The server prices delivery once the address or mode is known; until
    // then only the goods are shown.
    final server = ref.watch(ordrCartSyncProvider);
    final priced = server != null && server.totals.total > 0;
    final subtotal = priced ? server.totals.subtotal : cart.subtotal;
    final int? fee = priced && server.mode == 'delivery' ? server.totals.deliveryFee : null;
    final total = priced ? server.totals.total : cart.subtotal;
    return BottomSheetPanel(
      children: [
        _row(l10n.subtotal, Text(formatTenge(subtotal), style: AppText.num(14, weight: FontWeight.w600))),
        if (fee != null)
          _row(
            l10n.delivery,
            fee == 0
                ? Text(
                    l10n.free,
                    style: AppText.ui(14, weight: FontWeight.w700, color: AppColors.greenText),
                  )
                : Text(formatTenge(fee), style: AppText.num(14, weight: FontWeight.w600)),
          ),
        const SizedBox(height: 6),
        PillButton(
          label: l10n.checkoutCta,
          trailing: formatTenge(total),
          // Ordering needs an account: guests sign in first, then land on checkout.
          onPressed: () => context.push(ref.read(isSignedInProvider) ? '/checkout' : '/login?next=%2Fcheckout'),
        ),
      ],
    );
  }

  Widget _row(String label, Widget value) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Text(
        label,
        style: AppText.ui(14, weight: FontWeight.w500, color: AppColors.inkSoft),
      ),
      value,
    ],
  );
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            const QLogo(height: 56),
            Text(l10n.cartEmpty, style: AppText.heading(24)),
            Text(
              l10n.cartEmptyText,
              textAlign: TextAlign.center,
              style: AppText.ui(14, weight: FontWeight.w500, color: AppColors.inkSoft),
            ),
            const SizedBox(height: 8),
            PillButton(
              label: l10n.toMenu,
              onPressed: () {
                context.pop();
                context.go('/menu');
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// White panel pinned to the bottom with rounded top corners.
class BottomSheetPanel extends StatelessWidget {
  const BottomSheetPanel({super.key, required this.children, this.spacing = 10});

  final List<Widget> children;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        boxShadow: [BoxShadow(color: Color(0x0F1F1A17), blurRadius: 24, offset: Offset(0, -8))],
      ),
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, spacing: spacing, children: children),
      ),
    );
  }
}

/// Why a cart line can't be ordered; a call-centre-only item also gets a
/// button that calls the call centre.
class _Unavailable extends StatelessWidget {
  const _Unavailable({required this.problem, required this.lang});

  final CartProblem problem;
  final String lang;

  @override
  Widget build(BuildContext context) {
    final phone = problem.meta['phone'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Text(
          OrdrProblems.lineText(problem, lang),
          style: AppText.ui(12, weight: FontWeight.w600, color: AppColors.red, height: 1.25),
        ),
        if (OrdrProblems.isCallCenter(problem))
          TextButton.icon(
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: const Size(44, 32),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              foregroundColor: AppColors.primary,
            ),
            onPressed: () => callPhone(context, phone is String ? phone : Contacts.phone),
            icon: const Icon(Icons.call_rounded, size: 16),
            label: Text(
              lang == 'kk' ? 'Колл-орталыққа қоңырау шалу' : 'Позвонить в колл-центр',
              style: AppText.ui(13, weight: FontWeight.w700, color: AppColors.primary),
            ),
          ),
      ],
    );
  }
}
