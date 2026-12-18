import '../models/models.dart';

/// Turns ORDR External API JSON (`/api/v2/external/…`) into app models.
///
/// ORDR answers in one language per request (`Content-Language`), so the
/// repositories fetch `ru` and `kk` and pass both maps here; [kk] may be
/// null, then the Russian text is used for both.
abstract final class OrdrMappers {
  /// No photo from ORDR: [AppImage] draws a neutral tile, not a stand-in picture.
  static const placeholderImage = '';

  static const _tones = CategoryTone.values;

  /// Top-level categories with their children as subcategories.
  /// A category without its own image shows its first product's photo.
  static List<Category> categories(Map<String, Object?> ru, Map<String, Object?>? kk) {
    final cats = _list(ru['categories']);
    final kkNames = _namesById(kk?['categories']);
    final products = _list(ru['products']);
    final roots = cats.where((c) => c['parent_id'] == null).toList();
    return [
      for (final (i, c) in roots.indexed)
        Category(
          id: '${c['id']}',
          name: _text(c['name'], kkNames[c['id']]),
          tone: _tones[i % _tones.length],
          image: _string(c['image']) ?? _firstImage(products, c['id']),
          photo: _string(c['image']),
          subcategories: [for (final sub in cats.where((s) => s['parent_id'] == c['id'])) _text(sub['name'], kkNames[sub['id']])],
        ),
    ];
  }

  /// Products sorted as ORDR sorts them (category, then sort_order).
  static List<Product> products(Map<String, Object?> ru, Map<String, Object?>? kk) {
    final kkById = {for (final p in _list(kk?['products'])) p['id']: p};
    return [for (final p in _list(ru['products'])) product(p, kkById[p['id']])];
  }

  static Product product(Map<String, Object?> ru, Map<String, Object?>? kk) {
    return Product(
      id: '${ru['id']}',
      categoryId: '${ru['category_id']}',
      name: _text(ru['name'], kk?['name']),
      price: _int(ru['price']) ?? 0,
      weightGrams: weightGrams(ru['measure'], ru['weight']),
      image: _string(ru['image']) ?? placeholderImage,
      // Badge format isn't documented yet: strings or objects, "new" anywhere.
      isNew: ru['badges'] is List && (ru['badges']! as List).any((b) => '$b'.toLowerCase().contains('new')),
      description: _text(ru['description'], kk?['description']),
      composition: _text(ru['ingredients'], kk?['ingredients']),
      nutrition: nutrition(ru['nutrition']),
      modifierGroups: modifierGroups(ru['modifier_groups'], kk?['modifier_groups']),
      hasModifiers: ru['has_modifiers'] == true,
      callCenterOnly: ru['call_center_only'] == true,
      callCenterPhone: _string(ru['call_center_phone']),
      callCenterWhatsapp: _string(ru['call_center_whatsapp']),
      inStock: ru['in_stock'] != false,
      stopReason: _reason(ru['stop_reason']),
      availabilityReason: ru['available_now'] == false ? _reason(ru['availability_reason']) : null,
    );
  }

  /// `modifier_groups` of a product card (`menu/product`).
  static List<ModifierGroup> modifierGroups(Object? ru, Object? kk) {
    final kkGroups = {for (final g in _list(kk)) g['id']: g};
    return [
      for (final g in _list(ru))
        ModifierGroup(
          id: _int(g['id']) ?? 0,
          name: _text(g['name'], kkGroups[g['id']]?['name']),
          single: g['type'] != 'multiple',
          required: g['required'] == true,
          minSelect: _int(g['min_select']) ?? 0,
          maxSelect: _int(g['max_select']) ?? 1,
          options: [
            for (final o in _list(g['options']))
              ModifierOption(
                id: _int(o['id']) ?? 0,
                name: _text(o['name'], _list(kkGroups[g['id']]?['options']).where((k) => k['id'] == o['id']).firstOrNull?['name']),
                priceDelta: _int(o['price_delta']) ?? 0,
                isDefault: o['is_default'] == true,
                inStock: o['in_stock'] != false,
                commentEnabled: o['comment_enabled'] == true,
                commentRequired: o['comment_required'] == true,
              ),
          ],
        ),
    ];
  }

