import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/utils/format.dart';
import '../../core/utils/l10n.dart';
import '../../data/api/api_client.dart';
import '../../data/providers.dart';
import '../auth/auth_controller.dart';

/// What the bonus QR code holds: the customer's phone as digits only
/// (`77001234567`), the key the till looks a loyalty customer up by.
String bonusQrData(String phone) => phone.replaceAll(RegExp(r'\D'), '');

/// Phone of the customer whose bonus card the home screen shows, or null
/// for a guest (ORDR mode without sign-in) or while the profile loads.
String? _cardPhone(WidgetRef ref) {
  if (ref.watch(apiClientProvider) != null && !ref.watch(isSignedInProvider)) return null;
  final phone = ref.watch(profileProvider).value?.phone;
  return phone == null || bonusQrData(phone).isEmpty ? null : phone;
}

/// Opens the large QR code, or sign-in for a guest.
void openBonusCard(BuildContext context, WidgetRef ref) {
  if (_cardPhone(ref) == null) {
    context.push('/login?next=/home');
  } else {
    showBonusQr(context).ignore();
  }
}

/// Inside of the home tile with the bonus card QR code, shown at the till
/// to earn and spend bonuses: the code on a white card (Figma 1.0). A guest
/// sees a sign-in prompt instead.
class BonusQrTile extends ConsumerWidget {
  const BonusQrTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final phone = _cardPhone(ref);
    return Semantics(
      label: l10n.bonusCard,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.white,
          borderRadius: BorderRadius.circular(17),
          boxShadow: const [
            BoxShadow(color: Color(0x141F1A17), blurRadius: 10, offset: Offset(0, 7)),
            BoxShadow(color: Color(0x0A1F1A17), blurRadius: 1.3, offset: Offset(0, 1)),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: phone == null
              ? Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  spacing: 6,
                  children: [
                    const Icon(Icons.qr_code_2_rounded, size: 64, color: AppColors.inkSoft),
                    Text(
                      l10n.bonusCardSignIn,
                      textAlign: TextAlign.center,
                      style: AppText.ui(12, weight: FontWeight.w500, color: AppColors.inkSoft, height: 1.2),
                    ),
                  ],
                )
              : Center(
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: ExcludeSemantics(
                      child: _Qr(data: bonusQrData(phone), background: const Color(0x00000000)),
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

class _Qr extends StatelessWidget {
  const _Qr({required this.data, this.background = AppColors.white});

  final String data;
  final Color background;

  @override
  Widget build(BuildContext context) => QrImageView(
    data: data,
    padding: EdgeInsets.zero,
    backgroundColor: background,
    eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: AppColors.ink),
    dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: AppColors.ink),
  );
}

/// Large QR code to hold up to the till scanner, with the balance.
Future<void> showBonusQr(BuildContext context) =>
    showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (c) => const _BonusQrSheet());

class _BonusQrSheet extends ConsumerWidget {
  const _BonusQrSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final profile = ref.watch(profileProvider).value;
    final phone = _cardPhone(ref);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            Text(l10n.bonusCard, style: AppText.heading(22)),
            Text(
              l10n.bonusCardSub,
              style: AppText.ui(14, color: AppColors.inkSoft),
              textAlign: TextAlign.center,
            ),
            if (phone != null)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 280),
                child: AspectRatio(
                  aspectRatio: 1,
                  child: Semantics(
                    label: l10n.bonusCard,
                    image: true,
                    child: _Qr(data: bonusQrData(phone)),
                  ),
                ),
              ),
            if (phone != null) Text(phone, style: AppText.ui(15, weight: FontWeight.w600)),
            if (profile != null)
              Text('${l10n.bonuses}: ${formatThousands(profile.bonus)}', style: AppText.num(20, color: AppColors.primaryInk)),
          ],
        ),
      ),
    );
  }
}
