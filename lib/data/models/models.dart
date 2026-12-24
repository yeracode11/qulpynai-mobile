import '../../core/geo/geo.dart';
import 'localized_text.dart';

export '../../core/geo/geo.dart' show GeoPoint;

export 'localized_text.dart';

/// A city the menu can be shown for (ORDR `cities`).
class City {
  const City({required this.id, required this.name, this.modes = const {'delivery', 'pickup'}});

  final int id;
  final LocalizedText name;

  /// Ways to get an order that work in the city (ORDR `mode_master`):
  /// `delivery`, `pickup`, `dine_in`, `express`.
  final Set<String> modes;
}

/// When a branch takes orders for one way of getting them (ORDR terminal
/// settings). All times are the branch's local time.
class OrderTiming {
  const OrderTiming({
    this.asap = true,
    this.scheduled = true,
    this.preorder = true,
    this.slotMinutes = 60,
    this.strictSlots = false,
    this.horizonDays = 3,
    this.prepMinutes = 0,
    this.cutoffMinutes = 0,
    this.hours = const {},
  });

  /// "As soon as possible" is offered.
  final bool asap;

  /// A time can be picked.
  final bool scheduled;

  /// Days after today can be picked.
  final bool preorder;
  final int slotMinutes;

  /// ORDR `strict_slots`: time left after the last full slot of the day is
  /// added to that slot (2-hour slots until 20:30 end with 18:00–20:30).
  /// Without it the leftover is dropped (18:00–20:00).
  final bool strictSlots;

  /// How many days ahead, today included, can be picked.
  final int horizonDays;

  /// The earliest slot today starts at least this long from now.
  final int prepMinutes;

  /// The last slot ends at least this long before closing.
  final int cutoffMinutes;

  /// Opening and closing minute by weekday (1 = Monday). A missing day is
  /// open round the clock; a day off is (1440, 0).
  final Map<int, (int, int)> hours;

  (int, int) hoursOn(int weekday) => hours[weekday] ?? (0, 24 * 60);

  /// Start times to offer on [day] days from [now]; `null` first means
  /// "as soon as possible". Empty when nothing can be picked that day.
  List<DateTime?> slots(DateTime now, int day) {
    if (day > 0 && !preorder) return const [];
    if (day >= horizonDays.clamp(1, 30)) return const [];
    final date = DateTime(now.year, now.month, now.day + day);
    var (open, close) = hoursOn(date.weekday);
    if (open >= 24 * 60 && close == 0) return const []; // day off
    if (close <= open) close += 24 * 60; // past midnight
    final step = slotMinutes <= 0 ? 60 : slotMinutes;
    final nowMinutes = now.hour * 60 + now.minute;
    // "As soon as possible" only while an order made now is ready before closing.
    final openNow = day == 0 && nowMinutes >= open && nowMinutes + prepMinutes <= close - cutoffMinutes;
    var first = open;
    if (day == 0) first = first > nowMinutes + prepMinutes ? first : nowMinutes + prepMinutes;
    first = (first + step - 1) ~/ step * step; // on the slot grid
    final out = <DateTime?>[if (day == 0 && asap && openNow) null];
    if (scheduled) {
      for (var m = first; m + step <= close - cutoffMinutes; m += step) {
        out.add(date.add(Duration(minutes: m)));
      }
    }
    return out;
  }

  /// When the slot starting at [start] ends: [slotMinutes] later, or, with
  /// [strictSlots], at the last order minute for the day's last slot when
  /// what is left after it is shorter than a slot.
  DateTime slotEnd(DateTime start) {
    final step = slotMinutes <= 0 ? 60 : slotMinutes;
    final end = start.add(Duration(minutes: step));
    if (!strictSlots) return end;
    final date = DateTime(start.year, start.month, start.day);
    var (open, close) = hoursOn(date.weekday);
    if (open >= 24 * 60 && close == 0) return end; // day off
    if (close <= open) close += 24 * 60; // past midnight
    final last = date.add(Duration(minutes: close - cutoffMinutes));
    final tail = last.difference(end).inMinutes;
    return tail > 0 && tail < step ? last : end;
  }

