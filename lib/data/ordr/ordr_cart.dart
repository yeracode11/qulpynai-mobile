import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/key_value_store.dart';
import '../../features/auth/auth_controller.dart';
import '../../features/cart/cart_controller.dart';
import '../api/api_client.dart';
import '../models/localized_text.dart';
import '../providers.dart';

/// Server totals in tenge (ORDR cart `totals`).
class CartTotals {
  const CartTotals({
    required this.subtotal,
    required this.deliveryFee,
    required this.discount,
    required this.total,
    required this.bonus,
    required this.payable,
  });

  final int subtotal;
  final int deliveryFee;
  final int discount;
  final int total;

  /// Paid with bonuses.
  final int bonus;

  /// Left to pay with money.
  final int payable;
}

/// Something that stops the order, e.g. `delivery.below_min_order` with
/// `{"shortfall": 600}`.
class CartProblem {
  const CartProblem(this.key, [this.meta = const {}]);

  /// `{"key": "...", "meta": {...}}`; a text ORDR sends beside the key
  /// (`message`/`text`/`title`) is kept in [meta] as `message`.
  factory CartProblem.fromJson(Map<Object?, Object?> p) {
    final meta = p['meta'] is Map<String, Object?> ? p['meta']! as Map<String, Object?> : const <String, Object?>{};
    final text = [p['message'], p['text'], p['title'], p['description']].whereType<String>().where((t) => t.trim().isNotEmpty).firstOrNull;
    return CartProblem('${p['key']}', text == null || meta['message'] is String ? meta : {...meta, 'message': text});
  }

  final String key;
  final Map<String, Object?> meta;
}

/// A way to pay offered for this cart (ORDR `payment_methods`).
class PaymentOption {
  const PaymentOption({required this.typeId, required this.method, required this.name, required this.available, this.fee = 0});

  final String typeId;

  /// `kaspi`, `card`, `cash`, …
  final String method;
  final LocalizedText name;

  /// False when the sum is above this method's limit.
  final bool available;
  final int fee;
}

/// Promo code state; [message] is ORDR's own text for the customer.
class CouponState {
  const CouponState({required this.code, required this.applied, this.message, this.discount = 0});

  final String code;
  final bool applied;
  final String? message;
  final int discount;
}

/// The cart as ORDR calculated it. While [problems] isn't empty the order
/// can't be placed; the first one is the hint under the button.
class ServerCart {
  const ServerCart({
    required this.totals,
    required this.problems,
    required this.unavailable,
    this.mode,
    this.terminalId,
    this.scheduledAt,
    this.paymentMethod,
    this.paymentTypeId,
    this.paymentMethods = const [],
    this.coupon,
    this.leftToFreeDelivery,
    this.estimateMinutes,
    this.items = const [],
  });

  static ServerCart fromJson(Map<String, Object?> d) {
    Map<Object?, Object?> map(Object? v) => v is Map ? v : const {};
    final t = map(d['totals']);
    int n(String k) => (t[k] as num?)?.toInt() ?? 0;
    final user = map(d['user']);
    final payment = map(user['payment']);
    final delivery = map(d['delivery']);
    final coupon = d['coupon'];
    return ServerCart(
      totals: CartTotals(
        subtotal: n('subtotal'),
        deliveryFee: n('delivery_fee'),
        discount: n('discount'),
        total: n('total'),
        bonus: n('bonus'),
        payable: n('payable'),
      ),
      problems: [
        for (final p in (d['problems'] as List?) ?? const [])
          if (p is Map && p['key'] is String)
            CartProblem.fromJson(p),
      ],
      unavailable: {
        for (final i in (d['items'] as List?) ?? const [])
          if (i is Map && i['available'] == false) '${i['line_id']}': '${i['reason'] ?? ''}',
      },
      items: [for (final i in (d['items'] as List?) ?? const []) ?i is Map<String, Object?> ? i : null],
      mode: user['mode'] as String?,
      terminalId: (d['terminal_id'] as num?)?.toInt(),
      scheduledAt: user['scheduled_at'] as String?,
      paymentMethod: payment['payment_method'] as String?,
      paymentTypeId: payment['payment_type_id'] as String?,
      paymentMethods: [
        for (final m in (d['payment_methods'] as List?) ?? const [])
          if (m is Map && m['payment_type_id'] is String)
            PaymentOption(
              typeId: m['payment_type_id']! as String,
              method: '${m['method'] ?? ''}',
              name: _name(m['name'], m['fallback_name']),
              available: m['available'] != false,
              fee: (m['fee'] as num?)?.toInt() ?? 0,
            ),
      ],
      coupon: coupon is Map && coupon['code'] is String
          ? CouponState(
              code: coupon['code']! as String,
              applied: coupon['applied'] == true,
              message: coupon['message'] as String?,
              discount: (coupon['discount'] as num?)?.toInt() ?? 0,
            )
          : null,
      leftToFreeDelivery: (delivery['left_to_free'] as num?)?.toInt(),
      estimateMinutes: (delivery['estimate_minutes'] as num?)?.toInt(),
    );
  }

