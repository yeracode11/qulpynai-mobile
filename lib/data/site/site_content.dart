import 'dart:convert';

import 'package:http/http.dart' as http;

import '../api/api_client.dart';
import '../models/app_release.dart';
import '../models/models.dart';

/// Our own site backend (Django admin at qulpynai), which holds the app
/// content ORDR doesn't have, such as home banners. Production site unless
/// a build passes `--dart-define=SITE_API_URL=…`.
const siteApiUrl = String.fromEnvironment('SITE_API_URL', defaultValue: 'https://qulpynai.darasoft.kz/');

/// App content managed in the site admin ("Мобильное приложение").
class SiteContentRepository {
  SiteContentRepository(this.baseUrl, {http.Client? httpClient, this.timeout = const Duration(seconds: 15)})
    : _http = httpClient ?? http.Client();

  final String baseUrl;
  final Duration timeout;
  final http.Client _http;

  Uri _uri(String path) => Uri.parse(baseUrl.endsWith('/') ? baseUrl : '$baseUrl/').resolve(path);

  /// Home banners (`GET api/mobile/banners/`): only those switched on and
  /// within their dates, already in order. [placement] is `carousel` (the
  /// stories at the top) or `strip` (the banner under the tiles).
  Future<List<Promo>> banners({String placement = 'carousel'}) async {
    final http.Response res;
    try {
      res = await _http
          .get(
            _uri('api/mobile/banners/').replace(queryParameters: {'placement': placement}),
            headers: const {'Accept': 'application/json'},
          )
          .timeout(timeout);
    } on Exception catch (e) {
      throw ApiException('site: $e');
    }
    if (res.statusCode != 200) throw ApiException('site banners: HTTP ${res.statusCode}', statusCode: res.statusCode);
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(res.bodyBytes));
    } on FormatException {
      throw const ApiException('site banners: not JSON');
    }
    if (json is! List) throw const ApiException('site banners: unexpected response');
    return [for (final item in json.whereType<Map<String, Object?>>()) ?promoFromJson(item)];
  }

  /// The version now in the store of [platform] (`ios` or `android`), from
  /// `GET api/mobile/releases/<platform>/`; null when the admin has none or
  /// has switched the requirement off (404).
  Future<AppRelease?> release(String platform) async {
    final http.Response res;
    try {
      res = await _http.get(_uri('api/mobile/releases/$platform/'), headers: const {'Accept': 'application/json'}).timeout(timeout);
    } on Exception catch (e) {
      throw ApiException('site: $e');
    }
    if (res.statusCode == 404) return null;
    if (res.statusCode != 200) throw ApiException('site release: HTTP ${res.statusCode}', statusCode: res.statusCode);
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(res.bodyBytes));
    } on FormatException {
      throw const ApiException('site release: not JSON');
    }
    if (json is! Map) return null;
    final version = json['version'];
    final url = json['storeUrl'];
    final storeUrl = url is String ? Uri.tryParse(url) : null;
    if (version is! String || storeUrl == null || storeUrl.scheme != 'https') return null;
    return AppRelease(version: version, storeUrl: storeUrl);
  }

  /// A banner from the site, or null when it has neither a picture nor
  /// a video. Its text is optional.
  static Promo? promoFromJson(Map<String, Object?> json) {
    final image = json['image'] is String ? json['image']! as String : '';
    final video = json['video'] is String && (json['video']! as String).startsWith('http') ? json['video']! as String : null;
    if (image.isEmpty && video == null) return null;
    final link = json['link'];
    final alignment = json['imageAlignment'];
    return Promo(
      id: 'site-${json['id']}',
      title: _text(json['title']),
      subtitle: _text(json['subtitle']),
      image: image,
      video: video,
      imageAlignment: alignment is num ? alignment.toDouble().clamp(-1, 1) : 0,
      link: link is String && link.isNotEmpty ? link : null,
    );
  }

  static LocalizedText? _text(Object? value) {
    if (value is! Map) return null;
    // The site sends a blank title as a space, so trim before checking.
    String part(Object? v) => v is String ? v.trim() : '';
    final ru = part(value['ru']);
    final kk = part(value['kk']);
    if (ru.isEmpty && kk.isEmpty) return null;
    return LocalizedText(ru.isEmpty ? kk : ru, kk.isEmpty ? ru : kk);
  }
}
