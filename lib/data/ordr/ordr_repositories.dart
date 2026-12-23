import 'dart:convert';

import 'package:http/http.dart' as http;

import '../api/api_client.dart';
import '../models/models.dart';
import '../repositories/repositories.dart';
import 'ordr_mappers.dart';

/// City whose menu and branches the app shows, until a city picker exists.
/// `--dart-define=ORDR_CITY_ID=1` (1 is Almaty on the ORDR test stand).
const ordrCityId = int.fromEnvironment('ORDR_CITY_ID', defaultValue: 1);

/// GETs [path] in `ru` and `kk` at once and returns both `data` payloads.
/// A failed `kk` request falls back to Russian only.
Future<(T, T?)> _bothLanguages<T>(ApiClient api, String path, Map<String, String> query) async {
  final ru = api.get(path, query: query, language: 'ru');
  final kk = api.get(path, query: query, language: 'kk').then<Object?>((v) => v, onError: (Object _) => null);
  // Both run in parallel; awaited one by one so a failure stays an ApiException.
  final ruJson = await ru;
  final kkJson = await kk;
  final kkData = kkJson is Map ? kkJson['data'] : null;
  return (_data<T>(ruJson, path), kkData is T ? kkData : null);
}

T _data<T>(Object? json, String path) {
  final data = json is Map ? json['data'] : null;
  if (data is! T) throw ApiException('unexpected response from $path');
  return data;
}

/// Menu from ORDR (`menu/products`). The whole menu is loaded once and
/// kept; categories, lists and product cards are read from it.
///
/// ORDR has no reviews (they are hidden in the app); banners come from
/// the site admin.
class OrdrCatalogRepository implements CatalogRepository {
  OrdrCatalogRepository(this._api, {this.cityId = ordrCityId});

  final ApiClient _api;
  final int cityId;

  Future<_Menu>? _menu;

  Future<_Menu> _load() => _menu ??= _fetch().catchError((Object e) {
    _menu = null; // let the next call retry
    throw e;
  });

  Future<_Menu> _fetch() async {
    final (ru, kk) = await _bothLanguages<Map<String, Object?>>(_api, 'menu/products', {'city_id': '$cityId'});
    final products = OrdrMappers.products(ru, kk);
    return _Menu(
      categories: OrdrMappers.categories(ru, kk),
      products: products,
      byId: {for (final p in products) p.id: p},
      categoryIdsOf: {
        for (final p in (ru['products'] as List?)?.whereType<Map<String, Object?>>() ?? const <Map<String, Object?>>[])
          '${p['id']}': {
            for (final c in (p['category_ids'] as List?) ?? [p['category_id']]) '$c',
          },
      },
      parentOf: {
        for (final c in (ru['categories'] as List?)?.whereType<Map<String, Object?>>() ?? const <Map<String, Object?>>[])
          if (c['parent_id'] != null) '${c['id']}': '${c['parent_id']}',
      },
      withModifiers: {
        for (final p in (ru['products'] as List?)?.whereType<Map<String, Object?>>() ?? const <Map<String, Object?>>[])
          if (p['has_modifiers'] == true) '${p['id']}',
      },
      popular: OrdrMappers.popularIds(ru),
      hits: OrdrMappers.hitIds(ru),
      upsell: OrdrMappers.upsellIds(ru),
    );
  }

  @override
  Future<List<Category>> categories() async => (await _load()).categories;

  @override
  Future<List<Product>> products({String? categoryId}) async {
    final menu = await _load();
    if (categoryId == null) return menu.products;
    // A product shows in each of its categories, and in the parent of a subcategory.
    return menu.products.where((p) {
      final ids = menu.categoryIdsOf[p.id] ?? {p.categoryId};
      return ids.contains(categoryId) || ids.any((id) => menu.parentOf[id] == categoryId);
    }).toList();
  }

  @override
  Future<List<Product>> hits() async {
    final menu = await _load();
    // The «Хит» products from ORDR, as on qulpynai.kz. Only when none is
    // marked, fall back to the bestsellers by rank, then the menu.
    if (menu.hits.isNotEmpty) return menu.pick(menu.hits);
    final ids = menu.popular.isNotEmpty ? menu.popular : [for (final p in menu.products) p.id];
    return menu.pick(ids.take(8));
  }

