import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qulpynai_mobile/app/app.dart';
import 'package:qulpynai_mobile/app/router.dart';
import 'package:qulpynai_mobile/core/widgets/product_widgets.dart';
import 'package:qulpynai_mobile/data/providers.dart';

import 'support/fake_backend.dart';

void main() {
  testWidgets('swiping the product card shows the next product of the category, and back', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(overrides: fakeBackend());
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const QulpynaiApp()));
    appRouter.go('/product/97');
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    final cakes = container.read(productsProvider('30')).requireValue;
    final next = cakes[cakes.indexWhere((p) => p.id == '97') + 1];
    expect(find.text('Шпинатный торт'), findsWidgets);

    await tester.fling(find.byType(PageView), const Offset(-300, 0), 1500);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(find.text(next.name.ru), findsWidgets);
    expect(find.text('Шпинатный торт'), findsNothing);

    await tester.fling(find.byType(PageView), const Offset(300, 0), 1500);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(find.text('Шпинатный торт'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('opened from the hits, the card swipes through the hits', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(overrides: fakeBackend());
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const QulpynaiApp()));
    appRouter.go('/home');
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    final hits = container.read(hitsProvider).requireValue;
    appRouter.go(productPath(hits[0].id, from: ProductList.hits));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    await tester.fling(find.byType(PageView), const Offset(-300, 0), 1500);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(find.text(hits[1].name.ru), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
