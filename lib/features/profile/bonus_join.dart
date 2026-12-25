import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_gloss.dart';
import '../../core/theme/app_text.dart';
import '../../core/utils/format.dart';
import '../../core/utils/l10n.dart';
import '../../core/utils/launch.dart';
import '../../core/widgets/async_view.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/chips.dart';
import '../../core/widgets/clear_button.dart';
import '../../core/widgets/field_decoration.dart';
import '../../core/widgets/visuals.dart';
import '../../data/api/api_client.dart';
import '../../data/models/bonus_program.dart';
import '../../data/models/models.dart';
import '../../data/ordr/ordr_problems.dart';
import '../../data/providers.dart';
import '../auth/auth_controller.dart';
import '../home/bonus_card.dart';

/// Why the bonus card is empty and what joining gives.
String joinBonusHint(bool kk, int? joinBonuses) {
  final gift = joinBonuses != null && joinBonuses > 0;
  if (kk) {
    return 'Бонус жинау үшін бонустық бағдарламаға қосылыңыз${gift ? ' — қосылғаны үшін $joinBonuses бонус' : ''}';
  }
  return 'Чтобы копить бонусы, вступите в бонусную программу${gift ? ' — за вступление $joinBonuses бонусов' : ''}';
}

/// Opens [BonusJoinScreen]; completes when the customer leaves it.
Future<void> joinBonusProgramme(BuildContext context) => context.push<void>('/bonus/join');

/// The city's programme, and whether the customer is in it (null for a
/// guest), loaded each time the join screen opens.
final bonusJoinProvider = FutureProvider.autoDispose<({BonusProgram program, BonusJoinState? state})>((ref) async {
  final repo = ref.watch(loyaltyRepositoryProvider);
  final signedIn = ref.watch(isSignedInProvider);
  final program = await repo.program();
  if (!program.enabled || !signedIn) return (program: program, state: null);
  try {
    return (program: program, state: await repo.joinState());
  } on ApiException catch (e) {
    if (e.message == 'loyalty.disabled') return (program: const BonusProgram(enabled: false), state: null);
    rethrow;
  }
});

/// The page to read for a consent: ORDR's link when it gives one, else
/// [fallback] on qulpynai.kz. ORDR's site links have no language, and
/// without one the site opens in Kazakh, so Russian gets its prefix.
Uri bonusDocumentUrl(BonusDocument? doc, LegalDoc fallback, String languageCode) {
  final url = doc?.url;
  if (url == null || url.scheme != 'https' || url.host.isEmpty) return fallback.url(languageCode);
  if (url.host == fallback.url(languageCode).host && url.path.startsWith('/legal/') && languageCode == 'ru') {
    return url.replace(path: '/ru${url.path}');
  }
  return url;
}

/// Joining the bonus programme: its terms, the questionnaire (only what
/// ORDR doesn't know yet), consents, then the new card (ORDR API 1.5, 10).
class BonusJoinScreen extends ConsumerStatefulWidget {
  const BonusJoinScreen({super.key});

  @override
  ConsumerState<BonusJoinScreen> createState() => _BonusJoinScreenState();
}

class _BonusJoinScreenState extends ConsumerState<BonusJoinScreen> {
  BonusJoinResult? _joined;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    // Already a member (joined on the site): the profile on screen is stale.
    ref.listen(bonusJoinProvider, (_, next) {
      if (next.value?.state?.member ?? false) ref.invalidate(profileProvider);
    });
    return Scaffold(
      backgroundColor: AppColors.white,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            ScreenHeader(title: l10n.bonusProgram),
            Expanded(
              child: switch (_joined) {
                final result? => _Joined(result: result),
                null => AsyncView(
                  value: ref.watch(bonusJoinProvider),
                  onRetry: () => ref.invalidate(bonusJoinProvider),
                  builder: (data) {
                    final state = data.state;
                    if (state != null && state.member) return const _Joined(result: BonusJoinResult());
                    if (!data.program.joinable) return const _ProgramOff();
                    if (state == null) return _GuestProgram(program: data.program);
                    return _JoinForm(
                      program: data.program,
                      joinState: state,
                      onJoined: (result) => setState(() => _joined = result),
                    );
                  },
                ),
              },
            ),
          ],
        ),
      ),
    );
  }
}

