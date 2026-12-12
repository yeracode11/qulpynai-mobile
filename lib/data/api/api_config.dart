import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Production ORDR External API: the only backend the app talks to.
const prodApiBaseUrl = 'https://api-v2.qulpynai.kz/api/v2/external/';

/// Local file with the ORDR key, bundled into the build when it exists
/// (gitignored, see `config/ordr.example.json`). Same shape as `env/*.json`.
const apiKeysAsset = 'config/ordr.json';

const _definedBaseUrl = String.fromEnvironment('API_BASE_URL');
const _definedApiKey = String.fromEnvironment('ORDR_API_KEY');

/// Where the app's backend is and the key it sends as `X-Api-Key`.
///
/// The address is production unless a build passes `API_BASE_URL` (e.g.
/// `--dart-define-from-file=env/stand.json` for the test stand). The key
/// comes from `--dart-define ORDR_API_KEY`, else from [apiKeysAsset], so a
/// bare `flutter run` works once `config/ordr.json` is on the machine.
class ApiConfig {
  const ApiConfig({required this.baseUrl, required this.apiKey});

  /// Address and key passed at build time, before [apiKeysAsset] is read.
  static const defined = ApiConfig(baseUrl: _definedBaseUrl == '' ? prodApiBaseUrl : _definedBaseUrl, apiKey: _definedApiKey);

  final String baseUrl;
  final String apiKey;

  /// Whether a key is set; ORDR refuses every request without one.
  bool get hasKey => apiKey.trim().isNotEmpty;

  /// [defined], with the key (and address, if the build passed none) taken
  /// from [apiKeysAsset] when the build didn't pass one.
  static Future<ApiConfig> load([AssetBundle? bundle]) async {
    if (defined.hasKey) return defined;
    final String raw;
    try {
      raw = await (bundle ?? rootBundle).loadString(apiKeysAsset, cache: false);
    } on Object {
      return defined;
    }
    return parse(raw);
  }

  /// Reads `{"ORDR_API_KEY": "…", "API_BASE_URL": "…"}`; a missing or
  /// broken file gives [defined].
  static ApiConfig parse(String raw) {
    Object? json;
    try {
      json = jsonDecode(raw);
    } on FormatException {
      return defined;
    }
    if (json is! Map) return defined;
    final key = json['ORDR_API_KEY'];
    final url = json['API_BASE_URL'];
    return ApiConfig(
      baseUrl: _definedBaseUrl == '' && url is String && url.trim().isNotEmpty ? url.trim() : defined.baseUrl,
      apiKey: key is String ? key.trim() : '',
    );
  }
}

/// Overridden in `main()` with [ApiConfig.load]; tests get [ApiConfig.defined].
final apiConfigProvider = Provider<ApiConfig>((ref) => ApiConfig.defined);