  /// When it opens next if it's closed at [now]; null while open (or when
  /// it never opens in the next week).
  DateTime? nextOpening(DateTime now) {
    final nowMinutes = now.hour * 60 + now.minute;
    for (var d = 0; d < 8; d++) {
      final date = DateTime(now.year, now.month, now.day + d);
      var (open, close) = hoursOn(date.weekday);
      if (open >= 24 * 60 && close == 0) continue; // day off
      if (close <= open) close += 24 * 60; // past midnight
      if (d == 0) {
        if (nowMinutes >= open && nowMinutes < close) return null;
        // Still inside yesterday's past-midnight hours.
        final (yOpen, yClose) = hoursOn(DateTime(now.year, now.month, now.day - 1).weekday);
        if (yClose <= yOpen && yClose > 0 && nowMinutes < yClose && !(yOpen >= 24 * 60 && yClose == 0)) return null;
        if (nowMinutes < open) return date.add(Duration(minutes: open));
        continue;
      }
      return date.add(Duration(minutes: open));
    }
    return null;
  }

  /// Days from today that have something to pick, at most [max].
  List<int> days(DateTime now, {int max = 7}) => [
    for (var d = 0; d < max; d++)
      if (slots(now, d).isNotEmpty) d,
  ];
}

/// Colour family of a category tile; the UI maps it to brand colours.
enum CategoryTone { red, teal, cream, green, white }

class Category {
  const Category({required this.id, required this.name, required this.tone, this.subcategories = const [], this.image, this.photo});

  final String id;

  /// Photo shown on the category tile: an asset path or an http(s) URL.
  /// Null shows the striped placeholder.
  final String? image;

  /// The category's own picture from ORDR (URL), shown full-bleed on the
  /// tile ahead of the bundled art; null when ORDR has none.
  final String? photo;
  final LocalizedText name;
  final CategoryTone tone;
  final List<LocalizedText> subcategories;
}

class Nutrition {
  const Nutrition({required this.kcal, required this.protein, required this.fat, required this.carbs});

  final int kcal;
  final double protein;
  final double fat;
  final double carbs;
}

class ProductVariant {
  const ProductVariant({required this.weightGrams, required this.price});

  final int weightGrams;
  final int price;
}

/// One choice in a [ModifierGroup], e.g. "With inscription" (+500 ₸).
class ModifierOption {
  const ModifierOption({
    required this.id,
    required this.name,
    this.priceDelta = 0,
    this.isDefault = false,
    this.inStock = true,
    this.commentEnabled = false,
    this.commentRequired = false,
  });

  final int id;
  final LocalizedText name;
  final int priceDelta;
  final bool isDefault;
  final bool inStock;

  /// The option takes text from the customer, e.g. the cake inscription.
  final bool commentEnabled;
  final bool commentRequired;
}

/// A choice on the product card (sauce, size, inscription).
class ModifierGroup {
  const ModifierGroup({
    required this.id,
    required this.name,
    required this.options,
    this.single = true,
    this.required = false,
    this.minSelect = 0,
    this.maxSelect = 1,
  });

  final int id;
  final LocalizedText name;
  final List<ModifierOption> options;
  final bool single;

  /// Required groups need [minSelect]…[maxSelect] picks; optional ones may stay empty.
  final bool required;
  final int minSelect;
  final int maxSelect;
}

class Product {
  const Product({
    required this.id,
    required this.categoryId,
    required this.name,
    required this.price,
    required this.weightGrams,
    this.image = 'assets/images/product1.png',
    this.isNew = false,
    this.rating = 4.8,
    this.reviewsCount = 0,
    this.description = const LocalizedText.same(''),
    this.composition = const LocalizedText.same(''),
    this.storage = const LocalizedText.same(''),
    this.nutrition,
    this.variants = const [],
    this.modifierGroups = const [],
    this.hasModifiers = false,
    this.callCenterOnly = false,
    this.callCenterPhone,
    this.callCenterWhatsapp,
    this.inStock = true,
    this.stopReason,
    this.availabilityReason,
  });

