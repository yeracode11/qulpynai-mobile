import 'dart:convert';

import 'package:flutter/services.dart';

import '../models/models.dart';

/// Delivery zones of Almaty as qulpynai.kz draws them
/// (`/api/zones?city=almaty&kind=delivery`, GeoJSON), bundled because the
/// ORDR External API doesn't serve zones yet. Only for the map and the
/// price hint: ORDR still checks the address at checkout.
abstract final class ZonesSnapshot {
  /// ORDR city the snapshot belongs to (Almaty).
  static const cityId = 1;
  static const asset = 'assets/zones/almaty.json';

  static Future<List<DeliveryZone>> load() async => parse(await rootBundle.loadString(asset));

  static List<DeliveryZone> parse(String geoJson) {
    final json = jsonDecode(geoJson);
    final features = json is Map && json['features'] is List ? json['features']! as List : const [];
    return [
      for (final f in features.whereType<Map<String, Object?>>()) ?_zone(f),
    ];
  }

  static DeliveryZone? _zone(Map<String, Object?> f) {
    final geometry = f['geometry'];
    final props = f['properties'];
    if (geometry is! Map || geometry['type'] != 'Polygon' || props is! Map) return null;
    final rings = geometry['coordinates'];
    if (rings is! List || rings.isEmpty || rings.first is! List) return null;
    final points = [
      for (final c in rings.first as List)
        if (c is List && c.length >= 2 && c[0] is num && c[1] is num)
          GeoPoint((c[1] as num).toDouble(), (c[0] as num).toDouble()),
    ];
    if (points.length < 3) return null;
    // Rules: a paid one with no minimum, and a free one from some sum.
    final rules = [
      for (final r in (props['rules'] as List?) ?? const [])
        if (r is Map) r,
    ];
    int? fee;
    int? freeFrom;
    for (final r in rules) {
      final f = (r['fee'] as num?)?.toInt();
      final min = (r['min_order_amount'] as num?)?.toInt() ?? 0;
      if (f == null) continue;
      if (f == 0 && min > 0) {
        freeFrom = freeFrom == null || min < freeFrom ? min : freeFrom;
      } else if (min == 0) {
        fee = f;
      }
    }
    final hex = '${props['color'] ?? ''}'.replaceFirst('#', '');
    return DeliveryZone(
      id: int.tryParse('${props['id']}') ?? 0,
      name: '${props['name'] ?? ''}',
      color: hex.length == 6 ? int.parse('FF$hex', radix: 16) : 0xFF07A9A9,
      points: points,
      price: fee ?? 0,
      freeFrom: freeFrom,
    );
  }
}
