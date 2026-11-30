import 'package:flutter_test/flutter_test.dart';
import 'package:qulpynai_mobile/core/geo/geo.dart';
import 'package:qulpynai_mobile/data/mock/mock_data.dart';
import 'package:qulpynai_mobile/data/models/models.dart';

void main() {
  const square = [GeoPoint(0, 0), GeoPoint(0, 10), GeoPoint(10, 10), GeoPoint(10, 0)];

  test('point in polygon', () {
    expect(pointInPolygon(const GeoPoint(5, 5), square), isTrue);
    expect(pointInPolygon(const GeoPoint(15, 5), square), isFalse);
    expect(pointInPolygon(const GeoPoint(5, -1), square), isFalse);
  });

  test('backend [lat, lng] pairs round-trip', () {
    final p = GeoPoint.fromJson([43.25, 76.93]);
    expect(p, const GeoPoint(43.25, 76.93));
    expect(p.toJson(), [43.25, 76.93]);
  });

  test('distance across Almaty is a few km', () {
    final d = distanceKm(const GeoPoint(43.2380, 76.9455), const GeoPoint(43.2337, 76.9561));
    expect(d, closeTo(0.97, .1));
  });

  test('stores sit in the Almaty area and the saved address is in a delivery zone', () {
    bool covered(GeoPoint p) => MockData.deliveryZones.any((z) => z.contains(p));
    for (final s in MockData.stores) {
      expect(distanceKm(GeoPoint.almaty, s.location), lessThan(40), reason: s.name);
    }
    expect(covered(MockData.user.address.location!), isTrue);
    expect(covered(const GeoPoint(43.40, 77.20)), isFalse);
  });

  group('store hours', () {
    const store = Store(
      id: 'x',
      name: 'x',
      address: LocalizedText.same(''),
      phone: '',
      location: GeoPoint.almaty,
      opensAt: 8 * 60,
      closesAt: 22 * 60,
    );
    DateTime at(int h, int m) => DateTime(2026, 11, 30, h, m);

    test('open, closing soon and closed', () {
      expect(store.statusAt(at(7, 59)), StoreStatus.closed);
      expect(store.statusAt(at(8, 0)), StoreStatus.open);
      expect(store.statusAt(at(21, 0)), StoreStatus.closingSoon);
      expect(store.minutesToCloseAt(at(21, 20)), 40);
      expect(store.statusAt(at(22, 0)), StoreStatus.closed);
      expect(store.closesAtLabel, '22:00');
    });

    test('closing at midnight and past midnight', () {
      final midnight = MockData.stores.firstWhere((s) => s.closesAt == 24 * 60);
      expect(midnight.closesAtLabel, '00:00');
      expect(midnight.isOpenAt(at(23, 30)), isTrue);
      expect(midnight.isOpenAt(at(0, 10)), isFalse);

      const late = Store(
        id: 'n',
        name: 'n',
        address: LocalizedText.same(''),
        phone: '',
        location: GeoPoint.almaty,
        opensAt: 10 * 60,
        closesAt: 2 * 60,
      );
      expect(late.isOpenAt(at(23, 0)), isTrue);
      expect(late.minutesToCloseAt(at(1, 30)), 30);
      expect(late.isOpenAt(at(3, 0)), isFalse);
    });

    test('every store has a name, phone and opening hours', () {
      expect(MockData.stores, hasLength(25));
      for (final s in MockData.stores) {
        expect(s.name, isNotEmpty);
        expect(s.phone, startsWith('+7'));
        expect(s.address.ru, isNotEmpty, reason: s.name);
        expect(s.opensAt, lessThan(s.closesAt), reason: s.name);
      }
    });
  });
}
