import 'dart:convert';

import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qulpynai_mobile/core/storage/key_value_store.dart';
import 'package:qulpynai_mobile/data/api/api_client.dart';
import 'package:qulpynai_mobile/data/models/app_release.dart';
import 'package:qulpynai_mobile/data/providers.dart';
import 'package:qulpynai_mobile/data/site/site_content.dart';
import 'package:qulpynai_mobile/features/home/home_screen.dart';
import 'package:qulpynai_mobile/features/update/update_prompt.dart';
import 'package:qulpynai_mobile/l10n/app_localizations.dart';

import 'support/fake_backend.dart';

const _store = 'https://play.google.com/store/apps/details?id=kz.qulpynai.qulpynai_mobile';
const _title = 'Вышла новая версия';

SiteContentRepository _site(http.Response Function(http.Request) answer) =>
    SiteContentRepository('https://site.test/', httpClient: MockClient((r) async => answer(r)));

http.Response _release(String version, [String url = _store]) =>
    http.Response(jsonEncode({'version': version, 'storeUrl': url}), 200);

/// Home of app 1.0.0 while the store has [latest].
Future<void> _pumpHome(WidgetTester tester, {required String latest}) async {
  tester.view
    ..physicalSize = const Size(1170, 2532)
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: fakeBackend(site: _site((_) => _release(latest))),
      child: MaterialApp(
        locale: const Locale('ru'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
        home: const HomeScreen(),
      ),
    ),
  );
  await _settle(tester);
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

  test('the same version is offered again after a pause, a newer one at once', () {
    final now = DateTime(2026, 12, 25, 12);
    final store = MemoryStore({StoreKeys.updateOffered: '1.0.1|${now.toIso8601String()}'});
    expect(updateRecentlyOffered(store, '1.0.1', now.add(const Duration(days: 2))), isTrue);
    expect(updateRecentlyOffered(store, '1.0.1', now.add(updatePromptPause)), isFalse);
    expect(updateRecentlyOffered(store, '1.0.2', now), isFalse);
  });

  testWidgets('Home offers a newer version once; «Позже» closes it', (tester) async {
    await _pumpHome(tester, latest: '1.0.1');
    expect(find.text(_title), findsOneWidget);
    expect(find.textContaining('1.0.1'), findsOneWidget);

    await tester.tap(find.text('Позже'));
    await _settle(tester);
    expect(find.text(_title), findsNothing);
  });

  testWidgets('nothing is offered on the latest version', (tester) async {
    await _pumpHome(tester, latest: '1.0.0');
    expect(find.text(_title), findsNothing);
  });

  testWidgets('the offer waits until Home is in view', (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    tester.view
      ..physicalSize = const Size(1170, 2532)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final answer = MockClient((_) => Future.delayed(const Duration(seconds: 2), () => _release('1.0.1')));
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: fakeBackend(site: SiteContentRepository('https://site.test/', httpClient: answer)),
        child: MaterialApp(
          navigatorKey: navigator,
          locale: const Locale('ru'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
          home: const HomeScreen(),
        ),
      ),
    );
    navigator.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('Оплата')))).ignore();
    await _settle(tester);
    await tester.pump(const Duration(seconds: 2));
    await _settle(tester);
    expect(find.text(_title), findsNothing);

    navigator.currentState!.pop();
    await _settle(tester);
    expect(find.text(_title), findsOneWidget);
  });
}
