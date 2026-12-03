import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/key_value_store.dart';
import '../../data/mock/mock_data.dart';
import '../../data/models/models.dart';

/// An option picked in a product's modifier group (ORDR `selected_modifiers`),
/// e.g. "With inscription" plus the text to write on the cake.
class SelectedModifier {
  const SelectedModifier({required this.groupId, required this.optionId, this.name = '', this.priceDelta = 0, this.comment});

  final int groupId;
  final int optionId;

  /// Option name for the cart line, in the language it was picked in.
  final String name;
  final int priceDelta;
  final String? comment;

  Map<String, Object?> toJson() => {
    'group_id': groupId,
    'option_id': optionId,
    if (comment != null && comment!.isNotEmpty) 'comment': comment,
  };

  Map<String, Object?> toStorage() => {...toJson(), 'name': name, 'priceDelta': priceDelta};

  static SelectedModifier? tryParse(Object? json) {
    if (json is! Map) return null;
    final group = json['group_id'], option = json['option_id'];
    if (group is! int || option is! int) return null;
    return SelectedModifier(
      groupId: group,
      optionId: option,
      name: json['name'] is String ? json['name']! as String : '',
      priceDelta: json['priceDelta'] is int ? json['priceDelta']! as int : (json['price_delta'] as num?)?.toInt() ?? 0,
      comment: json['comment'] is String ? json['comment']! as String : null,
    );
  }

  /// Modifiers of a server cart or order line.
  static List<SelectedModifier> listFromServer(Object? json) => json is List ? [for (final m in json) ?tryParse(m)] : const [];

  /// Part of the cart line key: the same cake with another text is another line.
  String get key => '$groupId.$optionId${comment == null || comment!.isEmpty ? '' : ':${comment.hashCode}'}';
}

/// One line in the cart. [key] separates the same product in different
/// variants (e.g. 750 g vs 2 kg Medovik, or a custom cake configuration).
class CartLine {
  const CartLine({
    required this.key,
    required this.product,
    required this.unitPrice,
    required this.weightGrams,
    required this.qty,
    this.note,
    this.modifiers = const [],
  });

  final String key;
  final Product product;
  final int unitPrice;
  final int weightGrams;
  final int qty;
  final String? note;

  /// Options picked on the product card; [unitPrice] already includes them.
  final List<SelectedModifier> modifiers;

  int get total => unitPrice * qty;

  CartLine copyWith({int? qty}) => CartLine(
    key: key,
    product: product,
    unitPrice: unitPrice,
    weightGrams: weightGrams,
    qty: qty ?? this.qty,
    note: note,
    modifiers: modifiers,
  );

  /// Saves the line with a small product snapshot (name, photo, price), so
  /// the cart shows instantly on the next launch without a catalog request.
  Map<String, Object?> toJson() => {
    'key': key,
    'unitPrice': unitPrice,
    'weightGrams': weightGrams,
    'qty': qty,
    if (note != null) 'note': note,
    if (modifiers.isNotEmpty) 'modifiers': [for (final m in modifiers) m.toStorage()],
    'product': {
      'id': product.id,
      'categoryId': product.categoryId,
      'name': {'ru': product.name.ru, 'kk': product.name.kk},
      'price': product.price,
      'weightGrams': product.weightGrams,
      'image': product.image,
    },
  };

  /// Returns null for a malformed entry, so one bad line never loses the cart.
  static CartLine? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final p = json['product'];
    if (p is! Map) return null;
    final name = p['name'];
    final key = json['key'], unitPrice = json['unitPrice'], weight = json['weightGrams'], qty = json['qty'];
    final id = p['id'], categoryId = p['categoryId'], price = p['price'], pWeight = p['weightGrams'], image = p['image'];
    if (key is! String || unitPrice is! int || weight is! int || qty is! int || qty <= 0) return null;
    if (id is! String || categoryId is! String || price is! int || pWeight is! int || image is! String) return null;
    if (name is! Map || name['ru'] is! String || name['kk'] is! String) return null;
    final note = json['note'];
    return CartLine(
      key: key,
      product: Product(
        id: id,
        categoryId: categoryId,
        name: LocalizedText(name['ru'] as String, name['kk'] as String),
        price: price,
        weightGrams: pWeight,
        image: image,
      ),
      unitPrice: unitPrice,
      weightGrams: weight,
      qty: qty,
      note: note is String ? note : null,
      modifiers: SelectedModifier.listFromServer(json['modifiers']),
    );
  }
}

