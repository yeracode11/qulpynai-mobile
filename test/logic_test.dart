import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qulpynai_mobile/core/state/app_state.dart';
import 'package:qulpynai_mobile/core/storage/key_value_store.dart';
import 'package:qulpynai_mobile/core/storage/token_storage.dart';

import 'support/fake_backend.dart';

import 'package:qulpynai_mobile/data/models/models.dart';
import 'package:qulpynai_mobile/features/auth/auth_controller.dart';
import 'package:qulpynai_mobile/features/cart/cart_controller.dart';
import 'package:qulpynai_mobile/features/favorites/favorites_controller.dart';
import 'package:flutter/widgets.dart' show Locale;

ProviderContainer _container(KeyValueStore store, {TokenStorage? tokens, AuthSession? session}) {
  final c = ProviderContainer(
    overrides: [
      ...fakeBackend(savedLanguage: null),
      keyValueStoreProvider.overrideWithValue(store),
      tokenStorageProvider.overrideWithValue(tokens ?? MemoryTokenStorage()),
      initialSessionProvider.overrideWithValue(session),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  final cake = MockData.products.first;

  group('cart', () {
    test('starts empty', () {
      expect(_container(MemoryStore()).read(cartProvider).isEmpty, isTrue);
    });

    test('survives a restart, with variant price and note', () async {
      final store = MemoryStore();
      final first = _container(store);
      first.read(cartProvider.notifier)
        ..add(cake, qty: 2)
        ..add(cake, keySuffix: 'custom', unitPrice: 12345, note: 'Надпись');
      await Future<void>.delayed(Duration.zero);

      final restored = _container(store).read(cartProvider);
      expect(restored.lines, hasLength(2));
      expect(restored.lines.first.product.id, cake.id);
      expect(restored.lines.first.product.name.ru, cake.name.ru);
      expect(restored.lines.first.qty, 2);
      expect(restored.lines.last.unitPrice, 12345);
      expect(restored.lines.last.note, 'Надпись');
      expect(restored.subtotal, first.read(cartProvider).subtotal);
    });

    test('clearing removes the saved cart', () async {
      final store = MemoryStore();
      _container(store).read(cartProvider.notifier)
        ..add(cake)
        ..clear();
      await Future<void>.delayed(Duration.zero);
      expect(store.getString(StoreKeys.cart), isNull);
    });

    test('a corrupted save starts an empty cart instead of crashing', () {
      final broken = MemoryStore({StoreKeys.cart: '{not json'});
      expect(_container(broken).read(cartProvider).isEmpty, isTrue);
      final partly = MemoryStore({StoreKeys.cart: '[{"key": 1}, "x"]'});
      expect(_container(partly).read(cartProvider).isEmpty, isTrue);
    });

    test('quantity is capped', () {
      final c = _container(MemoryStore());
      c.read(cartProvider.notifier).add(cake, qty: 500);
      expect(c.read(cartProvider).lines.single.qty, 99);
    });
  });

  test('favorites survive a restart', () async {
    final store = MemoryStore();
    _container(store).read(favoritesProvider.notifier)
      ..toggle('a')
      ..toggle('b')
      ..toggle('a');
    await Future<void>.delayed(Duration.zero);
    expect(_container(store).read(favoritesProvider), {'b'});
  });

  test('language survives a restart', () async {
    final store = MemoryStore();
    _container(store).read(localeProvider.notifier).set(const Locale('ru'));
    await Future<void>.delayed(Duration.zero);
    expect(_container(store).read(localeProvider).languageCode, 'ru');
    expect(_container(MemoryStore()).read(localeProvider).languageCode, 'kk');
    expect(_container(MemoryStore({StoreKeys.locale: 'en'})).read(localeProvider).languageCode, 'kk');
  });

  group('auth', () {
    test('sign-in saves the session, sign-out clears it', () async {
      final tokens = MemoryTokenStorage();
      final c = _container(MemoryStore(), tokens: tokens);
      expect(c.read(isSignedInProvider), isFalse);

      await c.read(authProvider.notifier).signIn(const AuthSession(token: 't1', phone: '+77001112233'));
      expect(c.read(isSignedInProvider), isTrue);
      expect(AuthSession.tryParse(await tokens.read())?.token, 't1');

      await c.read(authProvider.notifier).signOut();
      expect(c.read(isSignedInProvider), isFalse);
      expect(await tokens.read(), isNull);
    });

    test('restored session is used on start', () {
      final c = _container(
        MemoryStore(),
        session: const AuthSession(token: 't', phone: '+7'),
      );
      expect(c.read(authProvider)?.token, 't');
    });

    test('garbage in storage means signed out', () {
      expect(AuthSession.tryParse('nope'), isNull);
      expect(AuthSession.tryParse('{"token": 5}'), isNull);
      expect(AuthSession.tryParse('{"token": "", "phone": "+7"}'), isNull);
    });
  });

  group('bonus rules', () {
    const rules = BonusRules(maxSharePercent: 30, earnPercent: 5, minOrder: 2000);

    test('write-off is capped by the share of goods and by the balance', () {
      expect(rules.maxWriteOff(balance: 1250, subtotal: 10000), 1250);
      expect(rules.maxWriteOff(balance: 5000, subtotal: 10000), 3000);
      expect(rules.maxWriteOff(balance: 0, subtotal: 10000), 0);
    });

    test('nothing below the minimum order', () {
      expect(rules.maxWriteOff(balance: 1000, subtotal: 1999), 0);
      expect(rules.maxWriteOff(balance: 1000, subtotal: 0), 0);
    });

    test('earning is a share of the paid amount', () {
      expect(rules.earned(10000), 500);
      expect(rules.earned(99), 4);
      expect(rules.earned(0), 0);
    });
  });
}
