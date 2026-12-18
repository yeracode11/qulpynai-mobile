import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:qulpynai_mobile/data/api/api_client.dart';
import 'package:qulpynai_mobile/data/ordr/ordr_mappers.dart';
import 'package:qulpynai_mobile/data/ordr/ordr_repositories.dart';

/// Shapes copied from the ORDR test stand (api.ordr.kz, 2026-12-03).
Map<String, Object?> _menu(String lang) => {
  'data': {
    'categories': [
      {'id': 7, 'parent_id': null, 'name': lang == 'kk' ? 'Пирожныйлар' : 'Пирожные', 'image': null, 'sort_order': 1},
      {'id': 9, 'parent_id': 7, 'name': 'Эклеры', 'image': null, 'sort_order': 2},
      {'id': 2, 'parent_id': null, 'name': 'Холодные напитки', 'image': 'https://x/cat2.jpg', 'sort_order': 3},
    ],
    'products': [
      {
        'id': 71,
        'category_id': 7,
        'category_ids': [7],
        'name': lang == 'kk' ? 'Павлова десерті' : 'Десерт Павлова',
        'description': null,
        'ingredients': 'Безе, крем',
        'image': 'https://api.ordr.kz/storage/products/534.jpg',
        'weight': 0.039,
        'measure': {'value': 39.063, 'unit': 'g'},
        'nutrition': {'calories': '364.00', 'protein': '4.20', 'fat': '24.40', 'carbs': '31.90'},
        'badges': [],
        'price': 750,
        'popularity_rank': 2,
      },
      {
        'id': 8,
        'category_id': 2,
        'category_ids': [2],
        'name': 'Айс латте',
        'image': 'https://images.example/latte.jpg',
        'weight': 350,
        'measure': {'value': 350, 'unit': 'ml'},
        'nutrition': null,
        'badges': [],
        'price': 1500,
        'popularity_rank': 1,
      },
      {
        'id': 90,
        'category_id': 9,
        'category_ids': [9],
        'name': 'Эклер',
        'image': null,
        'measure': null,
        'weight': 0.08,
        'price': 600,
        'popularity_rank': null,
      },
    ],
    'upsells': <String, Object?>{},
  },
};

const _terminals = {
  'data': [
    {
      'id': 1,
      'name': 'Медеуский',
      'address': 'Толе би 12',
      'phone': '+77001111111',
      'lat': 43.2553468,
      'lng': 76.9578063,
      'is_delivery': false,
      'is_pickup': true,
      'work_days': [
        {'day_of_week': 3, 'is_day_off': false, 'is_full_day': false, 'open_time': '08:00:00', 'close_time': '22:30:00'},
        {'day_of_week': 4, 'is_day_off': true, 'is_full_day': false, 'open_time': null, 'close_time': null},
      ],
    },
    {'id': 2, 'name': 'Медеуский (доставка)', 'lat': 43.2, 'lng': 76.9, 'is_delivery': true, 'is_pickup': false, 'work_days': []},
  ],
};

