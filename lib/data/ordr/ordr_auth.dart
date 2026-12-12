import '../../features/auth/auth_controller.dart';
import '../api/api_client.dart';
import '../models/models.dart';
import '../repositories/repositories.dart';
import 'ordr_repositories.dart';

Map<String, Object?> _data(Object? json) {
  final data = json is Map ? json['data'] : null;
  if (data is! Map<String, Object?>) throw const ApiException('unexpected response');
  return data;
}

/// Sign-in through ORDR: a code by WhatsApp/SMS or the Telegram bot.
class OrdrAuthRepository implements AuthRepository {
  OrdrAuthRepository(this._api, {this.cityId = ordrCityId});

  final ApiClient _api;
  final int cityId;

  AuthConfig? _config;

  /// Changes only from the ORDR admin, so it's kept for the app's lifetime.
  @override
  Future<AuthConfig> config() async {
    if (_config case final cached?) return cached;
    final d = _data(await _api.get('auth/config', query: {'city_id': '$cityId'}));
    return _config = AuthConfig(
      channels: [for (final c in (d['channels'] as List?) ?? const []) '$c'],
      preferred: d['default'] as String?,
      otpLength: (d['otp_length'] as num?)?.toInt() ?? 4,
      resendSeconds: (d['resend_cooldown'] as num?)?.toInt() ?? 42,
    );
  }

  @override
  Future<void> requestCode(String phone) => _api.post('auth/otp/request', body: {'phone': phone, 'city_id': cityId});

  @override
  Future<AuthSession?> verifyCode(String phone, String code) async {
    try {
      return session(_data(await _api.post('auth/otp/login', body: {'phone': phone, 'code': code})), phone: phone);
    } on ApiException catch (e) {
      if (e.statusCode == 400 && e.message == 'otp_invalid_code') return null;
      rethrow;
    }
  }

  @override
  Future<TelegramLink> telegramLink({String? previousToken}) async {
    final d = _data(await _api.post('auth/telegram/link', body: {'token': ?previousToken, 'city_id': cityId}));
    return TelegramLink(
      token: d['token']! as String,
      url: Uri.parse(d['link_url']! as String),
      expiresIn: Duration(seconds: (d['expires_in'] as num?)?.toInt() ?? 180),
    );
  }

  @override
  Future<TelegramStatus> telegramStatus(String token) async {
    final d = _data(await _api.get('auth/telegram/session', query: {'token': token}));
    return switch (d['status']) {
      'confirmed' => TelegramConfirmed(session(d)),
      'pending' => const TelegramPending(),
      _ => const TelegramExpired(),
    };
  }

  @override
  Future<AuthSession?> refresh(AuthSession current) async {
    try {
      final d = _data(await _api.post('auth/refresh', headers: {'Refresh': current.refreshToken ?? ''}, bearer: false));
      return session(d, phone: current.phone);
    } on ApiException catch (e) {
      if (e.statusCode == 401 || e.statusCode == 400) return null;
      rethrow;
    }
  }

  @override
  Future<void> logout() => _api.post('auth/logout');

  /// Session from a token answer (`auth/otp/login`, `auth/refresh`,
  /// confirmed `auth/telegram/session`).
  static AuthSession session(Map<String, Object?> d, {String? phone}) {
    final access = d['access_token'];
    if (access is! String || access.isEmpty) throw const ApiException('no access_token');
    final user = d['user'];
    final userPhone = user is Map ? user['phone'] : null;
    return AuthSession(token: access, refreshToken: d['refresh_token'] as String?, phone: userPhone is String ? userPhone : phone ?? '');
  }
}

/// Profile and bonus balance from ORDR. Saved addresses and loyalty rules
/// aren't in the API yet: the address lives on the device for this session
/// and the rules still come from [fallback].
class OrdrProfileRepository implements ProfileRepository {
  OrdrProfileRepository(this._api, {this.fallback = const MockProfileRepository()});

  final ApiClient _api;
  final ProfileRepository fallback;

  static const _noAddress = Address(street: LocalizedText.same(''), apartment: '', floor: '');
  Address _address = _noAddress;

  @override
  Future<UserProfile> me() async {
    final bonus = _loyalty(); // never throws, runs alongside the profile request
    final p = _data(await _api.get('profile'));
    final (balance, :canJoin, :joinBonuses) = await bonus;
    return UserProfile(
      name: LocalizedText.same((p['name'] as String? ?? '').trim()),
      surname: (p['surname'] as String? ?? '').trim(),
      email: p['email'] as String? ?? '',
      birthday: DateTime.tryParse(p['birthday'] as String? ?? ''),
      gender: Gender.values.where((g) => g.name == p['gender']).firstOrNull,
      phone: p['phone'] as String? ?? '',
      bonus: balance,
      address: _address,
      canJoinBonus: canJoin,
      joinBonuses: joinBonuses,
    );
  }

  /// Bonus balance (0 when the program is off or the request fails) and
  /// whether the customer still has to join the programme.
  Future<(int, {bool canJoin, int? joinBonuses})> _loyalty() async {
    try {
      final d = _data(await _api.get('cart/loyalty'));
      // On prod `enabled` stays false until the customer signs up for the
      // programme on the site, so that also means "not joined yet". The
      // balance is shown whenever ORDR sends one.
      if (d['enabled'] != true) {
        return ((d['balance'] as num?)?.toInt() ?? 0, canJoin: true, joinBonuses: (d['join_bonuses'] as num?)?.toInt());
      }
      return (
        (d['balance'] as num?)?.toInt() ?? 0,
        canJoin: d['member'] == false,
        joinBonuses: (d['join_bonuses'] as num?)?.toInt(),
      );
    } on ApiException {
      return (0, canJoin: false, joinBonuses: null);
    }
  }

  @override
  Future<void> updateAddress(Address address) async => _address = address;

  @override
  Future<void> updateProfile(ProfileChanges c) => _api.post(
    'profile/update',
    body: {
      'name': ?c.name,
      'surname': ?c.surname,
      'email': ?c.email,
      if (c.birthday case final b?)
        'birthday': '${b.year.toString().padLeft(4, '0')}-${b.month.toString().padLeft(2, '0')}-${b.day.toString().padLeft(2, '0')}',
      'gender': ?c.gender?.name,
    },
  );

  @override
  Future<BonusRules> bonusRules() => fallback.bonusRules();
}