class CartState {
  const CartState(this.lines);

  final List<CartLine> lines;

  int get count => lines.fold(0, (s, l) => s + l.qty);
  int get subtotal => lines.fold(0, (s, l) => s + l.total);
  bool get isEmpty => lines.isEmpty;
  int get deliveryFee => subtotal >= MockData.freeDeliveryFrom || isEmpty ? 0 : MockData.deliveryFee;
  int get total => subtotal + deliveryFee;
}

/// On-device cart. Starts empty and is saved after every change, so it
/// survives an app restart.
class CartController extends Notifier<CartState> {
  static const _maxQty = 99;

  @override
  CartState build() {
    final raw = ref.read(keyValueStoreProvider).getString(StoreKeys.cart);
    if (raw == null) return const CartState([]);
    try {
      final list = jsonDecode(raw);
      if (list is! List) return const CartState([]);
      return CartState([for (final e in list) ?CartLine.tryFromJson(e)]);
    } on FormatException {
      return const CartState([]);
    }
  }

  @override
  set state(CartState value) {
    super.state = value;
    final store = ref.read(keyValueStoreProvider);
    final save = value.isEmpty
        ? store.remove(StoreKeys.cart)
        : store.setString(StoreKeys.cart, jsonEncode([for (final l in value.lines) l.toJson()]));
    save.ignore();
  }

  void add(
    Product product, {
    ProductVariant? variant,
    int qty = 1,
    String? keySuffix,
    int? unitPrice,
    String? note,
    List<SelectedModifier> modifiers = const [],
  }) {
    final weight = variant?.weightGrams ?? product.weightGrams;
    final mods = modifiers.isEmpty ? '' : '-${modifiers.map((m) => m.key).join('+')}';
    final key = '${product.id}-${keySuffix ?? weight}$mods';
    final lines = [...state.lines];
    final i = lines.indexWhere((l) => l.key == key);
    if (i >= 0) {
      lines[i] = lines[i].copyWith(qty: (lines[i].qty + qty).clamp(1, _maxQty));
    } else {
      lines.add(
        CartLine(
          key: key,
          product: product,
          unitPrice: unitPrice ?? (variant?.price ?? product.price) + modifiers.fold(0, (s, m) => s + m.priceDelta),
          weightGrams: weight,
          qty: qty.clamp(1, _maxQty),
          note: note ?? (modifiers.isEmpty ? null : _describe(modifiers)),
          modifiers: modifiers,
        ),
      );
    }
    state = CartState(lines);
  }

  /// "With inscription «Happy birthday»" for the cart line.
  static String? _describe(List<SelectedModifier> modifiers) {
    final texts = [for (final m in modifiers) ?(m.comment?.isNotEmpty ?? false) ? m.comment : null];
    return texts.isEmpty ? null : texts.join(', ');
  }

  void increment(String key) => _update(key, 1);
  void decrement(String key) => _update(key, -1);

  void clear() => state = const CartState([]);

  /// Puts back a previously saved cart (used by "Undo").
  void restore(CartState saved) => state = saved;

  void _update(String key, int delta) {
    final lines = <CartLine>[];
    for (final l in state.lines) {
      if (l.key != key) {
        lines.add(l);
      } else if (l.qty + delta > 0) {
        lines.add(l.copyWith(qty: (l.qty + delta).clamp(1, _maxQty)));
      }
    }
    state = CartState(lines);
  }
}

final cartProvider = NotifierProvider<CartController, CartState>(CartController.new);
