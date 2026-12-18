import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/state/app_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/utils/format.dart';
import '../../core/utils/l10n.dart';
import '../../core/utils/phone_input.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/chips.dart';
import '../../core/widgets/visuals.dart';
import '../../data/api/api_client.dart';
import '../../data/models/models.dart';
import '../../data/ordr/ordr_cart.dart';
import '../../data/ordr/ordr_problems.dart';
import '../../data/providers.dart';
import '../auth/auth_controller.dart';
import '../cart/cart_controller.dart';
import '../cart/cart_screen.dart';
import '../../core/widgets/clear_button.dart';
import 'store_picker.dart';

/// 1k — checkout: delivery/pickup, address, time slot, recipient.
/// With ORDR every choice is saved to the server cart, which answers with
/// the total and what still stops the order.
class CheckoutScreen extends ConsumerStatefulWidget {
  const CheckoutScreen({super.key});

  @override
  ConsumerState<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends ConsumerState<CheckoutScreen> {
  int _day = 0;
  int _slot = 0;
  final _comment = TextEditingController();
  final _coupon = TextEditingController();

  /// The order goes to (or is picked up by) someone else.
  bool _forOther = false;
  final _otherName = TextEditingController();
  final _otherPhone = TextEditingController();
  final _otherPhoneFocus = FocusNode();

  /// Ten digits after +7, or null while incomplete.
  String? get _otherPhoneFull {
    final local = _otherPhone.text.replaceAll(RegExp(r'\D'), '');
    return local.length == 10 ? '+7$local' : null;
  }

  /// A started but unfinished number, shown once the field is left.
  bool get _otherPhoneShort => !_otherPhoneFocus.hasFocus && _otherPhone.text.isNotEmpty && _otherPhoneFull == null;

  /// What was last sent as mode and time ("delivery|2026-12-18T14:00"),
  /// null before the first send or when it went without the branch's
  /// settings. When what's on screen differs (settings loaded late, the
  /// picked slot moved as time passed), it's sent again, so ORDR's hint
  /// doesn't stay stale until delivery/pickup is switched back and forth.
  String? _sent;
  bool _saving = false;

  /// Why the last choice wasn't accepted (ORDR refused it or no
  /// connection); cleared by the next send that goes through.
  String? _choiceError;

  /// ORDR refused the choice (not just no connection): no going on to pay.
  bool _choiceRefused = false;
  DateTime? _failedAt;

  /// Redraws the slots each half minute, so a slot that has passed drops
  /// out (and the new pick is sent) while the screen stays open.
  Timer? _ticker;

  static String _signature(FulfilmentMode mode, DateTime? start) => '${mode.ordrMode}|${start == null ? 'asap' : _local(start)}';

  bool get _otherValid => !_forOther || (_otherName.text.trim().isNotEmpty && _otherPhoneFull != null);

  @override
  void initState() {
    super.initState();
    _otherPhoneFocus.addListener(() => setState(() {}));
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_saveChoices()));
    _ticker = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _comment.dispose();
    _coupon.dispose();
    _otherName.dispose();
    _otherPhone.dispose();
    _otherPhoneFocus.dispose();
    super.dispose();
  }

  OrdrCartSync get _sync => ref.read(ordrCartSyncProvider.notifier);

  /// Days and start times to offer. They follow the branch's settings
  /// (hours, slot length, days ahead, cut-off); without them, whole hours.
  static _Plan _plan({required OrderTiming? timing, required int day, required DateTime now}) {
    if (timing != null) {
      final days = timing.days(now);
      final d = days.contains(day) ? day : (days.firstOrNull ?? 0);
      return _Plan(days: days, day: d, starts: timing.slots(now, d), step: timing.slotMinutes, timing: timing);
    }
    final d = day.clamp(0, 2);
    if (d == 0) {
      final next = DateTime(now.year, now.month, now.day, now.hour + 2);
      return _Plan(days: const [0, 1, 2], day: d, starts: [null, next, next.add(const Duration(hours: 1))], step: 60);
    }
    final date = DateTime(now.year, now.month, now.day + d);
    return _Plan(
      days: const [0, 1, 2],
      day: d,
      starts: [
        for (final h in [10, 13, 16]) DateTime(date.year, date.month, date.day, h),
      ],
      step: 60,
    );
  }

  static String _two(int n) => n.toString().padLeft(2, '0');

  static String _hhmm(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}';

  static String _local(DateTime t) => '${t.year}-${_two(t.month)}-${_two(t.day)}T${_hhmm(t)}:00';

  /// Settings that decide the slots for [mode]: the picked branch's for
  /// pickup and eating in, the city's delivering branch for delivery.
  static OrderTiming? _timingFor(FulfilmentMode mode, Store? store, OrderTiming? delivery) =>
      mode.atStore ? store?.timing[mode.ordrMode] : delivery;

  /// Sends mode, place and time to ORDR; quiet on errors (the next choice
  /// sends them again, and problems show under the button).
  Future<void> _saveChoices() async {
    _saving = true;
    try {
      if (ref.read(cartProvider).isEmpty) return;
      await _sendChoices();
    } finally {
      _saving = false;
    }
  }

  Future<void> _sendChoices() async {
    final mode = ref.read(fulfilmentProvider);
    final atStore = mode.atStore;
    Store? store;
    OrderTiming? delivery;
    try {
      if (atStore) {
        store = await ref.read(pickupStoreProvider.future);
      } else {
        delivery = await ref.read(deliveryTimingProvider.future);
      }
    } on ApiException {
      // Fall back to whole hours; the server still checks the time.
    }
    if (!mounted) return;
    final timing = _timingFor(mode, store, delivery);
    final plan = _plan(timing: timing, day: _day, now: DateTime.now());
    final start = plan.starts.isEmpty ? null : plan.starts[_slot.clamp(0, plan.starts.length - 1)];
    final signature = timing == null ? null : _signature(mode, start);
    final fields = <String, Object?>{'mode': mode.ordrMode, 'scheduled_at': start == null ? null : _local(start)};
    if (atStore) {
      if (int.tryParse(store?.id ?? '') case final id?) fields['terminal_id'] = id;
    } else {
      final address = ref.read(addressProvider);
      if (address.location case final p?) {
        fields.addAll({
          'coordinates': [p.lat, p.lng],
          'address': address.street.ru,
          'apartment': address.apartment,
          'floor': address.floor,
          'entrance': address.entrance,
          'intercom': address.intercom,
          'address_comment': address.comment,
        });
      }
    }
    try {
      await _sync.update(fields);
      _sent = signature;
      if (mounted && _choiceError != null) {
        setState(() {
          _choiceError = null;
          _choiceRefused = false;
        });
      }
    } on ApiException catch (e) {
      // Shown under the button: silence here left the last answer's hint
      // on screen as if it were still true.
      // Not re-sent on every frame: the half-minute redraw tries again.
      _sent = signature;
      _failedAt = DateTime.now();
      if (!mounted) return;
      final lang = Localizations.localeOf(context).languageCode;
      setState(() {
        _choiceError = OrdrProblems.error(e, lang, fallback: _notSavedText(lang));
        // A refusal with a reason; no connection, a missing route or a
        // server fault don't block (the order call checks again).
        final code = e.statusCode ?? 0;
        _choiceRefused = code >= 400 && code < 500 && code != 401 && code != 404;
      });
    }
  }

  static String _notSavedText(String lang) =>
      lang == 'kk' ? 'Таңдауды сақтау мүмкін болмады, қайталап көріңіз' : 'Не удалось сохранить выбор, попробуйте ещё раз';

  /// Applies or clears the promo code; ORDR answers whether it worked.
  Future<void> _applyCoupon() async {
    final code = _coupon.text.trim();
    try {
      await _sync.update({'coupon_code': code.isEmpty ? null : code});
    } on ApiException catch (e) {
      if (!mounted) return;
      final lang = Localizations.localeOf(context).languageCode;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(OrdrProblems.error(e, lang, fallback: _notSavedText(lang)))));
    }
  }

  Future<void> _toPayment() async {
    final router = GoRouter.of(context);
    final signedIn = ref.read(isSignedInProvider);
    try {
      await _sync.update({
        if (_comment.text.trim().isNotEmpty) 'comment': _comment.text.trim(),
        // null clears a recipient set earlier.
        'recipient_name': _forOther ? _otherName.text.trim() : null,
        'recipient_phone': _forOther ? _otherPhoneFull : null,
      });
    } on ApiException {
      // Optional details; don't block payment on them.
    }
    // Paying needs an account: unsigned users sign in first and come back here.
    unawaited(router.push(signedIn ? '/payment' : '/login?next=%2Fpayment'));
  }

  InputDecoration _fieldDecoration(String hint) => InputDecoration(
    hintText: hint,
    hintStyle: AppText.ui(13, weight: FontWeight.w500, color: AppColors.muted),
    errorStyle: AppText.ui(12, weight: FontWeight.w500, color: AppColors.red),
    filled: true,
    fillColor: AppColors.bg,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
  );

  Widget _slotChip(List<String> slots, int i, int selected) => Semantics(
    selected: i == selected,
    button: true,
    child: GestureDetector(
      onTap: () {
        setState(() => _slot = i);
        unawaited(_saveChoices());
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        // Grows with large system text instead of cutting the time.
        constraints: const BoxConstraints(minHeight: 44),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: i == selected ? AppColors.primary : AppColors.line, width: i == selected ? 2 : 1.5),
        ),
        child: Text(
          slots[i],
          textAlign: TextAlign.center,
          style: slots[i] == context.l10n.asap
              ? AppText.ui(12, weight: FontWeight.w700, color: i == selected ? AppColors.primaryInk : AppColors.ink, height: 1.15)
              : AppText.num(13, color: i == selected ? AppColors.primaryInk : AppColors.ink),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final mode = ref.watch(fulfilmentProvider);
    final pickup = mode.atStore;
    final profile = ref.watch(profileProvider).value;
    final address = ref.watch(addressProvider);
    final cart = ref.watch(cartProvider);
    final server = ref.watch(ordrCartSyncProvider);
    final store = pickup ? ref.watch(pickupStoreProvider).value : null;
    final delivery = !pickup ? ref.watch(deliveryTimingProvider).value : null;
    // Payment problems are solved on the next screen.
    // Items on the stop list count as nothing, so ORDR may call the cart
    // empty; say which items instead.
    final stoppedLine = server == null ? null : cart.lines.where((l) => server.unavailable.containsKey(l.key)).firstOrNull;
    final catalog = ref.watch(productsProvider(null)).value;
    final stopped = stoppedLine == null
        ? null
        : OrdrProblems.line(
            catalog?.where((p) => p.id == stoppedLine.product.id).firstOrNull,
            server!.unavailable[stoppedLine.key]!,
            name: context.tr(stoppedLine.product.name),
          );
    // Lines the picked store can't sell now (its own stop list): named with
    // the store, with ways out right under the hint.
    final stoppedLines = server == null
        ? const <CartLine>[]
        : [
            for (final l in cart.lines)
              if (server.unavailable.containsKey(l.key)) l,
          ];
    final kk = Localizations.localeOf(context).languageCode == 'kk';
    final storeMissing = pickup && store != null && stopped != null && !OrdrProblems.isCallCenter(stopped);
    final problem = server?.problems.where((p) => !OrdrProblems.isPayment(p)).firstOrNull;
    final shown = problem != null && problem.key == 'order.empty_cart' && stopped != null ? stopped : (problem ?? stopped);
    final total = server != null && server.totals.total > 0 ? server.totals.total : cart.subtotal;
    final now = DateTime.now();
    final timing = _timingFor(mode, store, delivery);
    final plan = _plan(timing: timing, day: _day, now: now);
    // Closed right now (as the site says): when it opens and that a time can be picked.
    final opens = timing?.nextOpening(now);
    final closedNote = opens == null
        ? null
        : [
            l10n.closedNow,
            opens.day == now.day
                ? l10n.opensAt(_hhmm(opens))
                : (opens.difference(DateTime(now.year, now.month, now.day)).inDays == 1
                      ? l10n.opensTomorrowAt(_hhmm(opens))
                      : l10n.opensAt('${opens.day.toString().padLeft(2, '0')}.${opens.month.toString().padLeft(2, '0')} ${_hhmm(opens)}')),
            if ((timing?.scheduled ?? false) && plan.days.isNotEmpty) l10n.preorderHint,
          ].join(' · ');
    String dayLabel(int d) {
      if (d == 0) return l10n.today;
      if (d == 1) return l10n.tomorrow;
      final date = DateTime(now.year, now.month, now.day + d);
      return '${_two(date.day)}.${_two(date.month)}';
    }

    final slot = plan.starts.isEmpty ? 0 : _slot.clamp(0, plan.starts.length - 1);
    // What's on screen differs from what ORDR has: send it again.
    final retry = _choiceError != null && now.difference(_failedAt ?? now).inSeconds >= 25;
    if (timing != null &&
        !_saving &&
        !cart.isEmpty &&
        (retry || _signature(mode, plan.starts.isEmpty ? null : plan.starts[slot]) != _sent)) {
      _saving = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_saveChoices()));
    }
    final slots = [for (final t in plan.starts) t == null ? l10n.asap : '${_hhmm(t)}–${_hhmm(plan.end(t))}'];
    final modes = ref.watch(cityModesProvider);
    final modeOptions = [
      if (modes.contains('delivery')) (FulfilmentMode.delivery, l10n.delivery),
      if (modes.contains('pickup')) (FulfilmentMode.pickup, l10n.pickup),
      if (modes.contains('dine_in')) (FulfilmentMode.dineIn, l10n.dineIn),
    ];
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            ScreenHeader(title: l10n.checkout),
            Expanded(
              child: ListView(
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                children: [
                  Segmented(
                    value: mode,
                    onChanged: (m) {
                      ref.read(fulfilmentProvider.notifier).set(m);
                      unawaited(_saveChoices());
                    },
                    options: modeOptions,
                  ),
                  const SizedBox(height: 12),
                  Material(
                    color: AppColors.white,
                    borderRadius: BorderRadius.circular(22),
                    elevation: 6,
                    shadowColor: const Color(0x401F1A17),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(22),
                      onTap: () async {
                        if (pickup) {
                          if (await pickPickupStore(context, ref) && mounted) unawaited(_saveChoices());
                          return;
                        }
                        await context.push('/address');
                        if (mounted) unawaited(_saveChoices());
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                        child: Row(
                          spacing: 12,
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: const BoxDecoration(color: AppColors.primary, shape: BoxShape.circle),
                              child: Icon(pickup ? Icons.storefront_rounded : Icons.location_on_rounded, size: 20, color: AppColors.white),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                spacing: 4,
                                children: [
                                  Text(
                                    pickup
                                        ? (store == null ? 'Qulpynai' : 'Qulpynai · ${store.name}')
                                        : (address.street.ru.trim().isEmpty ? l10n.addAddress : context.tr(address.street)),
                                    style: AppText.ui(15, weight: FontWeight.w700),
                                  ),
                                  Text(
                                    pickup
                                        ? (store == null ? l10n.pickupSub : context.tr(store.address))
                                        : address.street.ru.trim().isEmpty
                                        ? ''
                                        : l10n.apartment(address.apartment, address.floor),
                                    style: AppText.ui(12, weight: FontWeight.w500, color: AppColors.muted),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (closedNote != null) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(16)),
                      child: Row(
                        spacing: 10,
                        children: [
                          const Icon(Icons.schedule_rounded, size: 20, color: AppColors.primaryInk),
                          Expanded(
                            child: Text(
                              closedNote,
                              style: AppText.ui(13, weight: FontWeight.w600, color: AppColors.primaryInk, height: 1.3),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  QCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 12,
                      children: [
                        Text(switch (mode) {
                          FulfilmentMode.delivery => l10n.whenDeliver,
                          FulfilmentMode.pickup => l10n.whenPickup,
                          FulfilmentMode.dineIn => l10n.whenDineIn,
                        }, style: AppText.ui(15, weight: FontWeight.w700)),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final d in plan.days)
                              QChip(
                                label: dayLabel(d),
                                selected: d == plan.day,
                                color: AppColors.bg,
                                onTap: () {
                                  setState(() {
                                    _day = d;
                                    _slot = 0;
                                  });
                                  unawaited(_saveChoices());
                                },
                              ),
                          ],
                        ),
                        if (slots.isEmpty)
                          Text(l10n.noSlots, style: AppText.ui(13, color: AppColors.muted))
                        else if (slots.length <= 3)
                          IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              spacing: 8,
                              children: [for (var i = 0; i < slots.length; i++) Expanded(child: _slotChip(slots, i, slot))],
                            ),
                          )
                        else
                          // Many slots: a row to scroll, the picked one kept in reach.
                          SizedBox(
                            height: MediaQuery.textScalerOf(context).scale(44).clamp(44, 72),
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: slots.length,
                              separatorBuilder: (_, _) => const SizedBox(width: 8),
                              itemBuilder: (_, i) => SizedBox(width: 112, child: _slotChip(slots, i, slot)),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  QCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 10,
                      children: [
                        Text(pickup ? l10n.pickupBy : l10n.recipient, style: AppText.ui(15, weight: FontWeight.w700)),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(
                              child: Text(
                                profile == null ? '' : context.tr(profile.fullName),
                                style: AppText.ui(14),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Text(profile == null ? '' : formatPhone(profile.phone), style: AppText.num(14, weight: FontWeight.w600)),
                          ],
                        ),
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          value: _forOther,
                          activeThumbColor: AppColors.primary,
                          onChanged: (v) => setState(() => _forOther = v),
                          title: Text(l10n.forOther, style: AppText.ui(14, weight: FontWeight.w600)),
                        ),
                        if (_forOther) ...[
                          TextField(
                            controller: _otherName,
                            textCapitalization: TextCapitalization.words,
                            textInputAction: TextInputAction.next,
                            autofillHints: const [AutofillHints.name],
                            onChanged: (_) => setState(() {}),
                            onSubmitted: (_) => _otherPhoneFocus.requestFocus(),
                            style: AppText.ui(14, weight: FontWeight.w500),
                            decoration: _fieldDecoration(l10n.otherName).copyWith(
                              labelText: l10n.otherName,
                              hintText: null,
                              suffixIcon: ClearButton(controller: _otherName, onCleared: () => setState(() {})),
                            ),
                          ),
                          TextField(
                            controller: _otherPhone,
                            focusNode: _otherPhoneFocus,
                            keyboardType: TextInputType.phone,
                            textInputAction: TextInputAction.done,
                            autofillHints: const [AutofillHints.telephoneNumberNational],
                            inputFormatters: const [PhoneFormatter()],
                            onChanged: (_) => setState(() {}),
                            onTapOutside: (_) => _otherPhoneFocus.unfocus(),
                            style: AppText.num(14, weight: FontWeight.w600),
                            decoration: _fieldDecoration('700 000 00 00').copyWith(
                              labelText: l10n.otherPhone,
                              floatingLabelBehavior: FloatingLabelBehavior.always,
                              prefixText: '+7 ',
                              prefixStyle: AppText.num(14, weight: FontWeight.w600),
                              errorText: _otherPhoneShort ? l10n.otherPhoneShort : null,
                              suffixIcon: ClearButton(controller: _otherPhone, onCleared: () => setState(() {})),
                            ),
                          ),
                        ],
                        TextField(
                          controller: _comment,
                          style: AppText.ui(13, weight: FontWeight.w500),
                          decoration: InputDecoration(
                            hintText: pickup ? l10n.commentHintStore : l10n.commentHint,
                            hintStyle: AppText.ui(13, weight: FontWeight.w500, color: AppColors.muted),
                            suffixIcon: ClearButton(controller: _comment),
                            filled: true,
                            fillColor: AppColors.bg,
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  QCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 8,
                      children: [
                        Row(
                          spacing: 8,
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _coupon,
                                textCapitalization: TextCapitalization.characters,
                                textInputAction: TextInputAction.done,
                                onSubmitted: (_) => unawaited(_applyCoupon()),
                                style: AppText.ui(14, weight: FontWeight.w600),
                                decoration: InputDecoration(
                                  hintText: 'Промокод',
                                  suffixIcon: ClearButton(controller: _coupon),
                                  filled: true,
                                  fillColor: AppColors.bg,
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                                ),
                              ),
                            ),
                            TextLink(
                              label: Localizations.localeOf(context).languageCode == 'kk' ? 'Қолдану' : 'Применить',
                              color: AppColors.tealDark,
                              onPressed: () => unawaited(_applyCoupon()),
                            ),
                          ],
                        ),
                        if (server?.coupon case final c?)
                          Text(
                            c.message ?? (c.applied ? '−${formatTenge(c.discount)}' : ''),
                            style: AppText.ui(12, weight: FontWeight.w600, color: c.applied ? AppColors.greenText : AppColors.redDark),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            BottomSheetPanel(
              spacing: 12,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(l10n.total, style: AppText.ui(15)),
                    Text(formatTenge(total), style: AppText.num(22)),
                  ],
                ),
                if (_choiceError != null || shown != null)
                  Row(
                    spacing: 8,
                    children: [
                      const Icon(Icons.info_outline_rounded, size: 18, color: AppColors.redDark),
                      Expanded(
                        child: Text(
                          _choiceError ??
                              (storeMissing && identical(shown, stopped)
                                  ? _storeMissingText(store, stoppedLines, Localizations.localeOf(context).languageCode)
                                  : OrdrProblems.text(shown!, Localizations.localeOf(context).languageCode)),
                          style: AppText.ui(13, weight: FontWeight.w600, color: AppColors.redDark),
                        ),
                      ),
                    ],
                  ),
                if (_choiceError == null && stopped != null && identical(shown, stopped))
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (pickup)
                        _FixChip(
                          label: kk ? 'Басқа дүкен' : 'Сменить магазин',
                          onTap: () async {
                            if (await pickPickupStore(context, ref) && mounted) unawaited(_saveChoices());
                          },
                        ),
                      if (pickup && modes.contains('delivery'))
                        _FixChip(
                          label: l10n.delivery,
                          onTap: () {
                            ref.read(fulfilmentProvider.notifier).set(FulfilmentMode.delivery);
                            unawaited(_saveChoices());
                          },
                        ),
                      _FixChip(
                        label: kk ? 'Себеттен алып тастау' : 'Убрать из корзины',
                        onTap: () {
                          final cartCtrl = ref.read(cartProvider.notifier);
                          for (final l in stoppedLines) {
                            cartCtrl.remove(l.key);
                          }
                        },
                      ),
                    ],
                  ),
                PillButton(
                  label: l10n.toPay,
                  onPressed: cart.isEmpty || shown != null || _choiceRefused || !_otherValid ? null : _toPayment,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Days and start times offered at checkout; a null start is "as soon as possible".
class _Plan {
  const _Plan({required this.days, required this.day, required this.starts, required this.step, this.timing});

  /// Days from today that can be picked.
  final List<int> days;

  /// The picked day, one of [days].
  final int day;
  final List<DateTime?> starts;

  /// Slot length in minutes.
  final int step;

  /// The branch settings the slots came from; null for fixed slots.
  final OrderTiming? timing;

  /// When the slot starting at [start] ends (the day's last one may be longer).
  DateTime end(DateTime start) => timing?.slotEnd(start) ?? start.add(Duration(minutes: step));
}

/// "В магазине «Карасу» сейчас нет: Торт «Клубника»".
String _storeMissingText(Store store, List<CartLine> lines, String lang) {
  final names = [for (final l in lines) l.product.name.resolve(lang)].join(', ');
  return lang == 'kk'
      ? '«${store.name}» дүкенінде қазір жоқ: $names. Басқа дүкенді, жеткізуді таңдаңыз немесе тауарды алып тастаңыз'
      : 'В магазине «${store.name}» сейчас нет: $names. Выберите другой магазин, доставку или уберите товар';
}

/// A small outlined button under the checkout hint.
class _FixChip extends StatelessWidget {
  const _FixChip({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.white,
    shape: const StadiumBorder(side: BorderSide(color: AppColors.line, width: 1.5)),
    child: InkWell(
      customBorder: const StadiumBorder(),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Text(
            label,
            style: AppText.ui(13, weight: FontWeight.w700, color: AppColors.primaryInk),
          ),
        ),
      ),
    ),
  );
}
