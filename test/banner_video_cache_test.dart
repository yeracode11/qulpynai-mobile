import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qulpynai_mobile/core/widgets/banner_video_cache.dart';

void main() {
  late HttpServer server;
  late Directory dir;
  final asked = <String>[];
  var running = 0;
  var mostAtOnce = 0;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('banner_videos');
    BannerVideoCache.directory = dir;
    asked.clear();
    running = mostAtOnce = 0;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      asked.add(request.uri.path);
      running++;
      if (running > mostAtOnce) mostAtOnce = running;
      await Future<void>.delayed(const Duration(milliseconds: 50));
      running--;
      if (request.uri.path.contains('broken')) request.response.statusCode = 500;
      request.response.add([1, 2, 3]);
      await request.response.close();
    });
  });

  tearDown(() async {
    await server.close(force: true);
    dir.deleteSync(recursive: true);
  });

  Uri url(String name, [String query = '']) => Uri.parse('http://127.0.0.1:${server.port}/$name$query');

  test('videos are downloaded one at a time, in order, and a failed one does not stop the rest', () async {
    final files = await Future.wait([for (final n in ['a.mp4', 'broken.mp4', 'b.mp4']) BannerVideoCache.file(url(n))]);
    expect(asked, ['/a.mp4', '/broken.mp4', '/b.mp4']);
    expect(mostAtOnce, 1);
    expect([for (final f in files) f?.lengthSync()], [3, null, 3]);
  });

  test('cached never downloads, and finds a video by its address without the signature', () async {
    expect(await BannerVideoCache.cached(url('c.mp4')), isNull);
    expect(asked, isEmpty);
    await BannerVideoCache.file(url('c.mp4', '?sig=1'));
    expect(await BannerVideoCache.cached(url('c.mp4', '?sig=2')), isNotNull);
    expect(asked, ['/c.mp4']);
  });
}
