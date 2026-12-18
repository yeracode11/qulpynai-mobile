import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qulpynai_mobile/app/app.dart';
import 'package:qulpynai_mobile/app/router.dart';
import 'package:qulpynai_mobile/core/utils/format.dart';
import 'package:qulpynai_mobile/core/state/app_state.dart';
import 'package:qulpynai_mobile/data/providers.dart';
import 'package:qulpynai_mobile/features/cart/cart_controller.dart';

import 'support/fake_backend.dart';

void main() {
  testWidgets('a cake is sold by pieces: picking a quarter changes the price and goes to the cart', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(overrides: fakeBackend());
    addTearDown(container.dispose);
    // Already said how the order is received (otherwise the first add asks).
    container.read(fulfilmentChosenProvider.notifier).set(true);
    await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const QulpynaiApp()));
    appRouter.go('/product/97');
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    // Whole cake by default.
    expect(find.text('+ ${formatTenge(8500)}'), findsOneWidget);
    for (final size in ['Целый', 'Половина', 'Четверть', 'Кусочек']) {
      expect(find.text(size), findsOneWidget);
    }

    await tester.tap(find.text('Четверть'));
    await tester.pump();
    expect(find.text('+ ${formatTenge(2150)}'), findsOneWidget);

    await tester.tap(find.text('+ ${formatTenge(2150)}'));
    await tester.pump(const Duration(seconds: 1));
    final line = container.read(cartProvider).lines.single;
    expect(line.unitPrice, 2150);
    expect(line.modifiers.map((m) => m.name), ['Четверть']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the first add asks how the order is received, then adds', (tester) async {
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
    await tester.tap(find.text('+ ${formatTenge(8500)}'));
    await tester.pumpAndSettle();
    expect(find.text('Получение заказа'), findsOneWidget);
    expect(container.read(cartProvider).isEmpty, isTrue);

    await tester.tap(find.text('Самовывоз'));
    await tester.pumpAndSettle();
    final stores = container.read(storesProvider).requireValue;
    await tester.tap(find.text(stores[1].name).last);
    await tester.pumpAndSettle();

    expect(container.read(fulfilmentProvider), FulfilmentMode.pickup);
    expect(container.read(pickupStoreIdProvider), stores[1].id);
    expect(container.read(fulfilmentChosenProvider), isTrue);
    expect(container.read(cartProvider).lines, hasLength(1));
    expect(tester.takeException(), isNull);
  });
}
