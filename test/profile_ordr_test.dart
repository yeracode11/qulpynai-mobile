import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qulpynai_mobile/app/app.dart';
import 'package:qulpynai_mobile/app/router.dart';
import 'package:qulpynai_mobile/core/utils/format.dart';
import 'package:qulpynai_mobile/data/api/api_client.dart';
import 'package:qulpynai_mobile/core/storage/key_value_store.dart';
import 'package:qulpynai_mobile/data/models/models.dart';
import 'package:qulpynai_mobile/data/providers.dart';
import 'package:qulpynai_mobile/features/orders/order_details_screen.dart';
import 'package:qulpynai_mobile/features/auth/auth_controller.dart';

/// Profile tab on ORDR: a guest is asked to sign in, and a customer who
/// came through Telegram without a name sees their phone instead.
void main() {
  var deleteCalls = 0;
  setUp(() => deleteCalls = 0);

  Future<ProviderContainer> open(
    WidgetTester tester, {
    AuthSession? session,
    Map<String, Object?> loyalty = const {'enabled': false},
    http.Response Function()? onDelete,
    Map<String, String> stored = const {},
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        initialSessionProvider.overrideWithValue(session),
        keyValueStoreProvider.overrideWithValue(MemoryStore(stored)),
        apiClientProvider.overrideWith(
          (ref) => ApiClient(
            baseUrl: 'https://api.ordr.kz/api/v2/external/',
            token: () => ref.read(authProvider)?.token,
            language: () => 'ru',
            httpClient: MockClient((r) async {
              if (r.url.path.endsWith('/profile/delete')) {
                deleteCalls++;
                return onDelete?.call() ?? http.Response(jsonEncode({'data': {'deleted': true}}), 200);
              }
              final data = switch (r.url.path.split('/external/').last) {
                'profile' => {'id': 1, 'name': null, 'surname': null, 'phone': '+77001234567'},
                'cart/loyalty' => loyalty,
                'auth/config' => {
                  'channels': ['telegram'],
                },
                _ => null,
              };
              return http.Response(jsonEncode({'data': data}), 200, headers: {'content-type': 'application/json'});
            }),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const QulpynaiApp()));
    appRouter.go('/profile');
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    return container;
  }

  testWidgets('a guest is asked to sign in', (tester) async {
    await open(tester);
    expect(find.text('Войдите, чтобы видеть бонусы и заказы'), findsOneWidget);
    await tester.tap(find.text('Войти'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Войти через Telegram'), findsOneWidget);
  });

  testWidgets('a customer without a name sees the phone', (tester) async {
    await open(
      tester,
      session: const AuthSession(token: 't', phone: '+77001234567'),
    );
    // Avatar placeholder (the tab bar shows the same icon).
    expect(find.widgetWithIcon(CircleAvatar, Icons.person_rounded), findsOneWidget);
    expect(find.textContaining('700 123'), findsWidgets);
  });

  testWidgets('a customer outside the bonus programme is offered to join', (tester) async {
    await open(
      tester,
      session: const AuthSession(token: 't', phone: '+77001234567'),
      loyalty: {'enabled': true, 'member': false, 'balance': 0, 'join_bonuses': 500},
    );
    expect(find.text('Вступить в программу'), findsOneWidget);
    expect(find.textContaining('за вступление 500 бонусов'), findsOneWidget);
  });

  testWidgets('loyalty off (not signed up yet on prod) shows the balance and offers to join', (tester) async {
    await open(
      tester,
      session: const AuthSession(token: 't', phone: '+77001234567'),
      loyalty: {'enabled': false, 'balance': 1500},
    );
    expect(find.text(formatThousands(1500)), findsWidgets);
    expect(find.text('Вступить в программу'), findsOneWidget);
  });

  testWidgets('after joining on the site page in the app, the join offer goes away', (tester) async {
    await open(
      tester,
      session: const AuthSession(token: 't', phone: '+77001234567'),
      loyalty: {'enabled': false, 'balance': 0},
      stored: {StoreKeys.bonusJoined: '["+77001234567"]'},
    );
    expect(find.text('Вступить в программу'), findsNothing);
  });

  testWidgets('a member sees no join button', (tester) async {
    await open(
      tester,
      session: const AuthSession(token: 't', phone: '+77001234567'),
      loyalty: {'enabled': true, 'member': true, 'balance': 1200},
    );
    expect(find.text('Вступить в программу'), findsNothing);
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> askToDelete(WidgetTester tester) async {
    await tester.drag(find.byType(ListView).first, const Offset(0, -2000));
    await settle(tester);
    await tester.tap(find.text('Удалить аккаунт'));
    await settle(tester);
    expect(find.text('Удалить аккаунт?'), findsOneWidget);
    expect(find.textContaining('бонусы сгорят'), findsOneWidget);
    await tester.tap(find.text('Удалить'));
    await settle(tester);
  }

  testWidgets('a customer deletes the account and sees the guest profile', (tester) async {
    final container = await open(tester, session: const AuthSession(token: 't', phone: '+77001234567'));
    container.read(keyValueStoreProvider).setString(StoreKeys.cartToken, 'guest').ignore();

    await askToDelete(tester);

    expect(deleteCalls, 1);
    expect(container.read(authProvider), isNull);
    expect(container.read(keyValueStoreProvider).getString(StoreKeys.cartToken), isNull);
    expect(find.text('Аккаунт удалён'), findsOneWidget);
    expect(find.text('Войдите, чтобы видеть бонусы и заказы'), findsOneWidget);
  });

  testWidgets('with an order in progress the account stays and the customer is told why', (tester) async {
    final container = await open(
      tester,
      session: const AuthSession(token: 't', phone: '+77001234567'),
      onDelete: () => http.Response(jsonEncode({'error': {'message': 'account.active_orders'}}), 400),
    );

    await askToDelete(tester);

    expect(deleteCalls, 1);
    expect(container.read(authProvider)?.token, 't');
    expect(find.text('Удалить аккаунт можно после того, как завершится текущий заказ'), findsOneWidget);
  });

  test('app links from payment open the order', () {
    expect(appLinkLocation(Uri.parse('qulpynai://order/1042')), '/profile/orders/1042');
    expect(appLinkLocation(Uri.parse('qulpynai:///order/7')), '/profile/orders/7');
    expect(appLinkLocation(Uri.parse('qulpynai://order/01JD8Z')), '/profile/orders/01JD8Z');
    expect(appLinkLocation(Uri.parse('qulpynai://something')), '/home');
    expect(appLinkLocation(Uri.parse('/profile/orders/5')), isNull);
  });

  testWidgets('qulpynai://order/<id> from the OS opens that order and polls it', (tester) async {
    final container = await open(tester, session: const AuthSession(token: 't', phone: '+77001234567'));
    await tester.binding.handlePushRoute('qulpynai://order/1042');
    await settle(tester);
    expect(appRouter.state.matchedLocation, '/profile/orders/1042');
    expect(container.read(ordersFastPollProvider), isNotNull);
  });

  testWidgets('just back from paying, an unpaid order reads "checking payment" for 3 minutes', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final order = Order(
      id: 'A1',
      number: 18362,
      total: 5000,
      date: DateTime(2026, 12, 18),
      status: OrderStatus.awaitingPayment,
      itemsCount: 1,
      paymentUrl: Uri.parse('https://pay.example/1'),
    );
    final container = ProviderContainer(
      overrides: [
        initialSessionProvider.overrideWithValue(const AuthSession(token: 't', phone: '+77001234567')),
        keyValueStoreProvider.overrideWithValue(MemoryStore()),
        ordersProvider.overrideWith((ref) async {
          ref.watch(ordersFastPollProvider);
          return [order];
        }),
        apiClientProvider.overrideWith(
          (ref) => ApiClient(
            baseUrl: 'https://api.ordr.kz/api/v2/external/',
            token: () => 't',
            language: () => 'ru',
            httpClient: MockClient((r) async => http.Response(jsonEncode({'data': null}), 200, headers: {'content-type': 'application/json'})),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const QulpynaiApp()));
    appRouter.go('/profile/orders');
    await settle(tester);
    expect(find.text('Ожидает оплаты'), findsOneWidget);
    expect(find.text('Оплатить'), findsOneWidget);

    container.read(ordersFastPollProvider.notifier).start();
    await tester.pump();
    await tester.pump();
    expect(find.text('Проверяем оплату…'), findsOneWidget);
    expect(find.text('Оплатить'), findsNothing);

    await tester.pump(ordersFastPollFor);
    await tester.pump();
    await tester.pump();
    expect(container.read(ordersFastPollProvider), isNull);
    expect(find.text('Ожидает оплаты'), findsOneWidget);
  });

  test('the order screen finds an order by ORDR id or by number', () {
    final orders = [
      Order(id: '01JD8Z', number: 18362, total: 1, date: DateTime(2026), status: OrderStatus.accepted, itemsCount: 1),
      Order(id: '7', number: 1042, total: 1, date: DateTime(2026), status: OrderStatus.accepted, itemsCount: 1),
    ];
    expect(OrderDetailsScreen.find(orders, '01JD8Z')?.number, 18362);
    expect(OrderDetailsScreen.find(orders, '7')?.number, 1042); // id wins over a number
    expect(OrderDetailsScreen.find(orders, '18362')?.number, 18362);
    expect(OrderDetailsScreen.find(orders, 'nope'), isNull);
  });
}
