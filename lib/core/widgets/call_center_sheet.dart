import 'package:material_ui/material_ui.dart';

import '../../data/models/models.dart';
import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import '../utils/format.dart';
import '../utils/l10n.dart';
import '../utils/launch.dart';
import 'buttons.dart';

/// Products ORDR marks `call_center_only` (e.g. «Облачко») can't go into an
/// online cart; like the site's "Через колл-центр", this sheet offers a call
/// or a WhatsApp chat with the call centre instead.
Future<void> showCallCenterSheet(BuildContext context, Product p) => showModalBottomSheet<void>(
  context: context,
  backgroundColor: AppColors.white,
  shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
  builder: (_) => _CallCenterSheet(product: p),
);

class _CallCenterSheet extends StatelessWidget {
  const _CallCenterSheet({required this.product});

  final Product product;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final phone = kzPhoneDigits(product.callCenterPhone) ?? Contacts.phone.replaceAll('+', '');
    final whatsapp = kzPhoneDigits(product.callCenterWhatsapp) ?? phone;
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
            Text(context.tr(product.name), style: AppText.heading(22, height: 1.25)),
            Text(
              l10n.callCenterOnlyText,
              style: AppText.ui(15, weight: FontWeight.w500, color: AppColors.muted, height: 1.35),
            ),
            const SizedBox(height: 4),
            PillButton(label: '${l10n.call} ${formatPhone('+$phone')}', onPressed: () => callPhone(context, '+$phone')),
            PillButton(
              label: l10n.whatsapp,
              color: AppColors.divider,
              foreground: AppColors.ink,
              shadow: false,
              onPressed: () => openWhatsApp(context, number: whatsapp, text: context.tr(product.name)),
            ),
          ],
        ),
      ),
    );
  }
}