  /// `{"ru": "Kaspi"}` or a plain string; the test stand sends `{}` plus
  /// `fallback_name`.
  static LocalizedText _name(Object? name, Object? fallback) {
    final fb = fallback is String ? fallback : '';
    if (name is String && name.isNotEmpty) return LocalizedText.same(name);
    if (name is Map) {
      final ru = name['ru'] is String && (name['ru'] as String).isNotEmpty ? name['ru'] as String : fb;
      final kk = name['kk'] is String && (name['kk'] as String).isNotEmpty ? name['kk'] as String : ru;
      return LocalizedText(ru, kk);
    }
    return LocalizedText.same(fb);
  }

  final CartTotals totals;
  final List<CartProblem> problems;

  /// Lines that can't be ordered now: line id → reason key.
  final Map<String, String> unavailable;

  /// Raw `items` (product_id, quantity, …), used to rebuild the device cart.
  final List<Map<String, Object?>> items;

  /// `delivery`, `pickup` or `express`; null until chosen.
  final String? mode;
  final int? terminalId;
  final String? scheduledAt;
  final String? paymentMethod;
  final String? paymentTypeId;
  final List<PaymentOption> paymentMethods;
  final CouponState? coupon;

  /// How much more to add for free delivery; null means don't show.
  final int? leftToFreeDelivery;
  final int? estimateMinutes;
}

/// Bonus block of the cart (`cart/loyalty`).
class CartLoyalty {
  const CartLoyalty({
    required this.enabled,
    required this.balance,
    required this.willEarn,
    this.maxSpend,
    this.applied = 0,
    this.reason,
    this.member = true,
    this.joinBonuses,
  });

  final bool enabled;

  /// Whether the customer has joined the programme; until then nothing is
  /// earned or spent.
  final bool member;

  /// Bonuses given for joining, if any.
  final int? joinBonuses;
  final int balance;

  /// Credited for this order.
  final int willEarn;

  /// Most bonuses that can go to this order; null when spending isn't allowed.
  final int? maxSpend;
  final int applied;
  final String? reason;
}

/// An order ORDR just accepted, with what to do about payment.
class PlacedOrder {
  const PlacedOrder({required this.id, required this.number, required this.flow, this.paymentUrl});

  final String id;
  final int number;

  /// `redirect` (open [paymentUrl]), `pull` (Kaspi bill), `immediate`
  /// (pay on delivery/pickup).
  final String flow;
  final Uri? paymentUrl;
}

/// Order refused by ORDR; [problems] has the whole list, first is the main one.
class OrderRefused implements Exception {
  const OrderRefused(this.problems);

  final List<CartProblem> problems;
}

/// Keeps the ORDR cart in step with the on-device cart and carries the
/// checkout to an order.
///
/// The device cart stays the source the screens draw from; every change is
/// sent to `cart/items/save` a second after the last tap, and the answer
/// (server totals and problems) is this provider's state. A guest gets a
/// cart token first; on sign-in the guest cart moves to the customer, and
/// a customer with an empty device cart gets back the cart saved on the
/// server (e.g. filled on the website).
///
/// Null before the first answer.
class OrdrCartSync extends Notifier<ServerCart?> {
  static const debounce = Duration(seconds: 1);

  Timer? _timer;
  late ApiClient _api;

  @override
  ServerCart? build() {
    _api = ref.watch(apiClientProvider);
    ref.onDispose(() => _timer?.cancel());
    ref.listen(cartProvider, (_, _) => _schedule());
    ref.listen(authProvider, (before, now) {
      if (before == null && now != null) unawaited(_afterSignIn());
      if (before != null && now == null) state = null;
    });
    if (ref.read(authProvider) != null) {
      Future.microtask(_afterSignIn);
    } else if (!ref.read(cartProvider).isEmpty) {
      _schedule();
    }
    return null;
  }

