import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/tab_bar.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_gloss.dart';
import '../../core/theme/app_text.dart';
import '../../core/utils/format.dart';
import '../../core/utils/l10n.dart';
import '../../core/widgets/banner_media.dart';
import '../../core/widgets/async_view.dart';
import '../../core/widgets/chips.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/lang_switch.dart';
import '../../core/widgets/product_widgets.dart';
import '../../core/widgets/pull_to_refresh.dart';
import '../../core/widgets/visuals.dart';
import '../../data/models/models.dart';
import '../../data/providers.dart';
import '../fulfilment/fulfilment_sheet.dart';
import '../update/update_prompt.dart';
import 'bonus_card.dart';
import 'promo_carousel.dart';

/// Home tab. Renders one of the three design directions (1a / 1b / 1c).
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return UpdatePrompt(
      child: switch (ref.watch(homeVariantProvider)) {
        HomeVariant.bento => const _HomeBento(),
        HomeVariant.catalog => const _HomeCatalog(),
        HomeVariant.editorial => const _HomeEditorial(),
      },
    );
  }
}

/// Address pill shown in the home headers.
class _AddressPill extends ConsumerWidget {
  const _AddressPill();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // How the order is received: the address for delivery, the store for pickup.
    final label = fulfilmentLabel(context, ref);
    final street = ref.watch(fulfilmentChosenProvider) ? '${label.title} · ${label.place}' : label.title;
    final pickup = ref.watch(fulfilmentChosenProvider) && ref.watch(fulfilmentProvider).atStore;
    return Semantics(
      button: true,
      child: GestureDetector(
        onTap: () => unawaited(chooseFulfilment(context, ref)),
        child: LiquidGlass(
          radius: 22,
          tint: const Color(0x66FFFFFF),
          child: Container(
            height: 44,
            padding: const EdgeInsetsDirectional.only(start: 10, end: 12),
            child: Row(
              spacing: 8,
              children: [
                Icon(pickup ? Icons.storefront_outlined : Icons.location_on_outlined, size: 22, color: AppColors.white, shadows: _textShadow),
                Expanded(
                  child: Text(
                    street,
                    style: AppText.ui(15, color: AppColors.white).copyWith(shadows: _textShadow),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: AppColors.white, shadows: _textShadow),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Keeps white text on the glass readable over a light photo.
const _textShadow = [Shadow(color: Color(0x40000000), blurRadius: 6)];

// ───────────────────────────── 1a · Bento ─────────────────────────────

class _HomeBento extends ConsumerWidget {
  const _HomeBento();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    // Full-height story banner; the sheet with the tiles peeks in below it.
    final screen = MediaQuery.sizeOf(context);
    final heroHeight = screen.height * .72;
    final logoBottom = PromoCarousel.logoBottom(
      ref.watch(promosProvider).value ?? const [],
      Size(screen.width, heroHeight),
    );
    // Under the status bar, and under the logo in the banner videos.
    final headerTop = math.max(MediaQuery.paddingOf(context).top + 6, logoBottom + 8);
    return Scaffold(
      body: PullToRefresh(
        onRefresh: () => refreshCatalog(ref),
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.only(bottom: tabBarClearance(context)),
          child: Stack(
            children: [
              // Promo stories.
              PromoCarousel(height: heroHeight),
              SafeArea(
                top: false,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(16, headerTop, 16, 0),
                  child: Row(
                    spacing: 10,
                    children: const [
                      Expanded(child: _AddressPill()),
                      LangBadge(glass: true),
                    ],
                  ),
                ),
              ),
              // Sheet with bento tiles.
              Container(
                margin: EdgeInsets.only(top: heroHeight - 16),
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
                decoration: const BoxDecoration(
                  color: AppColors.white,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const _BentoTiles(),
                    const _PromoStrip(),
                    ...switch (ref.watch(usualProductsProvider).value) {
                      final usual? when usual.isNotEmpty => [
                        const SizedBox(height: 20),
                        SectionHeader(title: l10n.usual, action: l10n.all, onAction: () => context.push('/profile/orders')),
                        const SizedBox(height: 12),
                        _ProductShelf(products: usual),
                      ],
                      _ => const [SizedBox(height: 4)],
                    },
                    const SizedBox(height: 16),
                    SectionHeader(title: l10n.hits, action: l10n.all, onAction: () => context.go('/menu')),
                    const SizedBox(height: 12),
                    AsyncView(
                      value: ref.watch(hitsProvider),
                      onRetry: () => ref.invalidate(hitsProvider),
                      loadingHeight: 260,
                      builder: (hits) => _ProductShelf(products: hits, from: ProductList.hits),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BentoTiles extends ConsumerWidget {
  const _BentoTiles();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final bonus = ref.watch(profileProvider).value?.bonus;
    final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
    return SizedBox(
      // Figma 1.0: 192 px, taller with large system text.
      height: 192 + (textScale > 1 ? (textScale - 1) * 80 : 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          Expanded(
            flex: 197,
            child: _Tile(
              color: AppColors.primary.withValues(alpha: .5),
              padding: const EdgeInsets.all(13),
              onTap: () => openBonusCard(context, ref),
              child: const BonusQrTile(),
            ),
          ),
          Expanded(
            flex: 148,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 6,
              children: [
                Expanded(
                  child: _Tile(
                    color: AppColors.primary,
                    onTap: () {
                      ref.read(fulfilmentProvider.notifier).set(FulfilmentMode.pickup);
                      context.go('/stores');
                    },
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 4,
                      children: [
                        Text(
                          l10n.pickup,
                          style: AppText.ui(15, weight: FontWeight.w700, color: AppColors.white),
                        ),
                        Flexible(
                          child: Text(
                            l10n.pickupSub,
                            overflow: TextOverflow.fade,
                            style: AppText.ui(12, weight: FontWeight.w500, color: AppColors.white),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: _Tile(
                    color: AppColors.primary,
                    onTap: () => context.go('/profile'),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(l10n.bonuses, style: AppText.ui(12, color: AppColors.white)),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(
                            bonus == null ? '—' : formatThousands(bonus),
                            style: AppText.num(26, color: AppColors.white),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Bento tile: a flat colour with a light sheen on the top half.
class _Tile extends StatelessWidget {
  const _Tile({required this.color, required this.child, required this.onTap, this.padding = const EdgeInsets.all(16)});

  final Color color;
  final Widget child;
  final VoidCallback onTap;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(20);
    return DecoratedBox(
      decoration: BoxDecoration(color: color, borderRadius: radius, boxShadow: AppGloss.card),
      child: DecoratedBox(
        decoration: BoxDecoration(gradient: AppGloss.sheen, borderRadius: radius),
        child: Material(
          type: MaterialType.transparency,
          borderRadius: radius,
          child: InkWell(
            borderRadius: radius,
            onTap: onTap,
            child: Padding(padding: padding, child: child),
          ),
        ),
      ),
    );
  }
}

/// Banner under the tiles ("Тәтті комбо", Figma 1.0), managed in the site
/// admin as a "strip" banner. Takes no room while there is none.
class _PromoStrip extends ConsumerWidget {
  const _PromoStrip();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final promo = ref.watch(promoStripProvider).value;
    if (promo == null) return const SizedBox.shrink();
    final link = promo.link;
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Semantics(
        button: link != null,
        label: promoLabel(context, promo),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: AspectRatio(
            aspectRatio: 350 / 120,
            child: Material(
              color: AppColors.primary,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  BannerMedia(
                    image: promo.image,
                    video: promo.video,
                    download: ref.watch(bannerVideosAllowedProvider),
                    alignment: Alignment(0, promo.imageAlignment),
                  ),
                  if (link != null) InkWell(onTap: () => openPromoLink(context, link, switchTab: true)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Products from the customer's recent orders ("Вам как всегда?").
final usualProductsProvider = FutureProvider<List<Product>>((ref) async {
  final orders = await ref.watch(ordersProvider.future);
  final ids = <String>{for (final o in orders) ...o.lines.map((l) => l.productId)}.take(6);
  // Fetched together; a product that left the menu is skipped.
  final products = await Future.wait([
    for (final id in ids) ref.watch(productProvider(id).future).then<Product?>((p) => p, onError: (Object _) => null),
  ]);
  return products.nonNulls.toList();
});

/// Horizontal row of product cards.
class _ProductShelf extends StatelessWidget {
  const _ProductShelf({required this.products, this.from});

  final List<Product> products;
  final ProductList? from;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: productGridExtent(context) + 16,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        padding: const EdgeInsets.only(bottom: 16),
        itemCount: products.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (_, i) => SizedBox(
          width: 169,
          child: ProductGridCard(product: products[i], from: from),
        ),
      ),
    );
  }
}

// ──────────────────────────── 1b · Catalog-first ────────────────────────────

class _HomeCatalog extends ConsumerWidget {
  const _HomeCatalog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final mode = ref.watch(fulfilmentProvider);
    return Scaffold(
      body: PullToRefresh(
        onRefresh: () => refreshCatalog(ref),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.only(bottom: tabBarClearance(context)),
          children: [
            Container(
              decoration: const BoxDecoration(
                color: AppColors.white,
                borderRadius: BorderRadius.vertical(bottom: Radius.circular(32)),
                boxShadow: [BoxShadow(color: Color(0x0D1F1A17), blurRadius: 20, offset: Offset(0, 6))],
              ),
              padding: EdgeInsets.fromLTRB(16, MediaQuery.paddingOf(context).top + 4, 16, 16),
              child: Column(
                spacing: 12,
                children: [
                  Row(
                    spacing: 10,
                    children: [
                      const QLogo(height: 30),
                      Expanded(
                        child: GestureDetector(
                          onTap: () => unawaited(chooseFulfilment(context, ref)),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 2,
                            children: [
                              Text(
                                fulfilmentLabel(context, ref).title,
                                style: AppText.ui(11, weight: FontWeight.w500, color: AppColors.muted),
                              ),
                              Row(
                                spacing: 4,
                                children: [
                                  Flexible(
                                    child: Text(
                                      fulfilmentLabel(context, ref).place,
                                      style: AppText.ui(15, weight: FontWeight.w700),
                                    ),
                                  ),
                                  const Icon(Icons.keyboard_arrow_down_rounded, size: 16),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      const LangBadge(height: 36, border: AppColors.line),
                    ],
                  ),
                  Segmented(
                    style: SegmentedStyle.light,
                    height: 44,
                    value: mode,
                    onChanged: (m) => unawaited(switchFulfilment(context, ref, m)),
                    options: [(FulfilmentMode.delivery, l10n.delivery), (FulfilmentMode.pickup, l10n.pickup)],
                  ),
                  const _SearchRow(),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
              child: AsyncView(
                value: ref.watch(categoriesProvider),
                onRetry: () => ref.invalidate(categoriesProvider),
                builder: (c) => CategoryGrid(categories: c),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SearchRow extends StatelessWidget {
  const _SearchRow();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Row(
      spacing: 10,
      children: [
        Expanded(
          child: Material(
            color: AppColors.bg,
            shape: const StadiumBorder(),
            child: InkWell(
              customBorder: const StadiumBorder(),
              onTap: () => context.push('/search'),
              child: Container(
                height: 48,
                padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
                child: Row(
                  spacing: 10,
                  children: [
                    const Icon(Icons.search_rounded, size: 18, color: AppColors.muted),
                    Flexible(
                      child: Text(
                        l10n.searchHint,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.ui(14, weight: FontWeight.w500, color: AppColors.muted),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        Tooltip(
          message: l10n.filters,
          child: Material(
            color: AppColors.bg,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () => context.push('/search'),
              child: const SizedBox.square(dimension: 48, child: Icon(Icons.tune_rounded, size: 20)),
            ),
          ),
        ),
      ],
    );
  }
}

// ──────────────────────────── 1c · Editorial ────────────────────────────

class _HomeEditorial extends ConsumerStatefulWidget {
  const _HomeEditorial();

  @override
  ConsumerState<_HomeEditorial> createState() => _HomeEditorialState();
}

class _HomeEditorialState extends ConsumerState<_HomeEditorial> {
  int _chip = 0;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final profile = ref.watch(profileProvider).value;
    final categories = ref.watch(categoriesProvider).value ?? const [];
    final selectedCategory = _chip == 0 || _chip > categories.length ? null : categories[_chip - 1].id;
    return Scaffold(
      body: PullToRefresh(
        onRefresh: () => refreshCatalog(ref),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top + 8, bottom: tabBarClearance(context)),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Row(
                          spacing: 6,
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: const BoxDecoration(color: AppColors.green, shape: BoxShape.circle),
                            ),
                            Flexible(
                              child: GestureDetector(
                                onTap: () => unawaited(chooseFulfilment(context, ref)),
                                child: Text(
                                  fulfilmentLabel(context, ref).place,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppText.ui(13, color: AppColors.muted),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const LangBadge(height: 30),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    _greeting(context, profile == null ? '' : context.tr(profile.name)),
                    style: AppText.heading(34, height: 1.18),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Material(
                color: AppColors.teal,
                borderRadius: BorderRadius.circular(28),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => context.go('/menu'),
                  child: SizedBox(
                    height: 200,
                    child: Stack(
                      children: [
                        PositionedDirectional(
                          end: -60,
                          bottom: -10,
                          height: 200,
                          child: Image.asset('assets/images/baganashil.png', excludeFromSemantics: true),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(18),
                          child: SizedBox(
                            width: 190,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 8,
                              children: [
                                Container(
                                  height: 26,
                                  padding: const EdgeInsetsDirectional.symmetric(horizontal: 10),
                                  decoration: BoxDecoration(color: AppColors.white, borderRadius: BorderRadius.circular(13)),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    spacing: 6,
                                    children: [
                                      Container(
                                        width: 6,
                                        height: 6,
                                        decoration: const BoxDecoration(color: AppColors.green, shape: BoxShape.circle),
                                      ),
                                      Flexible(
                                        child: Text(
                                          l10n.bakedDaily,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: AppText.ui(11, weight: FontWeight.w700, color: AppColors.tealDark),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Text(l10n.freshToday, style: AppText.heading(24, color: AppColors.white, height: 1.15)),
                                const SizedBox(height: 6),
                                Row(
                                  spacing: 6,
                                  children: [
                                    Text(
                                      l10n.promoCta,
                                      style: AppText.ui(13, weight: FontWeight.w700, color: AppColors.white),
                                    ),
                                    const Icon(Icons.arrow_forward_rounded, size: 14, color: AppColors.white),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 18),
            ChipRow(
              labels: [l10n.all, ...categories.take(4).map((c) => context.tr(c.name))],
              selected: _chip,
              onSelected: (i) => setState(() => _chip = i),
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 230,
              child: AsyncView(
                value: ref.watch(productsProvider(selectedCategory)),
                onRetry: () => ref.invalidate(productsProvider(selectedCategory)),
                builder: (products) => ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsetsDirectional.symmetric(horizontal: 16),
                  itemCount: products.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 12),
                  itemBuilder: (_, i) => ProductShelfCard(product: products[i]),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The delivery street, or a prompt to add one.

/// "Good morning/afternoon/evening/night, name" by the phone's clock.
String _greeting(BuildContext context, String name) {
  final l10n = context.l10n;
  final h = DateTime.now().hour;
  final hello = h >= 5 && h < 12
      ? l10n.greetMorning
      : h >= 12 && h < 17
      ? l10n.greetDay
      : h >= 17 && h < 23
      ? l10n.greetEvening
      : l10n.greetNight;
  return name.trim().isEmpty ? hello : '$hello, ${name.trim()}';
}
