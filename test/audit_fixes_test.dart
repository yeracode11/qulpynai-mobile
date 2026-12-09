import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:qulpynai_mobile/data/mock/mock_data.dart';
import 'package:qulpynai_mobile/core/state/app_state.dart';
import 'package:qulpynai_mobile/core/storage/key_value_store.dart';
import 'package:qulpynai_mobile/data/api/api_client.dart';
import 'package:qulpynai_mobile/data/models/models.dart';
import 'package:qulpynai_mobile/data/ordr/ordr_cart.dart';
import 'package:qulpynai_mobile/data/providers.dart';
import 'package:qulpynai_mobile/features/auth/auth_controller.dart';
import 'package:qulpynai_mobile/features/cart/cart_controller.dart';

const _cake = Product(id: '71', categoryId: '7', name: LocalizedText.same('Павлова'), price: 750, weightGrams: 39);

http.Response _ok(Object? data) => http.Response(jsonEncode({'data': data}), 200, headers: {'content-type': 'application/json'});
http.Response _fail(int code, String key) => http.Response(
  jsonEncode({
    'error': {'message': key},
  }),
  code,
  headers: {'content-type': 'application/json'},
);

void main() {
  late List<String> paths;
  late http.Response? Function(String path) answer;
  late bool offline;

  ProviderContainer open({AuthSession? session, KeyValueStore? store}) {
    final c = ProviderContainer(
      overrides: [
        keyValueStoreProvider.overrideWithValue(store ?? MemoryStore()),
        initialSessionProvider.overrideWithValue(session),
        apiClientProvider.overrideWith(
          (ref) => ApiClient(
            baseUrl: 'https://api.ordr.kz/api/v2/external/',
            token: () => ref.read(authProvider)?.token,
            refreshSession: () => ref.read(authProvider.notifier).refresh(),
            onUnauthorized: () => ref.read(authProvider.notifier).signOut(),
            language: () => 'ru',
            httpClient: MockClient((r) async {
              final path = r.url.path.split('/external/').last;
              paths.add(path);
              if (offline) throw http.ClientException('offline');
              return answer(path) ?? _ok(<String, Object?>{});
            }),
          ),
        ),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  setUp(() {
    paths = [];
    offline = false;
    answer = (_) => null;
  });

  group('session', () {
    test('offline refresh: request fails as offline, session kept', () async {
      final c = open(
        session: const AuthSession(token: 'old', refreshToken: 'r', phone: '+7'),
      );
      var calls = 0;
      final api = ApiClient(
        baseUrl: 'https://api.ordr.kz/api/v2/external/',
        token: () => c.read(authProvider)?.token,
        refreshSession: () => c.read(authProvider.notifier).refresh(),
        onUnauthorized: () => c.read(authProvider.notifier).signOut(),
        language: () => 'ru',
        httpClient: MockClient((r) async {
          calls++;
          if (r.url.path.endsWith('auth/refresh')) throw http.ClientException('offline');
          return _fail(401, 'unauthorized');
        }),
      );
      // The auth repository uses the container's client; make it offline too.
      offline = true;
      await expectLater(api.get('profile'), throwsA(isA<ApiException>().having((e) => e.isNetwork, 'network', isTrue)));
      expect(c.read(authProvider), isNotNull, reason: 'no sign-out when the refresh could not reach the server');
      expect(calls, 1);
    });

    test('a refused refresh signs out', () async {
      final c = open(
        session: const AuthSession(token: 'old', refreshToken: 'r', phone: '+7'),
      );
      answer = (path) => switch (path) {
        'profile' => _fail(401, 'unauthorized'),
        'auth/refresh' => _fail(401, 'invalid_refresh_token'),
        _ => null,
      };
      await expectLater(c.read(apiClientProvider)!.get('profile'), throwsA(isA<ApiException>()));
      await pumpEventQueue();
      expect(c.read(authProvider), isNull);
    });

    test('a 401 for an old token after another refresh just repeats, no second refresh', () async {
      final c = open(
        session: const AuthSession(token: 'old', refreshToken: 'r', phone: '+7'),
      );
      var token = 'old';
      final api = ApiClient(
        baseUrl: 'https://api.ordr.kz/api/v2/external/',
        token: () => token,
        refreshSession: () async => fail('must not refresh again'),
        language: () => 'ru',
        httpClient: MockClient((r) async {
          if (r.headers['Authorization'] == 'Bearer old') {
            token = 'new'; // refreshed by another request meanwhile
            return _fail(401, 'unauthorized');
          }
          return _ok({'ok': true});
        }),
      );
      expect(await api.get('profile'), {
        'data': {'ok': true},
      });
      expect(c.read(authProvider), isNotNull);
    });
  });

  test('a guest has no orders and no request is made', () async {
    final c = open();
    expect(await c.read(ordersProvider.future), isEmpty);
    expect(paths, isNot(contains('orders')));
  });

  test('no order when the cart could not be sent first', () async {
    final c = open(
      session: const AuthSession(token: 't', phone: '+7'),
    );
    c.read(ordrCartSyncProvider);
    c.read(cartProvider.notifier).add(_cake);
    answer = (path) => path == 'cart/items/save' ? _fail(500, 'server_error') : null;
    await expectLater(c.read(ordrCartSyncProvider.notifier).createOrder(), throwsA(isA<ApiException>()));
    expect(paths, isNot(contains('order/create')));
    expect(c.read(cartProvider).isEmpty, isFalse, reason: 'the cart is kept');
  });

  group('address', () {
    test('kept on the device for guests, survives a restart', () {
      final store = MemoryStore();
      final c = open(store: store);
      expect(c.read(addressProvider).isEmpty, isTrue);
      c
          .read(addressProvider.notifier)
          .set(const Address(street: LocalizedText.same('Абая, 10'), apartment: '12', floor: '3', location: GeoPoint(43.24, 76.91)));
      final again = open(store: store).read(addressProvider);
      expect((again.street.ru, again.apartment, again.floor, again.location?.lat), ('Абая, 10', '12', '3', 43.24));
    });

    test('with ORDR the zones are the site snapshot, never the mocks', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final c = open();
      final zones = await c.read(deliveryZonesProvider.future);
      expect(zones, hasLength(15));
      expect(zones.any((z) => MockData.deliveryZones.any((m) => m.id == z.id && m.name == z.name)), isFalse);
    });
  });

  testWidgets('order status is not polled while the app is in the background', (tester) async {
    final c = open(
      session: const AuthSession(token: 't', phone: '+7'),
    );
    answer = (path) => path == 'orders'
        ? _ok([
            {'id': 1, 'order_number': 101, 'status': 'CookingStarted', 'total': 1500, 'items': <Object?>[]},
          ])
        : null;
    final sub = c.listen(ordersProvider, (_, _) {});
    addTearDown(sub.close);
    await tester.runAsync(() => c.read(ordersProvider.future));
    int polls() => paths.where((p) => p == 'orders').length;
    expect(polls(), 1);

    c.read(appForegroundProvider.notifier).set(false);
    await tester.pump(ordersPollInterval * 3);
    await tester.runAsync(pumpEventQueue);
    expect(polls(), 1, reason: 'no requests in the background');

    c.read(appForegroundProvider.notifier).set(true);
    await tester.pump();
    await tester.runAsync(() => c.read(ordersProvider.future));
    expect(polls(), 2, reason: 'one check right after coming back');
  });
}