  final String id;
  final String categoryId;
  final LocalizedText name;
  final int price;
  final int weightGrams;
  final String image;
  final bool isNew;
  final double rating;
  final int reviewsCount;
  final LocalizedText description;
  final LocalizedText composition;
  final LocalizedText storage;
  final Nutrition? nutrition;
  final List<ProductVariant> variants;

  /// Options picked before adding to the cart (ORDR products only).
  final List<ModifierGroup> modifierGroups;

  /// Has options to pick on the card before adding (groups may not be loaded yet).
  final bool hasModifiers;

  /// ORDR `call_center_only`: sold only by phone through the call centre
  /// (the site shows "Через колл-центр"); ORDR refuses it in an online cart.
  final bool callCenterOnly;

  /// ORDR `call_center_phone` ("87471111818"), null when not sent.
  final String? callCenterPhone;

  /// ORDR `call_center_whatsapp` ("87471111818"), null when not sent.
  final String? callCenterWhatsapp;

  /// ORDR `in_stock`: false while the item is on the stop list.
  final bool inStock;

  /// ORDR `stop_reason`, as sent (text or key), when [inStock] is false.
  final String? stopReason;

  /// ORDR `availability_reason` (text or key) when `available_now` is false.
  final String? availabilityReason;
}

enum StoreStatus { open, closingSoon, closed }

/// Home-screen promo banner (story-style carousel).
class Promo {
  const Promo({required this.id, required this.image, this.title, this.subtitle, this.link, this.imageAlignment = 0, this.video});

  final String id;
  /// Text drawn over the banner; both are optional, a banner may be just
  /// its picture or video.
  final LocalizedText? title;
  final LocalizedText? subtitle;

  /// Asset path or http(s) URL; empty for a banner that is only a video.
  final String image;

  /// MP4 played silently in a loop as the banner's background, or null.
  final String? video;

  /// Vertical focus of the cover crop, -1 (top) … 1 (bottom).
  final double imageAlignment;

  /// In-app route opened on tap, e.g. `/menu/category/30`.
  final String? link;
}

class Store {
  const Store({
    required this.id,
    required this.name,
    required this.address,
    required this.phone,
    required this.location,
    required this.opensAt,
    required this.closesAt,
    this.timing = const {},
  });

  /// When this branch takes orders, by way of getting them (`pickup`,
  /// `dine_in`); empty without ORDR, where checkout offers fixed slots.
  final Map<String, OrderTiming> timing;

  final String id;
  final String name;

  /// Where the store's pin goes on the map.
  final GeoPoint location;
  final LocalizedText address;
  final String phone;

  /// Opening and closing time, minutes after midnight (closing at 00:00 is 1440).
  final int opensAt;
  final int closesAt;

  /// Store counts as closing soon in the last hour.
  static const closingSoonMinutes = 60;

  bool isOpenAt(DateTime time) => minutesToCloseAt(time) > 0;

  /// Minutes until closing at [time]; 0 when closed.
  int minutesToCloseAt(DateTime time) {
    final now = time.hour * 60 + time.minute;
    if (closesAt > opensAt) return now >= opensAt && now < closesAt ? closesAt - now : 0;
    // Works past midnight (e.g. 10:00–02:00).
    if (now >= opensAt) return closesAt + 24 * 60 - now;
    return now < closesAt ? closesAt - now : 0;
  }

  StoreStatus statusAt(DateTime time) {
    final left = minutesToCloseAt(time);
    if (left <= 0) return StoreStatus.closed;
    return left <= closingSoonMinutes ? StoreStatus.closingSoon : StoreStatus.open;
  }

  /// Closing time as `HH:MM`, e.g. `22:00`, `23:59`, `00:00`.
  String get closesAtLabel => _hhmm(closesAt);

  String get opensAtLabel => _hhmm(opensAt);

