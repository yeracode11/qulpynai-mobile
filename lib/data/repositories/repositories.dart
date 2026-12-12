import '../../features/auth/auth_controller.dart';
import '../mock/mock_data.dart';
import '../models/models.dart';

/// Every repository below is an interface with a mock implementation.
/// When the backend is ready, add a real implementation and swap it
/// in `data/providers.dart` — screens don't change.

const _latency = Duration(milliseconds: 350);

abstract interface class CatalogRepository {
  Future<List<Category>> categories();
  Future<List<Product>> products({String? categoryId});
  Future<List<Promo>> promos();
  Future<List<Product>> hits();
  Future<List<Product>> upsell();
  Future<Product> product(String id);
  Future<List<Review>> reviews(String productId);
  Future<void> addReview(String productId, Review review);

  /// Ids of products matching [query], best first; null when the backend
  /// has no search and the app filters the menu itself.
  Future<List<String>?> search(String query);
}

class MockCatalogRepository implements CatalogRepository {
  const MockCatalogRepository();

  @override
  Future<List<String>?> search(String query) async => null;

  @override
  Future<List<Category>> categories() => Future.delayed(_latency, () => MockData.categories);

  @override
  Future<List<Product>> products({String? categoryId}) => Future.delayed(
    _latency,
    () => categoryId == null ? MockData.products : MockData.products.where((p) => p.categoryId == categoryId).toList(),
  );

  @override
  Future<List<Promo>> promos() => Future.delayed(_latency, () => MockData.promos);

  @override
  Future<List<Product>> hits() => Future.delayed(_latency, () => _byIds(MockData.hitIds));

  @override
  Future<List<Product>> upsell() => Future.delayed(_latency, () => _byIds(MockData.upsellIds));

  @override
  Future<Product> product(String id) => Future.delayed(_latency, () => MockData.products.firstWhere((p) => p.id == id));

  @override
  Future<List<Review>> reviews(String productId) =>
      Future.delayed(_latency, () => [...?_userReviews[productId]?.reversed, ...MockData.reviews]);

  static final Map<String, List<Review>> _userReviews = {};

  @override
  Future<void> addReview(String productId, Review review) => Future.delayed(_latency, () => (_userReviews[productId] ??= []).add(review));

  List<Product> _byIds(List<String> ids) => [for (final id in ids) MockData.products.firstWhere((p) => p.id == id)];
}

abstract interface class StoresRepository {
  Future<List<Store>> stores();

  /// When delivery orders are taken in the city; null offers fixed slots.
  Future<OrderTiming?> deliveryTiming();
}

class MockStoresRepository implements StoresRepository {
  const MockStoresRepository();

  @override
  Future<List<Store>> stores() => Future.delayed(_latency, () => MockData.stores);

  @override
  Future<OrderTiming?> deliveryTiming() async => null;
}

abstract interface class DeliveryRepository {
  Future<List<DeliveryZone>> zones();
}

class MockDeliveryRepository implements DeliveryRepository {
  const MockDeliveryRepository();

  @override
  Future<List<DeliveryZone>> zones() => Future.delayed(_latency, () => MockData.deliveryZones);
}

abstract interface class OrdersRepository {
  Future<List<Order>> orders();

  /// Places an order and returns its number. [total] is what the customer
  /// pays after [bonusUsed] bonuses were written off.
  Future<int> placeOrder({required int total, required List<OrderLine> lines, int bonusUsed = 0});
}

class MockOrdersRepository implements OrdersRepository {
  const MockOrdersRepository();

  static final List<Order> _placed = [];

  @override
  Future<List<Order>> orders() => Future.delayed(_latency, () => [..._placed.reversed, ...MockData.orders]);

  @override
  Future<int> placeOrder({required int total, required List<OrderLine> lines, int bonusUsed = 0}) =>
      Future.delayed(const Duration(milliseconds: 800), () {
        final number = 10483 + _placed.length;
        MockProfileRepository._applyBonus(spent: bonusUsed, earned: MockData.bonusRules.earned(total));
        _placed.add(
          Order(
            number: number,
            total: total,
            date: DateTime.now(),
            status: OrderStatus.accepted,
            itemsCount: lines.fold(0, (sum, l) => sum + l.qty),
            etaMinutes: 45,
            lines: lines,
          ),
        );
        return number;
      });
}

/// Which sign-in buttons to show (ORDR `auth/config`).
class AuthConfig {
  const AuthConfig({required this.channels, this.preferred, this.otpLength = 4, this.resendSeconds = 42});

