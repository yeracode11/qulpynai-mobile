import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/geo/geo.dart';
import '../../core/maps/location.dart';
import '../../core/maps/qmap.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/utils/format.dart';
import '../../core/utils/l10n.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/clear_button.dart';
import '../../core/widgets/visuals.dart';
import '../../data/api/api_client.dart';
import '../../data/models/models.dart';
import '../../data/ordr/ordr_repositories.dart';
import '../../data/providers.dart';

/// 1m — pick the delivery point on the Yandex map and check it against the
/// delivery zones. Without a MapKit key the map is a placeholder and the
/// saved point is checked as is.
class AddressMapScreen extends ConsumerStatefulWidget {
  const AddressMapScreen({super.key});

  @override
  ConsumerState<AddressMapScreen> createState() => _AddressMapScreenState();
}

class _AddressMapScreenState extends ConsumerState<AddressMapScreen> {
  final _map = QMapController();
  GeoPoint? _point;
  bool _moving = false;

  /// Whether the pin left the point saved with the street address.
  bool _moved = false;

  Future<void> _editAddress(Address current) async {
    final updated = await showModalBottomSheet<Address>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: AppColors.white,
      builder: (_) => _AddressForm(
        initial: current,
        geocoder: OrdrGeocoder(ref.read(apiClientProvider)),
        near: _point ?? current.location ?? GeoPoint.almaty,
      ),
    );
    if (updated == null || !mounted) return;
    // A picked or found address moves the pin there; otherwise the pin stays.
    final found = updated.location;
    ref
        .read(addressProvider.notifier)
        .set(
          Address(
            street: updated.street,
            apartment: updated.apartment,
            floor: updated.floor,
            entrance: updated.entrance,
            intercom: updated.intercom,
            comment: updated.comment,
            location: found ?? _point ?? current.location,
          ),
        );
    setState(() {
      _moved = false;
      if (found != null) _point = found;
    });
    if (found != null && _map.isLive) await _map.moveTo(found, zoom: 17);
  }

  /// Names the street under the pin (`geocode/reverse`). When
  /// the house is found the address is taken as is; otherwise the "check
  /// the street" hint stays so the customer adds the number.
  Future<void> _lookUp(GeoPoint p, Address current) async {
    final api = ref.read(apiClientProvider);
    final ({String address, bool hasHouse})? found;
    try {
      found = await OrdrGeocoder(api).reverse(p);
    } on ApiException {
      return;
    }
    if (found == null || !mounted || _point != p) return;
    ref.read(addressProvider.notifier).set(current.copyWith(street: LocalizedText.same(found.address), location: p));
    setState(() => _moved = !found!.hasHouse);
  }

  Future<void> _locate() async {
    final me = await locateMe(context);
    if (me == null || !mounted) return;
    unawaited(_map.showUser());
    if (_map.isLive) {
      await _map.moveTo(me, zoom: 16);
    } else {
      setState(() {
        _point = me;
        _moved = true;
      });
    }
  }

  Future<void> _confirm(Address address, GeoPoint point) async {
    final router = GoRouter.of(context);
    ref.read(addressProvider.notifier).set(address.copyWith(location: point));
    router.pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final Address? address = ref.watch(addressProvider);
    // The zones are the site's snapshot; ORDR still checks at checkout.
    final zones = ref.watch(deliveryZonesProvider).value ?? const <DeliveryZone>[];
    final start = address?.location ?? GeoPoint.almaty;
    final point = _point ?? start;
    final zone = zones.where((z) => z.contains(point)).firstOrNull;
    final outside = zones.isNotEmpty && zone == null;
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(
            child: address == null
                ? const MapPlaceholder()
                : QMap(
                    center: start,
                    zoom: 15,
                    zones: zones,
                    controller: _map,
                    onCameraMove: () => setState(() => _moving = true),
                    onCameraIdle: (p) {
                      setState(() {
                        _moving = false;
                        _point = p;
                        _moved = address.location == null || distanceKm(p, address.location!) > .03;
                      });
                      if (_moved) unawaited(_lookUp(p, address));
                    },
                    fallback: const _FallbackMap(),
                  ),
          ),
          // The pin stays in the middle; the map moves under it.
          Positioned.fill(
            child: IgnorePointer(
              child: Center(
                child: FractionalTranslation(
                  translation: const Offset(0, -.5),
                  child: AnimatedSlide(
                    offset: Offset(0, _moving ? -.08 : 0),
                    duration: const Duration(milliseconds: 150),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Room the pin was drawn with (it used to carry a time hint).
                        const SizedBox(height: 30),
                        const SizedBox(height: 6),
                        const Icon(Icons.location_on_rounded, size: 56, color: AppColors.red),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
              child: Row(
                spacing: 12,
                children: [
                  CircleIconButton(icon: Icons.arrow_back_rounded, tooltip: l10n.back, shadow: true, onPressed: () => context.pop()),
                  Container(
                    height: 44,
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppColors.white,
                      borderRadius: BorderRadius.circular(22),
                      boxShadow: const [BoxShadow(color: Color(0x1A1F1A17), blurRadius: 12, offset: Offset(0, 4))],
                    ),
                    child: Text(l10n.mapTitle, style: AppText.ui(15, weight: FontWeight.w700)),
                  ),
                ],
              ),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 18, 12),
                  child: QMapZoomButtons(controller: _map),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: CircleIconButton(
                    icon: Icons.near_me_outlined,
                    foreground: AppColors.teal,
                    size: 48,
                    shadow: true,
                    tooltip: l10n.myLocation,
                    onPressed: _locate,
                  ),
                ),
                Container(
                  decoration: const BoxDecoration(
                    color: AppColors.white,
                    borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
                  ),
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                  child: SafeArea(
                    top: false,
                    minimum: const EdgeInsets.only(bottom: 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 14,
                      children: [
                        Center(
                          child: Container(
                            width: 40,
                            height: 4,
                            decoration: BoxDecoration(color: AppColors.line, borderRadius: BorderRadius.circular(2)),
                          ),
                        ),
                        _AddressField(address: address, moved: _moved, onTap: address == null ? null : () => _editAddress(address)),
                        if (outside)
                          _ZoneNote(ok: false, title: l10n.outOfZone, body: l10n.outOfZoneHint)
                        else if (zone != null)
                          _ZoneNote(
                            ok: true,
                            title: l10n.inZone,
                            body: [
                              l10n.zonePrice(formatTenge(zone.price)),
                              if (zone.freeFrom case final from?) l10n.freeFrom(formatTenge(from)),
                            ].join(' · '),
                          ),
                        PillButton(
                          label: l10n.confirmAddress,
                          onPressed: address == null || outside || address.street.ru.trim().isEmpty ? null : () => _confirm(address, point),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Placeholder map with a drawn zone, for builds without a MapKit key.
class _FallbackMap extends StatelessWidget {
  const _FallbackMap();

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(child: MapPlaceholder(caption: context.l10n.mapStub)),
        Positioned(
          left: 40,
          right: 50,
          top: 150,
          height: 360,
          child: Container(
            decoration: BoxDecoration(
              color: AppColors.teal.withValues(alpha: .14),
              borderRadius: const BorderRadius.only(
                topLeft: Radius.elliptical(130, 150),
                topRight: Radius.elliptical(170, 210),
                bottomRight: Radius.elliptical(150, 180),
                bottomLeft: Radius.elliptical(120, 150),
              ),
              border: Border.all(color: AppColors.teal, width: 2),
            ),
          ),
        ),
      ],
    );
  }
}

class _AddressField extends StatelessWidget {
  const _AddressField({required this.address, required this.moved, required this.onTap});

  final Address? address;
  final bool moved;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final address = this.address;
    final details = [
      if (address != null && address.apartment.isNotEmpty) '${l10n.aptLabel} ${address.apartment}',
      if (address != null && address.floor.isNotEmpty) '${l10n.floor} ${address.floor}',
    ].join(', ');
    return Material(
      color: AppColors.bg,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            spacing: 12,
            children: [
              const Icon(Icons.search_rounded, size: 18, color: AppColors.muted),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    if (address == null || address.street.ru.trim().isEmpty)
                      Text(
                        l10n.streetHint,
                        style: AppText.ui(15, weight: FontWeight.w600, color: AppColors.muted),
                      )
                    else
                      Text(context.tr(address.street), style: AppText.ui(15, weight: FontWeight.w700)),
                    if (moved)
                      Text(
                        l10n.checkStreet,
                        style: AppText.ui(12, weight: FontWeight.w600, color: AppColors.orange),
                      )
                    else if (details.isNotEmpty)
                      Text(details, style: AppText.caption),
                  ],
                ),
              ),
              const Icon(Icons.edit_outlined, size: 18, color: AppColors.muted),
            ],
          ),
        ),
      ),
    );
  }
}