  @override
  Future<List<Product>> upsell() async {
    final menu = await _load();
    // Without ORDR recommendations, suggest the next bestsellers after the hits.
    final hits = menu.hits.isNotEmpty ? menu.hits.toSet() : menu.popular.take(8).toSet();
    final ids = menu.upsell.isNotEmpty ? menu.upsell : menu.popular.where((id) => !hits.contains(id));
    return menu.pick(ids.take(3));
  }

  @override
  Future<Product> product(String id) async {
    final menu = await _load();
    final p = menu.byId[id];
    if (p == null) throw ApiException('product $id not in menu', statusCode: 404);
    if (!menu.withModifiers.contains(id)) return p;
    // The menu only says a product has options; the card has the groups.
    final cached = _cards[id];
    if (cached != null) return cached;
    final (ru, kk) = await _bothLanguages<Map<String, Object?>>(_api, 'menu/product', {'id': id, 'city_id': '$cityId'});
    return _cards[id] = OrdrMappers.product(ru, kk);
  }

  final Map<String, Product> _cards = {};

  @override
  Future<List<String>?> search(String query) async {
    final q = query.trim();
    if (q.length < 3) return null; // ORDR doesn't take shorter queries
    final json = await _api.get('menu/search', query: {'q': q.length > 100 ? q.substring(0, 100) : q, 'city_id': '$cityId'});
    final ids = json is Map && json['data'] is Map ? (json['data']! as Map)['product_ids'] : null;
    if (ids is! List) throw const ApiException('unexpected response from menu/search');
    return [for (final id in ids) '$id'];
  }

  @override
  Future<List<Review>> reviews(String productId) async => List.unmodifiable(_reviews[productId] ?? const <Review>[]);

  /// ORDR has no reviews: only what the customer wrote in this session is
  /// kept, on the device.
  @override
  Future<void> addReview(String productId, Review review) async => (_reviews[productId] ??= []).insert(0, review);

  final Map<String, List<Review>> _reviews = {};
}

class _Menu {
  const _Menu({
    required this.categories,
    required this.products,
    required this.byId,
    required this.categoryIdsOf,
    required this.parentOf,
    required this.withModifiers,
    required this.popular,
    required this.hits,
    required this.upsell,
  });

  final List<Category> categories;
  final List<Product> products;
  final Map<String, Product> byId;
  final Map<String, Set<String>> categoryIdsOf;
  final Map<String, String> parentOf;
  final Set<String> withModifiers;
  final List<String> popular;

  /// Products marked «Хит» in ORDR, best rank first.
  final List<String> hits;
  final List<String> upsell;

  List<Product> pick(Iterable<String> ids) => [for (final id in ids) ?byId[id]];
}