EdgeInsets _pagePadding(BuildContext context) => EdgeInsets.fromLTRB(16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom);

class _ProgramOff extends StatelessWidget {
  const _ProgramOff();

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(context.l10n.bonusProgramOff, style: AppText.ui(16), textAlign: TextAlign.center),
    ),
  );
}

/// The terms for a guest (the session may end while the screen is open).
class _GuestProgram extends StatelessWidget {
  const _GuestProgram({required this.program});

  final BonusProgram program;

  @override
  Widget build(BuildContext context) => ListView(
    padding: _pagePadding(context),
    children: [
      _Terms(program: program),
      const SizedBox(height: 20),
      PillButton(label: context.l10n.signIn, onPressed: () => context.pushReplacement('/login?next=/bonus/join')),
    ],
  );
}

/// What the programme gives, from ORDR's settings.
class _Terms extends StatelessWidget {
  const _Terms({required this.program});

  final BonusProgram program;

  static String _percent(num p) => p == p.roundToDouble() ? '${p.round()}' : '$p'.replaceAll('.', ',');

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final base = program.levels.firstOrNull;
    final line = AppText.ui(13, weight: FontWeight.w500, color: AppColors.white, height: 1.35);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        // Deep teal: white text on it passes WCAG AA.
        gradient: AppGloss.fill(AppColors.tealDeep),
        borderRadius: BorderRadius.circular(28),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Text(
            base == null || base.percent <= 0 ? l10n.bonusProgram : l10n.bonusEarnTitle(_percent(base.percent)),
            style: AppText.heading(22, color: AppColors.white, height: 1.25),
          ),
          Text(l10n.bonusRate, style: line),
          if (program.accrualLifetimeDays > 0) Text(l10n.bonusLifetime(program.accrualLifetimeDays), style: line),
          if (program.levels.length > 1) ...[
            const SizedBox(height: 4),
            for (final level in program.levels)
              Row(
                spacing: 12,
                children: [
                  Expanded(
                    child: Text(
                      level.threshold > 0 ? '${level.name} · ${l10n.bonusLevelFrom(formatTenge(level.threshold))}' : level.name,
                      style: line,
                    ),
                  ),
                  Text('${_percent(level.percent)}%', style: AppText.num(15, color: AppColors.white)),
                ],
              ),
            if (program.levelWindowDays > 0) Text(l10n.bonusLevelsWindow(program.levelWindowDays), style: line),
          ],
        ],
      ),
    );
  }
}

class _JoinForm extends ConsumerStatefulWidget {
  const _JoinForm({required this.program, required this.joinState, required this.onJoined});

  final BonusProgram program;
  final BonusJoinState joinState;
  final ValueChanged<BonusJoinResult> onJoined;

  @override
  ConsumerState<_JoinForm> createState() => _JoinFormState();
}

class _JoinFormState extends ConsumerState<_JoinForm> {
  late final _name = TextEditingController(text: widget.joinState.name);
  late DateTime? _birthday = widget.joinState.birthday;
  Gender? _gender;
  late int _cityId = ref.read(cityIdProvider);

  var _personalData = false;
  var _rules = false;
  var _marketing = false;

  /// Fields ORDR asked for only in its answer to joining.
  Set<BonusField> _alsoMissing = const {};

  /// Empty fields are marked after the first try to join.
  var _showErrors = false;
  var _joining = false;

  /// Customers of the programme are 14 to 100 years old (10.3).
  static const _minAge = 14;
  static const _maxAge = 100;

  Set<BonusField> get _fields => {...widget.joinState.missing, ..._alsoMissing};

