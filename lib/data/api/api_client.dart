import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../core/state/app_state.dart';
import '../../core/storage/key_value_store.dart';
import '../../features/auth/auth_controller.dart';
import 'api_config.dart';

/// App version for the `X-App-Version` header, e.g. `0.1.0`.
const appVersion = String.fromEnvironment('APP_VERSION', defaultValue: '0.1.0');

/// A request that failed. [statusCode] is null when the server wasn't reached.
class ApiException implements Exception {
  const ApiException(this.message, {this.statusCode, this.meta = const {}});

  /// ORDR error key, e.g. `delivery.out_of_zone`, or a plain message.
  final String message;
  final int? statusCode;

  /// ORDR `error.meta`, e.g. `{"problems": [...]}` for a refused order.
  final Map<String, Object?> meta;

  bool get isUnauthorized => statusCode == 401;
  bool get isNetwork => statusCode == null;

  @override
  String toString() => 'ApiException($statusCode): $message';
}

/// Thin JSON-over-HTTP client shared by the real repositories.
/// Adds the bearer token and language, decodes JSON, and turns every
/// failure into an [ApiException]. On a 401 it refreshes the session once
/// and repeats the request; when that fails, the user is signed out.
class ApiClient {
  ApiClient({
    required this.baseUrl,
    required this.token,
    required this.language,
    this.apiKey = '',
    this.cartToken,
    this.refreshSession,
    this.onUnauthorized,
    http.Client? httpClient,
    this.timeout = const Duration(seconds: 20),
  }) : _http = httpClient ?? http.Client();

  final String baseUrl;
  final Duration timeout;

  /// Sent as `X-Api-Key` when not empty.
  final String apiKey;

  /// Current bearer token, null when signed out.
  final String? Function() token;

  /// `ru` or `kk`, sent as Accept-Language and Content-Language
  /// (ORDR picks the language of names and addresses from the latter).
  final String Function() language;

  /// Guest cart token, sent as `X-Cart-Token` while it exists (ORDR moves
  /// the guest cart to the customer on the first signed-in request).
  final String? Function()? cartToken;

  /// Gets a new access token after a 401; true when it did. Requests to
  /// `auth/…` never trigger it.
  final Future<bool> Function()? refreshSession;

  /// Called on HTTP 401 that a refresh couldn't fix.
  final void Function()? onUnauthorized;
  final http.Client _http;

  String? _bearer() => switch (token()) {
    final t? => 'Bearer $t',
    null => null,
  };

  /// [language] overrides the app language for this one request, e.g. to
  /// fetch the menu in both `ru` and `kk`.
  Future<Object?> get(String path, {Map<String, String>? query, String? language}) => _send('GET', path, query: query, language: language);

  /// [headers] are added to this request; [bearer] false leaves out the
  /// access token (used by `auth/refresh`).
  Future<Object?> post(String path, {Map<String, String>? query, Object? body, Map<String, String>? headers, bool bearer = true}) =>
      _send('POST', path, query: query, body: body, headers: headers, bearer: bearer);

  Future<Object?> patch(String path, {Object? body}) => _send('PATCH', path, body: body);

  Future<Object?> delete(String path) => _send('DELETE', path);