  static String _hhmm(int minutes) {
    final m = minutes % (24 * 60);
    return '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
  }
}

/// The tracker shows the first four as steps. [awaitingPayment] is an
/// order placed but not paid by card yet; [expired] wasn't paid in time.
enum OrderStatus { accepted, baking, onTheWay, delivered, cancelled, awaitingPayment, expired }

class OrderLine {
  const OrderLine(this.productId, this.qty, {this.image, this.name, this.unitPrice, this.lineTotal, this.options = const []});

  final String productId;
  final int qty;

  /// Photo URL the server sent with the order line, if any.
  final String? image;

  /// Name as it was ordered (ORDR sends it); when null it is looked up
  /// in the menu.
  final String? name;

  /// Price of one, and of the whole line, in tenge, as charged.
  final int? unitPrice;
  final int? lineTotal;

  /// Chosen modifiers, e.g. size or extras, as names.
  final List<String> options;
}

class Order {
  const Order({
    this.id,
    required this.number,
    required this.total,
    required this.date,
    required this.status,
    required this.itemsCount,
    this.etaMinutes,
    this.lines = const [],
    this.paymentUrl,
    this.pickup = false,
    this.subtotal,
    this.deliveryFee = 0,
    this.serviceFee = 0,
    this.paymentFee = 0,
    this.discount = 0,
    this.address,
    this.apartment,
    this.terminalId,
    this.comment,
    this.scheduledAt,
    this.paymentMethod,
    this.paid = false,
    this.handoverCode,
    this.bonusesEarned,
    this.bonusesCredited = false,
    this.bonusesSpent = 0,
  });

  /// Sum of the lines before fees and discounts; null when unknown.
  final int? subtotal;
  final int deliveryFee;
  final int serviceFee;
  final int paymentFee;
  final int discount;

  /// Delivery address and flat; null for pickup.
  final String? address;
  final String? apartment;

  /// ORDR terminal (store) the order goes to or is collected from.
  final int? terminalId;
  final String? comment;

  /// Time the customer asked for; null means "as soon as possible".
  final DateTime? scheduledAt;

  /// `kaspi`, `card`, `tiptoppay`, `cash`, … as ORDR names it.
  final String? paymentMethod;
  final bool paid;

  /// Code the customer says when collecting the order.
  final String? handoverCode;

  /// Bonuses for this order: expected or, when [bonusesCredited], already
  /// on the account. Null when the order isn't in the programme.
  final int? bonusesEarned;
  final bool bonusesCredited;
  final int bonusesSpent;

  /// Collected at a store (pickup or eat-in), so no courier steps.
  final bool pickup;

  /// Card payment page for an [OrderStatus.awaitingPayment] order whose
  /// link still works; null otherwise.
  final Uri? paymentUrl;

  /// What was ordered: product id and quantity. Used for thumbnails and "Repeat".
  final List<OrderLine> lines;

  /// Server id for requests (ORDR order id).
  final String? id;

  final int number;
  final int total;
  final DateTime date;
  final OrderStatus status;
  final int itemsCount;
  final int? etaMinutes;

  bool get isActive => switch (status) {
    OrderStatus.delivered || OrderStatus.cancelled || OrderStatus.expired => false,
    _ => true,
  };
}

class Review {
  const Review({required this.author, required this.rating, required this.daysAgo, required this.text, this.photos = 0});

  final String author;
  final int rating;
  final int daysAgo;
  final LocalizedText text;
  final int photos;
}

enum Gender { male, female }

class UserProfile {
  const UserProfile({
    required this.name,
    required this.phone,
    required this.bonus,
    required this.address,
    this.surname = '',
    this.email = '',
    this.birthday,
    this.gender,
    this.canJoinBonus = false,
    this.joinBonuses,
    this.bonusCard,
  });