  /// Weight in grams from `measure` ({value, unit}); `weight` alone is
  /// ambiguous on the test stand (350 for 350 ml, 0.039 for 39 g).
  /// Piece items (samsa, macarons) come as `{value: 1, unit: <pieces>}` and
  /// sizes as `cm`: those aren't grams, so they fall back to `weight` and
  /// end up 0 (weight hidden) when nothing sensible is left.
  static int weightGrams(Object? measure, Object? weight) {
    if (measure is Map) {
      final value = _double(measure['value']);
      final unit = '${measure['unit'] ?? ''}'.trim().toLowerCase();
      if (value != null) {
        final grams = switch (unit) {
          'kg' || 'кг' || 'l' || 'л' => value * 1000,
          'g' || 'г' || 'гр' || 'ml' || 'мл' => value,
          _ => null,
        };
        if (grams != null && grams >= 5) return grams.round();
      }
    }
    final w = _double(weight);
    if (w == null) return 0;
    // With a non-weight measure a whole `weight` (1 for one piece) is a count, not kg.
    if (measure is Map && w == w.roundToDouble() && w < 10) return 0;
    return _plausible(w < 10 ? w * 1000 : w);
  }

  /// Under 5 g is a placeholder (a "1" from iiko), not a real weight.
  static int _plausible(double grams) => grams < 5 ? 0 : grams.round();

  /// KBJU; ORDR sends the numbers as strings ("364.00").
  static Nutrition? nutrition(Object? json) {
    if (json is! Map) return null;
    final kcal = _double(json['calories']);
    if (kcal == null) return null;
    return Nutrition(
      kcal: kcal.round(),
      protein: _double(json['protein']) ?? 0,
      fat: _double(json['fat']) ?? 0,
      carbs: _double(json['carbs']) ?? 0,
    );
  }

  /// Bestsellers: products with a `popularity_rank`, best first.
  static List<String> popularIds(Map<String, Object?> ru) {
    final ranked = _list(ru['products']).where((p) => _int(p['popularity_rank']) != null).toList()
      ..sort((a, b) => _int(a['popularity_rank'])!.compareTo(_int(b['popularity_rank'])!));
    return [for (final p in ranked) '${p['id']}'];
  }

  /// Products the shop marked «Хит» in ORDR (`badges` holds "hit"), the
  /// same ones qulpynai.kz shows with the Хит badge. Best
  /// `popularity_rank` first; unranked ones keep the menu's order after them.
  static List<String> hitIds(Map<String, Object?> ru) {
    final products = _list(ru['products']);
    final hits = [
      for (var i = 0; i < products.length; i++)
        if (products[i]['badges'] is List && (products[i]['badges']! as List).any((b) => '$b'.toLowerCase() == 'hit')) i,
    ];
    int rank(int i) => _int(products[i]['popularity_rank']) ?? 1 << 30;
    hits.sort((a, b) {
      final byRank = rank(a).compareTo(rank(b));
      return byRank != 0 ? byRank : a.compareTo(b);
    });
    return [for (final i in hits) '${products[i]['id']}'];
  }

  /// Recommended ids from `upsells` ({"12": [45, 51]}), without repeats.
  static List<String> upsellIds(Map<String, Object?> ru) {
    final upsells = ru['upsells'];
    if (upsells is! Map) return const [];
    return {for (final ids in upsells.values) ...?(ids is List ? ids.map((id) => '$id') : null)}.toList();
  }

