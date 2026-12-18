import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/utils/format.dart';
import '../../core/utils/l10n.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/chips.dart';
import '../../core/widgets/visuals.dart';
import '../../data/api/api_client.dart';
import '../../data/models/models.dart';
import '../../data/ordr/ordr_problems.dart';
import '../../data/providers.dart';
import '../../core/widgets/clear_button.dart';

/// Name, surname, email, birthday and gender (ORDR `profile/update`).
/// The phone is the sign-in number and can't be changed here; the birthday
/// can be set only once.
class EditProfileScreen extends ConsumerWidget {
  const EditProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(profileProvider);
    return Scaffold(
      backgroundColor: AppColors.white,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            ScreenHeader(title: context.l10n.editProfile),
            Expanded(
              child: switch (profile) {
                AsyncData(:final value) => _EditProfileForm(profile: value),
                AsyncError() => Center(
                  child: PillButton(label: context.l10n.retry, onPressed: () => ref.invalidate(profileProvider)),
                ),
                _ => const Center(child: CircularProgressIndicator(color: AppColors.primary)),
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _EditProfileForm extends ConsumerStatefulWidget {
  const _EditProfileForm({required this.profile});

  final UserProfile profile;

  @override
  ConsumerState<_EditProfileForm> createState() => _EditProfileFormState();
}

class _EditProfileFormState extends ConsumerState<_EditProfileForm> {
  late final _name = TextEditingController(text: widget.profile.name.ru);
  late final _surname = TextEditingController(text: widget.profile.surname);
  late final _email = TextEditingController(text: widget.profile.email);
  late DateTime? _birthday = widget.profile.birthday;
  late Gender? _gender = widget.profile.gender;
  var _saving = false;

  static final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  @override
  void initState() {
    super.initState();
    for (final c in [_name, _surname, _email]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _surname.dispose();
    _email.dispose();
    super.dispose();
  }

  bool get _birthdayLocked => widget.profile.birthday != null;

  bool get _emailValid => _email.text.trim().isEmpty || _emailPattern.hasMatch(_email.text.trim());

  ProfileChanges get _changes {
    final p = widget.profile;
    String? changed(TextEditingController c, String old) => c.text.trim() == old ? null : c.text.trim();
    return ProfileChanges(
      name: changed(_name, p.name.ru),
      surname: changed(_surname, p.surname),
      email: changed(_email, p.email),
      birthday: _birthdayLocked || _birthday == null ? null : _birthday,
      gender: _gender == p.gender ? null : _gender,
    );
  }

  Future<void> _pickBirthday() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _birthday ?? DateTime(now.year - 25),
      firstDate: DateTime(now.year - 100),
      lastDate: now,
      initialEntryMode: DatePickerEntryMode.calendarOnly,
    );
    if (picked != null) setState(() => _birthday = picked);
  }

  Future<void> _save() async {
    final l10n = context.l10n;
    final lang = Localizations.localeOf(context).languageCode;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() => _saving = true);
    try {
      await ref.read(profileRepositoryProvider).updateProfile(_changes);
      ref.invalidate(profileProvider);
      messenger.showSnackBar(SnackBar(content: Text(l10n.profileSaved)));
      navigator.pop();
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(OrdrProblems.error(e, lang, fallback: l10n.profileNotSaved))));
    } on Exception {
      messenger.showSnackBar(SnackBar(content: Text(l10n.profileNotSaved)));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  InputDecoration _decoration(String label, {String? helper, String? error}) => InputDecoration(
    labelText: label,
    helperText: helper,
    errorText: error,
    helperMaxLines: 2,
    filled: true,
    fillColor: AppColors.bg,
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final canSave = !_saving && _name.text.trim().isNotEmpty && _emailValid && !_changes.isEmpty;
    return ListView(
      padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom),
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 14,
          children: [
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.givenName],
              decoration: _decoration(l10n.firstName).copyWith(suffixIcon: ClearButton(controller: _name)),
            ),
            TextField(
              controller: _surname,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.familyName],
              decoration: _decoration(l10n.surname).copyWith(suffixIcon: ClearButton(controller: _surname)),
            ),
            InputDecorator(
              decoration: _decoration(l10n.phone, helper: l10n.phoneSignIn).copyWith(enabled: false),
              child: Text(formatPhone(widget.profile.phone), style: AppText.num(16, color: AppColors.muted)),
            ),
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.email],
              decoration: _decoration(
                l10n.email,
                error: _emailValid ? null : l10n.emailInvalid,
              ).copyWith(suffixIcon: ClearButton(controller: _email)),
            ),
            Semantics(
              button: !_birthdayLocked,
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: _birthdayLocked ? null : _pickBirthday,
                child: InputDecorator(
                  isEmpty: _birthday == null,
                  decoration: _decoration(l10n.birthday, helper: _birthdayLocked ? l10n.birthdayLocked : l10n.birthdayOnce).copyWith(
                    enabled: !_birthdayLocked,
                    suffixIcon: Icon(_birthdayLocked ? Icons.lock_outline_rounded : Icons.calendar_today_rounded, size: 20),
                  ),
                  child: Text(
                    _birthday == null ? '' : DateFormat.yMMMMd(locale).format(_birthday!),
                    style: AppText.ui(16, color: _birthdayLocked ? AppColors.muted : AppColors.ink),
                  ),
                ),
              ),
            ),
            Text(
              l10n.gender,
              style: AppText.ui(13, weight: FontWeight.w600, color: AppColors.muted),
            ),
            Row(
              spacing: 10,
              children: [
                for (final (g, label) in [(Gender.female, l10n.genderFemale), (Gender.male, l10n.genderMale)])
                  QChip(label: label, selected: _gender == g, color: AppColors.bg, onTap: () => setState(() => _gender = g)),
              ],
            ),
            const SizedBox(height: 10),
            PillButton(label: l10n.save, loading: _saving, onPressed: canSave ? _save : null),
          ],
        ),
      ],
    );
  }
}
