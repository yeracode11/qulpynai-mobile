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
import 'package:qulpynai_mobile/features/auth/auth_controller.dart';

/// Profile tab on ORDR: a guest is asked to sign in, and a customer who
/// came through Telegram without a name sees their phone instead.
void main() {
  Future<ProviderContainer> open(
    WidgetTester tester, {
    AuthSession? session,
    Map<String, Object?> loyalty = const {'enabled': false},
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        initialSessionProvider.overrideWithValue(session),
        apiClientProvider.overrideWith(
          (ref) => ApiClient(
            baseUrl: 'https://api.ordr.kz/api/v2/external/',
            token: () => ref.read(authProvider)?.token,
            language: () => 'ru',
            httpClient: MockClient((r) async {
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

  testWidgets('a customer outside the bonus programme is told to join on the site', (tester) async {
    await open(
      tester,
      session: const AuthSession(token: 't', phone: '+77001234567'),
      loyalty: {'enabled': true, 'member': false, 'balance': 0, 'join_bonuses': 500},
    );
    expect(find.text('Вступить в программу'), findsNothing, reason: 'joining is on the site only');
    expect(find.textContaining('на сайте qulpynai.kz — за вступление 500 бонусов'), findsOneWidget);
  });

  testWidgets('loyalty off (not signed up yet on prod) still shows the balance', (tester) async {
    await open(
      tester,
      session: const AuthSession(token: 't', phone: '+77001234567'),
      loyalty: {'enabled': false, 'balance': 1500},
    );
    expect(find.text(formatThousands(1500)), findsWidgets);
    expect(find.textContaining('на сайте qulpynai.kz'), findsOneWidget);
  });

  testWidgets('a member sees no join button', (tester) async {
    await open(
      tester,
      session: const AuthSession(token: 't', phone: '+77001234567'),
      loyalty: {'enabled': true, 'member': true, 'balance': 1200},
    );
    expect(find.text('Вступить в программу'), findsNothing);
  });
}
