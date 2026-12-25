import '../../features/auth/auth_controller.dart';
import '../api/api_client.dart';
import '../models/models.dart';
import '../repositories/repositories.dart';
import 'ordr_loyalty.dart';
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
/// and the rules are [BonusRules.qulpynai].
class OrdrProfileRepository implements ProfileRepository {
  OrdrProfileRepository(this._api, {this.cityId = ordrCityId});

  final ApiClient _api;
  final int cityId;

  static const _noAddress = Address(street: LocalizedText.same(''), apartment: '', floor: '');
  Address _address = _noAddress;

  @override
  Future<UserProfile> me() async {
    final bonus = _loyalty(); // never throws, runs alongside the profile request
    final p = _data(await _api.get('profile'));
    final b = await bonus;
    return UserProfile(
      name: LocalizedText.same((p['name'] as String? ?? '').trim()),
      surname: (p['surname'] as String? ?? '').trim(),
      email: p['email'] as String? ?? '',
      birthday: DateTime.tryParse(p['birthday'] as String? ?? ''),
      gender: Gender.values.where((g) => g.name == p['gender']).firstOrNull,
      phone: p['phone'] as String? ?? '',
      bonus: b.balance,
      address: _address,
      canJoinBonus: b.canJoin,
      joinBonuses: b.joinBonuses,
      bonusCard: b.card,
    );
  }

  /// Bonus card, balance and whether the customer still has to join, from
  /// `loyalty/profile` (API 1.5, 10.4). Falls back to `cart/loyalty` when
  /// that call fails; it has no card and its balance is per cart.
  Future<Loyalty> _loyalty() async {
    final Loyalty mine;
    try {
      mine = parseLoyaltyProfile(_data(await _api.get('loyalty/profile', query: {'city_id': '$cityId'})));
    } on ApiException {
      return _cartLoyalty();
    }
    if (!mine.canJoin) return mine;
    // A programme in test mode isn't offered (10.1); only loyalty/program tells.
    try {
      final program = await OrdrLoyaltyRepository(_api, cityId: cityId).program();
      return (balance: mine.balance, canJoin: program.joinable, joinBonuses: mine.joinBonuses, card: mine.card);
    } on ApiException {
      return mine;
    }
  }

  Future<Loyalty> _cartLoyalty() async {
    try {
      final d = _data(await _api.get('cart/loyalty'));
      // `enabled` is also false with an empty cart, so only an explicit
      // `member: false` means "not joined".
      return (
        balance: (d['balance'] as num?)?.toInt() ?? 0,
        canJoin: d['member'] == false,
        joinBonuses: (d['join_bonuses'] as num?)?.toInt(),
        card: null,
      );
    } on ApiException {
      return (balance: 0, canJoin: false, joinBonuses: null, card: null);
    }
  }

  @override
  Future<void> updateAddress(Address address) async => _address = address;

  @override
  Future<void> deleteAccount() => _api.post('profile/delete');

  @override
  Future<void> updateProfile(ProfileChanges c) => _api.post(
    'profile/update',
    body: {
      'name': ?c.name,
      'surname': ?c.surname,
      'email': ?c.email,
      if (c.birthday case final b?) 'birthday': ordrDate(b),
      'gender': ?c.gender?.name,
    },
  );

  @override
  Future<BonusRules> bonusRules() async => BonusRules.qulpynai;
}

/// A date the way ORDR takes it: `1990-04-12`.
String ordrDate(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// The customer's bonus programme state as the profile needs it.
typedef Loyalty = ({int balance, bool canJoin, int? joinBonuses, BonusCard? card});

/// Reads ORDR `loyalty/profile` data: the card for the QR code, the balance
/// the customer can spend (sum of `available` over their bonus accounts),
/// and whether to offer joining (`member: false`). `enabled: false` means
/// no programme in the city: nothing to join, no card.
Loyalty parseLoyaltyProfile(Map<Object?, Object?> d) {
  if (d['enabled'] != true) return (balance: 0, canJoin: false, joinBonuses: null, card: null);
  final c = d['card'] is Map ? d['card']! as Map : null;
  final number = (c?['number'] ?? '').toString().replaceAll(RegExp(r'\D'), '');
  final card = c == null || number.isEmpty ? null : BonusCard(number: number, frozen: c['status'] == 'frozen', showCode: c['show_code'] != false);
  var balance = 0;
  for (final x in d['contours'] is List ? d['contours']! as List : const []) {
    final b = x is Map && x['balance'] is Map ? x['balance']! as Map : null;
    balance += (b?['available'] as num?)?.toInt() ?? 0;
  }
  return (balance: balance, canJoin: d['member'] == false, joinBonuses: null, card: card);
}
