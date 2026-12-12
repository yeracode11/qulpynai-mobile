import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:qulpynai_mobile/core/storage/key_value_store.dart';
import 'package:qulpynai_mobile/core/storage/token_storage.dart';
import 'package:qulpynai_mobile/data/api/api_client.dart';
import 'package:qulpynai_mobile/data/providers.dart';
import 'package:qulpynai_mobile/data/repositories/repositories.dart';
import 'package:qulpynai_mobile/data/site/site_content.dart';
import 'package:qulpynai_mobile/features/auth/auth_controller.dart';
import 'package:qulpynai_mobile/features/cart/cart_controller.dart';
import 'package:qulpynai_mobile/features/favorites/favorites_controller.dart';
import 'package:qulpynai_mobile/features/profile/account_deletion.dart';

class _FakeDeletion implements AccountDeletionRepository {
  _FakeDeletion(this.answers);

  final List<Object> answers; // int days, or an exception to throw
  final asked = <String>[];

  @override
  Future<int> requestDeletion(AuthSession session) async {
    asked.add(session.token);
    final answer = answers.removeAt(0);
    if (answer is Exception) throw answer;
    return answer as int;
  }
}

class _RefreshingAuth extends MockAuthRepository {
  const _RefreshingAuth();

  @override
  Future<AuthSession?> refresh(AuthSession session) async =>
      AuthSession(token: 'fresh', refreshToken: 'r2', phone: session.phone);
}

void main() {
  const session = AuthSession(token: 'old', refreshToken: 'r1', phone: '+77001234567');

  ({ProviderContainer container, MemoryStore store, MemoryTokenStorage tokens}) setUp(_FakeDeletion repo) {
    final store = MemoryStore({
      StoreKeys.cart: '[]',
      StoreKeys.favorites: '["p1"]',
      StoreKeys.cartToken: 'guest',
      StoreKeys.address: '{}',
      StoreKeys.locale: 'kk',
      StoreKeys.onboardingSeen: '1',
    });
    final tokens = MemoryTokenStorage();
    final container = ProviderContainer(
      overrides: [
        keyValueStoreProvider.overrideWithValue(store),
        tokenStorageProvider.overrideWithValue(tokens),
        initialSessionProvider.overrideWithValue(session),
        authRepositoryProvider.overrideWithValue(const _RefreshingAuth()),
        accountDeletionRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(container.dispose);
    return (container: container, store: store, tokens: tokens);
  }

  test('deletion request signs out and wipes customer data, keeps device settings', () async {
    final repo = _FakeDeletion([7]);
    final (:container, :store, tokens: _) = setUp(repo);
    expect(container.read(favoritesProvider), {'p1'});

    expect(await deleteAccount(container), 7);

    expect(repo.asked, ['old']);
    expect(container.read(authProvider), isNull);
    for (final key in [StoreKeys.cart, StoreKeys.favorites, StoreKeys.cartToken, StoreKeys.address]) {
      expect(store.getString(key), isNull, reason: key);
    }
    expect(store.getString(StoreKeys.locale), 'kk');
    expect(store.getString(StoreKeys.onboardingSeen), '1');
    expect(container.read(favoritesProvider), isEmpty);
    expect(container.read(cartProvider).isEmpty, isTrue);
  });

  test('an expired token is renewed once and the request repeated', () async {
    final repo = _FakeDeletion([const ApiException('expired', statusCode: 401), 7]);
    final (:container, store: _, tokens: _) = setUp(repo);

    expect(await deleteAccount(container), 7);
    expect(repo.asked, ['old', 'fresh']);
    expect(container.read(authProvider), isNull);
  });

  test('a failed request keeps the customer signed in and their data', () async {
    final repo = _FakeDeletion([const ApiException('site: offline')]);
    final (:container, :store, tokens: _) = setUp(repo);

    await expectLater(deleteAccount(container), throwsA(isA<ApiException>()));
    expect(container.read(authProvider)?.token, 'old');
    expect(store.getString(StoreKeys.favorites), '["p1"]');
  });

  test('site request carries the ORDR token, key and address; no body', () async {
    late http.Request sent;
    final site = SiteContentRepository(
      'https://site.test',
      httpClient: MockClient((req) async {
        sent = req;
        return http.Response.bytes(utf8.encode(jsonEncode({'id': 3, 'status': 'new', 'deleteWithinDays': 5})), 201);
      }),
    );
    final repo = SiteAccountDeletionRepository(site, apiKey: 'key', ordrUrl: 'https://ordr.test/ext/');

    expect(await repo.requestDeletion(session), 5);
    expect(sent.method, 'POST');
    expect(sent.url.toString(), 'https://site.test/api/mobile/account-deletion/');
    expect(sent.headers['Authorization'], 'Bearer old');
    expect(sent.headers['X-Api-Key'], 'key');
    expect(sent.headers['X-Ordr-Url'], 'https://ordr.test/ext/');
    expect(sent.body, isEmpty);
  });

  test('site errors become ApiException with the status', () async {
    final site = SiteContentRepository('https://site.test', httpClient: MockClient((_) async => http.Response('', 401)));
    await expectLater(
      site.requestAccountDeletion(token: 't'),
      throwsA(isA<ApiException>().having((e) => e.statusCode, 'statusCode', 401)),
    );
  });
}