  Future<Object?> _send(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
    String? language,
    Map<String, String>? headers,
    bool bearer = true,
    bool retried = false,
  }) async {
    // A base without a trailing slash would drop its last segment on resolve().
    final base = baseUrl.endsWith('/') ? baseUrl : '$baseUrl/';
    final uri = Uri.parse(base).resolve(path).replace(queryParameters: query);
    final lang = language ?? this.language();
    final sentToken = bearer ? token() : null;
    final request = http.Request(method, uri)
      ..headers.addAll({
        HttpHeaders.acceptHeader: 'application/json',
        HttpHeaders.acceptLanguageHeader: lang,
        HttpHeaders.contentLanguageHeader: lang,
        'X-App-Version': '$appVersion ${Platform.operatingSystem}',
        if (apiKey.isNotEmpty) 'X-Api-Key': apiKey,
        if (bearer) HttpHeaders.authorizationHeader: ?_bearer(),
        'X-Cart-Token': ?cartToken?.call(),
        ...?headers,
      });
    if (body != null) {
      request.headers[HttpHeaders.contentTypeHeader] = 'application/json; charset=utf-8';
      request.body = jsonEncode(body);
    }

    final http.Response response;
    try {
      response = await http.Response.fromStream(await _http.send(request).timeout(timeout));
    } on TimeoutException {
      throw const ApiException('timeout');
    } on SocketException catch (e) {
      throw ApiException(e.message);
    } on http.ClientException catch (e) {
      throw ApiException(e.message);
    }

    final text = utf8.decode(response.bodyBytes);
    // Debug builds only: what went to ORDR and what came back (never the
    // headers, which carry the key and the session).
    if (kDebugMode) {
      String cut(String v) => v.length > 1500 ? '${v.substring(0, 1500)}…' : v;
      debugPrint('[API] $method $path → ${response.statusCode}${request.body.isEmpty ? '' : '\n  sent: ${cut(request.body)}'}');
      debugPrint('  got: ${cut(text)}');
    }
    Object? json;
    if (text.isNotEmpty) {
      try {
        json = jsonDecode(text);
      } on FormatException {
        json = null;
      }
    }
    if (response.statusCode == 401 && bearer && sentToken != null && !path.startsWith('auth/')) {
      if (!retried) {
        // Another request refreshed the session meanwhile: just repeat.
        final current = token();
        final fresh = current != null && current != sentToken;
        // A refresh that fails on the network throws: the request fails as
        // offline and the customer stays signed in.
        if (fresh || (await refreshSession?.call() ?? false)) {
          return _send(method, path, query: query, body: body, language: language, headers: headers, retried: true);
        }
      }
      if (token() == sentToken) onUnauthorized?.call();
    }
    if (response.statusCode >= 400) {
      // ORDR: {"error": {"message": "delivery.out_of_zone", "meta": {...}}}
      // or {"errors": {"field": ["key"]}}; older backends: {"detail": "..."}.
      final error = json is Map ? json['error'] : null;
      // Validation errors: the first key of the first field.
      final errors = json is Map ? json['errors'] : null;
      final firstFieldError = errors is Map
          ? errors.values.map((v) => v is List ? v.firstOrNull : v).whereType<String>().firstOrNull
          : null;
      final detail = error is Map
          ? error['message']
          : json is Map
          ? (json['detail'] ?? json['message'] ?? error ?? firstFieldError ?? errors)
          : null;
      var meta = error is Map && error['meta'] is Map<String, Object?>
          ? error['meta']! as Map<String, Object?>
          : const <String, Object?>{};
      // A text for people sent beside the key, kept for the customer.
      final text = error is Map
          ? [error['text'], error['title'], error['description'], error['detail']].whereType<String>().where((t) => t.trim().isNotEmpty).firstOrNull
          : null;
      if (text != null && meta['message'] is! String) meta = {...meta, 'message': text};
      throw ApiException(detail?.toString() ?? 'HTTP ${response.statusCode}', statusCode: response.statusCode, meta: meta);
    }
    return json;
  }
}

/// The ORDR client every repository talks through (production by default,
/// see [ApiConfig]).
final apiClientProvider = Provider<ApiClient>((ref) {
  final config = ref.watch(apiConfigProvider);
  return ApiClient(
    baseUrl: config.baseUrl,
    apiKey: config.apiKey,
    token: () => ref.read(authProvider)?.token,
    cartToken: () => ref.read(keyValueStoreProvider).getString(StoreKeys.cartToken),
    refreshSession: () => ref.read(authProvider.notifier).refresh(),
    language: () => ref.read(localeProvider).languageCode,
    onUnauthorized: () => unawaited(ref.read(authProvider.notifier).signOut()),
  );
});
