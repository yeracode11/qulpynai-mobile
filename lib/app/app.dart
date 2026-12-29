import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/state/app_state.dart';
import '../core/theme/app_theme.dart';
import '../data/ordr/ordr_cart.dart';
import '../data/providers.dart';
import '../features/update/update_gate.dart';
import '../l10n/app_localizations.dart';
import 'router.dart';

class QulpynaiApp extends ConsumerWidget {
  const QulpynaiApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Keeps the ORDR cart in step with the device cart.
    ref.listen(ordrCartSyncProvider, (_, _) {});
    // Reloads the menu and its stock after a long time in the background.
    ref.listen(menuFreshnessProvider, (_, _) {});
    // Tells ORDR the chosen delivery address or pickup store.
    ref.listen(fulfilmentSyncProvider, (_, _) {});
    return MaterialApp.router(
      title: 'Qulpynai',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      routerConfig: appRouter,
      // An outdated app shows only the "update" screen.
      builder: (_, child) => UpdateGate(child: child ?? const SizedBox.shrink()),
      locale: ref.watch(localeProvider),
      supportedLocales: AppLocalizations.supportedLocales,
      // material_ui ships its own MaterialLocalizations, so use its delegates
      // rather than the deprecated flutter_localizations ones.
      localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
    );
  }
}
