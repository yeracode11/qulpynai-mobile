import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qulpynai_mobile/app/app.dart';
import 'package:qulpynai_mobile/app/router.dart';
import 'package:qulpynai_mobile/core/utils/format.dart';
import 'package:qulpynai_mobile/features/cart/cart_controller.dart';

import 'support/fake_backend.dart';

void main() {
  testWidgets('a cake is sold by pieces: picking a quarter changes the price and goes to the cart', (tester) async {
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
}