  /// ORDR order (7.1) as the app's [Order]. Minutes left come from
  /// `estimated_at`, and only for delivery (the courier's arrival).
  ///
  /// An order to be paid by card (`payment.flow` redirect) that isn't
  /// `paid` shows as waiting for payment whatever its kitchen status says,
  /// so a failed payment never looks like an order in the works.
  static Order order(Map<String, Object?> o, {required DateTime now}) {
    final items = _list(o['items']);
    final estimated = DateTime.tryParse('${o['estimated_at'] ?? ''}');
    final payment = o['payment'] is Map ? o['payment']! as Map : const {};
    final loyalty = o['loyalty'] is Map ? o['loyalty']! as Map : null;
    var status = orderStatus('${o['status'] ?? ''}');
    final unpaidCard = awaitsCardPayment(o);
    if (unpaidCard && status != OrderStatus.cancelled) {
      status = payment['expired'] == true ? OrderStatus.expired : OrderStatus.awaitingPayment;
    }
    final url = payment['url'] is String ? Uri.tryParse(payment['url']! as String) : null;
    final left = estimated?.difference(now).inMinutes;
    final delivery = o['mode'] == null || o['mode'] == 'delivery';
    // At a store, "cooked / waiting" means ready to collect: the third step.
    final raw = '${o['status'] ?? ''}';
    if (!delivery && status == OrderStatus.baking && (raw == 'CookingCompleted' || raw == 'Waiting')) {
      status = OrderStatus.onTheWay;
    }
    return Order(
      id: '${o['id']}',
      number: _int(o['order_number']) ?? 0,
      total: _int(o['total']) ?? 0,
      date: DateTime.tryParse('${o['created_at'] ?? ''}')?.toLocal() ?? now,
      status: status,
      itemsCount: items.fold(0, (sum, i) => sum + (_int(i['quantity']) ?? 0)),
      etaMinutes: delivery && (status == OrderStatus.onTheWay || status == OrderStatus.baking) && left != null && left > 0 ? left : null,
      lines: [
        for (final i in items)
          OrderLine(
            '${i['product_id']}',
            _int(i['quantity']) ?? 1,
            image: _string(i['image']),
            name: _string(i['name']),
            unitPrice: _int(i['unit_price']),
            lineTotal: _int(i['line_total']),
            options: [
              for (final m in _list(i['selected_modifiers']))
                if (_string(m['name']) case final name?) (_int(m['quantity']) ?? 1) > 1 ? '$name × ${_int(m['quantity'])}' : name,
            ],
          ),
      ],
      pickup: !delivery,
      paymentUrl: status == OrderStatus.awaitingPayment && url != null && url.hasScheme ? url : null,
      subtotal: _int(o['subtotal']),
      deliveryFee: _int(o['delivery_fee']) ?? 0,
      serviceFee: _int(o['service_fee']) ?? 0,
      paymentFee: _int(o['payment_fee']) ?? 0,
      discount: _int(o['discount']) ?? 0,
      address: delivery ? _string(o['address']) : null,
      apartment: delivery ? _string(o['apartment']) : null,
      terminalId: _int(o['terminal_id']),
      comment: _string(o['comment']),
      scheduledAt: DateTime.tryParse('${o['scheduled_at'] ?? ''}')?.toLocal(),
      paymentMethod: _string(payment['method']),
      paid: isPaid(o),
      handoverCode: _string(o['handover_code']),
      bonusesEarned: loyalty == null ? null : _int(loyalty['bonuses']),
      bonusesCredited: loyalty?['status'] == 'credited',
      bonusesSpent: loyalty == null ? 0 : _int(loyalty['spent']) ?? 0,
    );
  }

  /// Whether ORDR counts the order as paid: `paid`, or a `paid_at` time,
  /// or a payment whose own status already says it went through (the
  /// order flag can lag behind the payment for a while).
  static bool isPaid(Map<String, Object?> o) {
    bool stamped(Object? at) => at is String && at.isNotEmpty;
    if (o['paid'] == true || stamped(o['paid_at'])) return true;
    final payment = o['payment'] is Map ? o['payment']! as Map : const {};
    if (payment['paid'] == true || stamped(payment['paid_at'])) return true;
    const done = {'paid', 'succeeded', 'success', 'successful', 'completed', 'complete', 'captured', 'confirmed', 'authorized', 'charged'};
    return done.contains('${payment['status'] ?? ''}'.toLowerCase());
  }

  /// A card order (`payment.flow` redirect) still waiting for its money:
  /// shown with "Ожидает оплаты" and checked one by one with `GET order`.
  static bool awaitsCardPayment(Map<String, Object?> o) {
    final payment = o['payment'] is Map ? o['payment']! as Map : const {};
    return payment['flow'] == 'redirect' && !isPaid(o);
  }

  /// An order that was never paid and can't be any more: its payment
  /// expired, or it was cancelled or expired unpaid. Such orders never
  /// happened for the customer, so the history leaves them out. One still
  /// waiting for payment stays (it has the Pay button).
  static bool neverPaid(Map<String, Object?> o) {
    if (isPaid(o)) return false;
    final payment = o['payment'] is Map ? o['payment']! as Map : const {};
    final status = '${o['status'] ?? ''}';
    return payment['expired'] == true || status == 'Expired' || status == 'Cancelled';
  }

  /// ORDR status (7.3) → the four tracker steps.
  static OrderStatus orderStatus(String s) => switch (s) {
    'AwaitingPayment' => OrderStatus.awaitingPayment,
    'Expired' => OrderStatus.expired,
    'CookingStarted' || 'CookingCompleted' || 'Waiting' => OrderStatus.baking,
    'OnWay' => OrderStatus.onTheWay,
    'Delivered' || 'Served' || 'Closed' => OrderStatus.delivered,
    'Cancelled' => OrderStatus.cancelled,
    // New, Unconfirmed, WaitCooking, ReadyForCooking, Error
    _ => OrderStatus.accepted,
  };

  /// Pickup branches as stores. Opening hours are today's, from `work_days`
  /// (day_of_week 1 = Monday, as [DateTime.weekday]).
  static List<Store> stores(List<Object?> ru, List<Object?>? kk, {required DateTime now}) {
    final kkById = {for (final t in kk?.whereType<Map<String, Object?>>() ?? const <Map<String, Object?>>[]) t['id']: t};
    return [
      for (final t in ru.whereType<Map<String, Object?>>())
        if (t['is_pickup'] == true && _double(t['lat']) != null && _double(t['lng']) != null) _store(t, kkById[t['id']], now),
    ];
  }

