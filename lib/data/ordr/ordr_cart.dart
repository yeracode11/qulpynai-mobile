import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/key_value_store.dart';
import '../../features/auth/auth_controller.dart';
import '../../features/cart/cart_controller.dart';
import '../api/api_client.dart';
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

/// The cart as ORDR calculated it. While [problems] isn't empty the order
/// can't be placed; the first one is the hint under the button.
class ServerCart {
  const ServerCart({required this.totals, required this.problems, required this.unavailable});

  static ServerCart fromJson(Map<String, Object?> d) {
    final t = d['totals'] is Map ? d['totals']! as Map : const {};
    int n(String k) => (t[k] as num?)?.toInt() ?? 0;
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
          if (p is Map && p['key'] is String) p['key']! as String,
      ],
      unavailable: {
        for (final i in (d['items'] as List?) ?? const [])
          if (i is Map && i['available'] == false) '${i['line_id']}': '${i['reason'] ?? ''}',
      },
    );
  }

  final CartTotals totals;

  /// Problem keys by importance, e.g. `delivery.below_min_order`.
  final List<String> problems;

  /// Lines that can't be ordered now: line id → reason key.
  final Map<String, String> unavailable;
}

/// Keeps the ORDR cart in step with the on-device cart.
///
/// The device cart stays the source the screens draw from; every change is
/// sent to `cart/items/save` a second after the last tap, and the answer
/// (server totals and problems) is this provider's state. A guest gets a
/// cart token first; on sign-in the guest cart moves to the customer, and
/// a customer with an empty device cart gets back the cart saved on the
/// server (e.g. filled on the website).
///
/// Lines whose product isn't an ORDR product (mock ids, the custom cake)
/// stay on the device only. Null in mock mode or before the first answer.
class OrdrCartSync extends Notifier<ServerCart?> {
  static const debounce = Duration(seconds: 1);

  Timer? _timer;
  ApiClient? _api;

  @override
  ServerCart? build() {
    _api = ref.watch(apiClientProvider);
    if (_api == null) return null;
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

  /// Sends the whole device cart. Errors are kept quiet: the next change
  /// sends it again.
  Future<void> push() async {
    final api = _api;
    if (api == null) return;
    final items = [
      for (final l in ref.read(cartProvider).lines)
        if (int.tryParse(l.product.id) case final id?) {'line_id': l.key, 'product_id': id, 'quantity': l.qty},
    ];
    final signedIn = ref.read(authProvider) != null;
    try {
      if (!signedIn && _store.getString(StoreKeys.cartToken) == null) {
        if (items.isEmpty) return;
        final d = await api.post('cart/guest');
        final token = d is Map && d['data'] is Map ? (d['data'] as Map)['cart_token'] : null;
        if (token is! String) return;
        await _store.setString(StoreKeys.cartToken, token);
      }
      final answer = await api.post('cart/items/save', body: {'items': items});
      _accept(answer, signedIn: signedIn);
    } on ApiException {
      return;
    }
  }

  Future<void> _afterSignIn() async {
    final api = _api;
    if (api == null) return;
    final cart = ref.read(cartProvider.notifier);
    if (!ref.read(cartProvider).isEmpty) return push();
    try {
      // With the guest token still attached, this also moves the guest cart.
      final answer = await api.get('cart');
      _accept(answer, signedIn: true);
      final items = answer is Map && answer['data'] is Map ? (answer['data'] as Map)['items'] : null;
      if (items is! List || !ref.read(cartProvider).isEmpty) return;
      final catalog = ref.read(catalogRepositoryProvider);
      for (final i in items.whereType<Map<Object?, Object?>>()) {
        final qty = (i['quantity'] as num?)?.toInt() ?? 0;
        if (qty <= 0) continue;
        try {
          cart.add(await catalog.product('${i['product_id']}'), qty: qty);
        } on Exception {
          continue; // no longer in the menu
        }
      }
    } on ApiException {
      return;
    }
  }

  void _accept(Object? answer, {required bool signedIn}) {
    final d = answer is Map ? answer['data'] : null;
    if (d is Map<String, Object?>) state = ServerCart.fromJson(d);
    // Once a signed-in request went through, the guest cart has moved.
    if (signedIn) unawaited(_store.remove(StoreKeys.cartToken));
  }
}

final ordrCartSyncProvider = NotifierProvider<OrdrCartSync, ServerCart?>(OrdrCartSync.new);
