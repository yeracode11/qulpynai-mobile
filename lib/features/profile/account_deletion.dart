import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/storage/key_value_store.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/utils/l10n.dart';
import '../../core/widgets/buttons.dart';
import '../../data/api/api_client.dart';
import '../../data/providers.dart';
import '../auth/auth_controller.dart';
import '../cart/cart_controller.dart';
import '../favorites/favorites_controller.dart';

/// How long deletion takes while it goes through a manager (see
/// [AccountDeletionRepository]); the confirmation promises this.
const accountDeletionDays = 7;

/// Asks to delete the signed-in customer's account, then signs out and
/// wipes what this device keeps about them. Returns in how many days the
/// account is gone. Throws [ApiException] when the request failed; nothing
/// is wiped then.
Future<int> deleteAccount(ProviderContainer container) async {
  final auth = container.read(authProvider.notifier);
  final session = container.read(authProvider);
  if (session == null) throw StateError('deleteAccount: not signed in');
  final repo = container.read(accountDeletionRepositoryProvider);
  int days;
  try {
    days = await repo.requestDeletion(session);
  } on ApiException catch (e) {
    // ORDR tokens live an hour: renew once and repeat.
    if (!e.isUnauthorized || !await auth.refresh()) rethrow;
    days = await repo.requestDeletion(container.read(authProvider)!);
  }
  await auth.logOut();
  await wipeCustomerData(container);
  return days;
}

/// Forgets the customer's data on this device: cart, favorites, the guest
/// cart token and the delivery address. Language, city and the onboarding
/// flag are device settings and stay.
Future<void> wipeCustomerData(ProviderContainer container) async {
  final store = container.read(keyValueStoreProvider);
  await Future.wait([
    for (final key in const [StoreKeys.cart, StoreKeys.favorites, StoreKeys.cartToken, StoreKeys.address]) store.remove(key),
  ]);
  container
    ..invalidate(cartProvider)
    ..invalidate(favoritesProvider)
    ..invalidate(addressProvider)
    ..invalidate(profileProvider)
    ..invalidate(ordersProvider);
}

/// "Delete account" in the profile: confirm, send the request, then tell
/// the customer when the account will be gone and go home signed out.
Future<void> confirmAccountDeletion(BuildContext context) async {
  final router = GoRouter.of(context);
  final days = await showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    builder: (_) => const _DeleteAccountSheet(),
  );
  if (days == null || !context.mounted) return;
  final l10n = context.l10n;
  await showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(l10n.deleteAccountDoneTitle, style: AppText.heading(20)),
      content: Text(l10n.deleteAccountDoneBody(days), style: AppText.ui(15, height: 1.4)),
      actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text(l10n.close))],
    ),
  );
  router.go('/home');
}

class _DeleteAccountSheet extends ConsumerStatefulWidget {
  const _DeleteAccountSheet();

  @override
  ConsumerState<_DeleteAccountSheet> createState() => _DeleteAccountSheetState();
}

class _DeleteAccountSheetState extends ConsumerState<_DeleteAccountSheet> {
  bool _sending = false;
  bool _failed = false;

  Future<void> _delete() async {
    setState(() {
      _sending = true;
      _failed = false;
    });
    final navigator = Navigator.of(context);
    try {
      final days = await deleteAccount(ProviderScope.containerOf(context, listen: false));
      if (mounted) navigator.pop(days);
    } on ApiException {
      if (mounted) {
        setState(() {
          _sending = false;
          _failed = true;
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
              Text(l10n.deleteAccountBody(accountDeletionDays), style: AppText.ui(15, height: 1.4, color: AppColors.inkBody)),
              if (_failed)
                Semantics(
                  liveRegion: true,
                  child: Text(l10n.deleteAccountFailed, style: AppText.ui(14, color: AppColors.redDark, height: 1.35)),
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