/// Green "in zone" or red "outside the zone" note under the address.
class _ZoneNote extends StatelessWidget {
  const _ZoneNote({required this.ok, required this.title, required this.body});

  final bool ok;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(color: ok ? AppColors.greenSoft : AppColors.redSoft, borderRadius: BorderRadius.circular(18)),
      child: Row(
        spacing: 12,
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(color: ok ? AppColors.green : AppColors.red, shape: BoxShape.circle),
            child: Icon(ok ? Icons.check_rounded : Icons.close_rounded, size: 18, color: AppColors.white),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                Text(
                  title,
                  style: AppText.ui(14, weight: FontWeight.w700, color: ok ? AppColors.greenInk : AppColors.red),
                ),
                Text(
                  body,
                  style: AppText.ui(12, weight: FontWeight.w500, color: ok ? const Color(0xFF3E5A30) : AppColors.inkSoft),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AddressForm extends StatefulWidget {
  const _AddressForm({required this.initial, required this.geocoder, required this.near});

  final Address initial;
  final OrdrGeocoder geocoder;

  /// Where to look first: the pin, or the city centre.
  final GeoPoint near;

  @override
  State<_AddressForm> createState() => _AddressFormState();
}

class _AddressFormState extends State<_AddressForm> {
  late final _street = TextEditingController(text: widget.initial.street.ru);
  late final _apartment = TextEditingController(text: widget.initial.apartment);
  late final _floor = TextEditingController(text: widget.initial.floor);
  late final _entrance = TextEditingController(text: widget.initial.entrance);
  late final _intercom = TextEditingController(text: widget.initial.intercom);
  late final _comment = TextEditingController(text: widget.initial.comment);

  /// Address hints for what is typed in the street field.
  List<AddressSuggestion> _hints = const [];

  /// The hint the customer tapped, while the field still holds its text.
  AddressSuggestion? _picked;

  /// Whether the street was edited since the sheet opened (no hints for
  /// the address that was already saved).
  bool _typed = false;
  bool _saving = false;

  /// Hints are being fetched for the current text.
  bool _loading = false;

  /// The geocoder answered for the current text (so an empty list means
  /// nothing was found, not "not asked yet").
  bool _answered = false;
  final _streetFocus = FocusNode();
  final _apartmentFocus = FocusNode();
  Timer? _debounce;
  String _lastText = '';

  @override
  void initState() {
    super.initState();
    _lastText = _street.text;
    _street.addListener(_onStreetChanged);
    _streetFocus.addListener(() => setState(() {}));
  }

  /// The customer is looking for the street: hints take the place of the
  /// flat fields so the list fits above the keyboard.
  bool get _searching => _streetFocus.hasFocus && _typed && _street.text.trim().length >= 2 && !(_picked?.hasHouse ?? false);

  void _onStreetChanged() {
    final text = _street.text;
    if (text == _lastText) {
      setState(() {});
      return;
    }
    _lastText = text;
    _typed = true;
    if (_picked != null && text.trim() != _picked!.title) _picked = null;
    _debounce?.cancel();
    if (text.trim().length < 2) {
      setState(() {
        _hints = const [];
        _loading = false;
        _answered = false;
      });
      return;
    }
    setState(() {
      _loading = true;
      _answered = false;
    });
    _debounce = Timer(const Duration(milliseconds: 300), () => unawaited(_loadHints(text)));
  }

  Future<void> _loadHints(String text) async {
    List<AddressSuggestion> hints;
    try {
      hints = await widget.geocoder.suggest(text, near: widget.near);
    } on ApiException {
      hints = const [];
    }
    // A late answer for older text is dropped.
    if (!mounted || _street.text != text) return;
    setState(() {
      _hints = hints;
      _loading = false;
      _answered = true;
    });
  }

  void _pick(AddressSuggestion hint) {
    // Without a house number, leave room to type it and keep the hints.
    final text = hint.hasHouse ? hint.title : '${hint.title}, ';
    _lastText = text;
    _street
      ..text = text
      ..selection = TextSelection.collapsed(offset: text.length);
    setState(() {
      _picked = hint;
      _hints = const [];
      _answered = false;
    });
    // With the house known, go straight on to the flat number.
    if (hint.hasHouse) _apartmentFocus.requestFocus();
  }

  /// Where the typed address is: the tapped hint when it names the house,
  /// otherwise whatever the geocoder finds for the text, then the tapped
  /// street. Null keeps the pin where it is.
  Future<GeoPoint?> _locate() async {
    final text = _street.text.trim();
    final picked = _picked;
    if (picked != null && picked.hasHouse && text == picked.title) return picked.point;
    if (!_typed) return null;
    try {
      final found = await widget.geocoder.search(text, near: widget.near);
      if (found != null) return found.point;
    } on ApiException {
      // Not found or offline: fall back to the street, or leave the pin.
    }
    return picked?.point;
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final point = await _locate();
    if (!mounted) return;
    Navigator.of(context).pop(
      Address(
        street: LocalizedText.same(_street.text.trim().replaceFirst(RegExp(r',\s*$'), '')),
        apartment: _apartment.text.trim(),
        floor: _floor.text.trim(),
        entrance: _entrance.text.trim(),
        intercom: _intercom.text.trim(),
        comment: _comment.text.trim(),
        location: point,
      ),
    );
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _streetFocus.dispose();
    _apartmentFocus.dispose();
    _street.dispose();
    _apartment.dispose();
    _floor.dispose();
    _entrance.dispose();
    _intercom.dispose();
    _comment.dispose();
    super.dispose();
  }

  InputDecoration _decoration(String label, TextEditingController c) => InputDecoration(
    labelText: label,
    filled: true,
    fillColor: AppColors.bg,
    suffixIcon: ClearButton(controller: c),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: const BorderSide(color: AppColors.teal, width: 1.5),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final valid = _street.text.trim().isNotEmpty;
    final searching = _searching;
    final needsHouse = _picked != null && !_picked!.hasHouse;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom + MediaQuery.paddingOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Text(l10n.mapTitle, style: AppText.title),
          TextField(
            controller: _street,
            focusNode: _streetFocus,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.search,
            autofillHints: const [AutofillHints.streetAddressLine1],
            style: AppText.ui(15, weight: FontWeight.w600),
            onSubmitted: (_) {
              // "Search" on the keyboard takes the first hint, as a tap would.
              // Without hints it closes the search and shows the save button.
              if (_hints.isNotEmpty) {
                _pick(_hints.first);
              } else {
                _streetFocus.unfocus();
              }
            },
            decoration: _decoration(l10n.street, _street).copyWith(
              hintText: l10n.streetHint,
              floatingLabelBehavior: FloatingLabelBehavior.always,
              prefixIcon: const Icon(Icons.search_rounded, color: AppColors.muted),
              suffixIcon: _loading
                  ? const Padding(
                      padding: EdgeInsets.all(14),
                      child: SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.teal)),
                    )
                  : ClearButton(controller: _street),
              helperText: needsHouse ? l10n.addHouseNumber : (searching || (_picked?.hasHouse ?? false) ? null : l10n.streetHelper),
              helperMaxLines: 2,
              helperStyle: needsHouse ? AppText.ui(12, weight: FontWeight.w600, color: AppColors.orange) : AppText.caption,
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            alignment: Alignment.topCenter,
            child: searching
                ? _SearchResults(
                    hints: _hints,
                    query: _street.text.trim(),
                    loading: _loading && _hints.isEmpty,
                    nothing: _answered && _hints.isEmpty,
                    onPick: _pick,
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [
                      Row(
                        spacing: 12,
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _apartment,
                              focusNode: _apartmentFocus,
                              textInputAction: TextInputAction.next,
                              decoration: _decoration(l10n.aptLabel, _apartment),
                            ),
                          ),
                          Expanded(
                            child: TextField(
                              controller: _entrance,
                              textInputAction: TextInputAction.next,
                              decoration: _decoration(l10n.entrance, _entrance),
                            ),
                          ),
                        ],
                      ),
                      Row(
                        spacing: 12,
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _floor,
                              keyboardType: TextInputType.number,
                              textInputAction: TextInputAction.next,
                              decoration: _decoration(l10n.floor, _floor),
                            ),
                          ),
                          Expanded(
                            child: TextField(
                              controller: _intercom,
                              textInputAction: TextInputAction.next,
                              decoration: _decoration(l10n.intercom, _intercom),
                            ),
                          ),
                        ],
                      ),
                      TextField(
                        controller: _comment,
                        textCapitalization: TextCapitalization.sentences,
                        textInputAction: TextInputAction.done,
                        decoration: _decoration(l10n.addressComment, _comment),
                      ),
                      const SizedBox(height: 4),
                      PillButton(label: l10n.save, loading: _saving, onPressed: valid && !_saving ? _save : null),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

/// What the street search found: hints, a loader, or "nothing found".
class _SearchResults extends StatelessWidget {
  const _SearchResults({required this.hints, required this.query, required this.loading, required this.nothing, required this.onPick});

