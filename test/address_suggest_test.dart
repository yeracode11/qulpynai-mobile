import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:qulpynai_mobile/data/api/api_client.dart';
import 'package:qulpynai_mobile/data/ordr/ordr_repositories.dart';

void main() {
  http.Response json(Object body, [int status = 200]) =>
      http.Response.bytes(utf8.encode(jsonEncode(body)), status, headers: const {'content-type': 'application/json'});

  // As qulpynai.kz/api/geocode/suggest answers «улица ом» (2026-12-18).
  final storefrontHints = [
    {
      'title': 'Омская улица',
      'subtitle': 'Алматы, Казахстан',
      'coordinates': [43.31, 76.9],
      'provider': 'yandex',
      'has_house': false,
    },
    {
      'title': 'улица Климента Тимирязева, 42',
      'subtitle': 'Алматы, Казахстан',
      'coordinates': [43.22, 76.91],
      'has_house': true,
    },
    {'title': 'broken'},
  ];

  ApiClient ordr(http.Response Function(http.Request) answer) => ApiClient(
    baseUrl: 'https://api.ordr.kz/api/v2/external/',
    token: () => null,
    language: () => 'ru',
    httpClient: MockClient((r) async => answer(r)),
  );

  test('hints come from ORDR when it has geocode/suggest', () async {
    final storefront = MockClient((_) async => fail('storefront not needed'));
    final geocoder = OrdrGeocoder(
      ordr((r) {
        expect(r.url.path, endsWith('geocode/suggest'));
        expect(r.url.queryParameters['query'], 'улица ом');
        return json({'data': storefrontHints});
      }),
      storefront: storefront,
    );
    final hints = await geocoder.suggest('улица ом');
    expect(hints.map((h) => h.title), ['Омская улица', 'улица Климента Тимирязева, 42']);
    expect(hints.first.hasHouse, isFalse);
    expect(hints.last.point.lat, 43.22);
  });

  test('without ORDR geocode/suggest the storefront answers', () async {
    var ordrCalls = 0;
    final seen = <Uri>[];
    final geocoder = OrdrGeocoder(
      ordr((_) {
        ordrCalls++;
        return json({'message': 'Not found'}, 404);
      }),
      storefront: MockClient((r) async {
        seen.add(r.url);
        return json(storefrontHints);
      }),
    );
    expect((await geocoder.suggest('улица ом')).length, 2);
    expect(seen.single.host, 'qulpynai.kz');
    expect(seen.single.path, '/api/geocode/suggest');
    expect(seen.single.queryParameters['sw_lat'], isNotNull);
    // ORDR isn't asked again on the next letter.
    await geocoder.suggest('улица омс');
    expect(ordrCalls, 1);
    expect(await geocoder.suggest('о'), isEmpty);
  });

  test('a typed address is found on save', () async {
    final geocoder = OrdrGeocoder(
      ordr((_) => json({}, 404)),
      storefront: MockClient((r) async {
        expect(r.url.path, '/api/geocode');
        return json({
          'coordinates': [43.22, 76.91],
          'address': 'улица Климента Тимирязева, 42',
          'has_house': true,
        });
      }),
    );
    final found = await geocoder.search('Тимирязева 42');
    expect(found!.hasHouse, isTrue);
    expect(found.point.lng, 76.91);
  });
}
