import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/utils/launch.dart';
import '../../data/providers.dart';

/// Why the bonus card is empty and what joining gives.
String joinBonusHint(bool kk, int? joinBonuses) {
  final gift = joinBonuses != null && joinBonuses > 0;
  if (kk) {
    return 'Бонус жинау үшін бонустық бағдарламаға қосылыңыз${gift ? ' — қосылғаны үшін $joinBonuses бонус' : ''}';
  }
  return 'Чтобы копить бонусы, вступите в бонусную программу${gift ? ' — за вступление $joinBonuses бонусов' : ''}';
}

/// Opens the site's sign-up page for the bonus programme (ORDR has no API
/// call for it yet) and reloads the balance and the cart bonuses after.
Future<void> joinBonusProgramme(BuildContext context, WidgetRef ref) async {
  await context.push('/legal/${LegalDoc.bonusJoin.name}');
  ref.invalidate(profileProvider);
}
