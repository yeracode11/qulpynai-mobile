import 'models.dart';

/// Bonus programme of a city (ORDR `loyalty/program`, API 1.5, 10.1).
class BonusProgram {
  const BonusProgram({
    required this.enabled,
    this.pilot = false,
    this.levels = const [],
    this.levelWindowDays = 0,
    this.accrualLifetimeDays = 0,
    this.rules,
    this.personalData,
  });

  /// The programme works in the city and the app can join it (ORDR also
  /// has `provider: maxma` cities, which its API doesn't support yet).
  final bool enabled;

  /// Test mode: customers outside the programme must not see it.
  final bool pilot;

  /// Levels by [BonusLevel.threshold], the lowest first.
  final List<BonusLevel> levels;

  /// Purchases of this many days count towards a level.
  final int levelWindowDays;

  /// Earned bonuses burn after this many days; 0 when not told.
  final int accrualLifetimeDays;

  /// Documents the customer agrees to when joining.
  final BonusDocument? rules;
  final BonusDocument? personalData;

  /// Whether a customer outside the programme can be offered to join.
  bool get joinable => enabled && !pilot;
}

/// A level: [percent] of each order comes back once purchases reach
/// [threshold] tenge.
class BonusLevel {
  const BonusLevel({required this.name, required this.threshold, required this.percent});

  final String name;
  final int threshold;
  final num percent;
}

/// A document to agree to; ORDR records which [version] the customer saw.
class BonusDocument {
  const BonusDocument({required this.version, this.url});

  final String version;
  final Uri? url;
}

/// Questionnaire fields of the programme.
enum BonusField {
  name('name'),
  birthday('birthday'),
  gender('gender'),
  city('city_id');

  const BonusField(this.key);

  /// ORDR's name of the field.
  final String key;

  static Set<BonusField> parse(Object? keys) => {
    if (keys is List)
      for (final f in values)
        if (keys.contains(f.key)) f,
  };
}

/// Whether the customer is in the programme and what to ask them (ORDR
/// `loyalty/join/state`, 10.2).
class BonusJoinState {
  const BonusJoinState({required this.member, this.name, this.birthday, this.missing = const {}, this.openingBalance = 0});

  final bool member;

  /// What ORDR already knows.
  final String? name;
  final DateTime? birthday;

  /// Fields to ask for.
  final Set<BonusField> missing;

  /// Bonuses of the previous programme that move over on joining.
  final int openingBalance;
}

/// What the customer agreed to and filled in; null fields aren't sent.
class BonusJoinForm {
  const BonusJoinForm({required this.program, required this.marketing, this.name, this.birthday, this.gender, this.cityId});

  /// The programme whose documents were on screen (their versions are sent).
  final BonusProgram program;
  final bool marketing;
  final String? name;
  final DateTime? birthday;
  final Gender? gender;
  final int? cityId;
}

/// Answer to joining (10.3).
class BonusJoinResult {
  const BonusJoinResult({this.card, this.posReadyMinutes = 0});

  final BonusCard? card;

  /// The till starts taking the card after this many minutes; 0 = already.
  final int posReadyMinutes;
}
