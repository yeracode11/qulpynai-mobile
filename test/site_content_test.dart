import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:qulpynai_mobile/data/api/api_client.dart';
import 'package:qulpynai_mobile/data/site/site_content.dart';

void main() {
  test('banners from the site admin become promos', () async {
    late Uri asked;
    final client = MockClient((req) async {
      asked = req.url;
      return http.Response.bytes(
        utf8.encode(
          jsonEncode([
            {
              'id': 7,
              'title': {'ru': 'Весенние торты', 'kk': 'Көктемгі торттар'},
              'subtitle': {'ru': 'Клубника', 'kk': 'Құлпынай'},
              'image': 'https://qulpynai.darasoft.kz/media/mobile/banners/a.jpg',
              'imageAlignment': 0.5,
              'link': '/menu/category/30',
            },
            {
              'id': 8,
              'title': {'ru': 'Сайт', 'kk': ''},
              'subtitle': null,
              'image': 'https://qulpynai.darasoft.kz/media/b.jpg',
              'imageAlignment': 0,
              'link': null,
            },
            {
              'id': 9,
              'title': {'ru': 'Без картинки'},
              'image': '',
            },
            {
              'id': 10,
              'title': {'ru': 'Видео'},
              'image': null,
              'video': 'https://qulpynai.darasoft.kz/media/mobile/banners/video/v.mp4',
            },
            {
              'id': 11,
              'title': {'ru': ' ', 'kk': ' '},
              'subtitle': null,
              'image': 'https://qulpynai.darasoft.kz/media/c.jpg',
            },
          ]),
        ),
        200,
      );
    });

    final promos = await SiteContentRepository('https://qulpynai.darasoft.kz', httpClient: client).banners();

    expect(asked.toString(), 'https://qulpynai.darasoft.kz/api/mobile/banners/?placement=carousel');
    expect(promos, hasLength(4));
    expect(promos[0].id, 'site-7');
    expect(promos[0].title?.kk, 'Көктемгі торттар');
    expect(promos[0].subtitle?.ru, 'Клубника');
    expect(promos[0].imageAlignment, .5);
    expect(promos[0].link, '/menu/category/30');
    expect(promos[1].title?.kk, 'Сайт');
    expect(promos[1].subtitle, isNull);
    expect(promos[1].link, isNull);
    expect(promos[1].video, isNull);
    expect((promos[2].image, promos[2].video), ('', 'https://qulpynai.darasoft.kz/media/mobile/banners/video/v.mp4'));
    expect((promos[3].id, promos[3].title, promos[3].subtitle), ('site-11', null, null));
  });

  test('the strip banner is asked for by placement', () async {
    late Uri asked;
    final client = MockClient((req) async {
      asked = req.url;
      return http.Response('[]', 200);
    });
    expect(await SiteContentRepository('https://x.kz/', httpClient: client).banners(placement: 'strip'), isEmpty);
    expect(asked.queryParameters['placement'], 'strip');
  });

  test('a failed request is an ApiException', () async {
    final client = MockClient((_) async => http.Response('oops', 502));
    expect(SiteContentRepository('https://x.kz/', httpClient: client).banners(), throwsA(isA<ApiException>()));
  });
}
