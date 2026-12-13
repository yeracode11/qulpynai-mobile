import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/token_storage.dart';
import '../../core/utils/l10n.dart';
import '../../data/api/api_client.dart';
import '../../data/ordr/ordr_problems.dart';
import '../../data/providers.dart';

/// A signed-in customer: the API token and the phone it was issued for.
class AuthSession {
  const AuthSession({required this.token, required this.phone, this.refreshToken});

  /// Access token (ORDR: lives 1 hour).
  final String token;
  final String phone;

  /// Exchanged for a new pair when [token] expires; null when the server gave none.
  final String? refreshToken;

  Map<String, Object?> toJson() => {'token': token, 'phone': phone, 'refreshToken': ?refreshToken};

  static AuthSession? tryParse(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final json = jsonDecode(raw) as Map<String, Object?>;
      final token = json['token'];
      final phone = json['phone'];
      if (token is! String || token.isEmpty || phone is! String) return null;
      final refresh = json['refreshToken'];
      return AuthSession(token: token, phone: phone, refreshToken: refresh is String ? refresh : null);
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }
}

/// Session restored from secure storage before the first frame
/// (see `main.dart`). Null means signed out.
final initialSessionProvider = Provider<AuthSession?>((ref) => null);

/// Current session. Screens watch [isSignedInProvider]; the API client
/// reads the token from here.
class AuthController extends Notifier<AuthSession?> {
  @override
  AuthSession? build() => ref.read(initialSessionProvider);

  Future<void> signIn(AuthSession session) async {
    state = session;
    await ref.read(tokenStorageProvider).write(jsonEncode(session.toJson()));
  }

  Future<void> signOut() async {
    state = null;
    await ref.read(tokenStorageProvider).clear();
  }

  /// "Sign out" in the profile: ends the session on the server too.
  /// The server call is best effort; the device forgets the tokens anyway.
  Future<void> logOut() async {
    if (state != null) {
      try {
        await ref.read(authRepositoryProvider).logout();
      } on Exception {
        // Offline or already expired: nothing to end on the server.
      }
    }
    await signOut();
  }

  Future<bool>? _refreshing;

  /// Swaps the refresh token for a new pair. Concurrent 401s share one
  /// refresh: a second refresh with the old token would be refused. False
  /// when the server refused it; throws [ApiException] when offline.
  Future<bool> refresh() => _refreshing ??= _refresh().whenComplete(() => _refreshing = null);

  Future<bool> _refresh() async {
    final session = state;
    if (session?.refreshToken == null) return false;
    final AuthSession? fresh;
    try {
      fresh = await ref.read(authRepositoryProvider).refresh(session!);
    } on ApiException catch (e) {
      // Offline or a server error: keep the session, the request fails as is.
      if (e.isNetwork || (e.statusCode ?? 0) >= 500) rethrow;
      return false;
    }
    if (fresh == null || state == null) return false;
    await signIn(fresh);
    return true;
  }
}

final authProvider = NotifierProvider<AuthController, AuthSession?>(AuthController.new);

final isSignedInProvider = Provider<bool>((ref) => ref.watch(authProvider) != null);

/// Snackbar text for a failed sign-in request: ORDR's own reason when it
/// answered (so a refused number isn't reported as "no connection"), the
/// network line only when it wasn't reached.
String authErrorText(BuildContext context, Object error) {
  if (error is ApiException && !error.isNetwork) {
    final lang = Localizations.localeOf(context).languageCode;
    return OrdrProblems.known(error.message, lang) ??
        (lang == 'kk'
            ? 'Сервер сұрауды қабылдамады (${error.statusCode}): ${error.message}'
            : 'Сервер отклонил запрос (${error.statusCode}): ${error.message}');
  }
  return context.l10n.networkError;
}
