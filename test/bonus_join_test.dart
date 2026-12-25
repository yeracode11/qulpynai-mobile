import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:qulpynai_mobile/app/app.dart';
import 'package:qulpynai_mobile/app/router.dart';
import 'package:qulpynai_mobile/core/utils/launch.dart';
import 'package:qulpynai_mobile/data/api/api_client.dart';
import 'package:qulpynai_mobile/data/models/bonus_program.dart';
import 'package:qulpynai_mobile/data/ordr/ordr_loyalty.dart';
import 'package:qulpynai_mobile/features/profile/bonus_join.dart';

import 'support/fake_backend.dart';

/// ORDR's loyalty calls (API 1.5, section 10) as the document shows them.
class FakeLoyalty {
  Map<String, Object?> program = {
    'enabled': true,
    'provider': 'own',
    'mode': 'iikocard',
    'pilot': false,
    'flow': 'accrual_only',
    'level_window_days': 90,
    'accrual_lifetime_days': 90,
    'levels': [
      {'id': 1, 'name': 'Базовый', 'threshold_amount': 0, 'accrual_percent': 3},
    ],
    'rules_document': {'id': 12, 'version': '2026-12-01', 'url': 'https://qulpynai.kz/legal/loyalty-rules'},
    'personal_data_document': {'id': 3, 'version': '2026-08-10', 'url': null},
  };
  Map<String, Object?> state = {
    'case': 'known',
    'known': {'name': 'Айгуль Ахметова', 'birthday': '1990-04-12'},
    'missing': ['gender', 'city_id'],
    'locked': ['birthday'],
  };

  /// Errors for the next joins, in order: key and meta.
  final refusals = <(String, Map<String, Object?>)>[];
  final joins = <Map<String, Object?>>[];
  final joinCities = <String?>[];

  late final api = ApiClient(
    baseUrl: 'https://ordr.test/api/v2/external/',
    token: () => 'test',
    language: () => 'ru',
    httpClient: MockClient((r) async {
      http.Response send(int code, Object body) =>
          http.Response(jsonEncode(body), code, headers: {'content-type': 'application/json; charset=utf-8'});
      switch (r.url.path.split('/external/').last) {
        case 'loyalty/program':
          return send(200, {'data': program});
        case 'loyalty/join/state':
          return send(200, {'data': state});
        case 'loyalty/join' when r.method == 'POST':
          joins.add(jsonDecode(r.body) as Map<String, Object?>);
          joinCities.add(r.url.queryParameters['city_id']);
          if (refusals.isNotEmpty) {
            final (key, meta) = refusals.removeAt(0);
            return send(400, {
              'error': {'message': key, 'meta': meta},
            });
          }
          return send(200, {
            'data': {
              'card': {'number': '418203957716', 'status': 'active'},
              'contours_joined': 1,
              'pos_ready_in_minutes': 30,
              'profile': {
                'enabled': true,
                'member': true,
                'card': {'number': '418203957716', 'status': 'active', 'show_code': true},
                'contours': <Object?>[],
              },
            },
          });
        default:
          return send(404, {
            'error': {'message': 'error.not_found'},
          });
      }
    }),
  );
}

