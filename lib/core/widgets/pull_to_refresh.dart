import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../theme/app_colors.dart';

/// Pull down to refresh: the iOS spinner on iPhone, the Material one on
/// Android. The scrollable inside must use [AlwaysScrollableScrollPhysics]
/// so a short page can still be pulled.
class PullToRefresh extends StatelessWidget {
  const PullToRefresh({super.key, required this.onRefresh, required this.child});

  final Future<void> Function() onRefresh;
  final Widget child;

  @override
  Widget build(BuildContext context) => RefreshIndicator.adaptive(
    onRefresh: onRefresh,
    color: AppColors.primary,
    edgeOffset: MediaQuery.paddingOf(context).top,
    child: child,
  );
}

/// Reloads the menu, banners and the customer's profile (bonus balance).
/// Errors are left to the screens, which show them in place.
Future<void> refreshCatalog(WidgetRef ref) async {
  // A new repository drops the ORDR menu kept in memory.
  ref
    ..invalidate(catalogRepositoryProvider)
    ..invalidate(categoriesProvider)
    ..invalidate(promosProvider)
    ..invalidate(promoStripProvider)
    ..invalidate(hitsProvider)
    ..invalidate(upsellProvider)
    ..invalidate(productsProvider)
    ..invalidate(productProvider)
    ..invalidate(profileProvider);
  await _settle([ref.read(categoriesProvider.future), ref.read(promosProvider.future), ref.read(hitsProvider.future)]);
}

/// Reloads the order history.
Future<void> refreshOrders(WidgetRef ref) async {
  ref.invalidate(ordersProvider);
  await _settle([ref.read(ordersProvider.future)]);
}

/// Reloads the profile and its bonus balance.
Future<void> refreshProfile(WidgetRef ref) async {
  ref.invalidate(profileProvider);
  await _settle([ref.read(profileProvider.future)]);
}

Future<void> _settle(List<Future<Object?>> futures) async {
  for (final f in futures) {
    try {
      await f;
    } on Object {
      // Shown by the screen's AsyncView; the spinner just stops.
    }
  }
}
