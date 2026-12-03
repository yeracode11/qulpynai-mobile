import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/auth/auth_controller.dart';
import 'api/api_client.dart';
import 'models/models.dart';
import 'ordr/ordr_auth.dart';
import 'ordr/ordr_repositories.dart';
import 'repositories/repositories.dart';

// Repositories: swap the mock for a real implementation here.
// With API_BASE_URL set, menu, stores, sign-in and profile come from ORDR;
// delivery zones and orders are still mocks.
final catalogRepositoryProvider = Provider<CatalogRepository>((ref) {
  final api = ref.watch(apiClientProvider);
  return api == null ? const MockCatalogRepository() : OrdrCatalogRepository(api);
});
final storesRepositoryProvider = Provider<StoresRepository>((ref) {
  final api = ref.watch(apiClientProvider);
  return api == null ? const MockStoresRepository() : OrdrStoresRepository(api);
});
final deliveryRepositoryProvider = Provider<DeliveryRepository>((ref) => const MockDeliveryRepository());
final ordersRepositoryProvider = Provider<OrdersRepository>((ref) => const MockOrdersRepository());
final authRepositoryProvider = Provider<AuthRepository>((ref) {
  final api = ref.watch(apiClientProvider);
  return api == null ? const MockAuthRepository() : OrdrAuthRepository(api);
});
final profileRepositoryProvider = Provider<ProfileRepository>((ref) {
  final api = ref.watch(apiClientProvider);
  return api == null ? const MockProfileRepository() : OrdrProfileRepository(api);
});
final authConfigProvider = FutureProvider<AuthConfig>((ref) => ref.watch(authRepositoryProvider).config());

// Read models.
final categoriesProvider = FutureProvider<List<Category>>((ref) => ref.watch(catalogRepositoryProvider).categories());
final promosProvider = FutureProvider<List<Promo>>((ref) => ref.watch(catalogRepositoryProvider).promos());
final hitsProvider = FutureProvider<List<Product>>((ref) => ref.watch(catalogRepositoryProvider).hits());
final upsellProvider = FutureProvider<List<Product>>((ref) => ref.watch(catalogRepositoryProvider).upsell());
final productsProvider = FutureProvider.family<List<Product>, String?>(
  (ref, categoryId) => ref.watch(catalogRepositoryProvider).products(categoryId: categoryId),
);
final productProvider = FutureProvider.family<Product, String>((ref, id) => ref.watch(catalogRepositoryProvider).product(id));
final reviewsProvider = FutureProvider.family<List<Review>, String>((ref, id) => ref.watch(catalogRepositoryProvider).reviews(id));
final cakeSizesProvider = FutureProvider<List<CakeSize>>((ref) => ref.watch(catalogRepositoryProvider).cakeSizes());
final cakeAddonsProvider = FutureProvider<List<CakeAddon>>((ref) => ref.watch(catalogRepositoryProvider).cakeAddons());
final storesProvider = FutureProvider<List<Store>>((ref) => ref.watch(storesRepositoryProvider).stores());
final deliveryZonesProvider = FutureProvider<List<DeliveryZone>>((ref) => ref.watch(deliveryRepositoryProvider).zones());
final ordersProvider = FutureProvider<List<Order>>((ref) => ref.watch(ordersRepositoryProvider).orders());
final profileProvider = FutureProvider<UserProfile>((ref) {
  // Reload on sign-in and sign-out; ORDR answers 401 to a guest.
  ref.watch(authProvider);
  return ref.watch(profileRepositoryProvider).me();
});
final bonusRulesProvider = FutureProvider<BonusRules>((ref) => ref.watch(profileRepositoryProvider).bonusRules());