void main() {
  late FakeLoyalty server;
  setUp(() => server = FakeLoyalty());

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> open(WidgetTester tester, {bool signedIn = true}) async {
    tester.view.physicalSize = const Size(390, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(overrides: fakeBackend(signedIn: signedIn, api: server.api));
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const QulpynaiApp()));
    appRouter.go('/profile');
    await settle(tester);
    appRouter.push('/bonus/join');
    await settle(tester);
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).last);
    await tester.pump();
    await tester.tap(find.text(text).last);
    await settle(tester);
  }

  const personal = 'Я согласен(-на) на обработку персональных данных';
  const rules = 'Я принимаю положение о бонусной программе';

  testWidgets('a customer joins: asked only what is missing, consents and versions are sent, the card shows', (tester) async {
    await open(tester);
    expect(find.text('3% бонусами с каждого заказа'), findsOneWidget);
    expect(find.text('Бонусы действуют 90 дней'), findsOneWidget);
    expect(find.text('Айгуль Ахметова'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);

    // Nothing is ticked beforehand, and joining without consent isn't sent.
    expect(tester.widgetList<Checkbox>(find.byType(Checkbox)).map((c) => c.value), [false, false, false]);
    await tapText(tester, 'Вступить');
    expect(server.joins, isEmpty);
    expect(find.text('Заполните это поле'), findsOneWidget);
    expect(find.text('Чтобы вступить, отметьте первые два согласия'), findsOneWidget);

    await tapText(tester, 'Женский');
    await tapText(tester, personal);
    await tapText(tester, rules);
    await tapText(tester, 'Вступить');
    expect(server.joins.single, {
      'consents': {'personal_data': true, 'loyalty_rules': true, 'marketing': false},
      'document_versions': {'personal_data': '2026-08-10', 'loyalty_rules': '2026-12-01'},
      'profile': {'gender': 'female', 'city_id': 1},
    });
    expect(server.joinCities, ['1']);
    expect(find.text('Вы в бонусной программе'), findsOneWidget);
    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.text('4182 0395 7716'), findsOneWidget);
    expect(find.text('Карта заработает на кассе через 30 минут'), findsOneWidget);

    await tapText(tester, 'Готово');
    expect(find.byType(BonusJoinScreen), findsNothing);
  });

  testWidgets('updated documents have to be agreed to again', (tester) async {
    server.state = {'case': 'known', 'missing': <String>[]};
    server.refusals.add(('loyalty.document_outdated', const {}));
    await open(tester);
    await tapText(tester, personal);
    await tapText(tester, rules);
    server.program = {
      ...server.program,
      'rules_document': {'version': '2026-12-20', 'url': null},
    };
    await tapText(tester, 'Вступить');
    expect(find.textContaining('Документы программы обновились'), findsOneWidget);
    expect(tester.widgetList<Checkbox>(find.byType(Checkbox)).map((c) => c.value), [false, false, false]);

    await tapText(tester, personal);
    await tapText(tester, rules);
    await tapText(tester, 'Вступить');
    expect((server.joins.last['document_versions']! as Map)['loyalty_rules'], '2026-12-20');
    expect(server.joins.last.containsKey('profile'), isFalse);
    expect(find.text('Вы в бонусной программе'), findsOneWidget);
  });

  testWidgets('a field ORDR asks for only on joining appears in the form', (tester) async {
    server.state = {'case': 'known', 'missing': <String>[]};
    server.refusals.add((
      'loyalty.profile_incomplete',
      {
        'missing': ['name'],
      },
    ));
    await open(tester);
    await tapText(tester, personal);
    await tapText(tester, rules);
    await tapText(tester, 'Вступить');
    await tester.enterText(find.byType(TextField), 'Айгуль Ахметова');
    await tapText(tester, 'Вступить');
    expect(server.joins.last['profile'], {'name': 'Айгуль Ахметова'});
    expect(find.text('Вы в бонусной программе'), findsOneWidget);
  });

  testWidgets('a member sees that they are in, with no form', (tester) async {
    server.state = {
      'case': 'member',
      'card': {'number': '418203957716', 'status': 'active'},
    };
    await open(tester);
    expect(find.text('Вы в бонусной программе'), findsOneWidget);
    expect(find.text('Вступить'), findsNothing);
  });

  testWidgets('no programme in the city, or one in test mode: nothing to join', (tester) async {
    server.program = {...server.program, 'pilot': true};
    await open(tester);
    expect(find.text('В вашем городе бонусной программы пока нет'), findsOneWidget);
    expect(find.text('Вступить'), findsNothing);
  });

  testWidgets('a guest reads the terms and is asked to sign in', (tester) async {
    await open(tester, signedIn: false);
    expect(find.text('3% бонусами с каждого заказа'), findsOneWidget);
    expect(find.text('Войти'), findsWidgets);
    expect(find.text('Вступить'), findsNothing);
  });

  test('program: maxma is not supported, levels go from the lowest', () {
    expect(parseBonusProgram({'enabled': true, 'provider': 'maxma'}).joinable, isFalse);
    final p = parseBonusProgram({
      'enabled': true,
      'levels': [
        {'name': 'Золотой', 'threshold_amount': 50000, 'accrual_percent': 5},
        {'name': 'Базовый', 'threshold_amount': 0, 'accrual_percent': 3},
      ],
    });
    expect(p.levels.map((l) => l.percent), [3, 5]);
  });

  test('join state: a new customer fills everything, old bonuses add up', () {
    expect(parseBonusJoinState({'case': 'new'}).missing, BonusField.values.toSet());
    final s = parseBonusJoinState({
      'case': 'known',
      'missing': ['gender', 'something_new'],
      'opening_balances': [
        {'amount': 100},
        {'amount': 50},
      ],
    });
    expect(s.missing, {BonusField.gender});
    expect(s.openingBalance, 150);
  });

  test('consent links open in the app language', () {
    final doc = BonusDocument(version: '1', url: Uri.parse('https://qulpynai.kz/legal/loyalty-rules'));
    expect('${bonusDocumentUrl(doc, LegalDoc.loyaltyRules, 'ru')}', 'https://qulpynai.kz/ru/legal/loyalty-rules');
    expect('${bonusDocumentUrl(doc, LegalDoc.loyaltyRules, 'kk')}', 'https://qulpynai.kz/legal/loyalty-rules');
    expect('${bonusDocumentUrl(null, LegalDoc.personalData, 'ru')}', 'https://qulpynai.kz/ru/legal/personal-data-consent');
  });
}
