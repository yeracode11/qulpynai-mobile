import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qulpynai_mobile/app/app.dart';
import 'package:qulpynai_mobile/app/router.dart';
import 'package:qulpynai_mobile/core/state/app_state.dart';

import 'support/fake_backend.dart';

import 'package:qulpynai_mobile/data/providers.dart';
import 'package:qulpynai_mobile/features/auth/auth_controller.dart';
import 'package:qulpynai_mobile/features/cart/cart_controller.dart';
import 'package:qulpynai_mobile/features/favorites/favorites_controller.dart';

Future<ProviderContainer> _open(WidgetTester tester, String route, {bool signedIn = false}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(overrides: fakeBackend(signedIn: signedIn));
  addTearDown(container.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const QulpynaiApp()));
  appRouter.go(route);
  await _settle(tester);
  return container;
}

/// Lets mock latency and transitions finish; the home carousel timer means
/// pumpAndSettle can't be used.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('search finds products in Russian and Kazakh and shows an empty state', (tester) async {
    await _open(tester, '/search');
    await tester.enterText(find.byType(TextField), 'пепперони');
    await _settle(tester);
    expect(find.text('Пицца «Пепперони»'), findsOneWidget);
    expect(find.text('Пицца «Маргарита»'), findsNothing);

    await tester.enterText(find.byType(TextField), 'құлпынай торты');
    await _settle(tester);
    expect(find.text('Торт «Клубника»'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'суши');
    await _settle(tester);
    expect(find.text('Ничего не нашли'), findsOneWidget);
  });

  testWidgets('heart on a product card adds it to favorites', (tester) async {
    final container = await _open(tester, '/menu/category/18');
    await tester.tap(find.byTooltip('В избранное').first);
    await _settle(tester);
    expect(container.read(favoritesProvider), isNotEmpty);

    appRouter.go('/favorites');
    await _settle(tester);
    expect(find.text('Здесь пока пусто'), findsNothing);
    expect(find.byTooltip('Убрать из избранного'), findsOneWidget);
  });

  testWidgets('repeat puts a past order back in the cart', (tester) async {
    final container = await _open(tester, '/profile/orders', signedIn: true);
    container.read(cartProvider.notifier).clear();
    await tester.tap(find.text('Повторить').hitTestable().first);
    await _settle(tester);
    expect(container.read(cartProvider).lines, isNotEmpty);
  });

  testWidgets('reviews are hidden until they have a real backend', (tester) async {
    await _open(tester, '/product/97/reviews');
    expect(appRouter.state.uri.path, '/product/97');
    expect(find.textContaining('Отзывы'), findsNothing);
  });

  testWidgets('pickup store is picked from a list right on checkout', (tester) async {
    final container = await _open(tester, '/cart');
    container.read(cartProvider.notifier).add(MockData.products.first);
    container.read(fulfilmentProvider.notifier).set(FulfilmentMode.pickup);
    appRouter.push('/checkout');
    await _settle(tester);
    final stores = container.read(storesProvider).requireValue;
    expect(find.text('Qulpynai · ${stores.first.name}'), findsOneWidget);

    await tester.tap(find.text('Qulpynai · ${stores.first.name}'));
    await _settle(tester);
    expect(find.text('Магазин самовывоза'), findsOneWidget);
    await tester.tap(find.text(stores[1].name).last);
    await _settle(tester);

    expect(container.read(pickupStoreIdProvider), stores[1].id);
    expect(find.text('Qulpynai · ${stores[1].name}'), findsOneWidget);
    expect(appRouter.state.uri.path, '/checkout');
  });

  testWidgets('paying while signed out goes through sign-in and back to payment', (tester) async {
    final container = await _open(tester, '/cart');
    container.read(cartProvider.notifier).add(MockData.products.first);
    appRouter.push('/checkout');
    await _settle(tester);
    await tester.ensureVisible(find.text('Перейти к оплате'));
    await tester.tap(find.text('Перейти к оплате'));
    await _settle(tester);
    expect(find.text('Вход по номеру'), findsOneWidget);

    // The phone field starts empty (no sample number to send a code to).
    await tester.enterText(find.byType(TextField), '7071234567');
    await _settle(tester);
    await tester.tap(find.text('Получить код'));
    await _settle(tester);
    await tester.enterText(find.byType(TextField), MockAuthRepository.testCode);
    await _settle(tester);
    expect(container.read(isSignedInProvider), isTrue);
    expect(find.text('Оплатить'), findsOneWidget);

    // Back from payment returns to checkout, not to the sign-in screens.
    appRouter.pop();
    await _settle(tester);
    expect(find.text('Перейти к оплате'), findsOneWidget);
  });

  testWidgets('checkout from the cart signs a guest in first, then opens checkout', (tester) async {
    final container = await _open(tester, '/cart');
    container.read(cartProvider.notifier).add(MockData.products.first);
    await _settle(tester);
    await tester.tap(find.text('Оформить'));
    await _settle(tester);
    expect(find.text('Вход по номеру'), findsOneWidget);
    expect(find.text('Перейти к оплате'), findsNothing);

    await tester.enterText(find.byType(TextField), '7071234567');
    await _settle(tester);
    await tester.tap(find.text('Получить код'));
    await _settle(tester);
    await tester.enterText(find.byType(TextField), MockAuthRepository.testCode);
    await _settle(tester);
    expect(container.read(isSignedInProvider), isTrue);
    expect(appRouter.state.uri.path, '/checkout');
  });

  testWidgets('payment never spends bonuses (app only shows and earns them until January)', (tester) async {
    final container = await _open(tester, '/cart');
    await container.read(authProvider.notifier).signIn(const AuthSession(token: 't', phone: '+77071234567'));
    container.read(cartProvider.notifier).add(MockData.products.first, qty: 3);

    appRouter.push('/payment');
    await _settle(tester);
    // No write-off switch on the payment screen.
    expect(find.byType(Switch), findsNothing);
    expect(find.text('Оплатить'), findsOneWidget);
  });
}
