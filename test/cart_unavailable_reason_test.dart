import 'package:flutter_test/flutter_test.dart';
import 'package:qulpynai_mobile/data/ordr/ordr_mappers.dart';
import 'package:qulpynai_mobile/data/ordr/ordr_problems.dart';

void main() {
  // Shape of «Торт «Облачко»» in prod `menu/products` (2026-12).
  final cloud = OrdrMappers.product({
    'id': 273,
    'category_id': 30,
    'name': 'Торт «Облачко»',
    'price': 5900,
    'in_stock': true,
    'stop_reason': null,
    'call_center_only': true,
    'call_center_phone': '87471111818',
    'available_now': true,
    'availability_reason': null,
  }, null);

  test('call-centre-only product says so in the cart and at checkout', () {
    expect(cloud.callCenterOnly, isTrue);
    final p = OrdrProblems.line(cloud, 'availability.stop_list', name: 'Торт «Облачко»');
    expect(OrdrProblems.isCallCenter(p), isTrue);
    expect(p.meta['phone'], '87471111818');
    expect(OrdrProblems.lineText(p, 'ru'), 'Этот товар заказывают только через колл-центр, онлайн его оформить нельзя. Уберите из корзины');
    expect(OrdrProblems.text(p, 'ru'), startsWith('Торт «Облачко»: этот товар заказывают только через колл-центр'));
    expect(OrdrProblems.lineText(p, 'kk'), contains('колл-орталық'));
  });

  test('stop list, human reason and unknown keys', () {
    final stopped = OrdrMappers.product({'id': 1, 'name': 'Самса', 'in_stock': false, 'stop_reason': 'Закончилось тесто'}, null);
    final s = OrdrProblems.line(stopped, '');
    expect(OrdrProblems.lineText(s, 'ru'), 'Закончился в магазине, сейчас его не готовят (Закончилось тесто). Уберите из корзины');
    expect(OrdrProblems.lineText(OrdrProblems.line(null, 'availability.stop_list'), 'ru'), startsWith('Закончился в магазине'));
    expect(OrdrProblems.lineText(OrdrProblems.line(null, 'availability.reserve'), 'ru'), 'Столько штук уже нет, уменьшите количество');
    expect(OrdrProblems.lineText(OrdrProblems.line(null, 'something.new'), 'ru'), 'Сейчас нет в продаже. Уберите из корзины');
  });
}
