import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:qulpynai_mobile/data/api/api_client.dart';
import 'package:qulpynai_mobile/data/models/models.dart';
import 'package:qulpynai_mobile/data/ordr/ordr_mappers.dart';
import 'package:qulpynai_mobile/data/ordr/ordr_repositories.dart';

/// A terminal as the ORDR test stand sends it (trimmed).
Map<String, Object?> terminal({bool preorder = true}) => {
  'id': 1,
  'name': 'Медеуский',
  'address': 'Толе би 12',
  'phone': '+77001111111',
  'lat': 43.25,
  'lng': 76.95,
  'is_delivery': true,
  'is_pickup': true,
  'order_interval_minutes': 30,
  'slot_minutes': {'delivery': 60, 'pickup': 30, 'dine_in': 30},
  'strict_slots': {'delivery': true, 'pickup': false, 'dine_in': false},
  'horizon_days': 3,
  'prep_time_minutes': 30,
  'order_cutoff_minutes': {'delivery': 60, 'pickup': 0, 'dine_in': 0},
  'preorder_allowed': preorder,
  'order_intervals': {'asap': true, 'datetime': true},
  'work_days': [
    for (var d = 1; d <= 7; d++)
      d == 7 ? {'day_of_week': 7, 'is_day_off': true} : {'day_of_week': d, 'open_time': '09:00', 'close_time': '21:00'},
  ],
  'delivery_work_days': <Object?>[],
};

