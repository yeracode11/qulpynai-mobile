import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Where the auth session lives between launches. The real implementation
/// uses the iOS Keychain / Android Keystore, never plain preferences.
abstract interface class TokenStorage {
  Future<String?> read();
  Future<void> write(String value);
  Future<void> clear();
}

class SecureTokenStorage implements TokenStorage {
  const SecureTokenStorage();

  static const _key = 'auth.session';
  static const _storage = FlutterSecureStorage(iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock));

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String value) => _storage.write(key: _key, value: value);

  @override
  Future<void> clear() => _storage.delete(key: _key);
}

class MemoryTokenStorage implements TokenStorage {
  MemoryTokenStorage([this._value]);

  String? _value;

  @override
  Future<String?> read() async => _value;

  @override
  Future<void> write(String value) async => _value = value;

  @override
  Future<void> clear() async => _value = null;
}

/// Overridden in `main.dart` with [SecureTokenStorage].
final tokenStorageProvider = Provider<TokenStorage>((ref) => MemoryTokenStorage());
