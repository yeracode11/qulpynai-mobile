import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/storage/key_value_store.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/utils/l10n.dart';
import '../../core/utils/launch.dart';
import '../../core/widgets/buttons.dart';
import '../../data/models/app_release.dart';
import '../../data/providers.dart';

/// How long the update sheet stays away once shown for a version. A newer
/// version is offered straight away.
const updatePromptPause = Duration(days: 3);

/// Whether the sheet for [version] was shown less than [updatePromptPause] ago.
bool updateRecentlyOffered(KeyValueStore store, String version, DateTime now) {
  final saved = store.getString(StoreKeys.updateOffered)?.split('|');
  if (saved == null || saved.length != 2 || saved[0] != version) return false;
  final at = DateTime.tryParse(saved[1]);
  return at != null && now.difference(at) < updatePromptPause;
}

/// Offers a newer app version in a sheet over [child] (Home). Waits while
/// Home is covered by another screen or sheet, so an order isn't interrupted.
class UpdatePrompt extends ConsumerStatefulWidget {
  const UpdatePrompt({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<UpdatePrompt> createState() => _UpdatePromptState();
}

class _UpdatePromptState extends ConsumerState<UpdatePrompt> {
  bool _open = false;

  Future<void> _offer(AppRelease release) async {
    if (!mounted || _open || !TickerMode.valuesOf(context).enabled) return;
    if (Navigator.of(context, rootNavigator: true).canPop()) return;
    final store = ref.read(keyValueStoreProvider);
    final now = DateTime.now();
    if (updateRecentlyOffered(store, release.version, now)) return;
    store.setString(StoreKeys.updateOffered, '${release.version}|${now.toIso8601String()}').ignore();
    _open = true;
    try {
      await showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        backgroundColor: AppColors.white,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
        builder: (_) => _UpdateSheet(release: release),
      );
    } finally {
      _open = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    // Runs again when Home comes back into view, for a sheet that had to wait.
    final visible = TickerMode.valuesOf(context).enabled;
    final release = ref.watch(appUpdateProvider).value;
    if (visible && release != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_offer(release)));
    }
    return widget.child;
  }
}

class _UpdateSheet extends StatelessWidget {
  const _UpdateSheet({required this.release});

  final AppRelease release;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 16),
      child: SingleChildScrollView(
        padding: const EdgeInsetsDirectional.fromSTEB(20, 22, 20, 0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Text(l10n.updateTitle, style: AppText.heading(22, height: 1.25)),
            Text(
              l10n.updateText(release.version),
              style: AppText.ui(15, weight: FontWeight.w500, color: AppColors.muted, height: 1.35),
            ),
            const SizedBox(height: 4),
            PillButton(label: l10n.updateAction, onPressed: () => unawaited(openExternal(context, release.storeUrl))),
            PillButton(
              label: l10n.updateLater,
              color: AppColors.divider,
              foreground: AppColors.ink,
              shadow: false,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    );
  }
}
