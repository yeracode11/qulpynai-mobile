import 'dart:convert';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:qulpynai_mobile/core/storage/key_value_store.dart';
import 'package:qulpynai_mobile/data/api/api_client.dart';
import 'package:qulpynai_mobile/data/models/models.dart';
import 'package:qulpynai_mobile/data/providers.dart';
import 'package:qulpynai_mobile/data/repositories/repositories.dart';
import 'package:qulpynai_mobile/data/site/site_content.dart';
import 'package:qulpynai_mobile/features/auth/auth_controller.dart';

import 'mock_data.dart';

export 'mock_data.dart';

/// Test-only backend: in-memory repositories over [MockData] (the catalog
/// snapshot that used to ship as the app's mock mode), and an ORDR client
/// whose every request fails, so nothing in a test reaches the network.
const _latency = Duration(milliseconds: 350);

/// ORDR client that answers every request with a 404.
ApiClient offlineApiClient() => ApiClient(
  baseUrl: 'https://ordr.test/api/v2/external/',
  token: () => null,
  language: () => 'ru',
  httpClient: MockClient((_) async => http.Response(jsonEncode({'error': 'offline'}), 404)),
);

/// Overrides that run the app on the fakes below; [signedIn] starts with
/// the demo customer's session (the profile and bonus card need one);
/// [profile] replaces the demo customer's profile; [api] answers the
/// requests that still go to ORDR (offline by default); [catalog] replaces
/// the menu, [promos] and [strip] the banners on Home; [site] answers for the
/// rest of the site admin. The installed app is 1.0.0. The customer has
/// picked Russian, which the tests' texts are in ([savedLanguage]); null
/// leaves the store to the test.
List<Override> fakeBackend({
  List<Promo>? promos,
  Promo? strip,
  bool signedIn = false,
  ProfileRepository? profile,
  ApiClient? api,
  CatalogRepository? catalog,
  String? savedLanguage = 'ru',
  SiteContentRepository? site,
}) => [
  if (savedLanguage != null) keyValueStoreProvider.overrideWithValue(MemoryStore({StoreKeys.locale: savedLanguage})),
  if (signedIn) initialSessionProvider.overrideWithValue(const AuthSession(token: 'test', phone: '+77071234567')),
  apiClientProvider.overrideWithValue(api ?? offlineApiClient()),
  catalogRepositoryProvider.overrideWithValue(catalog ?? const MockCatalogRepository()),
  storesRepositoryProvider.overrideWithValue(const MockStoresRepository()),
  ordersRepositoryProvider.overrideWithValue(const MockOrdersRepository()),
  authRepositoryProvider.overrideWithValue(const MockAuthRepository()),
  profileRepositoryProvider.overrideWithValue(profile ?? const MockProfileRepository()),
  updateCheckProvider.overrideWithValue(true),
  installedVersionProvider.overrideWith((ref) async => '1.0.0'),
  siteContentProvider.overrideWithValue(
    site ?? SiteContentRepository('https://site.test/', httpClient: MockClient((_) async => http.Response('[]', 200))),
  ),
  promosProvider.overrideWith((ref) async => promos ?? MockData.promos),
  promoStripProvider.overrideWith((ref) async => strip ?? MockData.promoStrip),
  citiesProvider.overrideWith((ref) async => const <City>[]),
];

class MockCatalogRepository implements CatalogRepository {
  const MockCatalogRepository();

  @override
  Future<List<String>?> search(String query) async => null;

  @override
  Future<List<Category>> categories() => Future.delayed(_latency, () => MockData.categories);

  @override
  Future<List<Product>> products({String? categoryId}) => Future.delayed(
    _latency,
    () => categoryId == null ? MockData.products : MockData.products.where((p) => p.categoryId == categoryId).toList(),
  );

  @override
  Future<List<Product>> hits() => Future.delayed(_latency, () => _byIds(MockData.hitIds));

  @override
  Future<List<Product>> upsell() => Future.delayed(_latency, () => _byIds(MockData.upsellIds));

  @override
  Future<Product> product(String id) => Future.delayed(_latency, () => MockData.products.firstWhere((p) => p.id == id));

  @override
  Future<List<Review>> reviews(String productId) =>
      Future.delayed(_latency, () => [...?_userReviews[productId]?.reversed, ...MockData.reviews]);

  static final Map<String, List<Review>> _userReviews = {};

  @override
  Future<void> addReview(String productId, Review review) => Future.delayed(_latency, () => (_userReviews[productId] ??= []).add(review));

  List<Product> _byIds(List<String> ids) => [for (final id in ids) MockData.products.firstWhere((p) => p.id == id)];
}

class MockStoresRepository implements StoresRepository {
  const MockStoresRepository();

  @override
  Future<List<Store>> stores() => Future.delayed(_latency, () => MockData.stores);

  @override
  Future<OrderTiming?> deliveryTiming() async => null;
}

class MockOrdersRepository implements OrdersRepository {
  const MockOrdersRepository();

  static final List<Order> _placed = [];

  @override
  Future<List<Order>> orders() => Future.delayed(_latency, () => [..._placed.reversed, ...MockData.orders]);

  @override
  Future<int> placeOrder({required int total, required List<OrderLine> lines, int bonusUsed = 0}) =>
      Future.delayed(const Duration(milliseconds: 800), () {
        final number = 10483 + _placed.length;
        MockProfileRepository._applyBonus(spent: bonusUsed, earned: MockData.bonusRules.earned(total));
        _placed.add(
          Order(
            number: number,
            total: total,
            date: DateTime.now(),
            status: OrderStatus.accepted,
            itemsCount: lines.fold(0, (sum, l) => sum + l.qty),
            etaMinutes: 45,
            lines: lines,
          ),
        );
        return number;
      });
}

class MockAuthRepository implements AuthRepository {
  const MockAuthRepository();

  /// The only code the mock accepts. Shown on the OTP screen in mock mode.
  static const testCode = '1234';

  @override
  Future<AuthConfig> config() async => const AuthConfig(channels: ['phone']);

  @override
  Future<void> requestCode(String phone) => Future.delayed(_latency);

  @override
  Future<AuthSession?> verifyCode(String phone, String code) =>
      Future.delayed(_latency, () => code == testCode ? AuthSession(token: 'mock-$phone', phone: phone) : null);

  @override
  Future<TelegramLink> telegramLink({String? previousToken}) => throw UnsupportedError('no Telegram sign-in in mock mode');

  @override
  Future<TelegramStatus> telegramStatus(String token) async => const TelegramExpired();

  @override
  Future<AuthSession?> refresh(AuthSession session) async => session;

  @override
  Future<void> logout() async {}
}

class MockProfileRepository implements ProfileRepository {
  const MockProfileRepository();

  static UserProfile _me = MockData.user;

  @override
  Future<UserProfile> me() => Future.delayed(_latency, () => _me);

  @override
  Future<void> updateAddress(Address address) => Future.delayed(_latency, () => _me = _me.copyWith(address: address));

  @override
  Future<void> updateProfile(ProfileChanges changes) => Future.delayed(_latency, () => _me = _me.copyWith(changes: changes));

  @override
  Future<BonusRules> bonusRules() => Future.delayed(_latency, () => MockData.bonusRules);

  @override
  Future<void> deleteAccount() => Future.delayed(_latency);

  static void _applyBonus({required int spent, required int earned}) {
    final balance = _me.bonus - spent;
    _me = _me.copyWith(bonus: (balance < 0 ? 0 : balance) + earned);
  }
}
