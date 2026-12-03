import '../models/models.dart';

/// Turns ORDR External API JSON (`/api/v2/external/…`) into app models.
///
/// ORDR answers in one language per request (`Content-Language`), so the
/// repositories fetch `ru` and `kk` and pass both maps here; [kk] may be
/// null, then the Russian text is used for both.
abstract final class OrdrMappers {
  static const placeholderImage = 'assets/images/product1.png';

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
    );
  }

  /// Weight in grams from `measure` ({value, unit}); `weight` alone is
  /// ambiguous on the test stand (350 for 350 ml, 0.039 for 39 g).
  static int weightGrams(Object? measure, Object? weight) {
    if (measure is Map) {
      final value = _double(measure['value']);
      if (value != null) {
        return switch (measure['unit']) {
          'kg' || 'l' => (value * 1000).round(),
          _ => value.round(),
        };
      }
    }
    final w = _double(weight);
    if (w == null) return 0;
    return w < 10 ? (w * 1000).round() : w.round();
  }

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

  /// Recommended ids from `upsells` ({"12": [45, 51]}), without repeats.
  static List<String> upsellIds(Map<String, Object?> ru) {
    final upsells = ru['upsells'];
    if (upsells is! Map) return const [];
    return {for (final ids in upsells.values) ...?(ids is List ? ids.map((id) => '$id') : null)}.toList();
  }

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
