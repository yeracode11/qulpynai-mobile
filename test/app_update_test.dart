import 'dart:convert';

import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qulpynai_mobile/app/app.dart';
import 'package:qulpynai_mobile/app/router.dart';
import 'package:qulpynai_mobile/core/widgets/buttons.dart';
import 'package:qulpynai_mobile/data/api/api_client.dart';
import 'package:qulpynai_mobile/data/models/app_release.dart';
import 'package:qulpynai_mobile/data/providers.dart';
import 'package:qulpynai_mobile/data/site/site_content.dart';
import 'package:qulpynai_mobile/features/home/home_screen.dart';

import 'support/fake_backend.dart';

const _store = 'https://play.google.com/store/apps/details?id=kz.qulpynai.qulpynai_mobile';
const _title = 'Обновите приложение';

SiteContentRepository _site(http.Response Function(http.Request) answer) =>
    SiteContentRepository('https://site.test/', httpClient: MockClient((r) async => answer(r)));

http.Response _release(String version, [String url = _store]) =>
    http.Response(jsonEncode({'version': version, 'storeUrl': url}), 200);

/// The whole app, version 1.0.0, with [site] answering.
Future<ProviderContainer> _pumpApp(WidgetTester tester, SiteContentRepository site) async {
  tester.view
    ..physicalSize = const Size(1170, 2532)
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(retry: (_, _) => null, overrides: fakeBackend(site: site));
  addTearDown(container.dispose);
  appRouter.go('/home');
  await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const QulpynaiApp()));
  await _settle(tester);
  return container;
}

/// Home's carousel never stops, so pumpAndSettle can't be used.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  test('versions are compared part by part', () {
    expect(isNewerVersion('1.0.1', '1.0.0'), isTrue);
    expect(isNewerVersion('1.10.0', '1.9.9'), isTrue);
    expect(isNewerVersion('2', '1.9'), isTrue);
    expect(isNewerVersion('1.0', '1.0.0'), isFalse);
    expect(isNewerVersion('1.0.0', '1.0.0+7'), isFalse);
    expect(isNewerVersion('1.0.0', '1.0.1'), isFalse);
    expect(isNewerVersion('new', '1.0.0'), isFalse);
  });

  test('the site is asked for this platform; 404 means nothing to offer', () async {
    late Uri asked;
    final release = await _site((r) {
      asked = r.url;
      return _release('1.0.2');
    }).release('android');
    expect(asked.toString(), 'https://site.test/api/mobile/releases/android/');
    expect((release?.version, release?.storeUrl.toString()), ('1.0.2', _store));

    expect(await _site((_) => http.Response('{}', 404)).release('ios'), isNull);
    expect(await _site((_) => _release('1.0.2', 'http://x.kz')).release('ios'), isNull);
    expect(_site((_) => http.Response('oops', 502)).release('ios'), throwsA(isA<ApiException>()));
  });

  test('an iPhone asks for the App Store version', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    late Uri asked;
    final container = ProviderContainer(
      overrides: fakeBackend(
        site: _site((r) {
          asked = r.url;
          return _release('1.0.1');
        }),
      ),
    );
    addTearDown(container.dispose);
    expect((await container.read(appUpdateProvider.future))?.version, '1.0.1');
    expect(asked.path, '/api/mobile/releases/ios/');
  });

  test('a debug build is never outdated', () async {
    final container = ProviderContainer(
      overrides: [siteContentProvider.overrideWithValue(_site((_) => _release('9.0.0')))],
    );
    addTearDown(container.dispose);
    expect(await container.read(appUpdateProvider.future), isNull);
  });

  testWidgets('an outdated app shows only the update screen', (tester) async {
    await _pumpApp(tester, _site((_) => _release('1.0.1')));
    expect(find.text(_title), findsOneWidget);
    expect(find.textContaining('1.0.1'), findsOneWidget);
    expect(find.text('Обновить'), findsOneWidget);
    expect(find.byType(HomeScreen), findsNothing);

    // Another route (a deep link, a notification) doesn't get past it.
    appRouter.go('/menu');
    await _settle(tester);
    expect(find.text(_title), findsOneWidget);
    expect(find.byType(PillButton), findsOneWidget);
  });

  testWidgets('the latest version works as usual', (tester) async {
    await _pumpApp(tester, _site((_) => _release('1.0.0')));
    expect(find.text(_title), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('the app works when the site is down', (tester) async {
    await _pumpApp(tester, _site((_) => http.Response('oops', 502)));
    expect(find.text(_title), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('the screen goes away on return once switched off in the admin', (tester) async {
    var required = true;
    await _pumpApp(tester, _site((_) => required ? _release('1.0.1') : http.Response('{}', 404)));
    expect(find.text(_title), findsOneWidget);

    required = false;
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused, AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await _settle(tester);
    expect(find.text(_title), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
  });
}
