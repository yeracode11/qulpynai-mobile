import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qulpynai_mobile/core/widgets/banner_media.dart';
import 'package:qulpynai_mobile/data/api/api_client.dart';
import 'package:qulpynai_mobile/data/models/models.dart';
import 'package:qulpynai_mobile/data/providers.dart';
import 'package:qulpynai_mobile/data/repositories/repositories.dart';
import 'package:qulpynai_mobile/features/home/home_screen.dart';
import 'package:qulpynai_mobile/l10n/app_localizations.dart';

import 'support/fake_backend.dart';

const _video = 'https://x.kz/v.mp4';
const _promo = Promo(id: 'v', title: LocalizedText.same('Видео'), image: '', video: _video);

/// Home on a phone-sized screen with a video banner in both places.
Future<void> _pumpHome(WidgetTester tester, CatalogRepository catalog) async {
  tester.view
    ..physicalSize = const Size(1170, 2532)
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: fakeBackend(catalog: catalog, promos: const [_promo], strip: _promo),
      child: const MaterialApp(
        locale: Locale('ru'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
        home: HomeScreen(),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 500));
}

/// Whether each banner on Home may download its video.
List<bool> _downloads(WidgetTester tester) =>
    [for (final b in tester.widgetList<BannerMedia>(find.byType(BannerMedia, skipOffstage: false))) b.download];

void main() {
  testWidgets('banner videos wait for the menu', (tester) async {
    final catalog = _Catalog();
    await _pumpHome(tester, catalog);
    expect(_downloads(tester), [false, false]);

    catalog.menu.complete();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(_downloads(tester), [true, true]);
  });

  testWidgets('without a menu the videos start after a minute', (tester) async {
    await _pumpHome(tester, _Catalog());
    await tester.pump(bannerVideosMaxWait);
    await tester.pump();
    expect(_downloads(tester), [true, true]);
  });

  testWidgets('a failed menu on Home can be loaded again', (tester) async {
    final catalog = _Catalog(failures: 1)..menu.complete();
    await _pumpHome(tester, catalog);
    final retry = find.text('Повторить', skipOffstage: false);
    expect(retry, findsOneWidget);

    await tester.ensureVisible(retry);
    await tester.pump();
    await tester.tap(retry);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(retry, findsNothing);
    expect(catalog.hitsCalls, 2);
  });
}

/// Catalog whose menu arrives when [menu] completes; the first [failures]
/// requests for the hits fail.
class _Catalog extends MockCatalogRepository {
  _Catalog({this.failures = 0});

  final int failures;
  final menu = Completer<void>();
  var hitsCalls = 0;

  @override
  Future<List<Category>> categories() => menu.future.then((_) => MockData.categories);

  @override
  Future<List<Product>> hits() async {
    await menu.future;
    if (++hitsCalls <= failures) throw const ApiException('timeout');
    return MockData.products.take(2).toList();
  }
}
