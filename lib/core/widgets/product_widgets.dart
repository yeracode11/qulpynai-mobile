import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/models.dart';
import '../../features/cart/cart_controller.dart';
import '../../features/favorites/favorites_controller.dart';
import '../../features/fulfilment/fulfilment_sheet.dart';
import '../theme/app_colors.dart';
import '../theme/app_gloss.dart';
import '../theme/app_text.dart';
import '../utils/format.dart';
import '../utils/l10n.dart';
import 'buttons.dart';
import 'call_center_sheet.dart';
import 'visuals.dart';

/// Height of a [ProductGridCard] cell: the design's 276 px, taller with
/// large system text so the name, price and button still fit.
double productGridExtent(BuildContext context) {
  final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
  return 276 + (scale > 1 ? (scale - 1) * 150 : 0);
}

/// Lists a product card can be opened from and swiped through.
enum ProductList { hits }

/// Route of the product card; [from] picks what a sideways swipe goes through.
String productPath(String id, {ProductList? from}) => from == null ? '/product/$id' : '/product/$id?from=${from.name}';

Future<void> addToCartWithToast(BuildContext context, WidgetRef ref, Product p) async {
  HapticFeedback.lightImpact();
  // ORDR won't take it in an online cart; the call centre takes the order.
  if (p.callCenterOnly) {
    showCallCenterSheet(context, p);
    return;
  }
  // On ORDR's stop list: adding it would only fail at checkout.
  if (!p.inStock) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(context.l10n.outOfStockText)));
    return;
  }
  // Options (size, inscription) are picked on the product card first.
  if (p.hasModifiers) {
    unawaited(context.push('/product/${p.id}'));
    return;
  }
  // Delivery address or pickup store first, as on the site.
  if (!await ensureFulfilment(context, ref) || !context.mounted) return;
  ref.read(cartProvider.notifier).add(p);
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text('${context.l10n.addedToCart}: ${context.tr(p.name)}', maxLines: 2, overflow: TextOverflow.ellipsis),
        duration: const Duration(seconds: 3),
        action: SnackBarAction(label: context.l10n.goToCart, textColor: AppColors.white, onPressed: () => context.push('/cart')),
      ),
    );
}

/// The round "+" on a product card; a phone for call-centre-only items.
class AddProductButton extends ConsumerWidget {
  const AddProductButton({super.key, required this.product});

  final Product product;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!product.callCenterOnly && !product.inStock) {
      return Semantics(
        label: context.l10n.outOfStock,
        child: ExcludeSemantics(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(color: AppColors.divider, borderRadius: BorderRadius.circular(18)),
            child: Text(context.l10n.outOfStock, style: AppText.ui(11, weight: FontWeight.w700, color: AppColors.muted)),
          ),
        ),
      );
    }
    return AddRoundButton(
      tooltip: product.callCenterOnly ? context.l10n.viaCallCenter : context.l10n.addToCart,
      icon: product.callCenterOnly ? Icons.call_rounded : Icons.add_rounded,
      onPressed: () => unawaited(addToCartWithToast(context, ref, product)),
    );
  }
}

/// Heart toggle for a product; filled red when the product is in favorites.
class FavoriteButton extends ConsumerWidget {
  const FavoriteButton({super.key, required this.productId, this.size = 22});

  final String productId;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isFavorite = ref.watch(favoritesProvider.select((s) => s.contains(productId)));
    return IconButton(
      tooltip: isFavorite ? context.l10n.removeFavorite : context.l10n.favorite,
      isSelected: isFavorite,
      onPressed: () {
        HapticFeedback.selectionClick();
        ref.read(favoritesProvider.notifier).toggle(productId);
      },
      icon: Icon(
        isFavorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
        size: size,
        color: isFavorite ? AppColors.red : AppColors.muted,
      ),
    );
  }
}

/// Two-column grid card (design 1i).
class ProductGridCard extends ConsumerWidget {
  const ProductGridCard({super.key, required this.product, this.from});

  final Product product;