/// Pickup branches of the city from ORDR (`terminals`).
class OrdrStoresRepository implements StoresRepository {
  OrdrStoresRepository(this._api, {this.cityId = ordrCityId, DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final ApiClient _api;
  final int cityId;
  final DateTime Function() _clock;

  @override
  Future<List<Store>> stores() async {
    final (ru, kk) = await _bothLanguages<List<Object?>>(_api, 'terminals', {'city_id': '$cityId'});
    return OrdrMappers.stores(ru, kk, now: _clock());
  }

  /// The server picks the delivering branch by address; until then the
  /// first delivering branch's settings stand for the city.
  @override
  Future<OrderTiming?> deliveryTiming() async {
    final json = await _api.get('terminals', query: {'city_id': '$cityId'});
    final data = json is Map ? json['data'] : null;
    final terminal = data is List ? data.whereType<Map<String, Object?>>().where((t) => t['is_delivery'] == true).firstOrNull : null;
    return terminal == null ? null : OrdrMappers.orderTiming(terminal, 'delivery');
  }
}

/// Order history from ORDR (`orders`): orders from every channel —
/// app, website, call centre — newest first.
class OrdrOrdersRepository implements OrdersRepository {
  OrdrOrdersRepository(this._api);

  final ApiClient _api;

  @override
  Future<List<Order>> orders() async {
    final json = await _api.get('orders', query: {'per_page': '50'});
    final data = json is Map ? json['data'] : null;
    if (data is! List) throw const ApiException('unexpected response from orders');
    final list = data.whereType<Map<String, Object?>>().toList();
    // ORDR (7.2, 9.2): after paying, poll `GET order` until `paid` is
    // true. The history list can keep the old "not paid" for a while, so
    // each card order still waiting for its money is asked for on its own.
    final fresh = await Future.wait([
      for (final o in list)
        if (OrdrMappers.awaitsCardPayment(o) && !OrdrMappers.neverPaid(o) && o['id'] != null) _order('${o['id']}'),
    ]);
    final byId = {for (final o in fresh.nonNulls) '${o['id']}': o};
    return [
      for (final listed in list)
        if (byId['${listed['id']}'] ?? listed case final o when !OrdrMappers.neverPaid(o)) OrdrMappers.order(o, now: DateTime.now()),
    ];
  }

  /// One order from `GET order`; null when it can't be had right now, so
  /// the list's own copy stands.
  Future<Map<String, Object?>?> _order(String id) async {
    try {
      final json = await _api.get('order', query: {'id': id});
      final data = json is Map ? json['data'] : null;
      return data is Map<String, Object?> && '${data['id']}' == id ? data : null;
    } on ApiException {
      return null;
    }
  }

  /// Checkout goes through `OrdrCartSync.createOrder`; this is the plain
  /// fallback with the same server call.
  @override
  Future<int> placeOrder({required int total, required List<OrderLine> lines, int bonusUsed = 0}) async {
    final json = await _api.post('order/create');
    final data = json is Map && json['data'] is Map ? json['data']! as Map : const {};
    return (data['order_number'] as num?)?.toInt() ?? 0;
  }
}

/// Cities from ORDR (`cities`).
class OrdrCities {
  const OrdrCities(this._api);

  final ApiClient _api;

  Future<List<City>> cities() async {
    final (ru, kk) = await _bothLanguages<List<Object?>>(_api, 'cities', const {});
    final kkById = {for (final c in kk?.whereType<Map<String, Object?>>() ?? const <Map<String, Object?>>[]) c['id']: c};
    return [
      for (final c in ru.whereType<Map<String, Object?>>())
        if (c['active'] != false && c['id'] is num)
          City(
            id: (c['id']! as num).toInt(),
            name: LocalizedText('${c['name'] ?? ''}', '${kkById[c['id']]?['name'] ?? c['name'] ?? ''}'),
            modes: c['mode_master'] is Map
                ? {
                    for (final MapEntry(:key, :value) in (c['mode_master']! as Map).entries)
                      if (value == true) '$key',
                  }
                : const {'delivery', 'pickup'},
          ),
    ];
  }
}

/// Address for a point on the map (`geocode/reverse`).
class OrdrGeocoder {
  const OrdrGeocoder(this._api, {this.cityId = ordrCityId, http.Client? storefront}) : _storefrontClient = storefront;

  final ApiClient _api;

  /// ORDR city the search is limited to (`city_id`).
  final int cityId;

  /// Client for the storefront's geocoder (the fallback); tests pass a fake.
  final http.Client? _storefrontClient;

  /// Street and house at [p]; null when nothing is found. `hasHouse` false
  /// means only the street is known and the house number must be asked.
  Future<({String address, bool hasHouse})?> reverse(GeoPoint p) async {
    final json = await _api.get('geocode/reverse?coordinates%5B%5D=${p.lat}&coordinates%5B%5D=${p.lng}');
    final d = json is Map ? json['data'] : null;
    if (d is! Map || d['address'] is! String) return null;
    return (address: d['address']! as String, hasHouse: d['has_house'] == true);
  }

  /// Streets and houses that match what the customer is typing
  /// (`geocode/suggest?query=&city_id=`, as ORDR asked on 2026-12-23).
  /// Only when ORDR can't be asked (an error other than no network) the
  /// storefront qulpynai.kz, which runs the same geocoder, answers instead.
  Future<List<AddressSuggestion>> suggest(String query, {GeoPoint near = GeoPoint.almaty, int limit = 5}) async {
    final q = query.trim();
    if (q.length < 2) return const [];
    try {
      final json = await _api.get('geocode/suggest', query: {'query': q, 'city_id': '$cityId', 'limit': '$limit'});
      return AddressSuggestion.listFrom(json is Map ? json['data'] : json);
    } on ApiException catch (e) {
      if (e.isNetwork) rethrow;
    }
    return AddressSuggestion.listFrom(await _storefront('api/geocode/suggest', {'query': q, 'limit': '$limit', ..._box(near)}));
  }

  /// The point of a typed address ("Тимирязева 42") that wasn't picked from
  /// the hints (`geocode?address=&city_id=`). Null when nothing is found;
  /// `hasHouse` false means only the street was found.
  Future<AddressSuggestion?> search(String query) async {
    final q = query.trim();
    if (q.isEmpty) return null;
    final Object? json;
    try {
      json = await _api.get('geocode', query: {'address': q, 'city_id': '$cityId'});
    } on ApiException catch (e) {
      if (e.statusCode == 404 || e.statusCode == 422) return null;
      rethrow;
    }
    final d = json is Map && json['data'] is Map ? json['data'] : json;
    return d is Map ? AddressSuggestion.fromJson(d) : null;
  }

  static Map<String, String> _box(GeoPoint c) => {
    'sw_lat': '${c.lat - .35}',
    'sw_lon': '${c.lng - .35}',
    'ne_lat': '${c.lat + .35}',
    'ne_lon': '${c.lng + .35}',
  };

  static final _http = http.Client();

  Future<Object?> _storefront(String path, Map<String, String> query) async {
    final uri = Uri.parse(storefrontUrl).resolve(path).replace(queryParameters: query);
    final http.Response res;
    try {
      res = await (_storefrontClient ?? _http).get(uri, headers: const {'Accept': 'application/json'}).timeout(const Duration(seconds: 10));
    } on Exception catch (e) {
      throw ApiException('geocode: $e');
    }
    if (res.statusCode != 200) throw ApiException('geocode: HTTP ${res.statusCode}', statusCode: res.statusCode);
    try {
      return jsonDecode(utf8.decode(res.bodyBytes));
    } on FormatException {
      throw const ApiException('geocode: not JSON');
    }
  }
}

/// ORDR's storefront for the city (the website), used for address search.
const storefrontUrl = String.fromEnvironment('STOREFRONT_URL', defaultValue: 'https://qulpynai.kz/');

/// One line of the address hints under the street field, or the result
/// of a text search.
class AddressSuggestion {
  const AddressSuggestion({required this.title, required this.subtitle, required this.point, required this.hasHouse, this.provider});

  /// Street and house, e.g. «улица Климента Тимирязева, 42».
  final String title;

  /// Where it is, e.g. «Алматы, Казахстан».
  final String subtitle;
  final GeoPoint point;

  /// False when only the street is known and the house number is missing.
  final bool hasHouse;

  /// Which geocoder found it (`yandex`, `2gis`…), sent to ORDR as
  /// `coordinates_source`.
  final String? provider;

  /// Null for an entry without a name or a point.
  static AddressSuggestion? fromJson(Map<Object?, Object?> item) {
    final title = item['title'] ?? item['address'];
    final point = _point(item['coordinates'] ?? item['location'] ?? item);
    if (title is! String || title.trim().isEmpty || point == null) return null;
    return AddressSuggestion(
      title: title,
      subtitle: item['subtitle'] is String ? item['subtitle']! as String : '',
      point: point,
      hasHouse: item['has_house'] == true,
      provider: item['provider'] is String && (item['provider']! as String).isNotEmpty ? item['provider']! as String : null,
    );
  }

  /// Suggestions from a JSON list; malformed entries are skipped.
  static List<AddressSuggestion> listFrom(Object? json) => [
    if (json is List)
      for (final item in json.whereType<Map<Object?, Object?>>()) ?fromJson(item),
  ];

  /// `[lat, lng]` (as ORDR and the storefront send coordinates) or a map
  /// with `lat` and `lng`/`lon`.
  static GeoPoint? _point(Object? c) {
    if (c is List && c.length == 2 && c[0] is num && c[1] is num) return GeoPoint((c[0] as num).toDouble(), (c[1] as num).toDouble());
    if (c is Map && c['lat'] is num && (c['lng'] ?? c['lon']) is num) {
      return GeoPoint((c['lat']! as num).toDouble(), ((c['lng'] ?? c['lon'])! as num).toDouble());
    }
    return null;
  }
}