  bool _isEmpty(BonusField f) => switch (f) {
    BonusField.name => _name.text.trim().isEmpty,
    BonusField.birthday => _birthday == null,
    BonusField.gender => _gender == null,
    BonusField.city => false,
  };

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pickBirthday() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _birthday ?? DateTime(now.year - 25),
      firstDate: DateTime(now.year - _maxAge, now.month, now.day),
      lastDate: DateTime(now.year - _minAge, now.month, now.day),
      initialEntryMode: DatePickerEntryMode.calendarOnly,
    );
    if (picked != null && mounted) setState(() => _birthday = picked);
  }

  Future<void> _join() async {
    final fields = _fields;
    if (!_personalData || !_rules || fields.any(_isEmpty)) {
      setState(() => _showErrors = true);
      return;
    }
    final l10n = context.l10n;
    final lang = Localizations.localeOf(context).languageCode;
    final messenger = ScaffoldMessenger.of(context);
    // The customer may leave the screen before ORDR answers.
    final container = ProviderScope.containerOf(context);
    setState(() => _joining = true);
    try {
      final result = await ref
          .read(loyaltyRepositoryProvider)
          .join(
            BonusJoinForm(
              program: widget.program,
              marketing: _marketing,
              name: fields.contains(BonusField.name) ? _name.text.trim() : null,
              birthday: fields.contains(BonusField.birthday) ? _birthday : null,
              gender: fields.contains(BonusField.gender) ? _gender : null,
              cityId: fields.contains(BonusField.city) ? _cityId : null,
            ),
          );
      container.invalidate(profileProvider);
      if (mounted) widget.onJoined(result);
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(OrdrProblems.error(e, lang, fallback: l10n.bonusJoinFailed))));
      if (!mounted) return;
      if (e.message == 'loyalty.document_outdated') {
        // New versions of the documents: they have to be agreed to again.
        setState(() => _personalData = _rules = false);
        ref.invalidate(bonusJoinProvider);
      } else if (e.message == 'loyalty.profile_incomplete') {
        setState(() {
          _alsoMissing = {..._alsoMissing, ...BonusField.parse(e.meta['missing'])};
          _showErrors = true;
        });
      }
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  void _openDocument(BonusDocument? doc, LegalDoc fallback) {
    final url = bonusDocumentUrl(doc, fallback, Localizations.localeOf(context).languageCode);
    context.push(Uri(path: '/legal/${fallback.name}', queryParameters: {'url': '$url'}).toString());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final known = widget.joinState;
    final fields = _fields;
    final cities = ref.watch(citiesProvider).value ?? const <City>[];
    String? required(BonusField f) => _showErrors && _isEmpty(f) ? l10n.bonusFieldRequired : null;
    final label = AppText.ui(13, weight: FontWeight.w600, color: AppColors.muted);
    final error = AppText.ui(12, weight: FontWeight.w500, color: AppColors.redDark);
    final askName = fields.contains(BonusField.name);
    final askBirthday = fields.contains(BonusField.birthday);
    // With one city there is nothing to choose; it is sent as it is.
    final askCity = fields.contains(BonusField.city) && cities.length > 1;
    final askGender = fields.contains(BonusField.gender);
    final hasForm = askName || known.name != null || askBirthday || known.birthday != null || askCity || askGender;
    return ListView(
      padding: _pagePadding(context),
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 14,
          children: [
            _Terms(program: widget.program),
            if (known.openingBalance > 0) Text(l10n.bonusOpening(formatThousands(known.openingBalance)), style: AppText.ui(14)),
            if (hasForm) Text(l10n.bonusForm, style: AppText.headline),
            if (askName)
              TextField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.name],
                decoration: qFieldDecoration(
                  l10n.bonusFullName,
                  error: required(BonusField.name),
                ).copyWith(suffixIcon: ClearButton(controller: _name)),
              )
            else if (known.name case final name?)
              InputDecorator(
                decoration: qFieldDecoration(l10n.bonusFullName).copyWith(enabled: false),
                child: Text(name, style: AppText.ui(16, color: AppColors.muted)),
              ),
            if (askBirthday || known.birthday != null)
              Semantics(
                button: askBirthday,
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: askBirthday ? _pickBirthday : null,
                  child: InputDecorator(
                    isEmpty: _birthday == null,
                    decoration: qFieldDecoration(l10n.birthday, error: askBirthday ? required(BonusField.birthday) : null).copyWith(
                      enabled: askBirthday,
                      suffixIcon: Icon(askBirthday ? Icons.calendar_today_rounded : Icons.lock_outline_rounded, size: 20),
                    ),
                    child: Text(
                      _birthday == null ? '' : DateFormat.yMMMMd(locale).format(_birthday!),
                      style: AppText.ui(16, color: askBirthday ? AppColors.ink : AppColors.muted),
                    ),
                  ),
                ),
              ),
            if (askGender) ...[
              Text(l10n.gender, style: label),
              Row(
                spacing: 10,
                children: [
                  for (final (g, text) in [(Gender.female, l10n.genderFemale), (Gender.male, l10n.genderMale)])
                    QChip(label: text, height: 44, selected: _gender == g, color: AppColors.bg, onTap: () => setState(() => _gender = g)),
                ],
              ),
              if (required(BonusField.gender) case final text?) Text(text, style: error),
            ],
            if (askCity) ...[
              Text(l10n.bonusCity, style: label),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final c in cities)
                    QChip(
                      label: context.tr(c.name),
                      height: 44,
                      selected: _cityId == c.id,
                      color: AppColors.bg,
                      onTap: () => setState(() => _cityId = c.id),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 2),
            _Consent(
              text: l10n.bonusConsentPersonal,
              value: _personalData,
              error: _showErrors && !_personalData,
              onChanged: (v) => setState(() => _personalData = v),
              onRead: () => _openDocument(widget.program.personalData, LegalDoc.personalData),
            ),
            _Consent(
              text: l10n.bonusConsentRules,
              value: _rules,
              error: _showErrors && !_rules,
              onChanged: (v) => setState(() => _rules = v),
              onRead: () => _openDocument(widget.program.rules, LegalDoc.loyaltyRules),
            ),
            _Consent(
              text: l10n.bonusConsentMarketing,
              value: _marketing,
              onChanged: (v) => setState(() => _marketing = v),
              onRead: () => _openDocument(null, LegalDoc.marketing),
            ),
            if (_showErrors && !(_personalData && _rules)) Text(l10n.bonusConsentRequired, style: error),
            const SizedBox(height: 4),
            PillButton(label: l10n.bonusJoinAction, loading: _joining, onPressed: _joining ? null : _join),
          ],
        ),
      ],
    );
  }
}