  UserProfile copyWith({int? bonus, Address? address, ProfileChanges? changes}) => UserProfile(
    name: changes?.name == null ? name : LocalizedText.same(changes!.name!),
    surname: changes?.surname ?? surname,
    email: changes?.email ?? email,
    birthday: changes?.birthday ?? birthday,
    gender: changes?.gender ?? gender,
    phone: phone,
    bonus: bonus ?? this.bonus,
    address: address ?? this.address,
    canJoinBonus: canJoinBonus,
    joinBonuses: joinBonuses,
    bonusCard: bonusCard,
  );

  /// First name.
  final LocalizedText name;
  final String surname;
  final String phone;
  final String email;

  /// Set once; after that only an operator can change it (ORDR rule).
  final DateTime? birthday;
  final Gender? gender;
  final int bonus;
  final Address address;

  /// The bonus programme is on but the customer hasn't joined it yet
  /// (ORDR `cart/loyalty` member: false): no bonuses until they sign up.
  final bool canJoinBonus;

  /// Bonuses given for joining, when the programme offers them.
  final int? joinBonuses;

  /// The customer's bonus card (ORDR `loyalty/profile`), null until they
  /// join the programme or when ORDR doesn't send one.
  final BonusCard? bonusCard;

  /// First name and surname, for the profile header and the order recipient.
  LocalizedText get fullName => surname.isEmpty ? name : LocalizedText('${name.ru} $surname'.trim(), '${name.kk} $surname'.trim());
}

/// Bonus card from ORDR `loyalty/profile` (API 1.5, 10.4). The till finds
/// the customer by [number], so the QR code and barcode hold exactly it.
class BonusCard {
  const BonusCard({required this.number, this.frozen = false, this.showCode = true});

  /// Card number, digits only (`418203957716`).
  final String number;

  /// Frozen card: no code, the customer has to contact support.
  final bool frozen;

  /// Whether the till accepts the card; when false no code is shown.
  final bool showCode;

  /// Whether a code can be shown at the till.
  bool get scannable => showCode && !frozen && number.isNotEmpty;

  /// Number in groups of four, for the caption under the code.
  String get grouped =>
      [for (var i = 0; i < number.length; i += 4) number.substring(i, i + 4 > number.length ? number.length : i + 4)].join(' ');
}

/// Fields the customer changed on the edit screen; null means unchanged.
class ProfileChanges {
  const ProfileChanges({this.name, this.surname, this.email, this.birthday, this.gender});

  final String? name;
  final String? surname;
  final String? email;
  final DateTime? birthday;
  final Gender? gender;

  bool get isEmpty => name == null && surname == null && email == null && birthday == null && gender == null;
}

/// Loyalty rules: 1 bonus = 1 ₸. The customer can pay part of the goods
/// (not delivery) with bonuses and earns a share of what they paid.
class BonusRules {
  const BonusRules({required this.maxSharePercent, required this.earnPercent, this.minOrder = 0});

  /// Qulpynai's loyalty terms (confirmed by the owner): bonuses cover up to
  /// half of the goods, and 3% of what is paid comes back. ORDR doesn't
  /// serve them yet.
  static const qulpynai = BonusRules(maxSharePercent: 50, earnPercent: 3);

  /// Largest part of the goods subtotal that bonuses may cover, 0–100.
  final int maxSharePercent;

  /// Bonuses earned from the amount actually paid, 0–100.
  final int earnPercent;

  /// Goods subtotal below which bonuses can't be spent, tenge.
  final int minOrder;

  /// How many bonuses can go towards an order with this goods [subtotal].
  int maxWriteOff({required int balance, required int subtotal}) {
    if (subtotal <= 0 || subtotal < minOrder || balance <= 0) return 0;
    final cap = subtotal * maxSharePercent ~/ 100;
    return balance < cap ? balance : cap;
  }

  /// Bonuses credited for an order paid with [paid] tenge.
  int earned(int paid) => paid <= 0 ? 0 : paid * earnPercent ~/ 100;
}

class Address {
  const Address({
    required this.street,
    required this.apartment,
    required this.floor,
    this.location,
    this.coordinatesSource,
    this.entrance = '',
    this.intercom = '',
    this.comment = '',
  });

  final LocalizedText street;
  final String apartment;
  final String floor;
  final String entrance;
  final String intercom;

