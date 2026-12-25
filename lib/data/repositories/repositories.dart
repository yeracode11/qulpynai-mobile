import '../../features/auth/auth_controller.dart';
import '../models/bonus_program.dart';
import '../models/models.dart';

/// Repository interfaces. The app implements them over the ORDR API
/// (`data/ordr/`) and wires them in `data/providers.dart`; tests use fakes.

abstract interface class CatalogRepository {
  Future<List<Category>> categories();
  Future<List<Product>> products({String? categoryId});
  Future<List<Product>> hits();
  Future<List<Product>> upsell();
  Future<Product> product(String id);
  Future<List<Review>> reviews(String productId);
  Future<void> addReview(String productId, Review review);

  /// Ids of products matching [query], best first; null when the backend
  /// has no search and the app filters the menu itself.
  Future<List<String>?> search(String query);
}

abstract interface class StoresRepository {
  Future<List<Store>> stores();

  /// When delivery orders are taken in the city; null offers fixed slots.
  Future<OrderTiming?> deliveryTiming();
}

abstract interface class OrdersRepository {
  Future<List<Order>> orders();

  /// Places an order and returns its number. [total] is what the customer
  /// pays after [bonusUsed] bonuses were written off.
  Future<int> placeOrder({required int total, required List<OrderLine> lines, int bonusUsed = 0});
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

/// The city's bonus programme and joining it.
abstract interface class LoyaltyRepository {
  Future<BonusProgram> program();

  /// Whether the signed-in customer is a member and which fields to ask.
  Future<BonusJoinState> joinState();

  /// Joins with the customer's consents and issues the card. Joining twice
  /// returns the same card. Throws `ApiException` with a `loyalty.*` key,
  /// e.g. `loyalty.document_outdated`, when ORDR refuses.
  Future<BonusJoinResult> join(BonusJoinForm form);
}

abstract interface class ProfileRepository {
  Future<UserProfile> me();
  Future<void> updateAddress(Address address);

  /// Saves the changed profile fields (ORDR `profile/update`).
  Future<void> updateProfile(ProfileChanges changes);
  Future<BonusRules> bonusRules();

  /// Deletes the customer's account for good (ORDR `profile/delete`, App
  /// Store 5.1.1(v)); bonuses are lost. Throws `ApiException` with message
  /// `account.active_orders` (400) while an order is still in progress.
  Future<void> deleteAccount();
}
