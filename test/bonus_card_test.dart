import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:qulpynai_mobile/app/app.dart';
import 'package:qulpynai_mobile/app/router.dart';
import 'package:qulpynai_mobile/features/home/bonus_card.dart';

import 'support/fake_backend.dart';

void main() {
  test('the QR holds the phone digits only', () {
    expect(bonusQrData('+7 (700) 123-45-67'), '77001234567');
  });

  testWidgets('home shows the bonus card QR, tap enlarges it', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(overrides: fakeBackend(signedIn: true));
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const QulpynaiApp()));
    appRouter.go('/home');
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    expect(find.bySemanticsLabel('Бонусная карта'), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(find.byType(QrImageView), findsOneWidget);

    await tester.tap(find.byType(QrImageView));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(QrImageView), findsNWidgets(2));
    expect(find.textContaining('Бонусы:'), findsOneWidget);
  });
}