  /// For the courier about this address (gate, landmark), not the order.
  final String comment;

  Address copyWith({LocalizedText? street}) => Address(
    street: street ?? this.street,
    apartment: apartment,
    floor: floor,
    entrance: entrance,
    intercom: intercom,
    comment: comment,
    location: location,
    coordinatesSource: coordinatesSource,
  );

  /// The same address delivered to [point], found by [source]; a null
  /// point clears both (the customer still has to place the pin).
  Address at(GeoPoint? point, {String? source}) => Address(
    street: street,
    apartment: apartment,
    floor: floor,
    entrance: entrance,
    intercom: intercom,
    comment: comment,
    location: point,
    coordinatesSource: point == null ? null : source,
  );

  /// Where the courier goes: a house the geocoder found or the pin the
  /// customer placed. Null until then; never the map's start point.
  final GeoPoint? location;

  /// How [location] was found, sent to ORDR as `coordinates_source`: the
  /// geocoder's `provider`, or [manualSource] for a pin the customer
  /// placed. Null for addresses saved before this was recorded.
  final String? coordinatesSource;

  static const manualSource = 'manual';

  /// Fields for ORDR's cart (`cart/checkout/update`); empty without a point.
  Map<String, Object?> toOrdrFields() {
    final p = location;
    if (p == null) return const {};
    return {
      'coordinates': [p.lat, p.lng],
      'coordinates_source': ?coordinatesSource,
      'address': street.ru,
      'apartment': apartment,
      'floor': floor,
      'entrance': entrance,
      'intercom': intercom,
      'address_comment': comment,
    };
  }

  /// Nothing entered yet.
  bool get isEmpty => street.ru.trim().isEmpty && location == null;

  Map<String, Object?> toJson() => {
    'street': {'ru': street.ru, 'kk': street.kk},
    'apartment': apartment,
    'floor': floor,
    'entrance': entrance,
    'intercom': intercom,
    'comment': comment,
    if (location case final p?) 'location': [p.lat, p.lng],
    'coordinates_source': ?coordinatesSource,
  };

  /// Null for a malformed entry.
  static Address? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final street = json['street'];
    if (street is! Map || street['ru'] is! String) return null;
    final loc = json['location'];
    final source = json['coordinates_source'] is String ? json['coordinates_source'] as String : null;
    var location = loc is List && loc.length == 2 && loc[0] is num && loc[1] is num
        ? GeoPoint((loc[0] as num).toDouble(), (loc[1] as num).toDouble())
        : null;
    // Builds before 2026-12-23 saved the map's start point when the pin
    // was never moved; that isn't the customer's address (ORDR, Ilya).
    if (source == null && location == GeoPoint.almaty) location = null;
    return Address(
      street: LocalizedText(street['ru'] as String, street['kk'] is String ? street['kk'] as String : street['ru'] as String),
      apartment: json['apartment'] is String ? json['apartment'] as String : '',
      floor: json['floor'] is String ? json['floor'] as String : '',
      entrance: json['entrance'] is String ? json['entrance'] as String : '',
      intercom: json['intercom'] is String ? json['intercom'] as String : '',
      comment: json['comment'] is String ? json['comment'] as String : '',
      location: location,
      coordinatesSource: location == null ? null : source,
    );
  }
}

/// Delivery zone drawn on the map, mirrors the backend's `DeliveryZone`
/// (`GET /api/delivery-zones/`).
class DeliveryZone {
  const DeliveryZone({required this.id, required this.name, required this.color, required this.points, required this.price, this.freeFrom});

  final int id;
  final String name;

  /// Fill/stroke colour as ARGB, parsed from the backend's `#RRGGBB`.
  final int color;

  /// Outer ring of the polygon.
  final List<GeoPoint> points;

  /// Delivery price in this zone, tenge.
  final int price;

  /// Order sum from which delivery here is free, tenge; null if never.
  final int? freeFrom;

  bool contains(GeoPoint p) => pointInPolygon(p, points);
}