void main() {
  // Wednesday 2026-12-02.
  final wed1810 = DateTime(2026, 12, 2, 18, 10);

  group('OrderTiming.slots', () {
    final pickup = OrdrMappers.orderTiming(terminal(), 'pickup');

    test('today: asap, then 30-min slots from now + prep, last one ends at closing', () {
      final slots = pickup.slots(wed1810, 0);
      expect(slots.first, isNull);
      expect(slots[1], DateTime(2026, 12, 2, 19)); // 18:10 + 30 → 18:40 → next slot 19:00
      expect(slots.last, DateTime(2026, 12, 2, 20, 30));
      expect(slots, hasLength(1 + 4));
    });

    test('tomorrow from opening; Sunday is a day off; horizon is 3 days', () {
      expect(pickup.slots(wed1810, 1).first, DateTime(2026, 12, 3, 9));
      expect(pickup.slots(DateTime(2026, 12, 5, 10), 1), isEmpty); // Sunday
      expect(pickup.slots(wed1810, 3), isEmpty);
      expect(pickup.days(wed1810), [0, 1, 2]);
    });

    test('delivery: its own slot length and cut-off', () {
      final delivery = OrdrMappers.orderTiming(terminal(), 'delivery');
      final slots = delivery.slots(DateTime(2026, 12, 3, 8), 0);
      expect(slots.first, isNotNull, reason: 'closed at 8:00, so no asap');
      expect(slots.whereType<DateTime>().first, DateTime(2026, 12, 3, 9));
      expect(slots.whereType<DateTime>().last, DateTime(2026, 12, 3, 19)); // 19–20, an hour before 21:00
    });

    test('strict_slots: the leftover joins the last slot; otherwise it is dropped', () {
      final hours = {for (var w = 1; w <= 7; w++) w: (10 * 60, 21 * 60)};
      final loose = OrderTiming(slotMinutes: 120, cutoffMinutes: 30, hours: hours);
      expect(loose.slotEnd(DateTime(2026, 12, 3, 18)), DateTime(2026, 12, 3, 20));
      final t = OrderTiming(slotMinutes: 120, cutoffMinutes: 30, strictSlots: true, hours: hours);
      final day = DateTime(2026, 12, 3);
      final starts = t.slots(DateTime(2026, 12, 2, 7), 1).whereType<DateTime>().toList();
      expect(starts.last, DateTime(2026, 12, 3, 18));
      expect(t.slotEnd(starts.last), DateTime(2026, 12, 3, 20, 30));
      expect(t.slotEnd(day.add(const Duration(hours: 16))), DateTime(2026, 12, 3, 18));
      // Read per mode from ORDR.
      expect(OrdrMappers.orderTiming(terminal(), 'delivery').strictSlots, isTrue);
      expect(OrdrMappers.orderTiming(terminal(), 'pickup').strictSlots, isFalse);
    });

    test('closed now: no asap; after hours today has nothing, so tomorrow comes first', () {
      final late = DateTime(2026, 12, 2, 20, 50);
      expect(pickup.slots(late, 0), isEmpty);
      expect(pickup.days(late).first, 1);
      expect(pickup.slots(DateTime(2026, 12, 2, 7), 0).first, DateTime(2026, 12, 2, 9));
    });

    test('no preorder: today only', () {
      final today = OrdrMappers.orderTiming(terminal(preorder: false), 'pickup');
      expect(today.days(wed1810), [0]);
    });
  });

  test('stores carry pickup and dine-in timing', () {
    final stores = OrdrMappers.stores([terminal()], null, now: wed1810);
    expect(stores.single.timing.keys, containsAll(['pickup', 'dine_in']));
    expect(stores.single.timing['pickup']!.slotMinutes, 30);
  });

  group('ORDR requests', () {
    final requests = <http.Request>[];
    final api = ApiClient(
      baseUrl: 'https://api.ordr.kz/api/v2/external/',
      apiKey: 'ordr_test',
      token: () => null,
      language: () => 'ru',
      httpClient: MockClient((r) async {
        requests.add(r);
        final data = switch (r.url.path.split('/external/').last) {
          'menu/search' => {
            'product_ids': [76, 99, 106],
          },
          'terminals' => [
            {...terminal(), 'is_delivery': false, 'id': 2},
            terminal(),
          ],
          'cities' => [
            {
              'id': 1,
              'name': 'Алматы',
              'active': true,
              'mode_master': {'delivery': true, 'pickup': true, 'dine_in': true, 'express': false},
            },
          ],
          _ => null,
        };
        return http.Response(jsonEncode({'data': data}), 200, headers: {'content-type': 'application/json'});
      }),
    );

    test('search sends q and city, returns ids in order; short queries are not sent', () async {
      final repo = OrdrCatalogRepository(api);
      expect(await repo.search('то'), isNull);
      expect(await repo.search('торт'), ['76', '99', '106']);
      expect(requests.last.url.queryParameters, {'q': 'торт', 'city_id': '1'});
    });

    test('delivery timing comes from a delivering branch', () async {
      final timing = (await OrdrStoresRepository(api).deliveryTiming())!;
      expect((timing.slotMinutes, timing.cutoffMinutes), (60, 60));
    });

    test('city modes from mode_master', () async {
      final city = (await OrdrCities(api).cities()).single;
      expect(city.modes, {'delivery', 'pickup', 'dine_in'});
    });
  });

  test('when a closed store opens next', () {
    // 07:30–23:59 every day.
    const t = OrderTiming(
      hours: {1: (450, 1439), 2: (450, 1439), 3: (450, 1439), 4: (450, 1439), 5: (450, 1439), 6: (450, 1439), 7: (450, 1439)},
    );
    expect(t.nextOpening(DateTime(2026, 12, 10, 0, 6)), DateTime(2026, 12, 10, 7, 30));
    expect(t.nextOpening(DateTime(2026, 12, 10, 12)), isNull);
    expect(t.nextOpening(DateTime(2026, 12, 10, 23, 59, 30)), DateTime(2026, 12, 11, 7, 30));
    // Sunday off: Saturday night opens Monday.
    const weekdays = OrderTiming(
      hours: {1: (480, 1200), 2: (480, 1200), 3: (480, 1200), 4: (480, 1200), 5: (480, 1200), 6: (480, 1200), 7: (1440, 0)},
    );
    expect(weekdays.nextOpening(DateTime(2026, 12, 12, 21)), DateTime(2026, 12, 14, 8));
  });
}