void main() {
  late List<http.Request> requests;

  ApiClient client({int status = 200}) => ApiClient(
    baseUrl: 'https://api.ordr.kz/api/v2/external',
    apiKey: 'ordr_test',
    token: () => null,
    language: () => 'ru',
    httpClient: MockClient((request) async {
      requests.add(request);
      final lang = request.headers['Content-Language']!;
      final body = switch (request.url.path) {
        _ when status != 200 => {
          'error': {'message': 'unauthorized'},
        },
        '/api/v2/external/menu/products' => _menu(lang),
        '/api/v2/external/terminals' => _terminals,
        _ => {
          'error': {'message': 'error.not_found'},
        },
      };
      return http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json; charset=utf-8'});
    }),
  );

  setUp(() => requests = []);

  test('sends the ORDR headers and keeps the /external/ path', () async {
    await OrdrCatalogRepository(client()).categories();
    final r = requests.first;
    expect(r.url.toString(), startsWith('https://api.ordr.kz/api/v2/external/menu/products?city_id=1'));
    expect(r.headers['X-Api-Key'], 'ordr_test');
    expect(r.headers['X-App-Version'], isNotEmpty);
    expect({for (final r in requests) r.headers['Content-Language']}, {'ru', 'kk'});
  });

  test('menu maps to categories and products in both languages', () async {
    final repo = OrdrCatalogRepository(client());
    final cats = await repo.categories();
    expect([for (final c in cats) c.id], ['7', '2']);
    expect(cats.first.name.kk, 'Пирожныйлар');
    expect(cats.first.subcategories.single.ru, 'Эклеры');
    // No category image: the first product's photo stands in.
    expect(cats.first.image, 'https://api.ordr.kz/storage/products/534.jpg');
    expect(cats.first.photo, isNull);
    // ORDR's own category picture goes on the tile ahead of the bundled art.
    expect(cats.last.photo, 'https://x/cat2.jpg');

    final pavlova = await repo.product('71');
    expect(pavlova.name.kk, 'Павлова десерті');
    expect(pavlova.weightGrams, 39);
    expect(pavlova.nutrition!.kcal, 364);
    expect(pavlova.composition.ru, 'Безе, крем');
    expect((await repo.product('8')).weightGrams, 350);
    final eclair = await repo.product('90');
    expect(eclair.weightGrams, 80);
    expect(eclair.image, OrdrMappers.placeholderImage);

    // The parent category also lists its subcategory's products.
    expect([for (final p in await repo.products(categoryId: '7')) p.id], ['71', '90']);
    // No product carries the «hit» badge: the bestsellers by rank stand in.
    expect([for (final p in await repo.hits()) p.id], ['8', '71']);
    expect(requests, hasLength(2), reason: 'menu is fetched once (ru + kk)');
  });

  test('hits are the products badged «hit», best rank first', () {
    final ru = <String, Object?>{
      'products': [
        {'id': 1, 'badges': ['new', 'promo'], 'popularity_rank': 1},
        {'id': 2, 'badges': ['hit'], 'popularity_rank': 6},
        {'id': 3, 'badges': ['hit'], 'popularity_rank': 3},
        {'id': 4, 'badges': ['hit'], 'popularity_rank': null},
        {'id': 5, 'badges': null, 'popularity_rank': 2},
        {'id': 6, 'badges': ['HIT'], 'popularity_rank': 3},
      ],
    };
    expect(OrdrMappers.hitIds(ru), ['3', '6', '2', '4']);
    expect(OrdrMappers.hitIds(const {'products': []}), isEmpty);
  });

  test('piece and size measures are not grams', () {
    expect(OrdrMappers.weightGrams({'value': 1, 'unit': 'pcs'}, 1), 0);
    expect(OrdrMappers.weightGrams({'value': 1, 'unit': 'шт'}, null), 0);
    expect(OrdrMappers.weightGrams({'value': 1, 'unit': 'g'}, null), 0);
    expect(OrdrMappers.weightGrams({'value': 1, 'unit': 'g'}, 0.08), 80);
    expect(OrdrMappers.weightGrams({'value': 30, 'unit': 'cm'}, 0.55), 550);
    expect(OrdrMappers.weightGrams({'value': 1, 'unit': 'pcs'}, 0.09), 90);
    expect(OrdrMappers.weightGrams(null, 1), 1000);
    expect(OrdrMappers.weightGrams({'value': 1.2, 'unit': 'kg'}, null), 1200);
  });

  test('terminals map to pickup stores with today\'s hours', () async {
    final wednesday = DateTime(2026, 12, 2, 12);
    final stores = await OrdrStoresRepository(client(), clock: () => wednesday).stores();
    expect(stores, hasLength(1));
    final s = stores.single;
    expect((s.opensAtLabel, s.closesAtLabel), ('08:00', '22:30'));
    expect(s.isOpenAt(wednesday), isTrue);

    final thursday = DateTime(2026, 12, 3, 12);
    final dayOff = (await OrdrStoresRepository(client(), clock: () => thursday).stores()).single;
    expect(dayOff.isOpenAt(thursday), isFalse);
  });

  test('ORDR error keys surface in ApiException', () async {
    await expectLater(
      OrdrCatalogRepository(client(status: 401)).categories(),
      throwsA(isA<ApiException>().having((e) => e.message, 'message', 'unauthorized').having((e) => e.statusCode, 'code', 401)),
    );
  });
}
