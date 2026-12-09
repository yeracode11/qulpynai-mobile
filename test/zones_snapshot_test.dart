import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qulpynai_mobile/data/models/models.dart';
import 'package:qulpynai_mobile/data/ordr/zones_snapshot.dart';

void main() {
  test('the site zones snapshot gives prices and the free-delivery sum', () {
    final zones = ZonesSnapshot.parse(File(ZonesSnapshot.asset).readAsStringSync());
    expect(zones, hasLength(15));
    // Таугуль-3: 500 ₸, free from 18 000 ₸.
    final taugul = zones.firstWhere((z) => z.id == 30);
    expect((taugul.price, taugul.freeFrom), (500, 18000));
    expect(taugul.contains(const GeoPoint(43.2, 76.86)), isTrue);
    // Middle of the Caspian is nowhere.
    expect(zones.any((z) => z.contains(const GeoPoint(42.0, 50.0))), isFalse);
  });
}
