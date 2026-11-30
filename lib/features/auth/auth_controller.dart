import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/token_storage.dart';

/// A signed-in customer: the API token and the phone it was issued for.
class AuthSession {
  const AuthSession({required this.token, required this.phone});

  final String token;
  final String phone;

  Map<String, Object?> toJson() => {'token': token, 'phone': phone};

  static AuthSession? tryParse(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final json = jsonDecode(raw) as Map<String, Object?>;
      final token = json['token'];
      final phone = json['phone'];
      if (token is! String || token.isEmpty || phone is! String) return null;
      return AuthSession(token: token, phone: phone);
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
}

final authProvider = NotifierProvider<AuthController, AuthSession?>(AuthController.new);

final isSignedInProvider = Provider<bool>((ref) => ref.watch(authProvider) != null);
