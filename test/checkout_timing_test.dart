import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qulpynai_mobile/app/app.dart';
import 'package:qulpynai_mobile/app/router.dart';
import 'package:qulpynai_mobile/core/state/app_state.dart';
import 'package:qulpynai_mobile/core/storage/key_value_store.dart';
import 'package:qulpynai_mobile/data/api/api_client.dart';

import 'support/fake_backend.dart';

import 'package:qulpynai_mobile/data/models/models.dart';
import 'package:qulpynai_mobile/data/providers.dart';
import 'package:qulpynai_mobile/features/cart/cart_controller.dart';

void main() {
  testWidgets('ORDR checkout: eat-in offered by the city, slots follow the branch, choice is sent', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final sent = <Map<String, Object?>>[];
    final store = MockData.stores.first;
    final timing = OrderTiming(slotMinutes: 30, horizonDays: 2, hours: {for (var d = 1; d <= 7; d++) d: (9 * 60, 21 * 60)});
    final container = ProviderContainer(
      overrides: [
        apiClientProvider.overrideWith(
          (ref) => ApiClient(
            baseUrl: 'https://api.ordr.kz/api/v2/external/',
            apiKey: 'ordr_test',
            token: () => 'a1',
            language: () => 'ru',
            httpClient: MockClient((r) async {
              if (r.url.path.endsWith('cart/checkout/update')) sent.add(jsonDecode(r.body) as Map<String, Object?>);
              return http.Response(jsonEncode({'data': <String, Object?>{}}), 200, headers: {'content-type': 'application/json'});
            }),
          ),
        ),
        keyValueStoreProvider.overrideWithValue(MemoryStore({StoreKeys.locale: 'ru'})),
        catalogRepositoryProvider.overrideWithValue(const MockCatalogRepository()),
        profileProvider.overrideWith((ref) async => MockData.user),
        storesProvider.overrideWith(
          (ref) async => [
            Store(
              id: '7',
              name: store.name,
              address: store.address,
              phone: store.phone,
              location: store.location,
              opensAt: 9 * 60,
              closesAt: 21 * 60,
              timing: {'pickup': timing, 'dine_in': timing},
            ),
          ],
        ),
        deliveryTimingProvider.overrideWith((ref) async => null),
        cityModesProvider.overrideWithValue(const {'delivery', 'pickup', 'dine_in'}),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const QulpynaiApp()));
    container.read(cartProvider.notifier).add(MockData.products.first);
    appRouter.go('/cart');
    await tester.pump(const Duration(seconds: 1));
    appRouter.push('/checkout');
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }

    expect(find.text('В зале'), findsOneWidget);
    await tester.tap(find.text('В зале'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(container.read(fulfilmentProvider), FulfilmentMode.dineIn);
    expect(sent.last['mode'], 'dine_in');
    expect(sent.last['terminal_id'], 7);

    // Tomorrow: half-hour slots from 9:00 to 20:30.
    await tester.tap(find.text('Завтра'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(find.text('09:00–09:30'), findsOneWidget);
    expect(sent.last['scheduled_at'], endsWith('T09:00:00'));

    // Order for someone else: the number is grouped, an 8 in front is dropped,
    // and an unfinished one is flagged once the field is left.
    await tester.scrollUntilVisible(find.text('Заказ для другого человека'), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Заказ для другого человека'));
    await tester.pump();
    final phone = find.widgetWithText(TextField, 'Телефон получателя');
    await tester.enterText(phone, '87771253345');
    await tester.pump();
    expect(find.text('777 125 33 45'), findsOneWidget);
    await tester.enterText(phone, '777 12');
    await tester.pump();
    expect(find.textContaining('Номер неполный'), findsNothing);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    expect(find.textContaining('Номер неполный'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
