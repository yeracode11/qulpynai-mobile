import '../api/api_client.dart';
import '../models/bonus_program.dart';
import '../repositories/repositories.dart';
import 'ordr_auth.dart';
import 'ordr_repositories.dart';

/// Bonus programme through ORDR (API 1.5, section 10).
class OrdrLoyaltyRepository implements LoyaltyRepository {
  OrdrLoyaltyRepository(this._api, {this.cityId = ordrCityId});

  final ApiClient _api;
  final int cityId;

  Map<String, String> get _city => {'city_id': '$cityId'};

  @override
  Future<BonusProgram> program() async => parseBonusProgram(_data(await _api.get('loyalty/program', query: _city)));

  @override
  Future<BonusJoinState> joinState() async => parseBonusJoinState(_data(await _api.get('loyalty/join/state', query: _city)));

  @override
  Future<BonusJoinResult> join(BonusJoinForm form) async {
    final profile = {
      BonusField.name.key: ?form.name,
      BonusField.birthday.key: ?switch (form.birthday) {
        final b? => ordrDate(b),
        null => null,
      },
      BonusField.gender.key: ?form.gender?.name,
      BonusField.city.key: ?form.cityId,
    };
    final d = _data(
      await _api.post(
        'loyalty/join',
        query: _city,
        body: {
          'consents': {'personal_data': true, 'loyalty_rules': true, 'marketing': form.marketing},
          'document_versions': {'personal_data': ?form.program.personalData?.version, 'loyalty_rules': ?form.program.rules?.version},
          if (profile.isNotEmpty) 'profile': profile,
        },
      ),
    );
    final mine = d['profile'];
    return BonusJoinResult(
      // `profile` is "My card" (10.4), the only place that tells show_code.
      card: mine is Map ? parseLoyaltyProfile(mine).card : null,
      posReadyMinutes: (d['pos_ready_in_minutes'] as num?)?.toInt() ?? 0,
    );
  }

  static Map<String, Object?> _data(Object? json) {
    final data = json is Map ? json['data'] : null;
    if (data is! Map<String, Object?>) throw const ApiException('unexpected response');
    return data;
  }
}

BonusProgram parseBonusProgram(Map<String, Object?> d) {
  BonusDocument? doc(Object? v) {
    if (v is! Map || v['version'] == null) return null;
    return BonusDocument(version: '${v['version']}', url: Uri.tryParse(v['url'] is String ? v['url'] as String : ''));
  }

  final levels = [
    if (d['levels'] case final List<Object?> list)
      for (final l in list)
        if (l is Map)
          BonusLevel(
            name: '${l['name'] ?? ''}',
            threshold: (l['threshold_amount'] as num?)?.toInt() ?? 0,
            percent: l['accrual_percent'] as num? ?? 0,
          ),
  ]..sort((a, b) => a.threshold.compareTo(b.threshold));
  return BonusProgram(
    enabled: d['enabled'] == true && d['provider'] != 'maxma',
    pilot: d['pilot'] == true,
    levels: levels,
    levelWindowDays: (d['level_window_days'] as num?)?.toInt() ?? 0,
    accrualLifetimeDays: (d['accrual_lifetime_days'] as num?)?.toInt() ?? 0,
    rules: doc(d['rules_document']),
    personalData: doc(d['personal_data_document']),
  );
}

BonusJoinState parseBonusJoinState(Map<String, Object?> d) {
  final known = d['known'];
  final name = known is Map ? known['name'] : null;
  final birthday = known is Map ? known['birthday'] : null;
  return BonusJoinState(
    member: d['case'] == 'member',
    name: name is String && name.trim().isNotEmpty ? name.trim() : null,
    birthday: birthday is String ? DateTime.tryParse(birthday) : null,
    // `new` means the whole questionnaire, whether or not it's listed.
    missing: d['case'] == 'new' && d['missing'] == null ? BonusField.values.toSet() : BonusField.parse(d['missing']),
    openingBalance: [
      if (d['opening_balances'] case final List<Object?> list)
        for (final b in list)
          if (b is Map) (b['amount'] as num?)?.toInt() ?? 0,
    ].fold(0, (a, b) => a + b),
  );
}
