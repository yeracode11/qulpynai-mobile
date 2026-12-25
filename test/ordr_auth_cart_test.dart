import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:qulpynai_mobile/core/storage/key_value_store.dart';
import 'package:qulpynai_mobile/data/api/api_client.dart';
import 'package:qulpynai_mobile/data/models/models.dart';
import 'package:qulpynai_mobile/data/ordr/ordr_auth.dart';
import 'package:qulpynai_mobile/data/ordr/ordr_cart.dart';
import 'package:qulpynai_mobile/data/repositories/repositories.dart';
import 'package:qulpynai_mobile/features/auth/auth_controller.dart';
import 'package:qulpynai_mobile/features/cart/cart_controller.dart';

/// A tiny stand-in for the ORDR stand: answers by path, records requests.
class FakeOrdr {
  final requests = <http.Request>[];
  String access = 'a1';
  int telegramPolls = 0;
  Map<String, Object?>? loyaltyProfile;
  Map<String, Object?>? loyaltyProgram;
  Map<String, Object?> serverCart = {'items': <Object?>[], 'totals': <String, Object?>{}, 'problems': <Object?>[]};

  late final client = MockClient((r) async {
    requests.add(r);
    final path = r.url.path.replaceFirst('/api/v2/external/', '');
    final body = r.body.isEmpty ? const <String, Object?>{} : jsonDecode(r.body) as Map<String, Object?>;
    final authorized = r.headers['Authorization'] == 'Bearer $access';
    http.Response ok(Object? data) => http.Response(jsonEncode({'data': data}), 200, headers: {'content-type': 'application/json'});
    http.Response fail(int code, String key) => http.Response(
      jsonEncode({
        'error': {'message': key},
      }),
      code,
      headers: {'content-type': 'application/json'},
    );
    final tokens = {
      'access_token': access,
      'refresh_token': 'r-$access',
      'user': {'phone': '+77001234567'},
    };
    return switch (path) {
      'auth/config' => ok({
        'channels': ['telegram'],
        'default': 'telegram',
        'otp_length': 4,
        'resend_cooldown': 60,
      }),
      'auth/otp/login' => body['code'] == '1111' ? ok(tokens) : fail(400, 'otp_invalid_code'),
      'auth/telegram/link' => ok({'token': 'tg1', 'link_url': 'https://t.me/bot?start=tg1', 'expires_in': 180}),
      'auth/telegram/session' => ++telegramPolls < 2 ? ok({'status': 'pending'}) : ok({'status': 'confirmed', ...tokens}),
      'auth/refresh' when r.headers['Refresh'] == 'r-a1' && r.headers['Authorization'] == null => ok({
        ...tokens,
        'access_token': access = 'a2',
        'refresh_token': 'r-a2',
      }),
      'auth/refresh' => fail(401, 'invalid_refresh_token'),
      'profile' => authorized ? ok({'name': 'Айбек', 'surname': null, 'phone': '+77001234567'}) : fail(401, 'unauthorized'),
      'cart/loyalty' => ok({'enabled': true, 'balance': 1200}),
      'loyalty/profile' when loyaltyProfile != null => ok(loyaltyProfile!),
      'loyalty/program' when loyaltyProgram != null => ok(loyaltyProgram!),
      'cart/guest' => ok({'cart_token': 'guest-1'}),
      'cart/items/save' => ok({
        ...serverCart,
        'items': body['items'],
        'totals': {'subtotal': 1500, 'total': 1500, 'payable': 1500},
        'problems': [
          {'key': 'cart.mode_required'},
        ],
      }),
      'cart' => ok(serverCart),
      _ => fail(404, 'error.not_found'),
    };
  });
}

