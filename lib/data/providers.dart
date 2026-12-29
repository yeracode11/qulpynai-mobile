import 'dart:convert';
import 'dart:async';

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kReleaseMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../core/state/app_state.dart';
import '../core/storage/key_value_store.dart';
import '../features/auth/auth_controller.dart';
import 'api/api_client.dart';
import 'models/app_release.dart';
import 'models/models.dart';
import 'ordr/ordr_auth.dart';
import 'ordr/ordr_loyalty.dart';
import 'ordr/ordr_cart.dart';
import '../features/cart/cart_controller.dart';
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
    final city = ref.watch(cityIdProvider);
    // Remembered per city: another city's store doesn't count.
    final saved = ref.read(keyValueStoreProvider).getString(StoreKeys.pickupStore)?.split(':');
    return saved != null && saved.length == 2 && saved[0] == '$city' ? saved[1] : null;
  }

  void set(String? id) {
    state = id;
    final store = ref.read(keyValueStoreProvider);
    (id == null ? store.remove(StoreKeys.pickupStore) : store.setString(StoreKeys.pickupStore, '${ref.read(cityIdProvider)}:$id')).ignore();
  }
}

final pickupStoreIdProvider = NotifierProvider<PickupStoreNotifier, String?>(PickupStoreNotifier.new);

/// The pickup store: the one picked, else the first in the list.
final pickupStoreProvider = FutureProvider<Store?>((ref) async {
  final stores = await ref.watch(storesProvider.future);
  final id = ref.watch(pickupStoreIdProvider);
  return stores.where((s) => s.id == id).firstOrNull ?? stores.firstOrNull;
});

/// Cities to choose from (ORDR `cities`).
final citiesProvider = FutureProvider<List<City>>((ref) => OrdrCities(ref.watch(apiClientProvider)).cities());

// Repositories: everything comes from the production ORDR API. Tests
// override these with fakes. Home banners come from our site admin
// (see [siteContentProvider]).
final catalogRepositoryProvider = Provider<CatalogRepository>(
  (ref) => OrdrCatalogRepository(ref.watch(apiClientProvider), cityId: ref.watch(cityIdProvider)),
);
final storesRepositoryProvider = Provider<StoresRepository>(
  (ref) => OrdrStoresRepository(ref.watch(apiClientProvider), cityId: ref.watch(cityIdProvider)),
);
final ordersRepositoryProvider = Provider<OrdersRepository>((ref) => OrdrOrdersRepository(ref.watch(apiClientProvider)));
final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => OrdrAuthRepository(ref.watch(apiClientProvider), cityId: ref.watch(cityIdProvider)),
);
final profileRepositoryProvider = Provider<ProfileRepository>(
  (ref) => OrdrProfileRepository(ref.watch(apiClientProvider), cityId: ref.watch(cityIdProvider)),
);
final loyaltyRepositoryProvider = Provider<LoyaltyRepository>(
  (ref) => OrdrLoyaltyRepository(ref.watch(apiClientProvider), cityId: ref.watch(cityIdProvider)),
);
final authConfigProvider = FutureProvider<AuthConfig>((ref) => ref.watch(authRepositoryProvider).config());

/// Content from our site admin that ORDR doesn't have (home banners).
final siteContentProvider = Provider<SiteContentRepository>((ref) => SiteContentRepository(siteApiUrl));

// Read models.
final categoriesProvider = FutureProvider<List<Category>>((ref) => ref.watch(catalogRepositoryProvider).categories());
final promosProvider = FutureProvider<List<Promo>>((ref) {
  _reloadWhenStale(ref);
  return ref.watch(siteContentProvider).banners();
});

/// Banner under the home tiles: the first "strip" banner from the site
/// admin, or none.
final promoStripProvider = FutureProvider<Promo?>((ref) async {
  _reloadWhenStale(ref);
  return (await ref.watch(siteContentProvider).banners(placement: 'strip')).firstOrNull;
});

/// Version of the installed app, e.g. `1.0.1`.
final installedVersionProvider = FutureProvider<String>((ref) async => (await PackageInfo.fromPlatform()).version);

