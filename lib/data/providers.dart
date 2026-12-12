import 'dart:convert';
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/state/app_state.dart';
import '../core/storage/key_value_store.dart';
import '../features/auth/auth_controller.dart';
import 'api/api_client.dart';
import 'mock/mock_data.dart';
import 'models/models.dart';
import 'ordr/ordr_auth.dart';
import 'ordr/ordr_repositories.dart';
import 'ordr/zones_snapshot.dart';
import 'repositories/repositories.dart';
import 'site/site_content.dart';

/// ORDR city whose menu and branches the app shows; saved on the device.
class CityIdNotifier extends Notifier<int> {
  @override
  int build() => int.tryParse(ref.read(keyValueStoreProvider).getString(StoreKeys.cityId) ?? '') ?? ordrCityId;

  void set(int id) {
    if (id == state) return;
    state = id;
    unawaited(ref.read(keyValueStoreProvider).setString(StoreKeys.cityId, '$id'));
  }
}

final cityIdProvider = NotifierProvider<CityIdNotifier, int>(CityIdNotifier.new);

/// Store picked for pickup (tapped in the stores list or on the map).
class PickupStoreNotifier extends Notifier<String?> {
  @override
  String? build() {
    ref.watch(cityIdProvider);
    return null;
  }

  void set(String? id) => state = id;
}

final pickupStoreIdProvider = NotifierProvider<PickupStoreNotifier, String?>(PickupStoreNotifier.new);

/// The pickup store: the one picked, else the first in the list.
final pickupStoreProvider = FutureProvider<Store?>((ref) async {
  final stores = await ref.watch(storesProvider.future);
  final id = ref.watch(pickupStoreIdProvider);
  return stores.where((s) => s.id == id).firstOrNull ?? stores.firstOrNull;
});

/// Cities to choose from; empty in mock mode (Almaty only).
final citiesProvider = FutureProvider<List<City>>((ref) async {
  final api = ref.watch(apiClientProvider);
  return api == null ? const [] : OrdrCities(api).cities();
});

// Repositories: swap the mock for a real implementation here.
// With API_BASE_URL set, everything the ORDR API covers comes from ORDR;
// reviews and delivery zones are still mocks. Home banners come from our
// site admin when SITE_API_URL is set (see [siteContentProvider]).
final catalogRepositoryProvider = Provider<CatalogRepository>((ref) {
  final api = ref.watch(apiClientProvider);
  return api == null ? const MockCatalogRepository() : OrdrCatalogRepository(api, cityId: ref.watch(cityIdProvider));
});
final storesRepositoryProvider = Provider<StoresRepository>((ref) {
  final api = ref.watch(apiClientProvider);
  return api == null ? const MockStoresRepository() : OrdrStoresRepository(api, cityId: ref.watch(cityIdProvider));
});
final deliveryRepositoryProvider = Provider<DeliveryRepository>((ref) => const MockDeliveryRepository());
final ordersRepositoryProvider = Provider<OrdersRepository>((ref) {
  final api = ref.watch(apiClientProvider);
  return api == null ? const MockOrdersRepository() : OrdrOrdersRepository(api);
});
final authRepositoryProvider = Provider<AuthRepository>((ref) {
  final api = ref.watch(apiClientProvider);
  return api == null ? const MockAuthRepository() : OrdrAuthRepository(api, cityId: ref.watch(cityIdProvider));
});
final profileRepositoryProvider = Provider<ProfileRepository>((ref) {
  final api = ref.watch(apiClientProvider);
  return api == null ? const MockProfileRepository() : OrdrProfileRepository(api);
});
final authConfigProvider = FutureProvider<AuthConfig>((ref) => ref.watch(authRepositoryProvider).config());

/// Content from our site admin that ORDR doesn't have; null without
/// SITE_API_URL, and then the mocks are used.
final siteContentProvider = Provider<SiteContentRepository?>(
  (ref) => siteApiUrl.isEmpty ? null : SiteContentRepository(siteApiUrl),
);

/// Account deletion: a request in the site admin while ORDR has no delete
/// call; the mock in mock mode. Swap in an ORDR implementation here later.
final accountDeletionRepositoryProvider = Provider<AccountDeletionRepository>((ref) {
  if (ref.watch(apiClientProvider) == null) return const MockAccountDeletionRepository();
  return SiteAccountDeletionRepository(ref.watch(siteContentProvider) ?? SiteContentRepository(productionSiteUrl));
});

// Read models.
final categoriesProvider = FutureProvider<List<Category>>((ref) => ref.watch(catalogRepositoryProvider).categories());
final promosProvider = FutureProvider<List<Promo>>((ref) {
  final site = ref.watch(siteContentProvider);
  return site == null ? ref.watch(catalogRepositoryProvider).promos() : site.banners();
});

