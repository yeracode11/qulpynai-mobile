import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/state/app_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/utils/l10n.dart';
import '../../core/utils/launch.dart';
import '../../core/widgets/buttons.dart';
import '../../data/models/app_release.dart';
import '../../data/providers.dart';

/// Replaces the whole app ([child]) with [UpdateScreen] when the installed
/// version is older than the one in the store. Until the site has answered,
/// or when it can't be reached, the app works as usual.
class UpdateGate extends ConsumerWidget {
  const UpdateGate({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final release = ref.watch(appUpdateProvider).value;
    // Back from the store or another app: ask again, so the screen goes
    // away once the admin switches the requirement off.
    ref.listen(appForegroundProvider, (was, now) {
      if (was == false && now && ref.read(appUpdateProvider).value != null) ref.invalidate(appUpdateProvider);
    });
    return release == null ? child : UpdateScreen(release: release);
  }
}

/// "Update the app": no way past it but the store.
class UpdateScreen extends StatelessWidget {
  const UpdateScreen({super.key, required this.release});

  final AppRelease release;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      backgroundColor: AppColors.white,
      body: SafeArea(
        minimum: const EdgeInsets.only(bottom: 16),
        child: Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Center(
                  // Scrolls when large text doesn't fit.
                  child: SingleChildScrollView(
                    child: Column(
                      spacing: 12,
                      children: [
                        Container(
                          width: 96,
                          height: 96,
                          margin: const EdgeInsets.only(bottom: 12),
                          decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: .12), shape: BoxShape.circle),
                          child: const Icon(Icons.system_update_rounded, size: 44, color: AppColors.primary),
                        ),
                        Text(l10n.updateTitle, textAlign: TextAlign.center, style: AppText.heading(26, height: 1.2)),
                        Text(
                          l10n.updateText(release.version),
                          textAlign: TextAlign.center,
                          style: AppText.ui(16, weight: FontWeight.w500, color: AppColors.muted, height: 1.4),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              PillButton(label: l10n.updateAction, onPressed: () => unawaited(openExternal(context, release.storeUrl))),
            ],
          ),
        ),
      ),
    );
  }
}
