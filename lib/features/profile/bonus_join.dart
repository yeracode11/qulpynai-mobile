import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/storage/key_value_store.dart';
import '../../core/utils/launch.dart';
import '../../data/providers.dart';
import '../auth/auth_controller.dart';

/// Why the bonus card is empty and what joining gives.
String joinBonusHint(bool kk, int? joinBonuses) {
  final gift = joinBonuses != null && joinBonuses > 0;
  if (kk) {
    return 'Бонус жинау үшін бонустық бағдарламаға қосылыңыз${gift ? ' — қосылғаны үшін $joinBonuses бонус' : ''}';
  }
  return 'Чтобы копить бонусы, вступите в бонусную программу${gift ? ' — за вступление $joinBonuses бонусов' : ''}';
}

/// Phones that joined the bonus programme on the site page opened in the
/// app. Prod ORDR keeps `cart/loyalty` at enabled:false even after joining,
/// so without this the app would keep offering to join. Saved on the device.
class BonusJoinedNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() {
    final raw = ref.read(keyValueStoreProvider).getString(StoreKeys.bonusJoined);
    if (raw == null) return const {};
    try {
      final list = jsonDecode(raw);
      return list is List ? {for (final p in list) if (p is String) p} : const {};
    } on FormatException {
      return const {};
    }
  }

  void add(String phone) {
    if (phone.isEmpty || state.contains(phone)) return;
    state = {...state, phone};
    ref.read(keyValueStoreProvider).setString(StoreKeys.bonusJoined, jsonEncode(state.toList())).ignore();
  }
}

final bonusJoinedProvider = NotifierProvider<BonusJoinedNotifier, Set<String>>(BonusJoinedNotifier.new);

/// Whether the signed-in customer joined the programme from this device.
final joinedBonusHereProvider = Provider<bool>((ref) {
  final phone = ref.watch(authProvider)?.phone;
  return phone != null && ref.watch(bonusJoinedProvider).contains(phone);
});

/// Opens the site's sign-up page for the bonus programme (ORDR has no API
/// call for it yet). The page closes itself once the site shows the
/// customer's card (joined, or already a member); then the app remembers it
/// and stops offering to join. Reloads the balance either way.
Future<void> joinBonusProgramme(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  final kk = Localizations.localeOf(context).languageCode == 'kk';
  final joined = await context.push<bool>('/legal/${LegalDoc.bonusJoin.name}');
  if (joined == true) {
    final phone = ref.read(authProvider)?.phone;
    if (phone != null) ref.read(bonusJoinedProvider.notifier).add(phone);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          kk ? 'Сіз бонустық бағдарламадасыз. Бонустар әр тапсырыстан жиналады' : 'Вы в бонусной программе. Бонусы копятся с каждого заказа',
        ),
      ),
    );
  }
  ref.invalidate(profileProvider);
}
