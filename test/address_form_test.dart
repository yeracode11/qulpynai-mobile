import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qulpynai_mobile/app/app.dart';
import 'package:qulpynai_mobile/app/router.dart';
import 'package:qulpynai_mobile/core/geo/geo.dart';
import 'package:qulpynai_mobile/data/api/api_client.dart';
import 'package:qulpynai_mobile/data/providers.dart';

import 'support/fake_backend.dart';

/// Set SHOTS=1 (with --update-goldens) to also write PNGs of each step.
final _shots = Platform.environment['SHOTS'] == '1';

Future<void> _loadFonts() async {
  final loader = FontLoader('Onest');
  for (final w in [400, 500, 600, 700, 800]) {
    loader.addFont(rootBundle.load('assets/fonts/Onest-$w.ttf'));
  }
  await loader.load();
  final icons = Platform.environment['ICON_FONT'];
  if (icons != null) {
    await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(File(icons).readAsBytesSync())))).load();
  }
}

void main() {
  setUpAll(_loadFonts);

  final hints = {
    'улица ом': [
      {
        'title': 'Омская улица',
        'subtitle': 'Алматы, Казахстан',
        'coordinates': [43.31, 76.9],
        'has_house': false,
      },
      {
        'title': 'улица Жамал Омаровой',
        'subtitle': 'Алматы, Казахстан',
        'coordinates': [43.3, 76.88],
        'has_house': false,
      },
    ],
    'Омская улица, 5': [
      {
        'title': 'Омская улица, 5',
        'provider': 'yandex',
        'subtitle': 'Алматы, Казахстан',
        'coordinates': [43.311, 76.901],
        'has_house': true,
      },
    ],
  };
  final api = ApiClient(
    baseUrl: 'https://ordr.test/api/v2/external/',
    token: () => null,
    language: () => 'ru',
    httpClient: MockClient((r) async {
      if (r.url.path.endsWith('geocode/suggest')) {
        return http.Response.bytes(utf8.encode(jsonEncode({'data': hints[r.url.queryParameters['query']] ?? []})), 200);
      }
      if (r.url.path.endsWith('/geocode')) return http.Response('{"message":"not found"}', 404);
      return http.Response('{}', 404);
    }),
  );

  Future<void> shot(WidgetTester tester, String name) async {
    if (_shots) await expectLater(find.byType(QulpynaiApp), matchesGoldenFile('shots/$name.png'));
  }

  testWidgets('street hints: pick a street, add the house, pick it, go on to the flat', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(overrides: fakeBackend(api: api));
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const QulpynaiApp()));
    appRouter.go('/address');
    await tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 5));
    await shot(tester, '0-map');

    await tester.tap(find.text('Например: Абая 10'));
    await tester.pumpAndSettle();
    await shot(tester, '1-sheet');

    final street = find.byType(TextField).first;
    await tester.enterText(street, 'улица ом');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('Квартира'), findsNothing, reason: 'flat fields give way to the hints');
    await shot(tester, '2-hints');

    await tester.tap(find.textContaining('Омская', findRichText: true).first);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(street).controller!.text, 'Омская улица, ');
    expect(find.text('Добавьте номер дома'), findsOneWidget);

    await tester.enterText(street, 'Омская улица, 5');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Омская улица, 5', findRichText: true).last);
    await tester.pumpAndSettle();
    expect(find.text('Квартира'), findsOneWidget);
    await shot(tester, '3-picked');

    // Saved with the picked house: its point and the geocoder go to ORDR.
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    var saved = container.read(addressProvider);
    expect(saved.location, const GeoPoint(43.311, 76.901));
    expect(saved.coordinatesSource, 'yandex');
    await shot(tester, '4-saved');

    // A typed address that isn't found leaves no point and asks for the pin.
    await tester.tap(find.text('Омская улица, 5'));
    await tester.pumpAndSettle();
    await tester.enterText(street, 'Нетакой улицы 1');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    saved = container.read(addressProvider);
    expect(saved.location, isNull);
    expect(find.text('Поставьте метку на дом'), findsOneWidget);
    await shot(tester, '5-pin-needed');

    await tester.tap(find.text('Нетакой улицы 1'));
    await tester.pumpAndSettle();
    // Every field has its «x»: wipe the street.
    await tester.tap(find.byTooltip('Стереть').first);
    await tester.pump();
    expect(tester.widget<TextField>(street).controller!.text, isEmpty);
  });
}
