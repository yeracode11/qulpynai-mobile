import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:qulpynai_mobile/data/api/api_client.dart';
import 'package:qulpynai_mobile/data/models/models.dart';
import 'package:qulpynai_mobile/data/ordr/ordr_repositories.dart';

void main() {
  http.Response json(Object body, [int status = 200]) =>
      http.Response.bytes(utf8.encode(jsonEncode(body)), status, headers: const {'content-type': 'application/json'});

  // As qulpynai.kz/api/geocode/suggest answers «улица ом» (2026-12-18).
  final hints = [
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
      'provider': 'yandex',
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

  test('hints come from ORDR geocode/suggest with the city', () async {
    final geocoder = OrdrGeocoder(
      ordr((r) {
        expect(r.url.path, endsWith('geocode/suggest'));
        expect(r.url.queryParameters, containsPair('query', 'улица ом'));
        expect(r.url.queryParameters, containsPair('city_id', '1'));
        return json({'data': hints});
      }),
      storefront: MockClient((_) async => fail('storefront not needed')),
    );
    final found = await geocoder.suggest('улица ом');
    expect(found.map((h) => h.title), ['Омская улица', 'улица Климента Тимирязева, 42']);
    expect(found.first.hasHouse, isFalse);
    expect(found.last.point.lat, 43.22);
    expect(found.last.provider, 'yandex');
    expect(await geocoder.suggest('о'), isEmpty);
  });

  test('when ORDR fails the storefront answers', () async {
    final seen = <Uri>[];
    final geocoder = OrdrGeocoder(
      ordr((_) => json({'message': 'Server error'}, 500)),
      storefront: MockClient((r) async {
        seen.add(r.url);
        return json(hints);
      }),
    );
    expect((await geocoder.suggest('улица ом')).length, 2);
    expect(seen.single.host, 'qulpynai.kz');
  });

  test('a typed address is searched with ORDR geocode?address=', () async {
    final geocoder = OrdrGeocoder(
      ordr((r) {
        expect(r.url.path, endsWith('/geocode'));
        expect(r.url.queryParameters, containsPair('address', 'Тимирязева 42'));
        expect(r.url.queryParameters, containsPair('city_id', '1'));
        return json({
          'data': {
            'coordinates': [43.22, 76.91],
            'address': 'улица Климента Тимирязева, 42',
            'provider': '2gis',
            'has_house': true,
          },
        });
      }),
    );
    final found = await geocoder.search('Тимирязева 42');
    expect(found!.hasHouse, isTrue);
    expect(found.point.lng, 76.91);
    expect(found.provider, '2gis');
    expect(await OrdrGeocoder(ordr((_) => json({}, 404))).search('нет такого'), isNull);
  });

  group('Address point', () {
    test('ORDR fields carry coordinates_source, none without a point', () {
      const a = Address(street: LocalizedText.same('Абая 10'), apartment: '5', floor: '2');
      expect(a.toOrdrFields(), isEmpty);
      final fields = a.at(const GeoPoint(43.2, 76.9), source: 'yandex').toOrdrFields();
      expect(fields['coordinates'], [43.2, 76.9]);
      expect(fields['coordinates_source'], 'yandex');
      expect(a.at(const GeoPoint(43.2, 76.9), source: Address.manualSource).toOrdrFields()['coordinates_source'], 'manual');
    });

    test('the map start point saved by older builds is dropped', () {
      final old = Address.tryFromJson({
        'street': {'ru': 'Абая 10', 'kk': 'Абая 10'},
        'location': [43.2567, 76.9286],
      });
      expect(old!.location, isNull);
      final kept = Address.tryFromJson({
        'street': {'ru': 'Абая 10', 'kk': 'Абая 10'},
        'location': [43.2567, 76.9286],
        'coordinates_source': 'manual',
      });
      expect(kept!.location, GeoPoint.almaty);
      final roundTrip = Address.tryFromJson(jsonDecode(jsonEncode(kept.toJson())));
      expect(roundTrip!.coordinatesSource, 'manual');
    });
  });
}
