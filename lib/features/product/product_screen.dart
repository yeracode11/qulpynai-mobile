import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_gloss.dart';
import '../../core/theme/app_text.dart';
import '../../core/utils/format.dart';
import '../../core/utils/l10n.dart';
import '../../core/widgets/async_view.dart';
import '../../core/widgets/buttons.dart';
import '../../core/widgets/call_center_sheet.dart';
import '../../core/widgets/chips.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/product_widgets.dart';
import '../../core/widgets/visuals.dart';
import '../fulfilment/fulfilment_sheet.dart';
import 'reviews_screen.dart';
import '../../data/models/models.dart';
import '../../data/providers.dart';
import '../cart/cart_controller.dart';
import '../favorites/favorites_controller.dart';
import '../../core/widgets/clear_button.dart';

/// 1d — product sheet: nutrition, tabs, sticky add-to-cart bar.
///
/// Swiping sideways goes to the next or previous product of the list it
/// was opened from ([from]), or else of its category, in menu order.
class ProductScreen extends ConsumerStatefulWidget {
  const ProductScreen({super.key, required this.productId, this.from});

  final String productId;
  final ProductList? from;

  @override
  ConsumerState<ProductScreen> createState() => _ProductScreenState();
}

class _ProductScreenState extends ConsumerState<ProductScreen> {
  /// Product ids to swipe through, fixed once known so a menu refresh
  /// doesn't move the page under the finger.
  List<String>? _ids;
  PageController? _pages;

  @override
  void dispose() {
    _pages?.dispose();
    super.dispose();
  }

  List<String>? _siblings() {
    if (widget.from == ProductList.hits) {
      final loaded = ref.watch(hitsProvider).value;
      if (loaded == null) return null; // wait, don't settle on the category
      final hits = [for (final p in loaded) p.id];
      if (hits.contains(widget.productId)) return hits;
    }
    final categoryId = ref.watch(productProvider(widget.productId)).value?.categoryId;
    if (categoryId == null) return null;
    final ids = [for (final p in ref.watch(productsProvider(categoryId)).value ?? const <Product>[]) p.id];
    return ids.contains(widget.productId) ? ids : null;
  }

  @override
  Widget build(BuildContext context) {
    final ids = _ids ??= _siblings();
    if (ids == null || ids.length < 2) {
      return Scaffold(body: _ProductPage(productId: widget.productId));
    }
    final pages = _pages ??= PageController(initialPage: ids.indexOf(widget.productId));
    return Scaffold(
      body: PageView.builder(
        controller: pages,
        itemCount: ids.length,
        itemBuilder: (_, i) => _ProductPage(key: ValueKey(ids[i]), productId: ids[i]),
      ),
    );
  }
}

class _ProductPage extends ConsumerWidget {
  const _ProductPage({super.key, required this.productId});

  final String productId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AsyncView(
      value: ref.watch(productProvider(productId)),
      loadingHeight: double.infinity,
      builder: (p) => _ProductBody(product: p),
    );
  }
}

class _ProductBody extends ConsumerStatefulWidget {
  const _ProductBody({required this.product});

  final Product product;

  @override
  ConsumerState<_ProductBody> createState() => _ProductBodyState();
}

class _ProductBodyState extends ConsumerState<_ProductBody> {
  int _variant = 0;
  int _tab = 0;

  Product get p => widget.product;

  ProductVariant get _current => p.variants.isEmpty ? ProductVariant(weightGrams: p.weightGrams, price: p.price) : p.variants[_variant];

  /// Picked options by group id (ORDR modifier groups), defaults first.
  late final Map<int, Set<int>> _picked = {
    for (final g in p.modifierGroups)
      g.id: {
        for (final o in g.options)
          if (o.isDefault && o.inStock) o.id,
      },
  };

  /// Text for options that take one, by option id.
  final Map<int, TextEditingController> _comments = {};

  TextEditingController _comment(int optionId) => _comments.putIfAbsent(optionId, () => TextEditingController()..addListener(_refresh));

  /// A group of one option with a text is shown as a plain text field:
  /// the option counts as picked while text is typed.
  static bool _isText(ModifierGroup g) => g.options.length == 1 && g.options.first.commentEnabled;

  /// Size by pieces (whole, half, quarter, slice): shown as picture tiles.
  static bool _isSize(ModifierGroup g) => g.single && g.options.length > 1 && g.options.every((o) => _pieceShare(o.name.ru) != null);

