import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qulpynai_mobile/app/app.dart';
import 'package:qulpynai_mobile/app/router.dart';
import 'package:qulpynai_mobile/core/maps/qmap.dart';
import 'package:yandex_mapkit/yandex_mapkit.dart' as ym;

import 'support/fake_backend.dart';

/// The native map view is created only once its page is on screen and
/// settled, and dropped when hidden, so MapKit never comes back black.
void main() {
  testWidgets('stores map: created after checkout slides away, dropped on another tab', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(overrides: [...fakeBackend(), mapKitReadyProvider.overrideWith((ref) async => true)]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const QulpynaiApp()));
    appRouter.go('/home');
    await tester.pump(const Duration(seconds: 1));
    appRouter.push('/checkout');
    await tester.pump(const Duration(seconds: 1));

    appRouter.go('/stores');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(ym.YandexMap), findsNothing, reason: 'checkout is still sliding away');
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(find.byType(ym.YandexMap), findsOneWidget);

    appRouter.go('/home');
    await tester.pump();
    await tester.pump();
    expect(find.byType(ym.YandexMap, skipOffstage: false), findsNothing);

    appRouter.go('/stores');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.byType(ym.YandexMap), findsOneWidget);
    appRouter.go('/home');
    await tester.pump(const Duration(seconds: 1));
  });
}
