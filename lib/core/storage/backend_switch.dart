import 'key_value_store.dart';
import 'token_storage.dart';

/// Server the saved data was made with ('' for the mocks).
const backendKey = 'backend';

/// Drops what only makes sense on the server it came from when the app now
/// talks to another one (stand → prod, mocks → ORDR): the cart and
/// favorites hold that server's product ids, the cart token, session and
/// city are that server's too. Language, onboarding and the address stay.
///
/// Returns true when something was dropped (the session must not be used).
Future<bool> resetIfBackendChanged(KeyValueStore store, TokenStorage tokens, String backend) async {
  final saved = store.getString(backendKey);
  if (saved == backend) return false;
  final firstRun = saved == null && store.getString(StoreKeys.cart) == null && store.getString(StoreKeys.cartToken) == null;
  if (!firstRun) {
    for (final key in [StoreKeys.cart, StoreKeys.favorites, StoreKeys.cartToken, StoreKeys.cityId]) {
      await store.remove(key);
    }
    await tokens.clear().catchError((_) {});
  }
  await store.setString(backendKey, backend);
  return !firstRun;
}