  KeyValueStore get _store => ref.read(keyValueStoreProvider);

  void _schedule() {
    _timer?.cancel();
    _timer = Timer(debounce, () => unawaited(push()));
  }

  /// Device cart lines as ORDR items.
  List<Map<String, Object?>> _items() => [
    for (final l in ref.read(cartProvider).lines)
      if (int.tryParse(l.product.id) case final id?)
        {
          'line_id': l.key,
          'product_id': id,
          'quantity': l.qty,
          if (l.modifiers.isNotEmpty) 'selected_modifiers': [for (final m in l.modifiers) m.toJson()],
        },
  ];

  /// Calls that change the server cart run one after another, never side
  /// by side: otherwise an older answer could land last and bring back a
  /// stale problem (e.g. an items save answered without the mode just set,
  /// showing "choose delivery or pickup" until the mode was switched again).
  Future<void> _tail = Future.value();

  Future<T> _serial<T>(Future<T> Function() job) async {
    final before = _tail;
    final done = Completer<void>();
    _tail = done.future;
    try {
      await before;
      return await job();
    } finally {
      done.complete();
    }
  }

  /// Sends the whole device cart. Errors are kept quiet unless [strict]:
  /// the next change sends it again.
  Future<void> push({bool strict = false}) {
    _timer?.cancel();
    return _serial(() => _push(strict: strict));
  }

  Future<void> _push({bool strict = false}) async {
    if (!ref.mounted) return;
    _timer?.cancel();
    final api = _api;
    final items = _items();
    final signedIn = ref.read(authProvider) != null;
    try {
      if (!signedIn && _store.getString(StoreKeys.cartToken) == null) {
        if (items.isEmpty) return;
        final d = await api.post('cart/guest');
        final token = d is Map && d['data'] is Map ? (d['data'] as Map)['cart_token'] : null;
        if (token is! String) return;
        await _store.setString(StoreKeys.cartToken, token);
      }
      final seq = ++_sent;
      final answer = await api.post('cart/items/save', body: {'items': items});
      // An older save that answers late must not overwrite a newer cart.
      if (seq == _sent) _accept(answer, signedIn: signedIn);
    } on ApiException {
      if (strict) rethrow;
      return;
    }
  }

  /// Number of the last `cart/items/save` sent.
  int _sent = 0;

  /// Saves checkout choices (`cart/checkout/update`): only the given
  /// fields change, null erases one. Returns the recalculated cart.
  Future<ServerCart?> update(Map<String, Object?> fields) => _serial(() async {
    final api = _api;
    // A save still waiting, or one that failed earlier (the server cart is
    // empty while the device has items): send the cart first.
    final behind = (state?.items.isEmpty ?? true) && _items().isNotEmpty;
    if ((_timer?.isActive ?? false) || behind) await _push();
    _accept(await api.post('cart/checkout/update', body: fields), signedIn: ref.read(authProvider) != null);
    return state;
  });

  /// Fetches the cart as the server has it now.
  Future<ServerCart?> refresh() => _serial(() async {
    final api = _api;
    _accept(await api.get('cart'), signedIn: ref.read(authProvider) != null);
    return state;
  });

  Future<CartLoyalty?> loyalty() async {
    final api = _api;
    final json = await api.get('cart/loyalty');
    final d = json is Map && json['data'] is Map ? json['data']! as Map : const {};
    final spend = d['spend'] is Map ? d['spend']! as Map : null;
    return CartLoyalty(
      enabled: d['enabled'] == true,
      balance: (d['balance'] as num?)?.toInt() ?? 0,
      willEarn: (d['bonuses'] as num?)?.toInt() ?? 0,
      maxSpend: (spend?['max'] as num?)?.toInt(),
      applied: (spend?['applied'] as num?)?.toInt() ?? 0,
      reason: d['reason'] as String?,
      member: d['member'] != false,
      joinBonuses: (d['join_bonuses'] as num?)?.toInt(),
    );
  }

  /// Places the order from the server cart (`order/create`). A repeated
  /// call for the same cart returns the same order. On success the device
  /// cart is emptied, as the server's is.
  Future<PlacedOrder> createOrder() => _serial(_createOrder);

