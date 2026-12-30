import 'package:barcode_widget/barcode_widget.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:qulpynai_mobile/app/app.dart';
import 'package:qulpynai_mobile/app/router.dart';
import 'package:qulpynai_mobile/data/ordr/ordr_auth.dart';

import 'support/fake_backend.dart';

void main() {
  test('loyalty/profile: card number for the QR, balance summed over accounts', () {
    final l = parseLoyaltyProfile({
      'enabled': true,
      'member': true,
      'card': {'number': '418203957716', 'status': 'active', 'show_code': true},
      'contours': [
        {
          'balance': {'available': 1200, 'held': 0, 'pending': 340},
        },
        {
          'balance': {'available': 50},
        },
      ],
    });
    expect(l.card?.number, '418203957716');
    expect(l.card?.scannable, isTrue);
    expect(l.card?.grouped, '4182 0395 7716');
    expect(l.balance, 1250);
    expect(l.canJoin, isFalse);
  });

  test('loyalty/profile: not a member, frozen card, no programme', () {
    final guest = parseLoyaltyProfile({'enabled': true, 'member': false, 'card': null});
    expect(guest.card, isNull);
    expect(guest.canJoin, isTrue);

    final frozen = parseLoyaltyProfile({
      'enabled': true,
      'member': true,
      'card': {'number': '418203957716', 'status': 'frozen', 'show_code': true},
    });
    expect(frozen.card?.scannable, isFalse);

    final off = parseLoyaltyProfile({'enabled': false});
    expect(off.card, isNull);
    expect(off.canJoin, isFalse);
  });

  testWidgets('home shows the bonus card QR; the sheet has QR and barcode apart, at full brightness', (tester) async {
    const channel = MethodChannel('github.com/aaassseee/screen_brightness');
    final brightness = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      brightness.add(call.method == 'setApplicationScreenBrightness' ? 'set ${(call.arguments as Map)['brightness']}' : call.method);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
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

    expect(brightness, isEmpty);

    await tester.tap(find.byType(QrImageView));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(QrImageView), findsNWidgets(2));
    expect(find.byType(BarcodeWidget), findsNothing);
    expect(brightness, ['set 1.0']);

    final sheetHeight = tester.getSize(find.byType(BottomSheet)).height;
    await tester.tap(find.text('Штрихкод'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(BarcodeWidget), findsOneWidget);
    expect(find.byType(QrImageView), findsOneWidget); // only the home tile's
    expect(tester.getSize(find.byType(BottomSheet)).height, sheetHeight);
    expect(brightness, ['set 1.0']);

    await tester.tap(find.text('QR-код'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(BarcodeWidget), findsNothing);
    expect(find.byType(QrImageView), findsNWidgets(2));

    expect(find.text('4182 0395 7716'), findsOneWidget);
    expect(find.textContaining('Бонусы:'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tapAt(const Offset(195, 20)); // outside the sheet
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(BottomSheet), findsNothing);
    expect(brightness, ['set 1.0', 'resetApplicationScreenBrightness']);
  });
}