  /// `phone` and/or `telegram`; empty means sign-in is closed right now.
  final List<String> channels;
  final String? preferred;
  final int otpLength;
  final int resendSeconds;

  bool get phone => channels.contains('phone');
  bool get telegram => channels.contains('telegram');
}

/// Link to the Telegram bot that confirms the phone number.
class TelegramLink {
  const TelegramLink({required this.token, required this.url, required this.expiresIn});

  final String token;
  final Uri url;
  final Duration expiresIn;
}

/// Answer of the Telegram sign-in poll.
sealed class TelegramStatus {
  const TelegramStatus();
}

final class TelegramPending extends TelegramStatus {
  const TelegramPending();
}

final class TelegramExpired extends TelegramStatus {
  const TelegramExpired();
}

final class TelegramConfirmed extends TelegramStatus {
  const TelegramConfirmed(this.session);

  final AuthSession session;
}

abstract interface class AuthRepository {
  Future<AuthConfig> config();

  Future<void> requestCode(String phone);

  /// Returns a session when the code is accepted, null when it's wrong.
  Future<AuthSession?> verifyCode(String phone, String code);

  /// Bot link for Telegram sign-in; [previousToken] renews an expired one.
  Future<TelegramLink> telegramLink({String? previousToken});

  /// Polled every 2 s while the customer is in Telegram.
  Future<TelegramStatus> telegramStatus(String token);

  /// New token pair for [session], or null when it can't be renewed.
  Future<AuthSession?> refresh(AuthSession session);

  /// Ends the session on the server.
  Future<void> logout();
}

class MockAuthRepository implements AuthRepository {
  const MockAuthRepository();

  /// The only code the mock accepts. Shown on the OTP screen in mock mode.
  static const testCode = '1234';

  @override
  Future<AuthConfig> config() async => const AuthConfig(channels: ['phone']);

  @override
  Future<void> requestCode(String phone) => Future.delayed(_latency);

  @override
  Future<AuthSession?> verifyCode(String phone, String code) =>
      Future.delayed(_latency, () => code == testCode ? AuthSession(token: 'mock-$phone', phone: phone) : null);

  @override
  Future<TelegramLink> telegramLink({String? previousToken}) => throw UnsupportedError('no Telegram sign-in in mock mode');

  @override
  Future<TelegramStatus> telegramStatus(String token) async => const TelegramExpired();

  @override
  Future<AuthSession?> refresh(AuthSession session) async => session;

  @override
  Future<void> logout() async {}
}

/// Deleting the customer's account (App Store guideline 5.1.1(v)).
///
/// ORDR has no delete call yet, so the live implementation files a request
/// in our site admin and a manager deletes the customer in ORDR within a
/// few days ([SiteAccountDeletionRepository]). Once ORDR adds a delete
/// endpoint, implement this over ORDR, return 0 days and swap it in at
/// `accountDeletionRepositoryProvider`; the screens stay as they are.
abstract interface class AccountDeletionRepository {
  /// Asks to delete the account of [session]'s customer. Returns in how
  /// many days it will be gone (0 when deleted right away). Throws
  /// `ApiException` when the request didn't go through.
  Future<int> requestDeletion(AuthSession session);
}

class MockAccountDeletionRepository implements AccountDeletionRepository {
  const MockAccountDeletionRepository();

  @override
  Future<int> requestDeletion(AuthSession session) => Future.delayed(_latency, () => 7);
}

abstract interface class ProfileRepository {
  Future<UserProfile> me();
  Future<void> updateAddress(Address address);

  /// Saves the changed profile fields (ORDR `profile/update`).
  Future<void> updateProfile(ProfileChanges changes);
  Future<BonusRules> bonusRules();
}

class MockProfileRepository implements ProfileRepository {
  const MockProfileRepository();

  static UserProfile _me = MockData.user;

  @override
  Future<UserProfile> me() => Future.delayed(_latency, () => _me);

  @override
  Future<void> updateAddress(Address address) => Future.delayed(_latency, () => _me = _me.copyWith(address: address));

  @override
  Future<void> updateProfile(ProfileChanges changes) => Future.delayed(_latency, () => _me = _me.copyWith(changes: changes));

  @override
  Future<BonusRules> bonusRules() => Future.delayed(_latency, () => MockData.bonusRules);

  static void _applyBonus({required int spent, required int earned}) {
    final balance = _me.bonus - spent;
    _me = _me.copyWith(bonus: (balance < 0 ? 0 : balance) + earned);
  }
}
