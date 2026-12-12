import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../features/auth/auth_controller.dart';
import '../api/api_client.dart';
import '../models/models.dart';
import '../repositories/repositories.dart';

/// Our own site backend (Django admin at qulpynai), which holds the app
/// content ORDR doesn't have, such as home banners. With ORDR
/// (API_BASE_URL set) it defaults to the production site; on the mocks it
/// is off unless set with `--dart-define=SITE_API_URL=…`.
const siteApiUrl = String.fromEnvironment('SITE_API_URL', defaultValue: apiBaseUrl == '' ? '' : productionSiteUrl);

/// The production site; account deletion falls back to it when a build
/// with ORDR has SITE_API_URL switched off.
const productionSiteUrl = 'https://qulpynai.darasoft.kz/';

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

  /// Files an account deletion request (`POST api/mobile/account-deletion/`).
  /// The site asks ORDR who [token] belongs to, so the body carries nothing;
  /// [ordrUrl] tells it which ORDR (stand or prod) issued the token, and
  /// [apiKey] is the app's ORDR key. Repeating it while the request is open
  /// returns the same request. Returns in how many days the account is
  /// deleted.
  Future<int> requestAccountDeletion({required String token, String apiKey = '', String ordrUrl = ''}) async {
    final http.Response res;
    try {
      res = await _http
          .post(
            _uri('api/mobile/account-deletion/'),
            headers: {
              'Accept': 'application/json',
              'Authorization': 'Bearer $token',
              if (apiKey.isNotEmpty) 'X-Api-Key': apiKey,
              if (ordrUrl.isNotEmpty) 'X-Ordr-Url': ordrUrl,
            },
          )
          .timeout(timeout);
    } on Exception catch (e) {
      throw ApiException('site: $e');
    }
    if (res.statusCode != 200 && res.statusCode != 201) {
      throw ApiException('site account deletion: HTTP ${res.statusCode}', statusCode: res.statusCode);
    }
    try {
      final json = jsonDecode(utf8.decode(res.bodyBytes));
      final days = json is Map ? json['deleteWithinDays'] : null;
      return days is num ? days.toInt() : 7;
    } on FormatException {
      return 7; // accepted (2xx) even if the body is odd
    }
  }

  /// A banner from the site, or null when it lacks a title or has neither
  /// a picture nor a video.
  static Promo? promoFromJson(Map<String, Object?> json) {
    final title = _text(json['title']);
    final image = json['image'] is String ? json['image']! as String : '';
    final video = json['video'] is String && (json['video']! as String).startsWith('http') ? json['video']! as String : null;
    if (title == null || (image.isEmpty && video == null)) return null;
    final link = json['link'];
    final alignment = json['imageAlignment'];
    return Promo(
      id: 'site-${json['id']}',
      title: title,
      subtitle: _text(json['subtitle']),
      image: image,
      video: video,
      imageAlignment: alignment is num ? alignment.toDouble().clamp(-1, 1) : 0,
      link: link is String && link.isNotEmpty ? link : null,
    );
  }

  static LocalizedText? _text(Object? value) {
    if (value is! Map) return null;
    final ru = value['ru'];
    final kk = value['kk'];
    if (ru is! String || ru.isEmpty) return null;
    return LocalizedText(ru, kk is String && kk.isNotEmpty ? kk : ru);
  }
}

/// Account deletion through a request in our site admin, until ORDR has a
/// delete call (see [AccountDeletionRepository]).
class SiteAccountDeletionRepository implements AccountDeletionRepository {
  const SiteAccountDeletionRepository(this.site, {this.apiKey = ordrApiKey, this.ordrUrl = apiBaseUrl});

  final SiteContentRepository site;
  final String apiKey;
  final String ordrUrl;

  @override
  Future<int> requestDeletion(AuthSession session) =>
      site.requestAccountDeletion(token: session.token, apiKey: apiKey, ordrUrl: ordrUrl);
}
