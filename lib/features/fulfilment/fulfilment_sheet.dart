import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/state/app_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/utils/l10n.dart';
import '../../data/providers.dart';
import '../checkout/store_picker.dart';

/// Before the first item goes into the cart, asks how the order is received
/// (as qulpynai.kz does): a delivery address or a pickup store. ORDR checks
/// stock for that place, so an item missing there shows in the cart right
/// away instead of at checkout. Returns whether a choice is in place.
Future<bool> ensureFulfilment(BuildContext context, WidgetRef ref) async {
  if (ref.read(fulfilmentChosenProvider)) return true;
  return chooseFulfilment(context, ref);
}

/// The "Получение заказа" sheet: delivery (address on the map) or pickup
/// (store list). Returns whether the customer finished a choice.
Future<bool> chooseFulfilment(BuildContext context, WidgetRef ref) async {
  final mode = await showModalBottomSheet<FulfilmentMode>(
    context: context,
    useSafeArea: true,
    backgroundColor: AppColors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (_) => const _FulfilmentSheet(),
  );
  if (mode == null || !context.mounted) return false;
  if (mode == FulfilmentMode.delivery) {
    await context.push('/address');
    if (!context.mounted || ref.read(addressProvider).location == null) return false;
  } else {
    await pickPickupStore(context, ref);
    if (!context.mounted || ref.read(pickupStoreIdProvider) == null) return false;
  }
  ref.read(fulfilmentProvider.notifier).set(mode);
  ref.read(fulfilmentChosenProvider.notifier).set(true);
  return true;
}

/// Switches between delivery and pickup; asks for the address or the store
/// when that place isn't known yet.
Future<void> switchFulfilment(BuildContext context, WidgetRef ref, FulfilmentMode mode) async {
  ref.read(fulfilmentProvider.notifier).set(mode);
  if (mode.atStore && ref.read(pickupStoreIdProvider) == null) {
    await pickPickupStore(context, ref);
  } else if (!mode.atStore && ref.read(addressProvider).location == null) {
    await context.push('/address');
  }
  if (!context.mounted) return;
  final placed = mode.atStore ? ref.read(pickupStoreIdProvider) != null : ref.read(addressProvider).location != null;
  if (placed) ref.read(fulfilmentChosenProvider.notifier).set(true);
}

/// "Самовывоз · Карасу" / "Доставка · ул. Абая, 10" for headers and the cart.
({String title, String place}) fulfilmentLabel(BuildContext context, WidgetRef ref) {
  final l10n = context.l10n;
  final kk = Localizations.localeOf(context).languageCode == 'kk';
  final chosen = ref.watch(fulfilmentChosenProvider);
  final mode = ref.watch(fulfilmentProvider);
  if (!chosen) return (title: kk ? 'Тапсырысты алу' : 'Получение заказа', place: kk ? 'Таңдаңыз' : 'Выбрать');
  if (mode.atStore) {
    final store = ref.watch(pickupStoreIdProvider) == null ? null : ref.watch(pickupStoreProvider).value;
    return (title: l10n.pickup, place: store?.name ?? (kk ? 'Дүкенді таңдаңыз' : 'Выберите магазин'));
  }
  final address = ref.watch(addressProvider);
  return (title: l10n.delivery, place: address.street.ru.trim().isEmpty ? l10n.addAddress : context.tr(address.street));
}

class _FulfilmentSheet extends ConsumerWidget {
  const _FulfilmentSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final kk = Localizations.localeOf(context).languageCode == 'kk';
    final modes = ref.watch(cityModesProvider);
    final address = ref.watch(addressProvider);
    final storeId = ref.watch(pickupStoreIdProvider);
    final store = storeId == null ? null : ref.watch(pickupStoreProvider).value;
    final current = ref.watch(fulfilmentChosenProvider) ? ref.watch(fulfilmentProvider) : null;
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(20, 22, 20, 0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Text(kk ? 'Тапсырысты алу' : 'Получение заказа', style: AppText.heading(22, height: 1.25)),
            Text(
              kk
                  ? 'Мекенжайға немесе дүкенге қарай қолда бар тауарлар мен жеткізу бағасы өзгереді'
                  : 'От адреса или магазина зависят доступные товары и цена доставки',
              style: AppText.ui(14, weight: FontWeight.w500, color: AppColors.muted, height: 1.35),
            ),
            if (modes.contains('delivery'))
              _Option(
                icon: Icons.local_shipping_outlined,
                title: l10n.delivery,
                subtitle: address.location == null ? l10n.addAddress : context.tr(address.street),
                selected: current == FulfilmentMode.delivery,
                onTap: () => Navigator.of(context).pop(FulfilmentMode.delivery),
              ),
            if (modes.contains('pickup'))
              _Option(
                icon: Icons.storefront_outlined,
                title: l10n.pickup,
                subtitle: store?.name ?? (kk ? 'Дүкенді таңдаңыз' : 'Выберите магазин'),
                selected: current == FulfilmentMode.pickup,
                onTap: () => Navigator.of(context).pop(FulfilmentMode.pickup),
              ),
          ],
        ),
      ),
    );
  }
}

class _Option extends StatelessWidget {
  const _Option({required this.icon, required this.title, required this.subtitle, required this.selected, required this.onTap});

  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: Material(
      color: selected ? AppColors.primary.withValues(alpha: .08) : AppColors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: selected ? AppColors.primary : AppColors.line, width: selected ? 2 : 1.5),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            spacing: 14,
            children: [
              Icon(icon, color: AppColors.primaryInk, size: 26),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 3,
                  children: [
                    Text(title, style: AppText.ui(16, weight: FontWeight.w700)),
                    Text(subtitle, maxLines: 2, style: AppText.ui(13, weight: FontWeight.w500, color: AppColors.muted)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: AppColors.outline),
            ],
          ),
        ),
      ),
    ),
  );
}