  static Store _store(Map<String, Object?> t, Map<String, Object?>? kk, DateTime now) {
    final (opens, closes) = hoursOn(t['work_days'], now.weekday);
    return Store(
      id: '${t['id']}',
      name: _string(t['name']) ?? '',
      address: _text(t['address'], kk?['address']),
      phone: _string(t['phone']) ?? '',
      location: GeoPoint(_double(t['lat'])!, _double(t['lng'])!),
      opensAt: opens,
      closesAt: closes,
      timing: {'pickup': orderTiming(t, 'pickup'), if (_modeOn(t['slot_minutes'], 'dine_in')) 'dine_in': orderTiming(t, 'dine_in')},
    );
  }

  static bool _modeOn(Object? perMode, String mode) => perMode is Map && perMode.containsKey(mode);

  /// Terminal settings for [mode] (`delivery`, `pickup`, `dine_in`).
  /// Delivery uses `delivery_work_days` when the terminal has them.
  static OrderTiming orderTiming(Map<String, Object?> t, String mode) {
    final intervals = t['order_intervals'];
    int? perMode(String key) {
      final v = t[key];
      return v is Map ? _int(v[mode]) : _int(v);
    }

    final days = mode == 'delivery' && _list(t['delivery_work_days']).isNotEmpty ? t['delivery_work_days'] : t['work_days'];
    return OrderTiming(
      asap: intervals is! Map || intervals['asap'] != false,
      scheduled: intervals is! Map || intervals['datetime'] != false,
      preorder: t['preorder_allowed'] != false,
      slotMinutes: perMode('slot_minutes') ?? _int(t['order_interval_minutes']) ?? 60,
      strictSlots: switch (t['strict_slots']) {
        final Map<Object?, Object?> m => m[mode] == true,
        final bool b => b,
        _ => false,
      },
      horizonDays: _int(t['horizon_days']) ?? 3,
      prepMinutes: _int(t['prep_time_minutes']) ?? 0,
      cutoffMinutes: perMode('order_cutoff_minutes') ?? 0,
      hours: {for (var w = 1; w <= 7; w++) w: hoursOn(days, w)},
    );
  }

  /// Opening and closing minute for [weekday]. Round the clock is 0–1440;
  /// a day off is 1440–0, which [Store] reads as closed all day.
  static (int, int) hoursOn(Object? workDays, int weekday) {
    final day = _list(workDays).where((d) => _int(d['day_of_week']) == weekday).firstOrNull;
    if (day == null || day['is_full_day'] == true) return (0, 24 * 60);
    if (day['is_day_off'] == true) return (24 * 60, 0);
    final open = _minutes(day['open_time']), close = _minutes(day['close_time']);
    if (open == null || close == null) return (0, 24 * 60);
    return (open, close == 0 ? 24 * 60 : close);
  }

  /// "08:30" or "08:30:00" → 510.
  static int? _minutes(Object? hhmm) {
    final parts = '${hhmm ?? ''}'.split(':');
    if (parts.length < 2) return null;
    final h = int.tryParse(parts[0]), m = int.tryParse(parts[1]);
    return h == null || m == null ? null : h * 60 + m;
  }

  static String? _firstImage(List<Map<String, Object?>> products, Object? categoryId) => products
      .where((p) => p['category_id'] == categoryId || (p['category_ids'] is List && (p['category_ids']! as List).contains(categoryId)))
      .map((p) => _string(p['image']))
      .nonNulls
      .firstOrNull;

  static Map<Object?, Object?> _namesById(Object? list) => {for (final c in _list(list)) c['id']: c['name']};

  static LocalizedText _text(Object? ru, Object? kk) {
    final r = _string(ru) ?? '';
    return LocalizedText(r, _string(kk) ?? r);
  }

  static List<Map<String, Object?>> _list(Object? json) => json is List ? json.whereType<Map<String, Object?>>().toList() : const [];

  static String? _string(Object? v) => v is String && v.trim().isNotEmpty ? v : null;

  /// A stop/availability reason: a plain string, or an object with a key
  /// or text (format not documented; all seen values so far are null).
  static String? _reason(Object? v) => v is Map ? _string(v['key'] ?? v['code'] ?? v['message'] ?? v['ru']) : _string(v);

  static int? _int(Object? v) => switch (v) {
    final int i => i,
    final num n => n.round(),
    final String s => num.tryParse(s)?.round(),
    _ => null,
  };

  static double? _double(Object? v) => switch (v) {
    final num n => n.toDouble(),
    final String s => double.tryParse(s),
    _ => null,
  };
}
