import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app/app.dart';
import 'app/router.dart';
import 'core/storage/backend_switch.dart';
import 'core/storage/key_value_store.dart';
import 'core/storage/token_storage.dart';
import 'data/api/api_config.dart';
import 'features/auth/auth_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Production ORDR; without its key nothing works, so say so instead of
  // opening an app that can't load anything.
  final config = await ApiConfig.load();
  if (!config.hasKey) {
    debugPrint('ORDR key missing: put {"ORDR_API_KEY": "ordr_..."} into config/ordr.json (see config/ordr.example.json).');
    runApp(const MissingKeyApp());
    return;
  }

  // Read everything the first frame depends on (language, cart, session),
  // so the app opens straight into the right state.
  final store = await SharedPrefsStore.open();
  const tokens = SecureTokenStorage();
  // Cart, favorites and session from another server (e.g. the test stand) are useless here.
  await resetIfBackendChanged(store, tokens, config.baseUrl);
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
        apiConfigProvider.overrideWithValue(config),
        keyValueStoreProvider.overrideWithValue(store),
        tokenStorageProvider.overrideWithValue(tokens),
        initialSessionProvider.overrideWithValue(session),
      ],
      child: const QulpynaiApp(),
    ),
  );
}

/// Shown instead of the app when the build has no ORDR key.
class MissingKeyApp extends StatelessWidget {
  const MissingKeyApp({super.key});

  @override
  Widget build(BuildContext context) => const MaterialApp(
    debugShowCheckedModeBanner: false,
    home: Scaffold(
      body: SafeArea(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Center(
            child: Text(
              'Нет ключа ORDR.\n\n'
              'Положите в config/ordr.json строку {"ORDR_API_KEY": "ordr_…"} '
              '(образец: config/ordr.example.json) и запустите flutter run заново.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    ),
  );
}
