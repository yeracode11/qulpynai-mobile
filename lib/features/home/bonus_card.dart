import 'package:barcode_widget/barcode_widget.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/utils/format.dart';
import '../../core/utils/l10n.dart';
import '../../core/widgets/chips.dart';
import '../../core/widgets/max_brightness.dart';
import '../../data/models/models.dart';
import '../../data/providers.dart';
import '../auth/auth_controller.dart';
import '../profile/bonus_join.dart';

/// What the customer's bonus card tile and sheet show.
sealed class _CardView {
  const _CardView();
}

/// Guest: sign in first.
final class _SignIn extends _CardView {
  const _SignIn();
}

/// Signed in, profile still loading.
final class _Loading extends _CardView {
  const _Loading();
}

/// Not in the programme yet: join it.
final class _Join extends _CardView {
  const _Join();
}

/// No card and nothing to join: no programme in the city, or ORDR didn't
/// answer about it.
final class _Unavailable extends _CardView {
  const _Unavailable();
}

/// Card the till doesn't take now: frozen, or `show_code: false`.
final class _Blocked extends _CardView {
  const _Blocked(this.card);
  final BonusCard card;
}

/// Card to show at the till.
final class _Scan extends _CardView {
  const _Scan(this.card);
  final BonusCard card;
}

_CardView _cardView(WidgetRef ref) {
  if (!ref.watch(isSignedInProvider)) return const _SignIn();
  final profile = ref.watch(profileProvider).value;
  if (profile == null) return const _Loading();
  final card = profile.bonusCard;
  if (card == null) return profile.canJoinBonus ? const _Join() : const _Unavailable();
  return card.scannable ? _Scan(card) : _Blocked(card);
}

/// Opens the large QR code, sign-in for a guest, or joining the programme
/// for a customer without a card.
void openBonusCard(BuildContext context, WidgetRef ref) {
  switch (_cardView(ref)) {
    case _SignIn():
      context.push('/login?next=/home');
    case _Join():
      joinBonusProgramme(context).ignore();
    case _Unavailable():
      ref.invalidate(profileProvider); // ask again
    case _Loading():
      return;
    case _Scan() || _Blocked():
      showBonusQr(context).ignore();
  }
}

/// Inside of the home tile with the bonus card QR code, shown at the till
/// to earn bonuses: the code on a white card (Figma 1.0). The QR holds the
/// card number from ORDR `loyalty/profile`; the till finds the customer by
/// it. Without a card the tile says what to do instead.
class BonusQrTile extends ConsumerWidget {
  const BonusQrTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final view = _cardView(ref);
    final hint = switch (view) {
      _SignIn() => l10n.bonusCardSignIn,
      _Join() => l10n.bonusCardJoin,
      _Unavailable() => l10n.bonusCardUnavailable,
      _Blocked(:final card) => card.frozen ? l10n.bonusCardFrozen : l10n.bonusCardNotReady,
      _Loading() || _Scan() => null,
    };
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
          child: switch (view) {
            _Scan(:final card) => Center(
              child: AspectRatio(
                aspectRatio: 1,
                child: ExcludeSemantics(
                  child: BonusQr(data: card.number, background: const Color(0x00000000)),
                ),
              ),
            ),
            _ => Column(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 6,
              children: [
                const Icon(Icons.qr_code_2_rounded, size: 64, color: AppColors.inkSoft),
                if (hint != null)
                  Text(
                    hint,
                    textAlign: TextAlign.center,
                    style: AppText.ui(12, weight: FontWeight.w500, color: AppColors.inkSoft, height: 1.2),
                  ),
              ],
            ),
          },
        ),
      ),
    );
  }
}

/// QR code of a bonus card number, in the app's ink colour.
class BonusQr extends StatelessWidget {
  const BonusQr({super.key, required this.data, this.background = AppColors.white});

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

/// Large QR code or barcode to hold up to the till scanner, with the balance.
Future<void> showBonusQr(BuildContext context) => showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (c) => const _BonusQrSheet());

class _BonusQrSheet extends ConsumerWidget {
  const _BonusQrSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final profile = ref.watch(profileProvider).value;
    final view = _cardView(ref);
    return SafeArea(
      // Scrolls where the sheet is taller than a small phone's screen.
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            Text(l10n.bonusCard, style: AppText.heading(22)),
            Text(
              switch (view) {
                _Blocked(:final card) => card.frozen ? l10n.bonusCardFrozen : l10n.bonusCardNotReady,
                _ => l10n.bonusCardSub,
              },
              style: AppText.ui(14, color: AppColors.inkSoft),
              textAlign: TextAlign.center,
            ),
            if (view case _Scan(:final card)) ...[
              MaxBrightness(child: _CardCode(number: card.number)),
              Text(card.grouped, style: AppText.num(18)),
            ],
            if (profile != null) Text('${l10n.bonuses}: ${formatThousands(profile.bonus)}', style: AppText.num(20, color: AppColors.primaryInk)),
          ],
        ),
      ),
    );
  }
}

enum _CodeKind { qr, barcode }

/// The card number as one code at a time, so the till scanner can't catch
/// the wrong one: the QR code first, the barcode on the second tab.
class _CardCode extends StatefulWidget {
  const _CardCode({required this.number});

  final String number;

  @override
  State<_CardCode> createState() => _CardCodeState();
}

class _CardCodeState extends State<_CardCode> {
  static const _size = 240.0;

  _CodeKind _kind = _CodeKind.qr;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 20,
      children: [
        Segmented(
          options: [(_CodeKind.qr, l10n.bonusCodeQr), (_CodeKind.barcode, l10n.bonusCodeBarcode)],
          value: _kind,
          onChanged: (kind) => setState(() => _kind = kind),
          track: AppColors.bg,
          height: 52,
        ),
        // Same height for both codes: the sheet doesn't jump on switching.
        SizedBox(
          height: _size,
          child: Center(
            child: Semantics(
              label: switch (_kind) {
                _CodeKind.qr => l10n.bonusCodeQr,
                _CodeKind.barcode => l10n.bonusCodeBarcode,
              },
              image: true,
              child: switch (_kind) {
                _CodeKind.qr => SizedBox.square(dimension: _size, child: BonusQr(data: widget.number)),
                // Code 128 with the same digits, as on the site's card.
                _CodeKind.barcode => BarcodeWidget(
                  barcode: Barcode.code128(),
                  data: widget.number,
                  width: 320,
                  height: 140,
                  drawText: false,
                  color: AppColors.ink,
                  backgroundColor: AppColors.white,
                ),
              },
            ),
          ),
        ),
      ],
    );
  }
}