/// Whether the app checks its version. Only in release builds: `flutter run`
/// has the version from pubspec.yaml and would always count as outdated.
final updateCheckProvider = Provider<bool>((ref) => kReleaseMode);

/// The version in this phone's store when it is newer than the installed
/// one, else null. The app doesn't work until it is updated (see UpdateGate).
final appUpdateProvider = FutureProvider<AppRelease?>((ref) async {
  if (!ref.watch(updateCheckProvider)) return null;
  _reloadWhenStale(ref);
  final site = ref.watch(siteContentProvider);
  final installed = await ref.watch(installedVersionProvider.future);
  final release = await site.release(defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android');
  return release != null && isNewerVersion(release.version, installed) ? release : null;
});

/// Longest wait for the menu before banner videos start anyway, so a
/// broken menu doesn't leave a video-only banner empty for good.
const bannerVideosMaxWait = Duration(minutes: 1);

/// Whether banner videos may load: only once the menu is in. The videos
/// are tens of megabytes, and on a slow connection they would take it from
/// the menu, whose request gives up after 20 s. Stays true afterwards, so
/// reloading the menu doesn't stop a playing video.
class BannerVideosAllowed extends Notifier<bool> {
  @override
  bool build() {
    if (ref.read(categoriesProvider).hasValue) return true;
    final timer = Timer(bannerVideosMaxWait, () => state = true);
    ref
      ..onDispose(timer.cancel)
      ..listen(categoriesProvider, (_, menu) {
        if (!menu.hasValue) return;
        timer.cancel();
        state = true;
      });
    return false;
  }
}

final bannerVideosAllowedProvider = NotifierProvider<BannerVideosAllowed, bool>(BannerVideosAllowed.new);

/// How long banners loaded from the site stay in memory. Their picture and
/// video links are signed and stop working after a while, and the admin may
/// have changed the banners, so a customer coming back to the app after
/// this long gets them anew instead of empty slides.
const bannersMaxAge = Duration(minutes: 30);

void _reloadWhenStale(Ref ref) {
  final loadedAt = DateTime.now();
  ref.listen<bool>(appForegroundProvider, (wasShown, shown) {
    if (shown && wasShown == false && DateTime.now().difference(loadedAt) > bannersMaxAge) ref.invalidateSelf();
  });
}

final hitsProvider = FutureProvider<List<Product>>((ref) => ref.watch(catalogRepositoryProvider).hits());
final upsellProvider = FutureProvider<List<Product>>((ref) => ref.watch(catalogRepositoryProvider).upsell());
final productsProvider = FutureProvider.family<List<Product>, String?>(
  (ref, categoryId) => ref.watch(catalogRepositoryProvider).products(categoryId: categoryId),
);
final productProvider = FutureProvider.family<Product, String>((ref, id) => ref.watch(catalogRepositoryProvider).product(id));
final reviewsProvider = FutureProvider.family<List<Review>, String>((ref, id) => ref.watch(catalogRepositoryProvider).reviews(id));
final storesProvider = FutureProvider<List<Store>>((ref) => ref.watch(storesRepositoryProvider).stores());

/// When delivery orders are taken; null means fixed slots.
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

/// Delivery zones drawn on the address map. ORDR serves no zone borders
/// (it checks the address itself at checkout), so these are the bundled
/// snapshot of the site's real zones, Almaty only.
final deliveryZonesProvider = FutureProvider<List<DeliveryZone>>(
  (ref) async => ref.watch(cityIdProvider) == ZonesSnapshot.cityId ? ZonesSnapshot.load() : const [],
);

/// Delivery address, the same for guests and signed-in customers, saved
/// on the device. Starts empty.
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
    return empty;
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
/// minute; the bank's answer can take a couple of minutes to reach ORDR,
/// so the app keeps checking often for 3 minutes.
const ordersFastPollInterval = Duration(seconds: 3);
const ordersFastPollFor = Duration(minutes: 3);

/// Until when orders are polled fast; null when they aren't. While set,
/// an order still waiting for card payment reads "Проверяем оплату…"
/// instead of "Ожидает оплаты": the customer has just paid.
class OrdersFastPoll extends Notifier<DateTime?> {
  Timer? _end;

  @override
  DateTime? build() {
    ref.onDispose(() => _end?.cancel());
    return null;
  }

  /// Starts [ordersFastPollFor] of fast polling (call on return from payment).
  void start() {
    _end?.cancel();
    _end = Timer(ordersFastPollFor, () => state = null);
    state = DateTime.now().add(ordersFastPollFor);
  }
}

final ordersFastPollProvider = NotifierProvider<OrdersFastPoll, DateTime?>(OrdersFastPoll.new);

final ordersProvider = FutureProvider<List<Order>>((ref) async {
  // Orders belong to a signed-in customer; a guest has none.
  if (ref.watch(authProvider) == null) return const [];
  final fastUntil = ref.watch(ordersFastPollProvider);
  final orders = await ref.watch(ordersRepositoryProvider).orders();
  // ORDR status is polled: while an order is on its way, refresh every
  // 15 s, but only while the app is on screen. A check that falls due in
  // the background runs as soon as the app is opened again.
  if (orders.any((o) => o.isActive)) {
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
  // Reload on sign-in and sign-out (a guest gets 401).
  ref.watch(authProvider);
  return ref.watch(profileRepositoryProvider).me();
});
final bonusRulesProvider = FutureProvider<BonusRules>((ref) => ref.watch(profileRepositoryProvider).bonusRules());

/// The ORDR menu (with its stock: in_stock, stop lists) is kept in memory
/// once loaded, so after hours in the background the catalog could still
/// offer what has run out, and only the cart said so. When the app comes
/// back after [menuMaxAge], the menu is loaded again.
const menuMaxAge = Duration(minutes: 10);

final menuFreshnessProvider = Provider<void>((ref) {
  var loadedAt = DateTime.now();
  ref.listen(appForegroundProvider, (was, now) {
    if (was == false && now && DateTime.now().difference(loadedAt) >= menuMaxAge) {
      loadedAt = DateTime.now();
      ref
        ..invalidate(catalogRepositoryProvider)
        ..invalidate(categoriesProvider)
        ..invalidate(hitsProvider)
        ..invalidate(upsellProvider)
        ..invalidate(productsProvider)
        ..invalidate(productProvider);
      // The cart's stock is checked again too.
      if (ref.read(ordrCartSyncProvider) != null) {
        unawaited(ref.read(ordrCartSyncProvider.notifier).refresh().then((_) {}, onError: (Object _) {}));
      }
    }
  });
});

/// Sends the chosen delivery address or pickup store to the ORDR cart as
/// soon as something is in it, so ORDR checks stock for that place from
/// the first item (the site does the same), not only once checkout opens.
final fulfilmentSyncProvider = Provider<void>((ref) {
  String? sent;
  Timer? timer;
  ref.onDispose(() => timer?.cancel());

  Future<void> send() async {
    if (!ref.mounted || !ref.read(fulfilmentChosenProvider) || ref.read(cartProvider).isEmpty) return;
    final mode = ref.read(fulfilmentProvider);
    final fields = <String, Object?>{'mode': mode.ordrMode};
    if (mode.atStore) {
      final id = int.tryParse(ref.read(pickupStoreIdProvider) ?? '');
      if (id == null) return;
      fields['terminal_id'] = id;
    } else {
      final address = ref.read(addressProvider).toOrdrFields();
      if (address.isEmpty) return;
      fields.addAll(address);
    }
    final signature = jsonEncode(fields);
    if (signature == sent) return;
    try {
      await ref.read(ordrCartSyncProvider.notifier).update(fields);
      sent = signature;
    } on ApiException {
      sent = null; // the next change or checkout sends it again
    }
  }

  void schedule() {
    timer?.cancel();
    timer = Timer(const Duration(milliseconds: 300), () => unawaited(send()));
  }

  ref
    ..listen(fulfilmentProvider, (_, _) => schedule())
    ..listen(fulfilmentChosenProvider, (_, _) => schedule())
    ..listen(pickupStoreIdProvider, (_, _) => schedule())
    ..listen(addressProvider, (_, _) => schedule())
    ..listen(cartProvider, (before, now) {
      // A new cart (first item, or after an order): the server cart may
      // have lost the place, so send it again.
      if ((before?.isEmpty ?? true) && !now.isEmpty) {
        sent = null;
        schedule();
      }
    });
});