  final List<AddressSuggestion> hints;
  final String query;
  final bool loading;
  final bool nothing;
  final ValueChanged<AddressSuggestion> onPick;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (hints.isNotEmpty) return _Hints(hints: hints, query: query, onPick: onPick);
    final Widget child;
    if (nothing) {
      child = Column(
        spacing: 4,
        children: [
          Text(
            l10n.addressNotFound,
            textAlign: TextAlign.center,
            style: AppText.ui(14, weight: FontWeight.w700),
          ),
          Text(l10n.addressNotFoundHint, textAlign: TextAlign.center, style: AppText.caption),
        ],
      );
    } else if (loading) {
      child = const SizedBox(
        height: 24,
        child: Center(
          child: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.teal)),
        ),
      );
    } else {
      child = Text(l10n.streetHelper, textAlign: TextAlign.center, style: AppText.caption);
    }
    return Padding(padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8), child: child);
  }
}

/// Address hints under the street field; a tap fills the field.
class _Hints extends StatelessWidget {
  const _Hints({required this.hints, required this.query, required this.onPick});

  final List<AddressSuggestion> hints;

  /// What was typed; its words are shown in bold in each hint.
  final String query;
  final ValueChanged<AddressSuggestion> onPick;

  /// [title] with the typed words in bold, the rest regular.
  TextSpan _title(String title) {
    final words = query.toLowerCase().split(RegExp(r'[\s,]+')).where((w) => w.length > 1).toList();
    final bold = List<bool>.filled(title.length, false);
    final lower = title.toLowerCase();
    for (final w in words) {
      for (var i = lower.indexOf(w); i >= 0; i = lower.indexOf(w, i + w.length)) {
        for (var j = i; j < i + w.length; j++) {
          bold[j] = true;
        }
      }
    }
    final spans = <TextSpan>[];
    var start = 0;
    for (var i = 1; i <= title.length; i++) {
      if (i == title.length || bold[i] != bold[start]) {
        spans.add(
          TextSpan(
            text: title.substring(start, i),
            style: AppText.ui(15, weight: bold[start] ? FontWeight.w800 : FontWeight.w500),
          ),
        );
        start = i;
      }
    }
    return TextSpan(children: spans);
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.bg,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, h) in hints.indexed) ...[
            if (i > 0) const Divider(height: 1, indent: 42, color: AppColors.line),
            InkWell(
              onTap: () => onPick(h),
              child: Container(
                constraints: const BoxConstraints(minHeight: 48),
                padding: const EdgeInsetsDirectional.fromSTEB(14, 10, 14, 10),
                child: Row(
                  spacing: 10,
                  children: [
                    Icon(h.hasHouse ? Icons.home_outlined : Icons.signpost_outlined, size: 18, color: AppColors.muted),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 2,
                        children: [
                          Text.rich(_title(h.title)),
                          if (h.subtitle.isNotEmpty) Text(h.subtitle, style: AppText.caption),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
