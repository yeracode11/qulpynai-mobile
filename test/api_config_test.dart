import 'package:flutter_test/flutter_test.dart';
import 'package:qulpynai_mobile/data/api/api_config.dart';

void main() {
  test('production ORDR is the default backend', () {
    expect(ApiConfig.defined.baseUrl, prodApiBaseUrl);
    expect(prodApiBaseUrl, 'https://api-v2.qulpynai.kz/api/v2/external/');
  });

  test('the key comes from config/ordr.json (same shape as env/*.json)', () {
    final c = ApiConfig.parse('{"API_BASE_URL": "https://api.ordr.kz/api/v2/external/", "ORDR_API_KEY": " ordr_x "}');
    expect(c.apiKey, 'ordr_x');
    expect(c.hasKey, isTrue);
    expect(c.baseUrl, 'https://api.ordr.kz/api/v2/external/');
  });

  test('a file without a key, or a broken one, leaves the app without a key', () {
    expect(ApiConfig.parse('{"ORDR_API_KEY": ""}').hasKey, isFalse);
    expect(ApiConfig.parse('not json').hasKey, isFalse);
    expect(ApiConfig.parse('{}').baseUrl, prodApiBaseUrl);
  });
}