  /// Extras picked several at a time: shown as cards with a "+" button.
  static bool _isExtras(ModifierGroup g) => !g.single && !_isText(g);

  void _refresh() => setState(() {
    for (final g in p.modifierGroups.where(_isText)) {
      final o = g.options.first;
      _picked[g.id] = _comment(o.id).text.trim().isEmpty ? {} : {o.id};
    }
  });

  @override
  void dispose() {
    for (final c in _comments.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _toggle(ModifierGroup g, ModifierOption o) => setState(() {
    final picked = _picked[g.id]!;
    if (picked.contains(o.id)) {
      picked.remove(o.id);
    } else {
      if (g.single) {
        picked.clear();
      } else if (g.maxSelect > 0 && picked.length >= g.maxSelect) {
        // At the limit the earliest pick gives way, the others stay.
        picked.remove(picked.first);
      }
      picked.add(o.id);
    }
  });

  List<SelectedModifier> get _modifiers => [
    for (final g in p.modifierGroups)
      for (final o in g.options)
        if (_picked[g.id]!.contains(o.id))
          SelectedModifier(
            groupId: g.id,
            optionId: o.id,
            name: context.tr(o.name),
            priceDelta: o.priceDelta,
            comment: o.commentEnabled ? _comment(o.id).text.trim() : null,
          ),
  ];

  /// Required groups have enough picks and required texts are filled in.
  bool get _complete => p.modifierGroups.every((g) {
    final picked = _picked[g.id]!;
    if (g.required && picked.length < (g.minSelect < 1 ? 1 : g.minSelect)) return false;
    return g.options.every((o) => !picked.contains(o.id) || !o.commentRequired || _comment(o.id).text.trim().isNotEmpty);
  });

  int get _unitPrice => _current.price + _modifiers.fold(0, (s, m) => s + m.priceDelta);

  Future<void> _add() async {
    // Delivery address or pickup store first, as on the site.
    if (!await ensureFulfilment(context, ref) || !mounted) return;
    ref.read(cartProvider.notifier).add(p, variant: _current, modifiers: _modifiers);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.l10n.addedToCart), duration: const Duration(seconds: 1)));
    if (context.canPop()) context.pop();
  }

  Widget _textField(ModifierOption o, {required String hint}) => TextField(
    controller: _comment(o.id),
    maxLength: 60,
    textCapitalization: TextCapitalization.sentences,
    style: AppText.ui(15, weight: FontWeight.w500),
    decoration: InputDecoration(
      hintText: hint,
      hintStyle: AppText.ui(15, weight: FontWeight.w500, color: AppColors.muted),
      suffixIcon: ClearButton(controller: _comment(o.id)),
      filled: true,
      fillColor: AppColors.divider,
      counterText: '',
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final top = MediaQuery.paddingOf(context).top;
    final photoHeight = 400.0 + top - 54;
    final isFavorite = ref.watch(favoritesProvider.select((f) => f.contains(p.id)));
    final sections = [
      for (final (label, text) in [(l10n.tabComposition, context.tr(p.composition)), (l10n.tabStorage, context.tr(p.storage))])
        if (text.trim().isNotEmpty) (label, text.trim()),
    ];
    // Expand to the full screen so the add-to-cart bar sticks to the bottom
    // even when the content is shorter than the screen.
    return Stack(
      children: [
        const SizedBox.expand(),
        SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 140),
          child: Stack(
            children: [
              SizedBox(
                height: photoHeight,
                width: double.infinity,
                child: ColoredBox(
                  color: AppColors.bgDeep,
                  child: AppImage(src: p.image, fit: BoxFit.cover),
                ),
              ),
              Container(
                margin: EdgeInsets.only(top: photoHeight - 40),
                padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
                decoration: const BoxDecoration(
                  color: AppColors.bg,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 14,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 12,
                      children: [
                        Expanded(child: Text(context.tr(p.name), style: AppText.heading(26, height: 1.23))),
                        // No rating badge until the product has reviews.
                        if (reviewsEnabled && p.reviewsCount > 0)
                          Material(
                            color: AppColors.white,
                            shape: const StadiumBorder(),
                            child: InkWell(
                              customBorder: const StadiumBorder(),
                              onTap: () => context.push('/product/${p.id}/reviews'),
                              child: Container(
                                height: 28,
                                padding: const EdgeInsetsDirectional.symmetric(horizontal: 10),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  spacing: 4,
                                  children: [
                                    const Icon(Icons.star_rounded, size: 16, color: AppColors.red),
                                    Text(p.rating.toStringAsFixed(1), style: AppText.num(13)),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (context.tr(p.description).isNotEmpty)
                      Text(
                        context.tr(p.description),
                        style: AppText.ui(14, weight: FontWeight.w500, color: AppColors.inkSoft, height: 1.43),
                      ),
                    if (p.variants.isNotEmpty)
                      Wrap(
                        spacing: 8,
                        children: [
                          for (var i = 0; i < p.variants.length; i++)
                            QChip(
                              label: formatWeight(p.variants[i].weightGrams),
                              selected: i == _variant,
                              numeric: true,
                              onTap: () => setState(() => _variant = i),
                            ),
                        ],
                      ),
                    for (final g in p.modifierGroups.where((g) => !_isExtras(g)))
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 10,
                        children: [
                          Text(
                            g.required && !_isSize(g) ? '${context.tr(g.name)} *' : context.tr(g.name),
                            style: AppText.ui(16, weight: FontWeight.w700),
                          ),
                          if (_isSize(g))
                            _SizePicker(
                              photo: p.image,
                              options: [
                                for (final o in g.options)
                                  if (o.inStock) o,
                              ],
                              picked: _picked[g.id]!,
                              onPick: (o) => _picked[g.id]!.contains(o.id) ? null : _toggle(g, o),
                            )
                          else if (_isText(g))
                            _textField(g.options.first, hint: context.tr(g.options.first.name))
                          else ...[
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final o in g.options)
                                  if (o.inStock)
                                    QChip(
                                      label: o.priceDelta > 0 ? '${context.tr(o.name)} +${formatTenge(o.priceDelta)}' : context.tr(o.name),
                                      selected: _picked[g.id]!.contains(o.id),
                                      onTap: () => _toggle(g, o),
                                    ),
                              ],
                            ),
                            for (final o in g.options)
                              if (o.commentEnabled && _picked[g.id]!.contains(o.id)) _textField(o, hint: context.tr(o.name)),
                          ],
                        ],
                      ),
                    const SizedBox(height: 2),
                    // Only sections with text: ORDR often has no storage notes.
                    if (sections.length > 1)
                      _Tabs(
                        labels: [for (final (label, _) in sections) label],
                        selected: _tab.clamp(0, sections.length - 1),
                        onSelected: (i) => setState(() => _tab = i),
                      )
                    else if (sections.length == 1)
                      Text(sections.single.$1, style: AppText.ui(16, weight: FontWeight.w700)),
                    if (sections.isNotEmpty)
                      Text(
                        sections[_tab.clamp(0, sections.length - 1)].$2,
                        style: AppText.ui(13, weight: FontWeight.w500, color: AppColors.inkSoft, height: 1.46),
                      ),
                    if (p.nutrition case final n?) _NutritionCard(n: n),
                    for (final g in p.modifierGroups.where(_isExtras)) ...[
                      Text(context.tr(g.name), style: AppText.ui(16, weight: FontWeight.w700)),
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        padding: EdgeInsets.zero,
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          mainAxisSpacing: 12,
                          crossAxisSpacing: 12,
                          mainAxisExtent: 220 + (MediaQuery.textScalerOf(context).scale(14) / 14 - 1).clamp(0, 2) * 60,
                        ),
                        itemCount: g.options.where((o) => o.inStock).length,
                        itemBuilder: (_, i) {
                          final o = g.options.where((o) => o.inStock).elementAt(i);
                          return _ExtraCard(option: o, picked: _picked[g.id]!.contains(o.id), onTap: () => _toggle(g, o));
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Row(
              spacing: 10,
              children: [
                const BackCircleButton(icon: Icons.close_rounded),
                const Spacer(),
                CircleIconButton(
                  icon: Icons.ios_share_rounded,
                  tooltip: l10n.share,
                  onPressed: () => SharePlus.instance.share(
                    ShareParams(text: '${l10n.shareText(context.tr(p.name), formatTenge(_current.price))}\nhttps://qulpynai.kz'),
                  ),
                ),
                CircleIconButton(
                  icon: isFavorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                  foreground: AppColors.red,
                  tooltip: isFavorite ? l10n.removeFavorite : l10n.favorite,
                  onPressed: () => ref.read(favoritesProvider.notifier).toggle(p.id),
                ),
              ],
            ),
          ),
        ),
        // Floating add-to-cart button with the price.
        PositionedDirectional(
          start: 16,
          end: 16,
          bottom: 0,
          child: SafeArea(
            top: false,
            minimum: const EdgeInsets.only(bottom: 16),
            child: Center(
              child: LiquidGlass(
                radius: 34,
                tint: const Color(0xD9FFFFFF),
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: p.callCenterOnly
                      ? Semantics(
                          button: true,
                          label: '${l10n.viaCallCenter}, ${formatTenge(_unitPrice)}',
                          child: ExcludeSemantics(
                            child: Material(
                              color: AppColors.primary,
                              shape: const StadiumBorder(),
                              child: InkWell(
                                customBorder: const StadiumBorder(),
                                onTap: () => showCallCenterSheet(context, p),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    spacing: 8,
                                    children: [
                                      const Icon(Icons.call_rounded, color: AppColors.white, size: 22),
                                      Text(
                                        l10n.viaCallCenter,
                                        style: AppText.ui(18, weight: FontWeight.w700, color: AppColors.white, height: 1.55),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        )
                      : !p.inStock
                      ? Semantics(
                          label: l10n.outOfStock,
                          child: ExcludeSemantics(
                            child: Material(
                              color: AppColors.divider,
                              shape: const StadiumBorder(),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
                                child: Text(
                                  l10n.outOfStock,
                                  style: AppText.ui(18, weight: FontWeight.w700, color: AppColors.muted, height: 1.55),
                                ),
                              ),
                            ),
                          ),
                        )
                      : Semantics(
                          button: true,
                          enabled: _complete,
                          label: '${l10n.addToCart}, ${formatTenge(_unitPrice)}',
                          child: ExcludeSemantics(
                            child: Material(
                              color: _complete ? AppColors.primary : AppColors.primary.withValues(alpha: .5),
                              shape: const StadiumBorder(),
                              child: InkWell(
                                customBorder: const StadiumBorder(),
                                onTap: _complete ? () => unawaited(_add()) : null,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
                                  child: Text('+ ${formatTenge(_unitPrice)}', style: AppText.num(22, color: AppColors.white, height: 1.27)),
                                ),
                              ),
                            ),
                          ),
                        ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _NutritionCard extends StatelessWidget {
  const _NutritionCard({required this.n});

  final Nutrition n;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    String d(double v) => v.toStringAsFixed(1).replaceAll('.', ',');
    final cells = [('${n.kcal}', l10n.kcal), (d(n.protein), l10n.protein), (d(n.fat), l10n.fat), (d(n.carbs), l10n.carbs)];
    return QCard(
      radius: 24,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          Text(l10n.per100, style: AppText.ui(12, color: AppColors.muted)),
          Row(
            children: [
              for (final (v, label) in cells)
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Text(v, style: AppText.num(17)),
                      Text(
                        label,
                        style: AppText.ui(11, weight: FontWeight.w500, color: AppColors.muted),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Tabs extends StatelessWidget {
  const _Tabs({required this.labels, required this.selected, required this.onSelected});

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.line)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          spacing: 20,
          children: [
            for (var i = 0; i < labels.length; i++)
              Semantics(
                selected: i == selected,
                button: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onSelected(i),
                  child: Container(
                    padding: const EdgeInsets.only(bottom: 10),
                    decoration: BoxDecoration(
                      border: Border(bottom: BorderSide(color: i == selected ? AppColors.primary : Colors.transparent, width: 2)),
                    ),
                    child: Text(
                      labels[i],
                      style: AppText.ui(
                        14,
                        weight: i == selected ? FontWeight.w700 : FontWeight.w600,
                        color: i == selected ? AppColors.ink : AppColors.muted,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Share of a whole cake an option name stands for, or null if the name
/// isn't a size: whole 1, half ½, quarter ¼, slice ⅛.
double? _pieceShare(String ru) {
  final n = ru.toLowerCase();
  if (n.contains('целы')) return 1;
  if (n.contains('половин')) return .5;
  if (n.contains('четверт')) return .25;
  if (n.contains('кусоч') || n.contains('кусок')) return .125;
  return null;
}

/// Size tiles: the product photo cut to the share of the cake each size is.
class _SizePicker extends StatelessWidget {
  const _SizePicker({required this.photo, required this.options, required this.picked, required this.onPick});

  final String photo;
  final List<ModifierOption> options;
  final Set<int> picked;
  final ValueChanged<ModifierOption> onPick;

  @override
  Widget build(BuildContext context) {
    final big = MediaQuery.textScalerOf(context).scale(10) > 13;
    return Row(
      spacing: 10,
      children: [
        for (final o in options)
          Expanded(
            child: Semantics(
              button: true,
              selected: picked.contains(o.id),
              label: context.tr(o.name),
              child: ExcludeSemantics(
                child: GestureDetector(
                  onTap: () => onPick(o),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    padding: const EdgeInsets.fromLTRB(4, 8, 4, 6),
                    decoration: BoxDecoration(
                      color: picked.contains(o.id) ? AppColors.primarySoft : AppColors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: picked.contains(o.id) ? AppColors.primary : Colors.transparent),
                      boxShadow: AppGloss.card,
                    ),
                    child: Column(
                      spacing: 2,
                      children: [
                        SizedBox.square(
                          dimension: 52,
                          // The whole cake faded, with the share this size is in full colour.
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              Opacity(opacity: .22, child: ClipOval(child: _zoomed(photo))),
                              ClipPath(clipper: _PieceClipper(_pieceShare(o.name.ru) ?? 1), child: _zoomed(photo)),
                            ],
                          ),
                        ),
                        Text(
                          context.tr(o.name),
                          maxLines: big ? 2 : 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: AppText.ui(
                            12,
                            weight: FontWeight.w700,
                            color: picked.contains(o.id) ? AppColors.primaryInk : AppColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Product photo zoomed so the cake, not the plate margin, fills the circle.
Widget _zoomed(String photo) => Transform.scale(
  scale: 1.25,
  child: AppImage(src: photo, fit: BoxFit.cover),
);

/// Circle (the cake seen from above) cut to a wedge of [share].
class _PieceClipper extends CustomClipper<Path> {
  const _PieceClipper(this.share);

  final double share;

  @override
  Path getClip(Size size) {
    final rect = Offset.zero & size;
    if (share >= 1) return Path()..addOval(rect.deflate(2));
    final circle = rect.deflate(2);
    final sweep = share * 2 * 3.141592653589793;
    // Pieces start at 12 o'clock and go clockwise, like a clock face.
    const pi = 3.141592653589793;
    final start = -pi / 2;
    return Path()
      ..moveTo(circle.center.dx, circle.center.dy)
      ..arcTo(circle, start, sweep, false)
      ..close();
  }

  @override
  bool shouldReclip(_PieceClipper old) => old.share != share;
}

/// Extra (candle, gift box) as a card with a "+" that adds it to the cake.
class _ExtraCard extends StatelessWidget {
  const _ExtraCard({required this.option, required this.picked, required this.onTap});

  final ModifierOption option;
  final bool picked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: AppGloss.panel,
        borderRadius: BorderRadius.circular(24),
        boxShadow: AppGloss.card,
        border: Border.all(color: picked ? AppColors.primary : Colors.transparent, width: 1.5),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 6, 6, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                Expanded(
                  child: DecoratedBox(
                    decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(18)),
                    child: Center(
                      child: Icon(
                        option.name.ru.toLowerCase().contains('свеч') ? Icons.cake_outlined : Icons.card_giftcard_rounded,
                        size: 44,
                        color: AppColors.faint,
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 6),
                  child: Text(context.tr(option.name), maxLines: 2, overflow: TextOverflow.ellipsis, style: AppText.ui(14, height: 1.1)),
                ),
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 6),
                  child: Row(
                    children: [
                      Expanded(child: Text(formatTenge(option.priceDelta), style: AppText.num(15))),
                      CircleIconButton(
                        icon: picked ? Icons.check_rounded : Icons.add_rounded,
                        tooltip: picked ? l10n.removeExtra : l10n.addToCart,
                        onPressed: onTap,
                        background: AppColors.primary,
                        foreground: AppColors.white,
                        size: 36,
                        shadow: true,
                      ),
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
