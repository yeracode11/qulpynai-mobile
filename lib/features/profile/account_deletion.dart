import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/storage/key_value_store.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/utils/l10n.dart';
import '../../core/widgets/buttons.dart';
import '../../data/api/api_client.dart';
import '../../data/ordr/ordr_problems.dart';
import '../../data/providers.dart';
import '../auth/auth_controller.dart';
import '../cart/cart_controller.dart';
import '../favorites/favorites_controller.dart';
import 'bonus_join.dart';

/// ORDR's answer (400) while the customer still has an order in progress.
const accountActiveOrders = 'account.active_orders';

/// Deletes the signed-in customer's account in ORDR (`profile/delete`),
/// then forgets the session and what this device keeps about them.
/// Throws [ApiException] when ORDR refused or couldn't be reached
/// ([accountActiveOrders] while an order is in progress); nothing is wiped
/// then.
Future<void> deleteAccount(ProviderContainer container) async {
  await container.read(profileRepositoryProvider).deleteAccount();
  // The tokens died with the account: no auth/logout call, just forget them.
  await container.read(authProvider.notifier).signOut();
  await wipeCustomerData(container);
}

/// Forgets the customer's data on this device: cart, favorites, the guest
/// cart token and the delivery address. Language, city and the onboarding
/// flag are device settings and stay.
Future<void> wipeCustomerData(ProviderContainer container) async {
  final store = container.read(keyValueStoreProvider);
  await Future.wait([
    for (final key in const [StoreKeys.cart, StoreKeys.favorites, StoreKeys.cartToken, StoreKeys.address, StoreKeys.bonusJoined]) store.remove(key),
  ]);
  container
    ..invalidate(cartProvider)
    ..invalidate(favoritesProvider)
    ..invalidate(addressProvider)
    ..invalidate(bonusJoinedProvider)
    ..invalidate(profileProvider)
    ..invalidate(ordersProvider);
}

/// "Delete account" in the profile: confirm (bonuses burn), delete, then
/// show the profile as a guest sees it.
Future<void> confirmAccountDeletion(BuildContext context) async {
  final router = GoRouter.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final done = context.l10n.deleteAccountDone;
  final deleted = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (_) => const _DeleteAccountSheet(),
  );
  if (deleted != true) return;
  router.go('/profile');
  messenger.showSnackBar(SnackBar(content: Text(done)));
}

class _DeleteAccountSheet extends ConsumerStatefulWidget {
  const _DeleteAccountSheet();

  @override
  ConsumerState<_DeleteAccountSheet> createState() => _DeleteAccountSheetState();
}

class _DeleteAccountSheetState extends ConsumerState<_DeleteAccountSheet> {
  bool _sending = false;
  String? _error;

  Future<void> _delete() async {
    final l10n = context.l10n;
    setState(() {
      _sending = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    try {
      await deleteAccount(ProviderScope.containerOf(context, listen: false));
      if (mounted) navigator.pop(true);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _sending = false;
          _error = e.message == accountActiveOrders
              ? l10n.deleteAccountActiveOrders
              : OrdrProblems.error(e, Localizations.localeOf(context).languageCode, fallback: l10n.deleteAccountFailed);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return PopScope(
      canPop: !_sending,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 14,
            children: [
              Text(l10n.deleteAccountTitle, style: AppText.heading(22)),
              Text(l10n.deleteAccountBody, style: AppText.ui(15, height: 1.4, color: AppColors.inkBody)),
              if (_error case final error?)
                Semantics(
                  liveRegion: true,
                  child: Text(error, style: AppText.ui(14, color: AppColors.redDark, height: 1.35)),
                ),
              const SizedBox(height: 4),
              PillButton(
                label: l10n.deleteAccountConfirm,
                color: AppColors.red,
                loading: _sending,
                onPressed: _sending ? null : _delete,
              ),
              TextButton(
                onPressed: _sending ? null : () => Navigator.pop(context),
                style: TextButton.styleFrom(minimumSize: const Size(44, 48)),
                child: Text(l10n.deleteAccountKeep, style: AppText.ui(15, weight: FontWeight.w600)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
