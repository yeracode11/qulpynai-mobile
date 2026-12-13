import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/utils/l10n.dart';
import '../../core/utils/launch.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/visuals.dart';
import '../../data/providers.dart';
import '../../data/repositories/repositories.dart';
import 'auth_controller.dart';

/// 1g — sign in by phone number, or through the Telegram bot when ORDR
/// offers it (`auth/config`).
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key, this.next});

  /// Route to open after a successful sign-in (e.g. `/payment`); null goes home.
  final String? next;

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _controller = TextEditingController();
  bool _sending = false;

  /// Telegram sign-in in progress: the bot link's token, polled every 2 s.
  String? _tgToken;
  Timer? _tgPoll;
  bool _tgWaiting = false;
  bool _tgPolling = false;

  /// Back from Telegram: check at once instead of waiting for the next tick
  /// (timers may have been held while the app was in the background).
  late final _lifecycle = AppLifecycleListener(onResume: () => unawaited(_pollTelegram()));

  @override
  void initState() {
    super.initState();
    _lifecycle; // starts listening
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _tgPoll?.cancel();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _telegram() async {
    if (_tgWaiting) return;
    final repo = ref.read(authRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _tgWaiting = true);
    final TelegramLink link;
    try {
      link = await repo.telegramLink(previousToken: _tgToken);
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() => _tgWaiting = false);
      messenger.showSnackBar(SnackBar(content: Text(authErrorText(context, e))));
      return;
    }
    if (!mounted) return;
    _tgToken = link.token;
    _tgPoll?.cancel();
    // Keeps polling while the customer is in Telegram; the tokens are
    // ready when they come back.
    _tgPoll = Timer.periodic(const Duration(seconds: 2), (_) => unawaited(_pollTelegram()));
    await openExternal(context, link.url);
  }

  Future<void> _pollTelegram() async {
    final token = _tgToken;
    if (token == null || _tgPolling) return;
    _tgPolling = true;
    final TelegramStatus status;
    try {
      status = await ref.read(authRepositoryProvider).telegramStatus(token);
    } on Exception {
      return; // try again on the next tick
    } finally {
      _tgPolling = false;
    }
    if (!mounted) return;
    switch (status) {
      case TelegramPending():
        return;
      case TelegramExpired():
        _tgPoll?.cancel();
        setState(() => _tgWaiting = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.l10n.telegramExpired)));
      case TelegramConfirmed(:final session):
        _tgPoll?.cancel();
        _tgToken = null;
        await ref.read(authProvider.notifier).signIn(session);
        ref.invalidate(profileProvider);
        if (!mounted) return;
        final next = widget.next;
        if (next == '/profile') {
          // A tab: switch to it, dropping the sign-in screens.
          context.go(next!);
        } else if (next != null && next.startsWith('/')) {
          final router = GoRouter.of(context);
          router.pop();
          router.push(next);
        } else {
          context.go('/home');
        }
    }
  }

  String get _digits => _controller.text.replaceAll(RegExp(r'\D'), '');

  Future<void> _submit() async {
    if (_sending) return;
    setState(() => _sending = true);
    final phone = '+7$_digits';
    try {
      await ref.read(authRepositoryProvider).requestCode(phone);
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(authErrorText(context, e))));
      return;
    }
    if (!mounted) return;
    // Signing in by SMS now: stop waiting for a Telegram sign-in started earlier.
    _tgPoll?.cancel();
    _tgToken = null;
    setState(() {
      _sending = false;
      _tgWaiting = false;
    });
    context.push(Uri(path: '/otp', queryParameters: {'phone': phone, 'next': ?widget.next}).toString());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    // Until ORDR answers the phone sign-in shows as before.
    final config = ref.watch(authConfigProvider).value;
    final phone = config?.phone ?? true;
    final telegram = config?.telegram ?? false;
    final closed = config != null && config.channels.isEmpty;
    final telegramButton = PillButton(
      label: _tgWaiting ? l10n.telegramWaiting : l10n.loginTelegram,
      color: phone ? AppColors.bg : AppColors.teal,
      foreground: phone ? AppColors.ink : AppColors.white,
      onPressed: _tgWaiting ? null : _telegram,
    );
    return Scaffold(
      backgroundColor: AppColors.white,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: BackCircleButton(background: AppColors.bg),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
                children: [
                  const Align(alignment: AlignmentDirectional.centerStart, child: QLogo()),
                  const SizedBox(height: 12),
                  Text(l10n.loginTitle, style: AppText.heading(30, height: 1.2)),
                  const SizedBox(height: 12),
                  Text(
                    closed
                        ? l10n.loginClosed
                        : phone
                        ? l10n.loginText
                        : l10n.loginTelegramText,
                    style: AppText.ui(15, weight: FontWeight.w500, color: AppColors.inkSoft, height: 1.45),
                  ),
                  if (phone && !closed) ...[
                    const SizedBox(height: 32),
                    Text(l10n.phone, style: AppText.ui(13, color: AppColors.muted)),
                    const SizedBox(height: 8),
                    ValueListenableBuilder(
                      valueListenable: _controller,
                      builder: (context, value, _) => Container(
                        height: 60,
                        padding: const EdgeInsetsDirectional.symmetric(horizontal: 18),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: AppColors.teal, width: 2),
                        ),
                        child: Row(
                          spacing: 12,
                          children: [
                            Text('+7', style: AppText.num(20, color: AppColors.muted)),
                            Expanded(
                              child: TextField(
                                controller: _controller,
                                autofocus: true,
                                keyboardType: TextInputType.phone,
                                autofillHints: const [AutofillHints.telephoneNumberNational],
                                inputFormatters: [FilteringTextInputFormatter.digitsOnly, _PhoneFormatter()],
                                style: AppText.num(20),
                                decoration: const InputDecoration(border: InputBorder.none, isCollapsed: true, hintText: '700 000 00 00'),
                                onSubmitted: (_) => _digits.length == 10 ? _submit() : null,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (!closed)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
                child: Column(
                  spacing: 14,
                  children: [
                    if (phone)
                      ValueListenableBuilder(
                        valueListenable: _controller,
                        builder: (context, value, _) =>
                            PillButton(label: l10n.getCode, loading: _sending, onPressed: _digits.length == 10 ? _submit : null),
                      ),
                    if (telegram) telegramButton,
                    Text(
                      l10n.terms,
                      textAlign: TextAlign.center,
                      style: AppText.ui(12, weight: FontWeight.w500, color: AppColors.muted, height: 1.35),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Formats 10 digits as `707 123 45 67`.
class _PhoneFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final d = newValue.text.replaceAll(RegExp(r'\D'), '');
    final capped = d.length > 10 ? d.substring(0, 10) : d;
    final buf = StringBuffer();
    for (var i = 0; i < capped.length; i++) {
      if (i == 3 || i == 6 || i == 8) buf.write(' ');
      buf.write(capped[i]);
    }
    final text = buf.toString();
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