  Future<PlacedOrder> _createOrder() async {
    final api = _api;
    // Lines ORDR doesn't know (e.g. a product saved before a menu change)
    // would silently be left out of the order and then wiped with the cart.
    if (ref.read(cartProvider).lines.any((l) => int.tryParse(l.product.id) == null)) {
      throw const OrderRefused([CartProblem('cart.local_only')]);
    }
    // The order is made from the server cart, so it must match the device
    // cart first; if it can't be sent, no order with a stale cart.
    await _push(strict: true);
    Object? json;
    for (var attempt = 0; ; attempt++) {
      try {
        json = await api.post('order/create');
        break;
      } on ApiException catch (e) {
        // Still being created on the server: ask again in a moment.
        if (attempt < 3 && (e.message == 'order.in_progress' || e.message == 'availability.busy')) {
          await Future<void>.delayed(const Duration(seconds: 2));
          continue;
        }
        // Any refusal with a reason (400, 409, 422…): say that reason.
        if ((e.statusCode ?? 0) >= 400 && (e.statusCode ?? 0) < 500 && !e.isUnauthorized) {
          final problems = [
            for (final p in (e.meta['problems'] as List?) ?? const [])
              if (p is Map && p['key'] is String)
                CartProblem.fromJson(p),
          ];
          throw OrderRefused(problems.isEmpty ? [CartProblem(e.message, e.meta)] : problems);
        }
        rethrow;
      }
    }
    final d = json is Map && json['data'] is Map ? json['data']! as Map : const {};
    final payment = d['payment'] is Map ? d['payment']! as Map : const {};
    ref.read(cartProvider.notifier).clear();
    _timer?.cancel();
    state = null;
    return PlacedOrder(
      id: '${d['id']}',
      number: (d['order_number'] as num?)?.toInt() ?? 0,
      flow: '${payment['flow'] ?? 'immediate'}',
      paymentUrl: payment['url'] is String ? Uri.tryParse(payment['url']! as String) : null,
    );
  }

  /// "Repeat order": the server cart becomes that order (replacing what was
  /// there) and the device cart follows it. Returns what's no longer sold.
  Future<List<String>> repeat(String orderId) => _serial(() => _repeat(orderId));

  Future<List<String>> _repeat(String orderId) async {
    final api = _api;
    final json = await api.post('cart/repeat', body: {'order_id': orderId});
    _accept(json, signedIn: true);
    final d = json is Map && json['data'] is Map ? json['data']! as Map : const {};
    await _adopt(state?.items ?? const [], replace: true);
    return [
      for (final s in (d['skipped'] as List?) ?? const [])
        if (s is Map && s['name'] is String) s['name']! as String,
    ];
  }

  Future<void> _afterSignIn() => _serial(_afterSignInNow);

  Future<void> _afterSignInNow() async {
    if (!ref.mounted) return;
    final api = _api;
    if (!ref.read(cartProvider).isEmpty) return _push();
    try {
      // With the guest token still attached, this also moves the guest cart.
      _accept(await api.get('cart'), signedIn: true);
      if (!ref.mounted) return;
      if (ref.read(cartProvider).isEmpty) await _adopt(state?.items ?? const []);
    } on ApiException {
      return;
    }
  }

  /// Puts server [items] into the device cart.
  Future<void> _adopt(List<Map<String, Object?>> items, {bool replace = false}) async {
    final cart = ref.read(cartProvider.notifier);
    final catalog = ref.read(catalogRepositoryProvider);
    final lines = <(Object?, int, List<SelectedModifier>)>[
      for (final i in items)
        if (((i['quantity'] as num?)?.toInt() ?? 0) > 0)
          (i['product_id'], (i['quantity']! as num).toInt(), SelectedModifier.listFromServer(i['modifiers'])),
    ];
    if (replace) cart.clear();
    for (final (id, qty, modifiers) in lines) {
      try {
        cart.add(await catalog.product('$id'), qty: qty, modifiers: modifiers);
      } on Exception {
        continue; // no longer in the menu
      }
    }
  }

  void _accept(Object? answer, {required bool signedIn}) {
    if (!ref.mounted) return;
    final d = answer is Map ? answer['data'] : null;
    if (d is Map<String, Object?>) state = ServerCart.fromJson(d);
    // Once a signed-in request went through, the guest cart has moved.
    if (signedIn) unawaited(_store.remove(StoreKeys.cartToken));
  }
}

final ordrCartSyncProvider = NotifierProvider<OrdrCartSync, ServerCart?>(OrdrCartSync.new);