/// A checkbox with its text, and a link to the document it is about.
class _Consent extends StatelessWidget {
  const _Consent({required this.text, required this.value, required this.onChanged, required this.onRead, this.error = false});

  final String text;
  final bool value;
  final bool error;
  final ValueChanged<bool> onChanged;
  final VoidCallback onRead;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      MergeSemantics(
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => onChanged(!value),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Checkbox(value: value, isError: error, onChanged: (v) => onChanged(v ?? false)),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  child: Text(text, style: AppText.ui(14, weight: FontWeight.w500, height: 1.35)),
                ),
              ),
            ],
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsetsDirectional.only(start: 40),
        child: TextButton(
          onPressed: onRead,
          style: TextButton.styleFrom(
            foregroundColor: AppColors.primaryInk,
            minimumSize: const Size(44, 44),
            padding: const EdgeInsets.symmetric(horizontal: 8),
          ),
          child: Text(context.l10n.bonusReadDoc, style: AppText.ui(13, color: AppColors.primaryInk)),
        ),
      ),
    ],
  );
}

/// The customer is in: the new card, and when the till starts taking it.
class _Joined extends StatelessWidget {
  const _Joined({required this.result});

  final BonusJoinResult result;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final card = result.card;
    return ListView(
      padding: _pagePadding(context),
      children: [
        Column(
          spacing: 14,
          children: [
            const SizedBox(height: 8),
            const Icon(Icons.check_circle_rounded, size: 64, color: AppColors.primary),
            Text(l10n.bonusJoinedTitle, style: AppText.heading(24), textAlign: TextAlign.center),
            Text(l10n.bonusJoinedSub, style: AppText.body, textAlign: TextAlign.center),
            if (card != null && card.scannable) ...[
              SizedBox.square(
                dimension: 200,
                child: Semantics(
                  label: l10n.bonusCard,
                  image: true,
                  child: BonusQr(data: card.number),
                ),
              ),
              Text(card.grouped, style: AppText.num(18)),
            ],
            if (result.posReadyMinutes > 0)
              Text(l10n.bonusPosReady(result.posReadyMinutes), style: AppText.ui(14), textAlign: TextAlign.center),
            const SizedBox(height: 4),
            PillButton(label: l10n.bonusDone, onPressed: () => Navigator.of(context).pop()),
          ],
        ),
      ],
    );
  }
}
