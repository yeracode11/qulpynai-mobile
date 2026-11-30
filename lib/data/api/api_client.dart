import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../core/state/app_state.dart';
import '../../features/auth/auth_controller.dart';

/// Backend address, set at build time:
/// `flutter run --dart-define=API_BASE_URL=https://api.example.kz`.
/// Empty means the app runs on mock repositories.
const apiBaseUrl = String.fromEnvironment('API_BASE_URL');

/// A request that failed. [statusCode] is null when the server wasn't reached.
class ApiException implements Exception {
  const ApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  bool get isUnauthorized => statusCode == 401;
  bool get isNetwork => statusCode == null;

  @override
  String toString() => 'ApiException($statusCode): $message';
}

/// Thin JSON-over-HTTP client shared by the real repositories.
/// Adds the bearer token and language, decodes JSON, and turns every
/// failure into an [ApiException]. A 401 signs the user out.
class ApiClient {
  ApiClient({
    required this.baseUrl,
    required this.token,
    required this.language,
    this.onUnauthorized,
    http.Client? httpClient,
    this.timeout = const Duration(seconds: 20),
  }) : _http = httpClient ?? http.Client();

  final String baseUrl;
  final Duration timeout;

  /// Current bearer token, null when signed out.
  final String? Function() token;

  /// `ru` or `kk`, sent as Accept-Language.
  final String Function() language;

  /// Called on HTTP 401 (expired or revoked token).
  final void Function()? onUnauthorized;
  final http.Client _http;

  Future<Object?> get(String path, {Map<String, String>? query}) => _send('GET', path, query: query);

  Future<Object?> post(String path, {Object? body}) => _send('POST', path, body: body);

  Future<Object?> patch(String path, {Object? body}) => _send('PATCH', path, body: body);

  Future<Object?> delete(String path) => _send('DELETE', path);

  Future<Object?> _send(String method, String path, {Map<String, String>? query, Object? body}) async {
    final uri = Uri.parse(baseUrl).resolve(path).replace(queryParameters: query);
    final request = http.Request(method, uri)
      ..headers.addAll({
        HttpHeaders.acceptHeader: 'application/json',
        HttpHeaders.acceptLanguageHeader: language(),
        if (token() case final bearer?) HttpHeaders.authorizationHeader: 'Bearer $bearer',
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
    Object? json;
    if (text.isNotEmpty) {
      try {
        json = jsonDecode(text);
      } on FormatException {
        json = null;
      }
    }
    if (response.statusCode == 401) onUnauthorized?.call();
    if (response.statusCode >= 400) {
      final detail = json is Map ? (json['detail'] ?? json['message'] ?? json['error']) : null;
      throw ApiException(detail?.toString() ?? 'HTTP ${response.statusCode}', statusCode: response.statusCode);
    }
    return json;
  }
}

/// Null while [apiBaseUrl] is empty (mock mode).
final apiClientProvider = Provider<ApiClient?>((ref) {
  if (apiBaseUrl.isEmpty) return null;
  return ApiClient(
    baseUrl: apiBaseUrl,
    token: () => ref.read(authProvider)?.token,
    language: () => ref.read(localeProvider).languageCode,
    onUnauthorized: () => unawaited(ref.read(authProvider.notifier).signOut()),
  );
});
