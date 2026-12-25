import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/auth/login_screen.dart';
import '../features/auth/otp_screen.dart';
import '../features/cart/cart_screen.dart';
import '../features/checkout/address_map_screen.dart';
import '../features/checkout/checkout_screen.dart';
import '../features/checkout/card_payment_screen.dart';
import '../features/checkout/payment_screen.dart';
import '../features/favorites/favorites_screen.dart';
import '../features/home/home_screen.dart';
import '../features/menu/category_screen.dart';
import '../features/menu/menu_screen.dart';
import '../features/notifications/notifications_screen.dart';
import '../features/onboarding/onboarding_screen.dart';
import '../features/orders/order_details_screen.dart';
import '../features/orders/orders_screen.dart';
import '../core/widgets/product_widgets.dart';
import '../features/product/product_screen.dart';
import '../features/product/reviews_screen.dart';
import '../features/profile/profile_screen.dart';
import '../core/utils/launch.dart';
import '../features/legal/legal_doc_screen.dart';
import '../features/profile/bonus_join.dart';
import '../features/profile/edit_profile_screen.dart';
import '../features/search/search_screen.dart';
import '../features/stores/stores_screen.dart';
import '../features/support/support_screen.dart';
import '../data/providers.dart';
import 'tab_bar.dart';

final rootNavigatorKey = GlobalKey<NavigatorState>();

/// All routes. Tabs live in a [StatefulShellRoute] so each tab keeps its
/// own stack; full-screen flows (product, cart, checkout) sit on the root.
/// Where an app link opens: `qulpynai://order/<id>` (ORDR sends the
/// customer there after card payment, API 9.2) is that order's screen.
/// Null for ordinary in-app locations.
String? appLinkLocation(Uri uri) {
  if (uri.scheme != appLinkScheme) return null;
  final segments = [if (uri.host.isNotEmpty) uri.host, ...uri.pathSegments.where((s) => s.isNotEmpty)];
  // <id> is ORDR's order id (not always a number); the order screen also
  // accepts an order number.
  if (segments.length >= 2 && segments[0] == 'order') {
    return '/profile/orders/${Uri.encodeComponent(segments[1])}';
  }
  return '/home';
}

/// Custom URL scheme registered in Info.plist and AndroidManifest.xml.
const appLinkScheme = 'qulpynai';

final appRouter = GoRouter(
  navigatorKey: rootNavigatorKey,
  initialLocation: '/onboarding',
  redirect: (context, state) {
    final target = appLinkLocation(state.uri);
    if (target != null && target != '/home') {
      // Payment is confirmed a few seconds after the return: poll the order.
      ProviderScope.containerOf(context, listen: false).read(ordersFastPollProvider.notifier).start();
    }
    return target;
  },
  routes: [
    GoRoute(path: '/onboarding', builder: (_, _) => const OnboardingScreen()),
    GoRoute(
      path: '/login',
      builder: (_, state) => LoginScreen(next: state.uri.queryParameters['next']),
    ),
    GoRoute(
      path: '/otp',
      builder: (_, state) => OtpScreen(phone: state.uri.queryParameters['phone'] ?? '', next: state.uri.queryParameters['next']),
    ),
    StatefulShellRoute.indexedStack(
      builder: (context, state, shell) => _TabShell(shell: shell),
      branches: [
        StatefulShellBranch(
          routes: [GoRoute(path: '/home', builder: (_, _) => const HomeScreen())],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/menu',
              builder: (_, _) => const MenuScreen(),
              routes: [
                GoRoute(
                  path: 'category/:id',
                  builder: (_, s) => CategoryScreen(categoryId: s.pathParameters['id']!),
                ),
              ],
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [GoRoute(path: '/stores', builder: (_, _) => const StoresScreen())],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/profile',
              builder: (_, _) => const ProfileScreen(),
              routes: [
                GoRoute(
                  path: 'orders',
                  builder: (_, _) => const OrdersScreen(),
                  routes: [
                    GoRoute(
                      path: ':ref',
                      parentNavigatorKey: rootNavigatorKey,
                      builder: (_, s) => OrderDetailsScreen(orderRef: s.pathParameters['ref']!),
                    ),
                  ],
                ),
                GoRoute(path: 'edit', parentNavigatorKey: rootNavigatorKey, builder: (_, _) => const EditProfileScreen()),
              ],
            ),
          ],
        ),
      ],
    ),
    GoRoute(
      path: '/product/:id',
      parentNavigatorKey: rootNavigatorKey,
      builder: (_, s) =>
          ProductScreen(productId: s.pathParameters['id']!, from: ProductList.values.asNameMap()[s.uri.queryParameters['from']]),
      routes: [
        GoRoute(
          path: 'reviews',
          redirect: (_, s) => reviewsEnabled ? null : '/product/${s.pathParameters['id']}',
          builder: (_, s) => ReviewsScreen(productId: s.pathParameters['id']!),
        ),
      ],
    ),
    GoRoute(path: '/cart', parentNavigatorKey: rootNavigatorKey, builder: (_, _) => const CartScreen()),
    GoRoute(path: '/checkout', parentNavigatorKey: rootNavigatorKey, builder: (_, _) => const CheckoutScreen()),
    GoRoute(path: '/payment', parentNavigatorKey: rootNavigatorKey, builder: (_, _) => const PaymentScreen()),
    GoRoute(
      path: '/pay',
      parentNavigatorKey: rootNavigatorKey,
      redirect: (_, s) => (Uri.tryParse(s.uri.queryParameters['url'] ?? '')?.hasScheme ?? false) ? null : '/profile/orders',
      builder: (_, s) => CardPaymentScreen(
        url: Uri.parse(s.uri.queryParameters['url']!),
        orderNumber: int.tryParse(s.uri.queryParameters['order'] ?? ''),
      ),
    ),
    GoRoute(path: '/address', parentNavigatorKey: rootNavigatorKey, builder: (_, _) => const AddressMapScreen()),
    GoRoute(
      path: '/search',
      parentNavigatorKey: rootNavigatorKey,
      builder: (_, s) => SearchScreen(categoryId: s.uri.queryParameters['category']),
    ),
    GoRoute(path: '/favorites', parentNavigatorKey: rootNavigatorKey, builder: (_, _) => const FavoritesScreen()),
    GoRoute(path: '/notifications', parentNavigatorKey: rootNavigatorKey, builder: (_, _) => const NotificationsScreen()),
    GoRoute(path: '/bonus/join', parentNavigatorKey: rootNavigatorKey, builder: (_, _) => const BonusJoinScreen()),
    GoRoute(
      path: '/legal/:doc',
      parentNavigatorKey: rootNavigatorKey,
      builder: (_, state) =>
          LegalDocScreen(
            doc: LegalDoc.values.firstWhere((d) => d.name == state.pathParameters['doc'], orElse: () => LegalDoc.all),
            page: Uri.tryParse(state.uri.queryParameters['url'] ?? ''),
          ),
    ),
    GoRoute(path: '/support', parentNavigatorKey: rootNavigatorKey, builder: (_, _) => const SupportScreen()),
  ],
);

class _TabShell extends StatelessWidget {
  const _TabShell({required this.shell});

  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true,
      body: shell,
      bottomNavigationBar: QTabBar(
        currentIndex: shell.currentIndex,
        onTap: (i) => shell.goBranch(i, initialLocation: i == shell.currentIndex),
      ),
    );
  }
}
