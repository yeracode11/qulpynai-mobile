import 'package:flutter_test/flutter_test.dart';
import 'package:qulpynai_mobile/core/storage/backend_switch.dart';
import 'package:qulpynai_mobile/core/storage/key_value_store.dart';
import 'package:qulpynai_mobile/core/storage/token_storage.dart';

void main() {
  test('switching from the stand to prod drops the stand cart and session', () async {
    final store = MemoryStore();
    final tokens = MemoryTokenStorage();
    await store.setString(backendKey, 'https://api.ordr.kz/');
    await store.setString(StoreKeys.cart, '[{"id":"5"}]');
    await store.setString(StoreKeys.cartToken, 't');
    await store.setString(StoreKeys.locale, 'kk');
    await tokens.write('session');

    expect(await resetIfBackendChanged(store, tokens, 'https://api-v2.qulpynai.kz/'), isTrue);
    expect((store.getString(StoreKeys.cart), store.getString(StoreKeys.cartToken), await tokens.read()), (null, null, null));
    expect(store.getString(StoreKeys.locale), 'kk');

    // Same server next launch: nothing is touched.
    await store.setString(StoreKeys.cart, '[]');
    expect(await resetIfBackendChanged(store, tokens, 'https://api-v2.qulpynai.kz/'), isFalse);
    expect(store.getString(StoreKeys.cart), '[]');
  });

  test('an older install without the mark is treated as another server', () async {
    final store = MemoryStore();
    final tokens = MemoryTokenStorage();
    await store.setString(StoreKeys.cart, '[{"id":"5"}]');
    expect(await resetIfBackendChanged(store, tokens, 'https://api-v2.qulpynai.kz/'), isTrue);
    expect(store.getString(StoreKeys.cart), isNull);
  });
}
