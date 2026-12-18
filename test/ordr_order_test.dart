import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:qulpynai_mobile/core/storage/key_value_store.dart';
import 'package:qulpynai_mobile/data/api/api_client.dart';
import 'package:qulpynai_mobile/data/models/models.dart';
import 'package:qulpynai_mobile/data/ordr/ordr_cart.dart';
import 'package:qulpynai_mobile/data/ordr/ordr_mappers.dart';
import 'package:qulpynai_mobile/data/ordr/ordr_problems.dart';
import 'package:qulpynai_mobile/data/providers.dart';
import 'package:qulpynai_mobile/features/auth/auth_controller.dart';
import 'package:qulpynai_mobile/features/cart/cart_controller.dart';

const _cake = Product(id: '71', categoryId: '7', name: LocalizedText.same('Павлова'), price: 750, weightGrams: 39);

void main() {
  late List<http.Request> requests;
  late http.Response Function(String path, Map<String, Object?> body) answer;
  late ProviderContainer container;
  var slowSave = false;

  setUp(() {
    requests = [];
    slowSave = false;
    container = ProviderContainer(
      overrides: [
        keyValueStoreProvider.overrideWithValue(MemoryStore()),
        initialSessionProvider.overrideWithValue(const AuthSession(token: 't', phone: '+77001234567')),
        apiClientProvider.overrideWith(
          (ref) => ApiClient(
            baseUrl: 'https://api.ordr.kz/api/v2/external/',
            token: () => ref.read(authProvider)?.token,
            language: () => 'ru',
            httpClient: MockClient((r) async {
              requests.add(r);
              // A slow items save, to check answers can't overtake each other.
              if (r.url.path.endsWith('cart/items/save') && slowSave) await Future<void>.delayed(const Duration(milliseconds: 200));
              final body = r.body.isEmpty ? const <String, Object?>{} : jsonDecode(r.body) as Map<String, Object?>;
              return answer(r.url.path.split('/external/').last, body);
            }),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
  });

  http.Response ok(Object? data) => http.Response(jsonEncode({'data': data}), 200, headers: {'content-type': 'application/json'});
  http.Response refused(String key, Map<String, Object?> meta) => http.Response(
    jsonEncode({
      'error': {'message': key, 'meta': meta},
    }),
    400,
    headers: {'content-type': 'application/json'},
  );

  Map<String, Object?> cart({List<Object?> problems = const []}) => {
    'user': {
      'mode': 'pickup',
      'payment': {'payment_method': 'kaspi', 'payment_type_id': 'k1'},
    },
    'terminal_id': 1,
    'items': <Object?>[],
    'totals': {'subtotal': 1250, 'total': 1250, 'bonus': 0, 'payable': 1250},
    'payment_methods': [
      {'payment_type_id': 'k1', 'method': 'kaspi', 'name': <String, Object?>{}, 'fallback_name': 'Kaspi', 'available': true},
      {
        'payment_type_id': 'c1',
        'method': 'cash',
        'name': {'ru': 'Наличные', 'kk': 'Қолма-қол'},
        'available': false,
      },
    ],
    'problems': problems,
  };

  test('the inscription goes to ORDR as a modifier with its text', () async {
    answer = (path, body) => ok(cart());
    container.read(ordrCartSyncProvider);
    container
        .read(cartProvider.notifier)
        .add(
          _cake,
          modifiers: const [SelectedModifier(groupId: 4, optionId: 10, name: 'С надписью', priceDelta: 500, comment: 'С днём рождения')],
        );
    final line = container.read(cartProvider).lines.single;
    expect((line.unitPrice, line.note), (1250, 'С днём рождения'));
    await container.read(ordrCartSyncProvider.notifier).push();
    final save = requests.lastWhere((r) => r.url.path.endsWith('cart/items/save'));
    expect((jsonDecode(save.body) as Map)['items'], [
      {
        'line_id': line.key,
        'product_id': 71,
        'quantity': 1,
        'selected_modifiers': [
          {'group_id': 4, 'option_id': 10, 'comment': 'С днём рождения'},
        ],
      },
    ]);
  });

  test('checkout choices are saved and payment methods parsed', () async {
    answer = (path, body) => ok(cart());
    final server = await container.read(ordrCartSyncProvider.notifier).update({'mode': 'pickup', 'terminal_id': 1});
    final sent = requests.lastWhere((r) => r.url.path.endsWith('cart/checkout/update'));
    expect(jsonDecode(sent.body), {'mode': 'pickup', 'terminal_id': 1});
    expect((server!.mode, server.paymentTypeId, server.totals.payable), ('pickup', 'k1', 1250));
    expect(
      [for (final m in server.paymentMethods) (m.name.ru, m.name.kk, m.available)],
      [('Kaspi', 'Kaspi', true), ('Наличные', 'Қолма-қол', false)],
    );
  });

  test('a placed order empties the cart and says how to pay', () async {
    answer = (path, body) => switch (path) {
      'order/create' => ok({
        'id': '01JD8Z',
        'order_number': 18362,
        'status': 'AwaitingPayment',
        'payment': {'flow': 'redirect', 'url': 'https://pay.example/1'},
      }),
      _ => ok(cart()),
    };
    container.read(ordrCartSyncProvider);
    container.read(cartProvider.notifier).add(_cake);
    final order = await container.read(ordrCartSyncProvider.notifier).createOrder();
    expect((order.id, order.number, order.flow, order.paymentUrl?.host), ('01JD8Z', 18362, 'redirect', 'pay.example'));
    expect(container.read(cartProvider).isEmpty, isTrue);
  });

  test('a refused order brings its problems', () async {
    answer = (path, body) => switch (path) {
      'order/create' => refused('delivery.below_min_order', {
        'problems': [
          {
            'key': 'delivery.below_min_order',
            'meta': {'shortfall': 600},
          },
        ],
      }),
      _ => ok(cart()),
    };
    container.read(cartProvider.notifier).add(_cake);
    await expectLater(
      container.read(ordrCartSyncProvider.notifier).createOrder(),
      throwsA(isA<OrderRefused>().having((e) => OrdrProblems.text(e.problems.first, 'ru'), 'text', contains('600'))),
    );
    expect(container.read(cartProvider).isEmpty, isFalse);
  });

  test('ORDR orders map to the tracker steps', () {
    final now = DateTime.utc(2026, 12, 3, 9);
    final o = OrdrMappers.order({
      'id': '01JD8Z',
      'order_number': 18362,
      'status': 'OnWay',
      'created_at': '2026-12-03T13:12:00+05:00',
      'estimated_at': '2026-12-03T14:15:00+05:00',
      'total': 11200,
      'items': [
        {'product_id': 12, 'quantity': 2},
        {'product_id': 45, 'quantity': 1},
      ],
    }, now: now);
    expect((o.id, o.number, o.status, o.itemsCount, o.etaMinutes, o.isActive), ('01JD8Z', 18362, OrderStatus.onTheWay, 3, 15, true));
    expect(OrdrMappers.orderStatus('Expired'), OrderStatus.expired);
    expect(OrdrMappers.orderStatus('AwaitingPayment'), OrderStatus.awaitingPayment);
    expect(OrdrMappers.orderStatus('CookingStarted'), OrderStatus.baking);
  });

  test('ORDR order keeps what the details screen shows', () {
    final o = OrdrMappers.order({
      'id': '01JD8Z',
      'order_number': 18362,
      'status': 'Closed',
      'mode': 'delivery',
      'terminal_id': 7,
      'created_at': '2026-12-03T13:12:00+05:00',
      'paid': true,
      'handover_code': '4821',
      'subtotal': 10400,
      'delivery_fee': 800,
      'discount': 0,
      'total': 11200,
      'address': 'проспект Абая, 10',
      'apartment': '12',
      'items': [
        {
          'product_id': 12,
          'name': 'Маргарита',
          'unit_price': 5200,
          'quantity': 2,
          'line_total': 10400,
          'selected_modifiers': [
            {'name': 'Свечи', 'quantity': 3},
            {'id': 5},
          ],
        },
      ],
      'payment': {'method': 'kaspi', 'flow': 'pull'},
      'loyalty': {'status': 'credited', 'bonuses': 340, 'spent': 500},
    }, now: DateTime.utc(2026, 12, 3, 9));
    final line = o.lines.single;
    expect((line.name, line.unitPrice, line.lineTotal), ('Маргарита', 5200, 10400));
    expect(line.options, ['Свечи × 3']);
    expect(
      (o.subtotal, o.deliveryFee, o.address, o.apartment, o.terminalId, o.paymentMethod, o.paid, o.handoverCode),
      (10400, 800, 'проспект Абая, 10', '12', 7, 'kaspi', true, '4821'),
    );
    expect((o.bonusesEarned, o.bonusesCredited, o.bonusesSpent), (340, true, 500));
  });

  test('an unpaid card order never looks like it is being cooked', () {
    final now = DateTime.utc(2026, 12, 3, 9);
    Order map(String status, {bool paid = false, bool expired = false, String mode = 'delivery'}) => OrdrMappers.order({
      'id': '1',
      'order_number': 7,
      'status': status,
      'mode': mode,
      'paid': paid,
      'estimated_at': '2026-12-03T14:15:00+05:00',
      'payment': {'flow': 'redirect', 'url': 'https://pay.example/1', 'expired': expired},
      'items': [
        {'product_id': 12, 'quantity': 1, 'image': 'https://img.example/12.jpg'},
      ],
    }, now: now);
    final unpaid = map('CookingStarted');
    expect(
      (unpaid.status, unpaid.etaMinutes, unpaid.paymentUrl?.host, unpaid.isActive),
      (OrderStatus.awaitingPayment, null, 'pay.example', true),
    );
    expect(unpaid.lines.single.image, 'https://img.example/12.jpg');
    final late = map('AwaitingPayment', expired: true);
    expect((late.status, late.paymentUrl, late.isActive), (OrderStatus.expired, null, false));
    expect(map('CookingStarted', paid: true).status, OrderStatus.baking);
    // At a store, cooked means ready to collect.
    final ready = map('CookingCompleted', paid: true, mode: 'pickup');
    expect((ready.status, ready.pickup), (OrderStatus.onTheWay, true));
    // Pickup has no courier, so no "courier in N minutes".
    expect(map('CookingStarted', paid: true, mode: 'pickup').etaMinutes, isNull);
  });

  test('a card order counts as paid once ORDR says so in any of its fields', () {
    final now = DateTime.utc(2026, 12, 3, 9);
    Order map(Map<String, Object?> extra, {Map<String, Object?> payment = const {}}) => OrdrMappers.order({
      'id': '1',
      'order_number': 7,
      'status': 'New',
      'mode': 'pickup',
      'paid': false,
      'payment': {'flow': 'redirect', 'url': 'https://pay.example/1', 'status': 'pending', ...payment},
      ...extra,
    }, now: now);
    expect(map(const {}).status, OrderStatus.awaitingPayment);
    final stamped = map(const {'paid_at': '2026-12-03T09:14:00+05:00'});
    expect((stamped.status, stamped.paid), (OrderStatus.accepted, true));
    expect(map(const {}, payment: const {'status': 'paid'}).status, OrderStatus.accepted);
    expect(map(const {}, payment: const {'status': 'Succeeded'}).paid, isTrue);
    expect(map(const {}, payment: const {'status': 'failed'}).status, OrderStatus.awaitingPayment);
  });

  test('orders: an unpaid card order is checked with GET order, whose answer wins', () async {
    final listed = {
      'id': 'A1',
      'order_number': 18362,
      'status': 'AwaitingPayment',
      'mode': 'pickup',
      'paid': false,
      'payment': {'flow': 'redirect', 'url': 'https://pay.example/1', 'status': 'pending'},
    };
    final cash = {
      'id': 'B2',
      'order_number': 18000,
      'status': 'Closed',
      'mode': 'pickup',
      'paid': false,
      'payment': {'flow': 'immediate'},
    };
    answer = (path, body) => switch (path) {
      'orders' => ok([listed, cash]),
      'order' => ok({...listed, 'status': 'New', 'paid': true, 'paid_at': '2026-12-03T09:14:00+05:00'}),
      _ => ok(null),
    };
    final orders = await container.read(ordersRepositoryProvider).orders();
    expect(orders.map((o) => (o.number, o.status, o.paid)), [(18362, OrderStatus.accepted, true), (18000, OrderStatus.delivered, false)]);
    final asked = requests.where((r) => r.url.path.endsWith('/order')).toList();
    expect(asked.map((r) => r.url.queryParameters['id']), ['A1']);

    // GET order failing leaves the list's own copy.
    answer = (path, body) => path == 'orders' ? ok([listed]) : http.Response('oops', 500);
    final stale = await container.read(ordersRepositoryProvider).orders();
    expect(stale.single.status, OrderStatus.awaitingPayment);
  });

  test('modifier groups are read from the product card', () {
    final groups = OrdrMappers.modifierGroups([
      {
        'id': 4,
        'name': 'Надпись',
        'type': 'single',
        'required': false,
        'min_select': 1,
        'max_select': 1,
        'options': [
          {'id': 10, 'name': 'С надписью', 'price_delta': 500, 'comment_enabled': true, 'comment_required': true, 'in_stock': true},
        ],
      },
    ], null);
    final o = groups.single.options.single;
    expect((groups.single.name.ru, o.priceDelta, o.commentEnabled, o.commentRequired), ('Надпись', 500, true, true));
  });

  test('orders that were never paid and can no longer be are left out of the history', () {
    Map<String, Object?> o(String status, {bool paid = false, bool expired = false, String flow = 'pull'}) => {
      'status': status,
      'paid': paid,
      'payment': {'flow': flow, 'expired': expired},
    };
    // Like №16003 on prod: Kaspi bill expired, nothing paid.
    expect(OrdrMappers.neverPaid(o('Expired', expired: true)), isTrue);
    expect(OrdrMappers.neverPaid(o('Cancelled')), isTrue);
    expect(OrdrMappers.neverPaid(o('CookingStarted', flow: 'redirect', expired: true)), isTrue);
    // Still payable: stays, with the Pay button.
    expect(OrdrMappers.neverPaid(o('AwaitingPayment', flow: 'redirect')), isFalse);
    expect(OrdrMappers.neverPaid(o('New')), isFalse);
    // Paid and then cancelled (a refund): the customer should still see it.
    expect(OrdrMappers.neverPaid(o('Cancelled', paid: true)), isFalse);
    expect(OrdrMappers.neverPaid(o('Delivered', paid: true)), isFalse);
  });

  test('a slow items save answered late does not bring back an old hint', () async {
    // The save is answered as the server had it before the mode was set.
    answer = (path, body) => path == 'cart/items/save'
        ? ok(cart(problems: [{'key': 'cart.mode_required'}]))
        : ok(cart());
    slowSave = true;
    container.read(cartProvider.notifier).add(_cake);
    final sync = container.read(ordrCartSyncProvider.notifier);
    final save = sync.push();
    await sync.update({'mode': 'pickup'});
    await save;
    expect(container.read(ordrCartSyncProvider)!.problems, isEmpty);
    final paths = [for (final r in requests) r.url.path.split('/external/').last];
    expect(paths.indexOf('cart/items/save'), lessThan(paths.lastIndexOf('cart/checkout/update')));
  });

  test('an unknown refusal shows ORDR text or its key, not a guess', () {
    expect(OrdrProblems.text(const CartProblem('order.something_new'), 'ru'), 'Заказ сейчас не оформить (код: order.something_new)');
    expect(
      OrdrProblems.text(CartProblem.fromJson({'key': 'order.something_new', 'message': 'Кондитерская закрыта на санобработку'}), 'ru'),
      'Кондитерская закрыта на санобработку',
    );
    expect(OrdrProblems.error(const ApiException('delivery.out_of_zone', statusCode: 400), 'ru', fallback: 'x'), 'По этому адресу пока не доставляем');
    expect(OrdrProblems.error(const ApiException('order.new_key', statusCode: 422), 'ru', fallback: 'Не удалось'), 'Не удалось (код: order.new_key)');
    expect(OrdrProblems.error(const ApiException('timeout'), 'ru', fallback: 'x'), startsWith('Нет связи'));
    expect(OrdrProblems.error(const ApiException('HTTP 502', statusCode: 502), 'ru', fallback: 'x'), contains('502'));
  });
}