/// Banner under the home tiles: the first "strip" banner from the site
/// admin, or none. Without the site, the combo picture from the design.
final promoStripProvider = FutureProvider<Promo?>((ref) async {
  final site = ref.watch(siteContentProvider);
  if (site == null) return MockData.promoStrip;
  return (await site.banners(placement: 'strip')).firstOrNull;
});
final hitsProvider = FutureProvider<List<Product>>((ref) => ref.watch(catalogRepositoryProvider).hits());
final upsellProvider = FutureProvider<List<Product>>((ref) => ref.watch(catalogRepositoryProvider).upsell());
final productsProvider = FutureProvider.family<List<Product>, String?>(
  (ref, categoryId) => ref.watch(catalogRepositoryProvider).products(categoryId: categoryId),
);
final productProvider = FutureProvider.family<Product, String>((ref, id) => ref.watch(catalogRepositoryProvider).product(id));
final reviewsProvider = FutureProvider.family<List<Review>, String>(
  (ref, id) => ref.watch(catalogRepositoryProvider).reviews(id),
);
final storesProvider = FutureProvider<List<Store>>((ref) => ref.watch(storesRepositoryProvider).stores());

/// When delivery orders are taken; null (mocks) means fixed slots.
final deliveryTimingProvider = FutureProvider<OrderTiming?>((ref) => ref.watch(storesRepositoryProvider).deliveryTiming());

/// Product ids for a search query from the backend, best first; null when
/// the app should filter the menu itself.
final searchIdsProvider = FutureProvider.autoDispose.family<List<String>?, String>(
  (ref, query) => ref.watch(catalogRepositoryProvider).search(query),
);

/// Ways to get an order in the current city (ORDR `mode_master`).
final cityModesProvider = Provider<Set<String>>((ref) {
  final id = ref.watch(cityIdProvider);
  final city = (ref.watch(citiesProvider).value ?? const <City>[]).where((c) => c.id == id).firstOrNull;
  return city?.modes ?? const {'delivery', 'pickup'};
});

/// Delivery zones drawn on the address map. ORDR doesn't send zone
/// borders (it checks the address itself), so with ORDR there are none.
final deliveryZonesProvider = FutureProvider<List<DeliveryZone>>((ref) async {
  // ORDR serves no zones: the bundled snapshot of the site's, Almaty only.
  if (ref.watch(apiClientProvider) != null) {
    return ref.watch(cityIdProvider) == ZonesSnapshot.cityId ? ZonesSnapshot.load() : const [];
  }
  return ref.watch(deliveryRepositoryProvider).zones();
});

/// Delivery address, the same for guests and signed-in customers, saved
/// on the device. The mocks start with the demo customer's address.
class AddressNotifier extends Notifier<Address> {
  static const empty = Address(street: LocalizedText.same(''), apartment: '', floor: '');

  @override
  Address build() {
    final raw = ref.read(keyValueStoreProvider).getString(StoreKeys.address);
    if (raw != null) {
      try {
        if (Address.tryFromJson(jsonDecode(raw)) case final saved?) return saved;
      } on FormatException {
        // fall through to the default
      }
    }
    return ref.read(apiClientProvider) == null ? MockData.user.address : empty;
  }

  void set(Address address) {
    state = address;
    ref.read(keyValueStoreProvider).setString(StoreKeys.address, jsonEncode(address.toJson())).ignore();
  }
}

final addressProvider = NotifierProvider<AddressNotifier, Address>(AddressNotifier.new);

/// How often the status of an active ORDR order is checked.
const ordersPollInterval = Duration(seconds: 15);

/// After returning from card payment ORDR asks to check every 3 s for a
/// minute, so "paid" shows up right away.
const ordersFastPollInterval = Duration(seconds: 3);
const ordersFastPollFor = Duration(minutes: 1);

/// Until when orders are polled fast; null when they aren't.
class OrdersFastPoll extends Notifier<DateTime?> {
  @override
  DateTime? build() => null;

  /// Starts a minute of fast polling (call on return from payment).
  void start() => state = DateTime.now().add(ordersFastPollFor);
}

final ordersFastPollProvider = NotifierProvider<OrdersFastPoll, DateTime?>(OrdersFastPoll.new);

final ordersProvider = FutureProvider<List<Order>>((ref) async {
  // With ORDR, orders belong to a signed-in customer; a guest has none.
  if (ref.watch(apiClientProvider) != null && ref.watch(authProvider) == null) return const [];
  final fastUntil = ref.watch(ordersFastPollProvider);
  final orders = await ref.watch(ordersRepositoryProvider).orders();
  // ORDR status is polled: while an order is on its way, refresh every
  // 15 s, but only while the app is on screen. A check that falls due in
  // the background runs as soon as the app is opened again.
  if (ref.read(apiClientProvider) != null && orders.any((o) => o.isActive)) {
    var due = false;
    final fast = fastUntil != null && DateTime.now().isBefore(fastUntil);
    final timer = Timer(fast ? ordersFastPollInterval : ordersPollInterval, () {
      if (ref.read(appForegroundProvider)) {
        ref.invalidateSelf();
      } else {
        due = true;
      }
    });
    ref
      ..onDispose(timer.cancel)
      ..listen(appForegroundProvider, (_, onScreen) {
        if (onScreen && due) ref.invalidateSelf();
      });
  }
  return orders;
});
final profileProvider = FutureProvider<UserProfile>((ref) {
  // With ORDR, reload on sign-in and sign-out (a guest gets 401); the mock
  // profile doesn't depend on the session.
  if (ref.watch(apiClientProvider) != null) ref.watch(authProvider);
  return ref.watch(profileRepositoryProvider).me();
});
final bonusRulesProvider = FutureProvider<BonusRules>((ref) => ref.watch(profileRepositoryProvider).bonusRules());
