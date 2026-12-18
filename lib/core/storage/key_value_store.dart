import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Small on-device settings store: cart, favorites, language, onboarding flag.
/// Reads are synchronous (values are cached in memory), writes go to disk
/// in the background.
abstract interface class KeyValueStore {
  String? getString(String key);
  Future<void> setString(String key, String value);
  Future<void> remove(String key);
}

/// [SharedPreferences]-backed store used by the app.
class SharedPrefsStore implements KeyValueStore {
  SharedPrefsStore._(this._prefs);

  static Future<SharedPrefsStore> open() async =>
      SharedPrefsStore._(await SharedPreferencesWithCache.create(cacheOptions: const SharedPreferencesWithCacheOptions()));

  final SharedPreferencesWithCache _prefs;

  @override
  String? getString(String key) => _prefs.getString(key);

  @override
  Future<void> setString(String key, String value) => _prefs.setString(key, value);

  @override
  Future<void> remove(String key) => _prefs.remove(key);
}

/// In-memory store for tests and as the default before bootstrap.
class MemoryStore implements KeyValueStore {
  MemoryStore([Map<String, String>? initial]) : _values = {...?initial};

  final Map<String, String> _values;

  @override
  String? getString(String key) => _values[key];

  @override
  Future<void> setString(String key, String value) async => _values[key] = value;

  @override
  Future<void> remove(String key) async => _values.remove(key);
}

/// Overridden in `main.dart` with a [SharedPrefsStore]; tests get a fresh
/// in-memory store per container.
final keyValueStoreProvider = Provider<KeyValueStore>((ref) => MemoryStore());

/// Keys used in [KeyValueStore], kept in one place so they never collide.
abstract final class StoreKeys {
  static const cart = 'cart.v1';
  static const favorites = 'favorites.v1';
  static const locale = 'locale';
  static const onboardingSeen = 'onboarding.seen';

  /// ORDR guest cart token (`POST cart/guest`); dropped once the guest signs in.
  static const cartToken = 'ordr.cartToken';

  /// ORDR city id picked by the customer.
  static const cityId = 'ordr.cityId';

  /// Delivery address, kept on the device (ORDR has no saved addresses).
  static const address = 'address.v1';

  /// Phones that joined the bonus programme on the site page in the app
  /// (ORDR's cart/loyalty doesn't say so on prod yet).
  static const bonusJoined = 'bonus.joined.v1';

  /// How the order is received (`delivery`, `pickup`, `dineIn`) and whether
  /// the customer picked it (asked before the first item, as on the site).
  static const fulfilmentMode = 'fulfilment.mode';
  static const fulfilmentChosen = 'fulfilment.chosen';

  /// Picked pickup store as `<cityId>:<storeId>`.
  static const pickupStore = 'pickup.store.v1';
}
