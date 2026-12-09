import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app/app.dart';
import 'app/router.dart';
import 'core/storage/backend_switch.dart';
import 'core/storage/key_value_store.dart';
import 'core/storage/token_storage.dart';
import 'data/api/api_client.dart';
import 'features/auth/auth_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Read everything the first frame depends on (language, cart, session),
  // so the app opens straight into the right state.
  final store = await SharedPrefsStore.open();
  const tokens = SecureTokenStorage();
  // Cart, favorites and session from another server (e.g. the test stand) are useless here.
  await resetIfBackendChanged(store, tokens, apiBaseUrl);
  AuthSession? session;
  try {
    session = AuthSession.tryParse(await tokens.read());
  } on Exception {
    // Keychain/Keystore unreadable (e.g. after a restore to a new phone): start signed out.
    await tokens.clear().catchError((_) {});
  }

  // Onboarding is shown once; after that the app opens on Home.
  if (store.getString(StoreKeys.onboardingSeen) != null) appRouter.go('/home');

  runApp(
    ProviderScope(
      overrides: [
        keyValueStoreProvider.overrideWithValue(store),
        tokenStorageProvider.overrideWithValue(tokens),
        initialSessionProvider.overrideWithValue(session),
      ],
      child: const QulpynaiApp(),
    ),
  );
}
