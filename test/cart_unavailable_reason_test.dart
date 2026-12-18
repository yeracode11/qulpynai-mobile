import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qulpynai_mobile/core/utils/launch.dart';
import 'package:qulpynai_mobile/core/widgets/product_widgets.dart';
import 'package:qulpynai_mobile/features/cart/cart_controller.dart';
import 'package:qulpynai_mobile/l10n/app_localizations.dart';

import 'support/fake_backend.dart';
import 'package:qulpynai_mobile/data/ordr/ordr_mappers.dart';
import 'package:qulpynai_mobile/data/ordr/ordr_problems.dart';

void main() {
  // Shape of «Торт «Облачко»» in prod `menu/products` (2026-12).
  final cloud = OrdrMappers.product({
    'id': 273,
    'category_id': 30,
    'name': 'Торт «Облачко»',
    'price': 5900,
    'in_stock': true,
    'stop_reason': null,
    'call_center_only': true,
    'call_center_phone': '87471111818',
    'available_now': true,
    'availability_reason': null,
  }, null);

  test('call-centre-only product says so in the cart and at checkout', () {
    expect(cloud.callCenterOnly, isTrue);
    final p = OrdrProblems.line(cloud, 'availability.stop_list', name: 'Торт «Облачко»');
    expect(OrdrProblems.isCallCenter(p), isTrue);
    expect(p.meta['phone'], '87471111818');
    expect(OrdrProblems.lineText(p, 'ru'), 'Этот товар заказывают только через колл-центр, онлайн его оформить нельзя. Уберите из корзины');
    expect(OrdrProblems.text(p, 'ru'), startsWith('Торт «Облачко»: этот товар заказывают только через колл-центр'));
    expect(OrdrProblems.lineText(p, 'kk'), contains('колл-орталық'));
  });

  test('stop list, human reason and unknown keys', () {
    final stopped = OrdrMappers.product({'id': 1, 'name': 'Самса', 'in_stock': false, 'stop_reason': 'Закончилось тесто'}, null);
    final s = OrdrProblems.line(stopped, '');
    expect(OrdrProblems.lineText(s, 'ru'), 'Закончился в магазине, сейчас его не готовят (Закончилось тесто). Уберите из корзины');
    expect(OrdrProblems.lineText(OrdrProblems.line(null, 'availability.stop_list'), 'ru'), startsWith('Закончился в магазине'));
    expect(OrdrProblems.lineText(OrdrProblems.line(null, 'availability.reserve'), 'ru'), 'Столько штук уже нет, уменьшите количество');
    expect(OrdrProblems.lineText(OrdrProblems.line(null, 'something.new'), 'ru'), 'Сейчас нет в продаже. Уберите из корзины');
  });

  test('ORDR phone numbers become international digits', () {
    expect(kzPhoneDigits('87471111818'), '77471111818');
    expect(kzPhoneDigits('+7 747 111 18 18'), '77471111818');
    expect(kzPhoneDigits('7471111818'), '77471111818');
    expect(kzPhoneDigits('123'), isNull);
  });

  testWidgets('the card offers the call centre instead of adding to the cart', (tester) async {
    final container = ProviderContainer(overrides: fakeBackend());
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('ru'),
          localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: Center(child: ProductShelfCard(product: cloud))),
        ),
      ),
    );
    expect(find.byIcon(Icons.call_rounded), findsOneWidget);
    expect(find.byTooltip('Через колл-центр'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.call_rounded));
    await tester.pumpAndSettle();
    expect(find.textContaining('только через колл-центр'), findsOneWidget);
    expect(find.textContaining('Позвонить'), findsOneWidget);
    expect(find.text('WhatsApp'), findsOneWidget);
    expect(container.read(cartProvider).lines, isEmpty);
  });

  testWidgets('an item on the stop list shows "нет в наличии" and is not added', (tester) async {
    final container = ProviderContainer(overrides: fakeBackend());
    addTearDown(container.dispose);
    final gone = OrdrMappers.product({'id': 5, 'category_id': 30, 'name': 'Самса', 'price': 900, 'in_stock': false}, null);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('ru'),
          localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: Center(child: ProductShelfCard(product: gone))),
        ),
      ),
    );
    expect(find.text('Нет в наличии'), findsOneWidget);
    expect(find.byIcon(Icons.add_rounded), findsNothing);
    expect(container.read(cartProvider).lines, isEmpty);
  });

  test('remove takes the whole line out', () {
    final container = ProviderContainer(overrides: fakeBackend());
    addTearDown(container.dispose);
    final cart = container.read(cartProvider.notifier)..add(cloud, qty: 3);
    cart.remove(container.read(cartProvider).lines.single.key);
    expect(container.read(cartProvider).lines, isEmpty);
  });
}