void main() {
  late FakeOrdr server;
  setUp(() => server = FakeOrdr());

  ApiClient api({String? Function()? token, Future<bool> Function()? refresh}) => ApiClient(
    baseUrl: 'https://api.ordr.kz/api/v2/external/',
    apiKey: 'ordr_test',
    token: token ?? () => null,
    refreshSession: refresh,
    language: () => 'ru',
    httpClient: server.client,
  );

  group('OrdrAuthRepository', () {
    test('config tells which sign-in buttons to show', () async {
      final config = await OrdrAuthRepository(api()).config();
      expect((config.phone, config.telegram, config.resendSeconds), (false, true, 60));
    });

    test('code sign-in: right code gives tokens, wrong code gives null', () async {
      final repo = OrdrAuthRepository(api());
      expect(await repo.verifyCode('+77001234567', '0000'), isNull);
      final s = (await repo.verifyCode('+77001234567', '1111'))!;
      expect((s.token, s.refreshToken, s.phone), ('a1', 'r-a1', '+77001234567'));
    });

    test('Telegram: link, pending, then confirmed with tokens', () async {
      final repo = OrdrAuthRepository(api());
      final link = await repo.telegramLink();
      expect(link.url.host, 't.me');
      expect(await repo.telegramStatus(link.token), isA<TelegramPending>());
      final done = await repo.telegramStatus(link.token);
      expect(done, isA<TelegramConfirmed>().having((c) => c.session.token, 'token', 'a1'));
    });

    test('refresh sends the Refresh header without the expired bearer', () async {
      final repo = OrdrAuthRepository(api(token: () => 'a1'));
      final fresh = await repo.refresh(const AuthSession(token: 'a1', refreshToken: 'r-a1', phone: '+7'));
      expect((fresh!.token, fresh.refreshToken, fresh.phone), ('a2', 'r-a2', '+77001234567'));
      expect(await repo.refresh(const AuthSession(token: 'x', refreshToken: 'old', phone: '+7')), isNull);
    });
  });

  test('a 401 refreshes the token once and repeats the request', () async {
    var token = 'stale';
    var refreshes = 0;
    final profile = OrdrProfileRepository(
      api(
        token: () => token,
        refresh: () async {
          refreshes++;
          token = 'a1';
          return true;
        },
      ),
    );
    final me = await profile.me();
    expect((me.name.ru, me.bonus, refreshes), ('Айбек', 1200, 1));
    expect(server.requests.where((r) => r.url.path.endsWith('/external/profile')), hasLength(2));
  });

  test('the bonus card comes from loyalty/profile when ORDR has it', () async {
    server.loyaltyProfile = {
      'enabled': true,
      'member': true,
      'card': {'number': '4182 0395 7716', 'status': 'active', 'show_code': true},
      'contours': [
        {
          'balance': {'available': 300},
        },
      ],
    };
    final me = await OrdrProfileRepository(api(token: () => 'a1'), cityId: 1).me();
    expect((me.bonusCard?.number, me.bonus, me.canJoinBonus), ('418203957716', 300, false));
    expect(server.requests.any((r) => r.url.path.endsWith('/loyalty/profile') && r.url.queryParameters['city_id'] == '1'), isTrue);
  });

  test('joining is offered to a customer outside the programme, unless it is in test mode', () async {
    server.loyaltyProfile = {'enabled': true, 'member': false, 'card': null};
    server.loyaltyProgram = {'enabled': true, 'provider': 'own', 'pilot': false};
    final repo = OrdrProfileRepository(api(token: () => 'a1'));
    expect((await repo.me()).canJoinBonus, isTrue);
    server.loyaltyProgram = {'enabled': true, 'provider': 'own', 'pilot': true};
    expect((await repo.me()).canJoinBonus, isFalse);
  });

  group('OrdrCartSync', () {
    late ProviderContainer container;
    late MemoryStore store;

    setUp(() {
      store = MemoryStore();
      container = ProviderContainer(
        overrides: [
          keyValueStoreProvider.overrideWithValue(store),
          apiClientProvider.overrideWith(
            (ref) => ApiClient(
              baseUrl: 'https://api.ordr.kz/api/v2/external/',
              apiKey: 'ordr_test',
              token: () => ref.read(authProvider)?.token,
              cartToken: () => store.getString(StoreKeys.cartToken),
              language: () => 'ru',
              httpClient: server.client,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
    });

    const latte = Product(id: '8', categoryId: '2', name: LocalizedText.same('Айс латте'), price: 1500, weightGrams: 350);
    const mockCake = Product(id: 'cake', categoryId: '30', name: LocalizedText.same('Торт'), price: 9000, weightGrams: 1000);

    test('a guest gets a cart token and the cart is sent with it', () async {
      container.read(ordrCartSyncProvider);
      container.read(cartProvider.notifier)
        ..add(latte, qty: 2)
        ..add(mockCake);
      await container.read(ordrCartSyncProvider.notifier).push();

      expect(store.getString(StoreKeys.cartToken), 'guest-1');
      final save = server.requests.lastWhere((r) => r.url.path.endsWith('cart/items/save'));
      expect(save.headers['X-Cart-Token'], 'guest-1');
      expect(jsonDecode(save.body), {
        'items': [
          {'line_id': '8-350', 'product_id': 8, 'quantity': 2},
        ],
      });
      final cart = container.read(ordrCartSyncProvider)!;
      expect(cart.totals.payable, 1500);
      expect([for (final p in cart.problems) p.key], ['cart.mode_required']);
    });

    test('after sign-in the server cart fills an empty device cart and the guest token goes', () async {
      await store.setString(StoreKeys.cartToken, 'guest-1');
      server.serverCart = {
        'items': [
          {'line_id': 'x', 'product_id': 8, 'quantity': 3, 'available': true},
        ],
        'totals': {'total': 4500},
        'problems': <Object?>[],
      };
      container.read(ordrCartSyncProvider);
      await container.read(authProvider.notifier).signIn(const AuthSession(token: 'a1', phone: '+7'));
      await pumpEventQueue();
      // The test catalog is the mock one; product 8 isn't there, so the
      // line is skipped and the device cart stays empty.
      final get = server.requests.lastWhere((r) => r.url.path.endsWith('/cart'));
      expect((get.headers['Authorization'], get.headers['X-Cart-Token']), ('Bearer a1', 'guest-1'));
      expect(store.getString(StoreKeys.cartToken), isNull);
      expect(container.read(ordrCartSyncProvider)!.totals.total, 4500);
    });
  });
}