  /// List the product card swipes through, e.g. [ProductList.hits];
  /// null swipes through the product's category.
  final ProductList? from;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return DecoratedBox(
      decoration: BoxDecoration(gradient: AppGloss.panel, borderRadius: BorderRadius.circular(24), boxShadow: AppGloss.card),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(24),
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: () => context.push(productPath(product.id, from: from)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 6, 6, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                Container(
                  height: 150,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(18)),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Positioned.fill(
                        child: AppImage(src: product.image, fit: BoxFit.cover),
                      ),
                      PositionedDirectional(top: 0, end: 0, child: FavoriteButton(productId: product.id)),
                      if (product.isNew)
                        PositionedDirectional(
                          top: 10,
                          start: 10,
                          child: Container(
                            height: 22,
                            padding: const EdgeInsetsDirectional.symmetric(horizontal: 8),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(color: AppColors.greenText, borderRadius: BorderRadius.circular(11)),
                            child: Text(
                              l10n.newBadge,
                              style: AppText.ui(10, weight: FontWeight.w700, color: AppColors.white),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsetsDirectional.symmetric(horizontal: 6),
                  // Two lines of the name, as tall as the system text needs.
                  child: SizedBox(
                    height: MediaQuery.textScalerOf(context).scale(34),
                    child: Text(
                      context.tr(product.name),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.ui(13, height: 1.25),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsetsDirectional.symmetric(horizontal: 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 3,
                          children: [
                            Text(formatTenge(product.price), style: AppText.num(16)),
                            if (product.weightGrams > 0)
                              Text(
                                formatWeight(product.weightGrams),
                                style: AppText.ui(11, weight: FontWeight.w500, color: AppColors.muted),
                              ),
                          ],
                        ),
                      ),
                      AddProductButton(product: product),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Horizontal shelf card (design 1c).
class ProductShelfCard extends ConsumerWidget {
  const ProductShelfCard({super.key, required this.product, this.from});

  final Product product;

  /// List the product card swipes through, e.g. [ProductList.hits];
  /// null swipes through the product's category.
  final ProductList? from;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SizedBox(
      width: 156,
      child: GestureDetector(
        onTap: () => context.push(productPath(product.id, from: from)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Container(
              height: 156,
              width: double.infinity,
              decoration: BoxDecoration(color: AppColors.white, borderRadius: BorderRadius.circular(24)),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  ProductPhoto(asset: product.image, size: 128),
                  PositionedDirectional(
                    end: 8,
                    bottom: 8,
                    child: AddProductButton(product: product),
                  ),
                ],
              ),
            ),
            Text(context.tr(product.name), maxLines: 2, style: AppText.ui(13, height: 1.25)),
            Text(formatTenge(product.price), style: AppText.num(15)),
          ],
        ),
      ),
    );
  }
}

(Color, Color) categoryColors(CategoryTone tone) => switch (tone) {
  CategoryTone.red => (AppColors.redSoft, AppColors.redDark),
  CategoryTone.teal => (AppColors.tealSoft, AppColors.tealDark),
  CategoryTone.cream => (AppColors.cream, AppColors.brown),
  CategoryTone.green => (AppColors.greenSoft, AppColors.greenDark),
  CategoryTone.white => (AppColors.white, AppColors.ink),
};

/// Bundled photo for a category tile (Figma 1.0 menu), picked by the
/// category's Russian name, and the colour its title takes on that photo.
/// Null when no bundled photo fits: the tile then shows the product photo.
(String, Color)? categoryArt(Category c) {
  final name = c.name.ru.toLowerCase();
  bool has(List<String> words) => words.any(name.contains);
  if (has(['полуфабрик'])) return ('assets/images/menu/semi.jpg', AppColors.primaryInk);
  if (has(['торт'])) return ('assets/images/menu/cakes.jpg', AppColors.white);
  if (has(['пирог', 'бәліш'])) return ('assets/images/menu/pies.jpg', AppColors.white);
  if (has(['напит', 'кофе', 'чай', 'сок'])) return ('assets/images/menu/drinks.jpg', AppColors.white);
  if (has(['десерт', 'пирожн', 'сладк'])) return ('assets/images/menu/desserts.jpg', AppColors.white);
  if (has(['выпеч', 'хлеб', 'булоч', 'круассан'])) return ('assets/images/menu/bakery.jpg', const Color(0xFF554141));
  return null;
}

/// Category tile: a full-bleed photo with the name in the top corner.
class CategoryTile extends StatelessWidget {
  const CategoryTile({super.key, required this.category});

  final Category category;

  @override
  Widget build(BuildContext context) {
    // ORDR's own category picture comes first, then the bundled art.
    final photo = category.photo;
    final art = photo == null ? categoryArt(category) : null;
    final full = photo != null || art != null;
    final (bg, fg) = categoryColors(category.tone);
    final title = photo != null ? AppColors.white : (art?.$2 ?? fg);
    final light = title == AppColors.white;
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(24), boxShadow: AppGloss.card),
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push('/menu/category/${category.id}'),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (photo != null)
                Image.network(
                  photo,
                  fit: BoxFit.cover,
                  excludeFromSemantics: true,
                  errorBuilder: (_, _, _) => ColoredBox(color: bg),
                )
              else if (art != null)
                Image.asset(art.$1, fit: BoxFit.cover)
              else if (category.image case final image?)
                PositionedDirectional(end: -14, bottom: -14, width: 116, height: 116, child: ProductPhoto(asset: image, size: 116))
              else
                PositionedDirectional(
                  end: -14,
                  bottom: -14,
                  width: 110,
                  height: 110,
                  child: StripedPlaceholder(
                    label: context.l10n.photo,
                    shape: BoxShape.circle,
                    a: const Color(0x8CFFFFFF),
                    b: const Color(0x4DFFFFFF),
                    stripe: 8,
                    labelColor: const Color(0x731F1A17),
                  ),
                ),
              // Darkens the top of a photo so a white name stays readable.
              if (full && light)
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.center,
                      colors: [Color(0x66000000), Color(0x00000000)],
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(15, 16, 15, 0),
                child: Text(context.tr(category.name), style: AppText.heading(full ? 20 : 17, color: title, height: 1.0)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 2-column grid of category tiles.
class CategoryGrid extends StatelessWidget {
  const CategoryGrid({super.key, required this.categories});

  final List<Category> categories;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      itemCount: categories.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        mainAxisExtent: 172,
      ),
      itemBuilder: (_, i) => CategoryTile(category: categories[i]),
    );
  }
}
